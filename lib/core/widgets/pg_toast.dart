import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/plategrid_theme.dart';
import 'pg_motion_widgets.dart';

/// Semantic variants supported by [PgToast].
enum PgToastVariant { success, error, warning, info, loading }

/// Handle returned by [PgToast.loading] to morph or dismiss the toast in-place.
class PgToastHandle {
  PgToastHandle._(this._manager, this.id);

  final _PgToastManager _manager;
  final String id;

  /// Morphs the active loading toast into a success toast with animated checkmark.
  void resolveSuccess(
    String title, {
    String? subtitle,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = PgToast.defaultSuccessDuration,
  }) {
    _manager.resolve(
      id,
      variant: PgToastVariant.success,
      title: title,
      subtitle: subtitle,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
    );
  }

  /// Morphs the active loading toast into an error toast with micro-shake.
  void resolveError(
    String title, {
    String? subtitle,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = PgToast.defaultErrorDuration,
  }) {
    _manager.resolve(
      id,
      variant: PgToastVariant.error,
      title: title,
      subtitle: subtitle,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
    );
  }

  /// Updates the loading toast's copy in-place without dismissing.
  void update(String title, {String? subtitle}) {
    _manager.updateLoading(id, title: title, subtitle: subtitle);
  }

  /// Dismisses this toast immediately.
  void dismiss() {
    _manager.dismiss(id);
  }
}

/// Top-level toast scope to mount inside `MaterialApp.builder`.
///
/// Hosts a dedicated [Overlay] + [OverlayPortal] above all routes, dialogs,
/// and modal bottom sheets.
class PgToastScope extends StatefulWidget {
  const PgToastScope({super.key, required this.child});

  final Widget child;

  static _PgToastManager? _maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_PgToastScopeInherited>()
        ?.manager;
  }

  @override
  State<PgToastScope> createState() => _PgToastScopeState();
}

class _PgToastScopeState extends State<PgToastScope> {
  final _PgToastManager _manager = _PgToastManager();

  @override
  void dispose() {
    _manager.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _PgToastScopeInherited(
      manager: _manager,
      child: Overlay(
        initialEntries: [
          OverlayEntry(
            builder: (_) => _PgToastPortalHost(
              manager: _manager,
              child: widget.child,
            ),
          ),
        ],
      ),
    );
  }
}

class _PgToastScopeInherited extends InheritedWidget {
  const _PgToastScopeInherited({
    required this.manager,
    required super.child,
  });

  final _PgToastManager manager;

  @override
  bool updateShouldNotify(_PgToastScopeInherited oldWidget) =>
      manager != oldWidget.manager;
}

class _PgToastPortalHost extends StatefulWidget {
  const _PgToastPortalHost({
    required this.manager,
    required this.child,
  });

  final _PgToastManager manager;
  final Widget child;

  @override
  State<_PgToastPortalHost> createState() => _PgToastPortalHostState();
}

class _PgToastPortalHostState extends State<_PgToastPortalHost> {
  final OverlayPortalController _portalController = OverlayPortalController();

  @override
  void initState() {
    super.initState();
    widget.manager.addListener(_syncPortal);
    if (widget.manager.hasEntries) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.manager.hasEntries && !_portalController.isShowing) {
          _portalController.show();
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant _PgToastPortalHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.manager != widget.manager) {
      oldWidget.manager.removeListener(_syncPortal);
      widget.manager.addListener(_syncPortal);
    }
  }

  @override
  void dispose() {
    widget.manager.removeListener(_syncPortal);
    super.dispose();
  }

  void _syncPortal() {
    if (!mounted) return;
    if (widget.manager.hasEntries && !_portalController.isShowing) {
      _portalController.show();
    } else if (!widget.manager.hasEntries && _portalController.isShowing) {
      _portalController.hide();
    }
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal(
      controller: _portalController,
      overlayChildBuilder: (_) => _PgToastOverlayStack(manager: widget.manager),
      child: widget.child,
    );
  }
}

