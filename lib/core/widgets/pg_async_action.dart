import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/plategrid_theme.dart';
import 'pg_motion_widgets.dart';

/// Lifecycle states for a guarded async or rapid-tap UI action.
enum PgActionState { idle, processing, success, error }

/// System-wide anti-double-click & async processing state controller.
///
/// Prevents duplicate clicks while a [Future] is in-flight AND enforces a brief
/// post-completion cooldown window so rapid double-taps cannot re-trigger
/// mutations, navigation, or dialogs.
class PgActionGuard extends ChangeNotifier {
  PgActionGuard({
    this.defaultDebounceCooldown = const Duration(milliseconds: 250),
    this.defaultSuccessHoldDuration = const Duration(milliseconds: 550),
    this.defaultErrorHoldDuration = const Duration(milliseconds: 850),
    this.enforceCooldownInTests = false,
  });

  final Duration defaultDebounceCooldown;
  final Duration defaultSuccessHoldDuration;
  final Duration defaultErrorHoldDuration;
  final bool enforceCooldownInTests;

  PgActionState _state = PgActionState.idle;
  Object? _activeKey;
  Object? _lastError;
  DateTime? _cooldownUntil;
  Timer? _cooldownTimer;
  Timer? _resetTimer;
  bool _disposed = false;

  PgActionState get state => _state;
  Object? get activeKey => _activeKey;
  Object? get lastError => _lastError;

  bool get isProcessing => _state == PgActionState.processing;
  bool get isSuccess => _state == PgActionState.success;
  bool get isError => _state == PgActionState.error;

  bool get isInCooldown {
    if (PgMotion.isTestEnvironment && !enforceCooldownInTests) {
      return false;
    }
    final until = _cooldownUntil;
    if (until == null) {
      return false;
    }
    return DateTime.now().isBefore(until);
  }

  /// `true` while an async action is in-flight or within the cooldown window.
  bool get isLocked => isProcessing || isInCooldown;

  /// `true` when [key] is the currently processing action (or unkeyed lock).
  bool isProcessingKey(Object? key) =>
      isProcessing && (_activeKey == null || _activeKey == key);

  /// `true` when [key] is locked due to in-flight processing or cooldown.
  bool isLockedForKey(Object? key) =>
      isLocked && (_activeKey == null || _activeKey == key);

  /// Executes [action] if not currently locked by an in-flight call or cooldown.
  ///
  /// Synchronous callbacks execute immediately on the current frame with zero
  /// frame delay and schedule a cooldown unlock notification when needed. Async
  /// callbacks returning a [Future] immediately transition into
  /// [PgActionState.processing], lock out duplicate taps until settled,
  /// transition to [PgActionState.success] or [PgActionState.error], and stop
  /// all processing indicators upon completion.
  FutureOr<T?> run<T>(
    FutureOr<T> Function() action, {
    Object? key,
    Duration? debounceCooldown,
    Duration? successHoldDuration,
    Duration? errorHoldDuration,
    bool showSuccessState = true,
    bool rethrowError = true,
  }) {
    if (_disposed || isProcessing) return null;

    final cooldown = (PgMotion.isTestEnvironment && !enforceCooldownInTests)
        ? Duration.zero
        : (debounceCooldown ?? defaultDebounceCooldown);
    if (cooldown > Duration.zero && isInCooldown) {
      return null;
    }

    _resetTimer?.cancel();
    _resetTimer = null;

    try {
      final FutureOr<T> result = action();
      final Future<T>? pending = result is Future<T>
          ? result
          : (result is Future ? (result as Future).then((v) => v as T) : null);
      if (pending == null) {
        // True synchronous void/value action: already completed in same frame.
        _startCooldown(cooldown);
        if (cooldown > Duration.zero) {
          _safeNotify();
        }
        return result;
      }

      _cooldownTimer?.cancel();
      _cooldownTimer = null;
      _cooldownUntil = null;
      _state = PgActionState.processing;
      _activeKey = key;
      _lastError = null;
      _safeNotify();

      return _awaitFuture(
        pending,
        debounceCooldown: cooldown,
        successHoldDuration: successHoldDuration,
        errorHoldDuration: errorHoldDuration,
        showSuccessState: showSuccessState,
        rethrowError: rethrowError,
      );
    } catch (error) {
      _startCooldown(cooldown);
      _lastError = error;
      if (cooldown > Duration.zero) {
        _safeNotify();
      }
      if (rethrowError) rethrow;
      return null;
    }
  }