/// Enterprise overlay toast API for PlateGrid Local.
abstract final class PgToast {
  static const int maxVisible = 3;
  static const Duration defaultSuccessDuration = Duration(
    seconds: 3,
    milliseconds: 500,
  );
  static const Duration defaultInfoDuration = Duration(
    seconds: 3,
    milliseconds: 500,
  );
  static const Duration defaultWarningDuration = Duration(seconds: 4);
  static const Duration defaultErrorDuration = Duration(seconds: 5);

  static final Expando<_FallbackOverlayBinding> _fallbackOverlays =
      Expando<_FallbackOverlayBinding>('pg_toast_fallback');

  static _PgToastManager? _resolveManager(BuildContext context) {
    final scoped = PgToastScope._maybeOf(context);
    if (scoped != null) return scoped;

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return null;

    var binding = _fallbackOverlays[overlay];
    if (binding == null || binding.isDisposed) {
      final manager = _PgToastManager();
      late final OverlayEntry entry;
      entry = OverlayEntry(
        builder: (_) => _PgToastOverlayStack(
          manager: manager,
          onAllDismissed: () {
            if (entry.mounted) {
              entry.remove();
            }
            binding?.entryInserted = false;
          },
        ),
      );
      binding = _FallbackOverlayBinding(manager: manager, entry: entry);
      _fallbackOverlays[overlay] = binding;
    }
    binding.ensureInserted(overlay);
    return binding.manager;
  }

  /// Shows a success toast with emerald accent and stroke-drawn checkmark.
  static void success(
    BuildContext context,
    String title, {
    String? subtitle,
    String? actionLabel,
    VoidCallback? onAction,
    String? dedupeKey,
    Duration duration = defaultSuccessDuration,
  }) {
    _show(
      context,
      variant: PgToastVariant.success,
      title: title,
      subtitle: subtitle,
      actionLabel: actionLabel,
      onAction: onAction,
      dedupeKey: dedupeKey,
      duration: duration,
    );
  }

  /// Shows an error toast with crimson accent and subtle micro-shake.
  static void error(
    BuildContext context,
    String title, {
    String? subtitle,
    String? actionLabel,
    VoidCallback? onAction,
    String? dedupeKey,
    Duration duration = defaultErrorDuration,
  }) {
    _show(
      context,
      variant: PgToastVariant.error,
      title: title,
      subtitle: subtitle,
      actionLabel: actionLabel,
      onAction: onAction,
      dedupeKey: dedupeKey,
      duration: duration,
    );
  }

  /// Shows a warning toast with amber accent.
  static void warning(
    BuildContext context,
    String title, {
    String? subtitle,
    String? actionLabel,
    VoidCallback? onAction,
    String? dedupeKey,
    Duration duration = defaultWarningDuration,
  }) {
    _show(
      context,
      variant: PgToastVariant.warning,
      title: title,
      subtitle: subtitle,
      actionLabel: actionLabel,
      onAction: onAction,
      dedupeKey: dedupeKey,
      duration: duration,
    );
  }

  /// Shows an informational toast with indigo accent.
  static void info(
    BuildContext context,
    String title, {
    String? subtitle,
    String? actionLabel,
    VoidCallback? onAction,
    String? dedupeKey,
    Duration duration = defaultInfoDuration,
  }) {
    _show(
      context,
      variant: PgToastVariant.info,
      title: title,
      subtitle: subtitle,
      actionLabel: actionLabel,
      onAction: onAction,
      dedupeKey: dedupeKey,
      duration: duration,
    );
  }

  /// Shows a persistent loading toast returning a [PgToastHandle] for in-place
  /// resolution (`resolveSuccess` / `resolveError`).
  static PgToastHandle loading(
    BuildContext context,
    String title, {
    String? subtitle,
    String? dedupeKey,
  }) {
    final manager = _resolveManager(context);
    if (manager == null) {
      return PgToastHandle._(_PgToastManager()..dispose(), 'noop');
    }
    final id = manager.enqueue(
      variant: PgToastVariant.loading,
      title: title,
      subtitle: subtitle,
      dedupeKey: dedupeKey,
      duration: null,
    );
    return PgToastHandle._(manager, id);
  }

  static void _show(
    BuildContext context, {
    required PgToastVariant variant,
    required String title,
    String? subtitle,
    String? actionLabel,
    VoidCallback? onAction,
    String? dedupeKey,
    required Duration duration,
  }) {
    final manager = _resolveManager(context);
    if (manager == null) return;
    manager.enqueue(
      variant: variant,
      title: title,
      subtitle: subtitle,
      actionLabel: actionLabel,
      onAction: onAction,
      dedupeKey: dedupeKey,
      duration: duration,
    );
  }
}

class _FallbackOverlayBinding {
  _FallbackOverlayBinding({required this.manager, required this.entry});

  final _PgToastManager manager;
  final OverlayEntry entry;
  bool entryInserted = false;
  bool isDisposed = false;

  void ensureInserted(OverlayState overlay) {
    if (isDisposed || !overlay.mounted) return;
    if (!entryInserted && !entry.mounted) {
      entryInserted = true;
      overlay.insert(entry);
    }
  }
}

class _PgToastEntry {
  _PgToastEntry({
    required this.id,
    required this.variant,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.dedupeKey,
    this.duration,
  });

  final String id;
  PgToastVariant variant;
  String title;
  String? subtitle;
  String? actionLabel;
  VoidCallback? onAction;
  final String? dedupeKey;
  Duration? duration;
  int repeatCount = 1;
  int revision = 0;
}

class _PgToastManager extends ChangeNotifier {
  final List<_PgToastEntry> _visible = <_PgToastEntry>[];
  final List<_PgToastEntry> _queued = <_PgToastEntry>[];
  int _seq = 0;
  bool _disposed = false;

  List<_PgToastEntry> get visibleEntries => List.unmodifiable(_visible);
  bool get hasEntries => _visible.isNotEmpty || _queued.isNotEmpty;

  String enqueue({
    required PgToastVariant variant,
    required String title,
    String? subtitle,
    String? actionLabel,
    VoidCallback? onAction,
    String? dedupeKey,
    Duration? duration,
  }) {
    if (_disposed) return '';

    if (dedupeKey != null && dedupeKey.isNotEmpty) {
      final existingVisible = _visible
          .where((e) => e.dedupeKey == dedupeKey)
          .firstOrNull;
      if (existingVisible != null) {
        existingVisible
          ..variant = variant
          ..title = title
          ..subtitle = subtitle
          ..actionLabel = actionLabel
          ..onAction = onAction
          ..duration = duration
          ..repeatCount += 1
          ..revision += 1;
        notifyListeners();
        return existingVisible.id;
      }
      final existingQueued = _queued
          .where((e) => e.dedupeKey == dedupeKey)
          .firstOrNull;
      if (existingQueued != null) {
        existingQueued
          ..variant = variant
          ..title = title
          ..subtitle = subtitle
          ..actionLabel = actionLabel
          ..onAction = onAction
          ..duration = duration
          ..repeatCount += 1
          ..revision += 1;
        notifyListeners();
        return existingQueued.id;
      }
    }

    final entry = _PgToastEntry(
      id: 'pg_toast_${++_seq}',
      variant: variant,
      title: title,
      subtitle: subtitle,
      actionLabel: actionLabel,
      onAction: onAction,
      dedupeKey: dedupeKey,
      duration: duration,
    );

    if (_visible.length < PgToast.maxVisible) {
      _visible.insert(0, entry);
    } else {
      _queued.add(entry);
    }
    notifyListeners();
    return entry.id;
  }

  void resolve(
    String id, {
    required PgToastVariant variant,
    required String title,
    String? subtitle,
    String? actionLabel,
    VoidCallback? onAction,
    required Duration duration,
  }) {
    if (_disposed) return;
    final target = _findById(id);
    if (target == null) return;
    target
      ..variant = variant
      ..title = title
      ..subtitle = subtitle
      ..actionLabel = actionLabel
      ..onAction = onAction
      ..duration = duration
      ..revision += 1;
    notifyListeners();
  }

  void updateLoading(String id, {required String title, String? subtitle}) {
    if (_disposed) return;
    final target = _findById(id);
    if (target == null) return;
    target
      ..title = title
      ..subtitle = subtitle
      ..revision += 1;
    notifyListeners();
  }