  Future<T?> _awaitFuture<T>(
    Future<T> future, {
    required Duration debounceCooldown,
    Duration? successHoldDuration,
    Duration? errorHoldDuration,
    required bool showSuccessState,
    required bool rethrowError,
  }) async {
    try {
      final value = await future;
      if (_disposed) return value;
      _startCooldown(debounceCooldown);

      final hold =
          successHoldDuration ??
          (PgMotion.isTestEnvironment
              ? Duration.zero
              : defaultSuccessHoldDuration);

      if (showSuccessState && hold > Duration.zero) {
        _state = PgActionState.success;
        _safeNotify();
        _scheduleReset(hold);
      } else {
        _state = PgActionState.idle;
        _activeKey = null;
        _safeNotify();
      }
      return value;
    } catch (error) {
      _lastError = error;
      if (!_disposed) {
        _startCooldown(debounceCooldown);
        final hold =
            errorHoldDuration ??
            (PgMotion.isTestEnvironment
                ? Duration.zero
                : defaultErrorHoldDuration);
        if (hold > Duration.zero) {
          _state = PgActionState.error;
          _safeNotify();
          _scheduleReset(hold);
        } else {
          _state = PgActionState.idle;
          _activeKey = null;
          _safeNotify();
        }
      }
      if (rethrowError) rethrow;
      return null;
    }
  }

  void _startCooldown(Duration cooldown) {
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    if (cooldown <= Duration.zero || _disposed) {
      _cooldownUntil = null;
      return;
    }
    _cooldownUntil = DateTime.now().add(cooldown);
    _cooldownTimer = Timer(cooldown, () {
      _cooldownTimer = null;
      _cooldownUntil = null;
      _safeNotify();
    });
  }

  void _scheduleReset(Duration delay) {
    _resetTimer?.cancel();
    _resetTimer = Timer(delay, () {
      _resetTimer = null;
      if (_disposed) return;
      _state = PgActionState.idle;
      _activeKey = null;
      _safeNotify();
    });
  }

  /// Resets guard state back to [PgActionState.idle].
  void reset() {
    _resetTimer?.cancel();
    _resetTimer = null;
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    _cooldownUntil = null;
    if (_disposed) return;
    _state = PgActionState.idle;
    _activeKey = null;
    _lastError = null;
    _safeNotify();
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _resetTimer?.cancel();
    _resetTimer = null;
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    _cooldownUntil = null;
    super.dispose();
  }
}

/// Builder widget that provides an isolated or shared [PgActionGuard] and
/// triggers rebuilds when the action state transitions.
class PgActionBuilder extends StatefulWidget {
  const PgActionBuilder({
    super.key,
    required this.onAction,
    required this.builder,
    this.guard,
    this.guardKey,
    this.debounceCooldown = const Duration(milliseconds: 250),
    this.showSuccessState = true,
  });

  final FutureOr<void> Function()? onAction;
  final Widget Function(
    BuildContext context,
    PgActionState state,
    bool isLocked,
    VoidCallback? trigger,
  )
  builder;
  final PgActionGuard? guard;
  final Object? guardKey;
  final Duration debounceCooldown;
  final bool showSuccessState;

  @override
  State<PgActionBuilder> createState() => _PgActionBuilderState();
}

class _PgActionBuilderState extends State<PgActionBuilder> {
  PgActionGuard? _ownedGuard;

  PgActionGuard get _guard => widget.guard ?? (_ownedGuard ??= PgActionGuard());

  @override
  void didUpdateWidget(covariant PgActionBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.guard == null && widget.guard != null) {
      _ownedGuard?.dispose();
      _ownedGuard = null;
    }
  }

  @override
  void dispose() {
    _ownedGuard?.dispose();
    super.dispose();
  }

  void _trigger() {
    final cb = widget.onAction;
    if (cb == null) return;
    _guard.run<void>(
      cb,
      key: widget.guardKey,
      debounceCooldown: widget.debounceCooldown,
      showSuccessState: widget.showSuccessState,
    );
  }

  @override
  Widget build(BuildContext context) {
    final guard = _guard;
    return ListenableBuilder(
      listenable: guard,
      builder: (context, _) {
        final key = widget.guardKey;
        final activeState = key == null || guard.activeKey == key
            ? guard.state
            : PgActionState.idle;
        final locked = guard.isLockedForKey(key);
        return widget.builder(
          context,
          activeState,
          locked,
          widget.onAction == null || locked ? null : _trigger,
        );
      },
    );
  }
}

/// Top or bottom 2.5px linear progress bar visible ONLY while [isProcessing] is `true`.
///
/// Stops and unmounts immediately when processing completes so widget tests
/// never hang on idle tickers.
class PgLinearProcessingBar extends StatelessWidget {
  const PgLinearProcessingBar({
    super.key,
    required this.isProcessing,
    this.color,
    this.height = 2.5,
  });

  final bool isProcessing;
  final Color? color;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (!isProcessing) return const SizedBox.shrink();
    final tokens = context.pgTokens;
    final barColor = color ?? tokens.primary;
    final reduced = PgMotion.reduced(context);

    return SizedBox(
      height: height,
      child: LinearProgressIndicator(
        value: reduced ? 0.65 : null,
        minHeight: height,
        color: barColor,
        backgroundColor: barColor.withValues(alpha: 0.16),
      ),
    );
  }
}

/// Anti-double-click [IconButton] that automatically displays a spinner while
/// an async callback is in-flight and a checkmark briefly on completion.
class PgAsyncIconButton extends StatefulWidget {
  const PgAsyncIconButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.onPressedAsync,
    this.tooltip,
    this.color,
    this.iconSize = 18,
    this.constraints = const BoxConstraints(
      minWidth: AppSpacing.minTouchTarget,
      minHeight: AppSpacing.minTouchTarget,
    ),
    this.padding,
    this.visualDensity,
    this.isLoading = false,
    this.guard,
    this.guardKey,
    this.actionKey,
    this.debounceCooldown = const Duration(milliseconds: 250),
    this.showSuccessFeedback = true,
  });

  final Widget icon;
  final FutureOr<void> Function()? onPressed;
  final FutureOr<void> Function()? onPressedAsync;
  final String? tooltip;
  final Color? color;
  final double iconSize;
  final BoxConstraints? constraints;
  final EdgeInsetsGeometry? padding;
  final VisualDensity? visualDensity;
  final bool isLoading;
  final PgActionGuard? guard;
  final Object? guardKey;
  final Object? actionKey;
  final Duration debounceCooldown;
  final bool showSuccessFeedback;

  @override
  State<PgAsyncIconButton> createState() => _PgAsyncIconButtonState();
}

class _PgAsyncIconButtonState extends State<PgAsyncIconButton> {
  PgActionGuard? _ownedGuard;

  PgActionGuard get _guard => widget.guard ?? (_ownedGuard ??= PgActionGuard());
  FutureOr<void> Function()? get _effectiveCallback =>
      widget.onPressedAsync ?? widget.onPressed;
  Object? get _effectiveGuardKey => widget.actionKey ?? widget.guardKey;