  void dismiss(String id) {
    if (_disposed) return;
    final removedVisible = _visible.any((e) => e.id == id);
    _visible.removeWhere((e) => e.id == id);
    _queued.removeWhere((e) => e.id == id);
    if (removedVisible &&
        _visible.length < PgToast.maxVisible &&
        _queued.isNotEmpty) {
      final next = _queued.removeAt(0);
      _visible.insert(0, next);
    }
    notifyListeners();
  }

  _PgToastEntry? _findById(String id) {
    for (final e in _visible) {
      if (e.id == id) return e;
    }
    for (final e in _queued) {
      if (e.id == id) return e;
    }
    return null;
  }

  @override
  void dispose() {
    _disposed = true;
    _visible.clear();
    _queued.clear();
    super.dispose();
  }
}

class _PgToastOverlayStack extends StatefulWidget {
  const _PgToastOverlayStack({
    required this.manager,
    this.onAllDismissed,
  });

  final _PgToastManager manager;
  final VoidCallback? onAllDismissed;

  @override
  State<_PgToastOverlayStack> createState() => _PgToastOverlayStackState();
}

class _PgToastOverlayStackState extends State<_PgToastOverlayStack> {
  @override
  void initState() {
    super.initState();
    widget.manager.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant _PgToastOverlayStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.manager != widget.manager) {
      oldWidget.manager.removeListener(_onChanged);
      widget.manager.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    widget.manager.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    if (!widget.manager.hasEntries) {
      widget.onAllDismissed?.call();
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.manager.visibleEntries;
    if (entries.isEmpty) {
      return const SizedBox.shrink();
    }

    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final isWide = size.width >= 720;
    final topInset = math.max(padding.top, viewInsets.top);
    final reduced = PgMotion.reduced(context);

    return Positioned.fill(
      child: IgnorePointer(
        ignoring: false,
        child: Material(
          type: MaterialType.transparency,
          child: SafeArea(
            top: false,
            child: Align(
              alignment: isWide ? Alignment.topRight : Alignment.topCenter,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  topInset + (isWide ? AppSpacing.lg : AppSpacing.md),
                  AppSpacing.lg,
                  AppSpacing.lg + viewInsets.bottom,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: isWide ? 400 : 480,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: isWide
                        ? CrossAxisAlignment.end
                        : CrossAxisAlignment.center,
                    children: [
                      for (var i = 0; i < entries.length; i++)
                        _PgToastSlot(
                          key: ValueKey(entries[i].id),
                          entry: entries[i],
                          stackDepth: i,
                          isWide: isWide,
                          reduced: reduced,
                          onDismiss: () => widget.manager.dismiss(entries[i].id),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PgToastSlot extends StatelessWidget {
  const _PgToastSlot({
    super.key,
    required this.entry,
    required this.stackDepth,
    required this.isWide,
    required this.reduced,
    required this.onDismiss,
  });

  final _PgToastEntry entry;
  final int stackDepth;
  final bool isWide;
  final bool reduced;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final depthScale = reduced ? 1.0 : (1.0 - (stackDepth * 0.025)).clamp(0.92, 1.0);
    final depthOpacity = (1.0 - (stackDepth * 0.08)).clamp(0.80, 1.0);

    return AnimatedOpacity(
      opacity: depthOpacity,
      duration: reduced ? Duration.zero : PgMotion.fast,
      curve: PgMotion.standardEasing,
      child: AnimatedScale(
        scale: depthScale,
        alignment: isWide ? Alignment.topRight : Alignment.topCenter,
        duration: reduced ? Duration.zero : PgMotion.medium,
        curve: PgMotion.emphasizedDecelerate,
        child: Padding(
          padding: EdgeInsets.only(bottom: stackDepth < 2 ? AppSpacing.sm : 0),
          child: _PgToastCard(
            entry: entry,
            isWide: isWide,
            onDismiss: onDismiss,
          ),
        ),
      ),
    );
  }
}

class _PgToastCard extends StatefulWidget {
  const _PgToastCard({
    required this.entry,
    required this.isWide,
    required this.onDismiss,
  });

  final _PgToastEntry entry;
  final bool isWide;
  final VoidCallback onDismiss;

  @override
  State<_PgToastCard> createState() => _PgToastCardState();
}

class _PgToastCardState extends State<_PgToastCard>
    with TickerProviderStateMixin {
  late final AnimationController _enterCtrl;
  AnimationController? _shakeCtrl;
  AnimationController? _progressCtrl;
  Timer? _dismissTimer;
  Duration? _remaining;
  DateTime? _timerStartedAt;
  bool _isHovered = false;
  bool _isFocused = false;
  int _lastRevision = -1;
  PgToastVariant? _lastVariant;

  bool get _isPaused => _isHovered || _isFocused;

  @override
  void initState() {
    super.initState();
    _enterCtrl = AnimationController(
      vsync: this,
      duration: PgMotion.medium,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_lastRevision == -1) {
      if (PgMotion.reduced(context)) {
        _enterCtrl.value = 1.0;
      } else {
        _enterCtrl.forward();
      }
      _syncEntryState(isInitial: true);
    }
  }

  @override
  void didUpdateWidget(covariant _PgToastCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.entry.revision != _lastRevision ||
        widget.entry.variant != _lastVariant) {
      _syncEntryState(isInitial: false);
    }
  }

  void _syncEntryState({required bool isInitial}) {
    final prevVariant = _lastVariant;
    _lastRevision = widget.entry.revision;
    _lastVariant = widget.entry.variant;

    final reduced = PgMotion.reduced(context);
    if (widget.entry.variant == PgToastVariant.error &&
        !reduced &&
        (isInitial || prevVariant != PgToastVariant.error)) {
      _triggerErrorShake();
    }

    _restartCountdown();
  }

  void _triggerErrorShake() {
    _shakeCtrl?.dispose();
    _shakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    )..forward();
  }

  void _restartCountdown() {
    _dismissTimer?.cancel();
    _dismissTimer = null;
    _progressCtrl?.dispose();
    _progressCtrl = null;

    final total = widget.entry.duration;
    if (total == null || total <= Duration.zero) {
      _remaining = null;
      return;
    }
    _remaining = total;

    final useProgressTicker =
        !PgMotion.isTestEnvironment && !PgMotion.reduced(context);
    if (useProgressTicker) {
      _progressCtrl = AnimationController(
        vsync: this,
        duration: total,
        value: 1.0,
      );
    }

    if (!_isPaused) {
      _startActiveCountdown();
    }
  }

  void _startActiveCountdown() {
    final rem = _remaining;
    if (rem == null || rem <= Duration.zero) return;

    _dismissTimer?.cancel();
    _timerStartedAt = DateTime.now();
    _dismissTimer = Timer(rem, () {
      if (mounted) widget.onDismiss();
    });

    final pCtrl = _progressCtrl;
    if (pCtrl != null && mounted) {
      pCtrl.reverse(from: pCtrl.value);
    }
  }

  void _pauseCountdown() {
    final startedAt = _timerStartedAt;
    if (startedAt != null && _remaining != null) {
      final elapsed = DateTime.now().difference(startedAt);
      final left = _remaining! - elapsed;
      _remaining = left > Duration.zero ? left : const Duration(milliseconds: 120);
    }
    _dismissTimer?.cancel();
    _dismissTimer = null;
    _timerStartedAt = null;
    _progressCtrl?.stop();
  }

  void _updatePauseState() {
    if (_remaining == null) return;
    if (_isPaused) {
      _pauseCountdown();
    } else if (_dismissTimer == null) {
      _startActiveCountdown();
    }
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _enterCtrl.dispose();
    _shakeCtrl?.dispose();
    _progressCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final tokens = context.pgTokens;
    final isDark = tokens.isDark;
    final reduced = PgMotion.reduced(context);

    // Authentic Apple Notification Banner styling (crisp white in light mode,
    // elevated charcoal in dark mode, neutral shadow).
    final Color surfaceColor = tokens.toastSurface;
    final Color titleColor = tokens.toastOnSurface;
    final Color subColor = tokens.toastSubtleInk;
    final bool lightPill = surfaceColor.computeLuminance() > 0.5;

    final (Color accent, Color actionInk, Color softBg, String semanticPrefix) =
        switch (entry.variant) {
          PgToastVariant.success => (
            tokens.success,
            lightPill ? AppColors.lightSuccess : tokens.success,
            tokens.success.withValues(alpha: lightPill ? 0.12 : 0.18),
            'Success',
          ),
          PgToastVariant.error => (
            tokens.danger,
            lightPill ? AppColors.lightDanger : tokens.danger,
            tokens.danger.withValues(alpha: lightPill ? 0.12 : 0.18),
            'Error',
          ),
          PgToastVariant.warning => (
            tokens.secondary,
            lightPill ? AppColors.lightSecondary : tokens.secondary,
            tokens.secondary.withValues(alpha: lightPill ? 0.12 : 0.18),
            'Warning',
          ),
          PgToastVariant.info => (
            tokens.info,
            lightPill ? AppColors.lightInfo : tokens.info,
            tokens.info.withValues(alpha: lightPill ? 0.12 : 0.18),
            'Info',
          ),
          PgToastVariant.loading => (
            tokens.primary,
            lightPill ? AppColors.lightPrimary : tokens.primary,
            tokens.primary.withValues(alpha: lightPill ? 0.12 : 0.18),
            'Loading',
          ),
        };

    final borderColor = entry.variant == PgToastVariant.error
        ? accent.withValues(alpha: 0.42)
        : (lightPill ? AppColors.lightBorder : AppColors.darkBorderStrong);

    final dismissDirection = widget.isWide
        ? DismissDirection.horizontal
        : DismissDirection.up;

    final semanticText = [
      semanticPrefix,
      entry.title,
      if (entry.subtitle != null && entry.subtitle!.isNotEmpty) entry.subtitle!,
    ].join(': ');

    final cardContent = Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.48 : 0.12),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.04),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.card - 1),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _ToastLeadingIcon(
                    variant: entry.variant,
                    accent: actionInk,
                    softBg: softBg,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                entry.title,
                                style: AppTextStyles.bodyMedium.copyWith(
                                  color: titleColor,
                                  fontWeight: FontWeight.w700,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (entry.repeatCount > 1) ...[
                              const SizedBox(width: AppSpacing.xs),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: softBg,
                                  borderRadius: AppRadius.pillBorder,
                                ),
                                child: Text(
                                  '×${entry.repeatCount}',
                                  style: AppTextStyles.monoSmall.copyWith(
                                    color: actionInk,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (entry.subtitle != null &&
                            entry.subtitle!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            entry.subtitle!,
                            style: AppTextStyles.caption.copyWith(
                              color: subColor,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (entry.actionLabel != null && entry.onAction != null) ...[
                    const SizedBox(width: AppSpacing.xs),
                    TextButton(
                      onPressed: () {
                        entry.onAction?.call();
                        widget.onDismiss();
                      },
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm + 2,
                        ),
                        foregroundColor: actionInk,
                      ),
                      child: Text(
                        entry.actionLabel!,
                        style: AppTextStyles.caption.copyWith(
                          color: actionInk,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                  IconButton(
                    tooltip: 'Dismiss notification',
                    onPressed: widget.onDismiss,
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    icon: Icon(
                      LucideIcons.x,
                      size: 15,
                      color: subColor,
                    ),
                  ),
                ],
              ),
            ),
            if (entry.duration != null)
              _ToastProgressBar(
                controller: _progressCtrl,
                accent: accent,
                trackColor: accent.withValues(alpha: 0.12),
              ),
          ],
        ),
      ),
    );

    Widget interactive = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.onDismiss,
      },
      child: Focus(
        onFocusChange: (focused) {
          if (_isFocused != focused) {
            _isFocused = focused;
            _updatePauseState();
          }
        },
        child: MouseRegion(
          onEnter: (_) {
            if (!_isHovered) {
              _isHovered = true;
              _updatePauseState();
            }
          },
          onExit: (_) {
            if (_isHovered) {
              _isHovered = false;
              _updatePauseState();
            }
          },
          child: Semantics(
            liveRegion: true,
            label: semanticText,
            child: Dismissible(
              key: ValueKey('dismiss_${entry.id}'),
              direction: dismissDirection,
              onDismissed: (_) => widget.onDismiss(),
              child: cardContent,
            ),
          ),
        ),
      ),
    );

    if (!reduced) {
      final enterCurved = CurvedAnimation(
        parent: _enterCtrl,
        curve: PgMotion.emphasizedDecelerate,
      );
      interactive = AnimatedBuilder(
        animation: Listenable.merge([
          enterCurved,
          ?_shakeCtrl,
        ]),
        builder: (context, child) {
          final t = enterCurved.value.clamp(0.0, 1.0);
          final enterSlide = widget.isWide
              ? Offset(16 * (1.0 - t), 0)
              : Offset(0, -14 * (1.0 - t));
          final shakeVal = _shakeCtrl?.value ?? 0.0;
          final shakeDx = shakeVal > 0 && shakeVal < 1
              ? math.sin(shakeVal * math.pi * 5) * 5.0 * (1.0 - shakeVal)
              : 0.0;
          return Opacity(
            opacity: t,
            child: Transform.translate(
              offset: enterSlide + Offset(shakeDx, 0),
              child: child,
            ),
          );
        },
        child: interactive,
      );
    }

    return interactive;
  }
}

class _ToastLeadingIcon extends StatelessWidget {
  const _ToastLeadingIcon({
    required this.variant,
    required this.accent,
    required this.softBg,
  });

  final PgToastVariant variant;
  final Color accent;
  final Color softBg;

  @override
  Widget build(BuildContext context) {
    final reduced = PgMotion.reduced(context);

    final Widget inner = switch (variant) {
      PgToastVariant.success => PgAnimatedCheckmark(
        key: const ValueKey('toast_icon_success'),
        color: accent,
        size: 18,
        strokeWidth: 2.3,
        animate: !reduced,
      ),
      PgToastVariant.error => Icon(
        LucideIcons.alertCircle,
        key: const ValueKey('toast_icon_error'),
        size: 18,
        color: accent,
      ),
      PgToastVariant.warning => Icon(
        LucideIcons.alertTriangle,
        key: const ValueKey('toast_icon_warning'),
        size: 18,
        color: accent,
      ),
      PgToastVariant.info => Icon(
        LucideIcons.info,
        key: const ValueKey('toast_icon_info'),
        size: 18,
        color: accent,
      ),
      PgToastVariant.loading => SizedBox(
        key: const ValueKey('toast_icon_loading'),
        width: 16,
        height: 16,
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          valueColor: AlwaysStoppedAnimation<Color>(accent),
        ),
      ),
    };

    return AnimatedContainer(
      duration: reduced ? Duration.zero : PgMotion.fast,
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: softBg,
        shape: BoxShape.circle,
        border: Border.all(
          color: accent.withValues(
            alpha: variant == PgToastVariant.success ? 0.35 : 0.20,
          ),
        ),
        boxShadow: variant == PgToastVariant.success
            ? [
                BoxShadow(
                  color: accent.withValues(alpha: 0.18),
                  blurRadius: 8,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
      alignment: Alignment.center,
      child: AnimatedSwitcher(
        duration: reduced ? Duration.zero : PgMotion.fast,
        child: inner,
      ),
    );
  }
}

class _ToastProgressBar extends StatelessWidget {
  const _ToastProgressBar({
    required this.controller,
    required this.accent,
    required this.trackColor,
  });

  final AnimationController? controller;
  final Color accent;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    final ctrl = controller;
    if (ctrl == null) {
      return Container(
        height: 2.5,
        width: double.infinity,
        color: accent.withValues(alpha: 0.55),
      );
    }

    return Container(
      height: 2.5,
      width: double.infinity,
      color: trackColor,
      alignment: Alignment.centerLeft,
      child: AnimatedBuilder(
        animation: ctrl,
        builder: (context, _) {
          return FractionallySizedBox(
            widthFactor: ctrl.value.clamp(0.0, 1.0),
            child: Container(color: accent),
          );
        },
      ),
    );
  }
}