  @override
  void didUpdateWidget(covariant PgAsyncIconButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.guard == null && widget.guard != null) {
      _ownedGuard?.dispose();
      _ownedGuard = null;
    }
  }

  @override
  void dispose() {
    _ownedGuard?.dispose();
    super.dispose();
  }

  void _handlePressed() {
    final cb = _effectiveCallback;
    if (cb == null) return;
    _guard.run<void>(
      cb,
      key: _effectiveGuardKey,
      debounceCooldown: widget.debounceCooldown,
      showSuccessState: widget.showSuccessFeedback,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final guard = _guard;
    final activeGuardKey = _effectiveGuardKey;
    final callback = _effectiveCallback;

    return ListenableBuilder(
      listenable: guard,
      builder: (context, _) {
        final isMine = activeGuardKey == null || guard.activeKey == activeGuardKey;
        final processing =
            widget.isLoading || (guard.isProcessing && isMine);
        final success = guard.isSuccess && isMine;
        final locked = widget.isLoading || guard.isLockedForKey(activeGuardKey);
        final spinnerColor = widget.color ?? tokens.primary;

        Widget effectiveIcon = widget.icon;
        if (processing) {
          effectiveIcon = SizedBox(
            width: widget.iconSize,
            height: widget.iconSize,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(spinnerColor),
            ),
          );
        } else if (success && widget.showSuccessFeedback) {
          effectiveIcon = PgAnimatedCheckmark(
            color: tokens.primary,
            size: widget.iconSize,
            strokeWidth: 2.2,
          );
        }

        return IconButton(
          tooltip: widget.tooltip,
          color: widget.color,
          iconSize: widget.iconSize,
          constraints: widget.constraints,
          padding: widget.padding,
          visualDensity: widget.visualDensity,
          onPressed: (callback == null || locked) ? null : _handlePressed,
          icon: effectiveIcon,
        );
      },
    );
  }
}

/// Anti-double-click clickable wrapper for cards, list tiles, menu items,
/// floor-plan actions, and custom containers.
///
/// Guards async [onTap] futures and enforces a short cooldown window against
/// accidental double-taps, displaying an optional crisp top/bottom progress
/// bar or subtle spinner badge while processing.
class PgAsyncInkWell extends StatefulWidget {
  const PgAsyncInkWell({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.borderRadius = AppRadius.controlBorder,
    this.hoverColor,
    this.splashColor,
    this.enablePressable = false,
    this.pressedScale = 0.98,
    this.isProcessing = false,
    this.showProgressBar = true,
    this.progressColor,
    this.guard,
    this.guardKey,
    this.debounceCooldown = const Duration(milliseconds: 250),
  });

  final Widget child;
  final FutureOr<void> Function()? onTap;
  final VoidCallback? onLongPress;
  final BorderRadius borderRadius;
  final Color? hoverColor;
  final Color? splashColor;
  final bool enablePressable;
  final double pressedScale;
  final bool isProcessing;
  final bool showProgressBar;
  final Color? progressColor;
  final PgActionGuard? guard;
  final Object? guardKey;
  final Duration debounceCooldown;

  @override
  State<PgAsyncInkWell> createState() => _PgAsyncInkWellState();
}

class _PgAsyncInkWellState extends State<PgAsyncInkWell> {
  PgActionGuard? _ownedGuard;

  PgActionGuard get _guard => widget.guard ?? (_ownedGuard ??= PgActionGuard());

  @override
  void didUpdateWidget(covariant PgAsyncInkWell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.guard == null && widget.guard != null) {
      _ownedGuard?.dispose();
      _ownedGuard = null;
    }
  }

  @override
  void dispose() {
    _ownedGuard?.dispose();
    super.dispose();
  }

  void _handleTap() {
    final cb = widget.onTap;
    if (cb == null) return;
    _guard.run<void>(
      cb,
      key: widget.guardKey,
      debounceCooldown: widget.debounceCooldown,
      showSuccessState: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final guard = _guard;
    return ListenableBuilder(
      listenable: guard,
      builder: (context, _) {
        final isMine =
            widget.guardKey == null || guard.activeKey == widget.guardKey;
        final processing =
            widget.isProcessing || (guard.isProcessing && isMine);
        final locked =
            widget.isProcessing || guard.isLockedForKey(widget.guardKey);

        Widget content = widget.child;
        if (processing && widget.showProgressBar) {
          content = Stack(
            fit: StackFit.passthrough,
            children: [
              content,
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: ClipRRect(
                  borderRadius: BorderRadius.vertical(
                    bottom: widget.borderRadius.bottomLeft,
                  ),
                  child: PgLinearProcessingBar(
                    isProcessing: true,
                    color: widget.progressColor,
                  ),
                ),
              ),
            ],
          );
        }

        final ink = Material(
          color: Colors.transparent,
          borderRadius: widget.borderRadius,
          child: InkWell(
            onTap: (widget.onTap == null || locked) ? null : _handleTap,
            onLongPress: locked ? null : widget.onLongPress,
            borderRadius: widget.borderRadius,
            hoverColor: widget.hoverColor,
            splashColor: widget.splashColor,
            child: content,
          ),
        );

        if (!widget.enablePressable) return ink;
        return PgPressable(
          enabled: widget.onTap != null && !locked,
          passThroughPointers: true,
          enableHoverTint: false,
          borderRadius: widget.borderRadius,
          pressedScale: widget.pressedScale,
          child: ink,
        );
      },
    );
  }
}

/// Anti-double-click switch that locks out rapid repeat toggles and renders a
/// compact inline processing indicator while an async mutation is in-flight.
class PgAsyncSwitch extends StatefulWidget {
  const PgAsyncSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeColor,
    this.isProcessing = false,
    this.guard,
    this.guardKey,
    this.debounceCooldown = const Duration(milliseconds: 200),
  });

  final bool value;
  final FutureOr<void> Function(bool)? onChanged;
  final Color? activeColor;
  final bool isProcessing;
  final PgActionGuard? guard;
  final Object? guardKey;
  final Duration debounceCooldown;

  @override
  State<PgAsyncSwitch> createState() => _PgAsyncSwitchState();
}

class _PgAsyncSwitchState extends State<PgAsyncSwitch> {
  PgActionGuard? _ownedGuard;

  PgActionGuard get _guard => widget.guard ?? (_ownedGuard ??= PgActionGuard());

  @override
  void didUpdateWidget(covariant PgAsyncSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.guard == null && widget.guard != null) {
      _ownedGuard?.dispose();
      _ownedGuard = null;
    }
  }

  @override
  void dispose() {
    _ownedGuard?.dispose();
    super.dispose();
  }

  void _handleChanged(bool next) {
    final cb = widget.onChanged;
    if (cb == null) return;
    _guard.run<void>(
      () => cb(next),
      key: widget.guardKey,
      debounceCooldown: widget.debounceCooldown,
      showSuccessState: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final guard = _guard;
    final active = widget.activeColor ?? tokens.switchActive;

    return ListenableBuilder(
      listenable: guard,
      builder: (context, _) {
        final isMine =
            widget.guardKey == null || guard.activeKey == widget.guardKey;
        final processing =
            widget.isProcessing || (guard.isProcessing && isMine);
        final locked =
            widget.isProcessing || guard.isLockedForKey(widget.guardKey);

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (processing) ...[
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(active),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
            ],
            Switch.adaptive(
              value: widget.value,
              activeThumbColor: Colors.white,
              activeTrackColor: active,
              onChanged: (widget.onChanged == null || locked)
                  ? null
                  : _handleChanged,
            ),
          ],
        );
      },
    );
  }
}

/// Modal dialog/sheet guard that blocks accidental dismissal via [PopScope]
/// while [isBusy] is `true`, optionally absorbs duplicate pointer interactions,
/// and renders a top [PgLinearProcessingBar] while saving.
class PgAsyncModalGuard extends StatelessWidget {
  const PgAsyncModalGuard({
    super.key,
    required this.isBusy,
    required this.child,
    this.showProcessingBar = true,
    this.absorbPointers = true,
  });

  final bool isBusy;
  final Widget child;
  final bool showProcessingBar;
  final bool absorbPointers;

  @override
  Widget build(BuildContext context) {
    Widget content = absorbPointers
        ? AbsorbPointer(absorbing: isBusy, child: child)
        : child;

    if (showProcessingBar) {
      content = Stack(
        fit: StackFit.passthrough,
        children: [
          content,
          if (isBusy)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: PgLinearProcessingBar(isProcessing: true),
            ),
        ],
      );
    }

    return PopScope(
      canPop: !isBusy,
      child: content,
    );
  }
}
