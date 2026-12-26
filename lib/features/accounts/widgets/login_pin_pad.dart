import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import 'login_staff_selector.dart';

/// Animated PIN slot display, inline error/lockout feedback, hardware-synced
/// tactile 3×4 numeric keypad, and terminal unlock CTA.
class LoginPinPad extends StatefulWidget {
  const LoginPinPad({
    super.key,
    required this.pin,
    required this.selectedUser,
    required this.isBusy,
    required this.isPinFocused,
    required this.hasError,
    required this.errorMessage,
    required this.lockoutSecondsLeft,
    required this.shakeAnimation,
    this.activeHardwareKey,
    required this.onDigitPressed,
    required this.onClear,
    required this.onBackspace,
    required this.onSubmit,
    this.onTapPinWell,
  });

  final String pin;
  final UserAccount? selectedUser;
  final bool isBusy;
  final bool isPinFocused;
  final bool hasError;
  final String? errorMessage;
  final int lockoutSecondsLeft;
  final Animation<double> shakeAnimation;
  final String? activeHardwareKey;
  final ValueChanged<String> onDigitPressed;
  final VoidCallback onClear;
  final VoidCallback onBackspace;
  final VoidCallback onSubmit;
  final VoidCallback? onTapPinWell;

  @override
  State<LoginPinPad> createState() => _LoginPinPadState();
}

class _LoginPinPadState extends State<LoginPinPad> {
  bool _obscurePin = true;
  bool _revealTailDigit = false;
  Timer? _revealTimer;

  bool get _isLockedOut => widget.lockoutSecondsLeft > 0;

  @override
  void didUpdateWidget(covariant LoginPinPad oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pin.length > oldWidget.pin.length &&
        _obscurePin &&
        !PgMotion.isTestEnvironment &&
        !PgMotion.reduced(context)) {
      _revealTimer?.cancel();
      setState(() => _revealTailDigit = true);
      _revealTimer = Timer(const Duration(milliseconds: 320), () {
        if (mounted) {
          setState(() => _revealTailDigit = false);
        }
      });
    } else if (widget.pin.length < oldWidget.pin.length || widget.pin.isEmpty) {
      _revealTimer?.cancel();
      if (_revealTailDigit) {
        _revealTailDigit = false;
      }
    }
  }

  @override
  void dispose() {
    _revealTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reducedMotion = PgMotion.reduced(context);
    final slotCount = math.max(
      4,
      math.min(6, widget.pin.length < 4 ? 4 : widget.pin.length),
    );
    final selected = widget.selectedUser;
    final firstName = selected?.displayName.split(' ').first;
    final submitLabel = selected == null
        ? 'Sign In with PIN'
        : 'Unlock Terminal · $firstName';
    final accentColor = selected != null
        ? staffRoleColor(selected.role, tokens)
        : tokens.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Animated active profile / prompt header
        AnimatedSwitcher(
          duration: PgMotion.duration(context, PgMotion.fast),
          switchInCurve: PgMotion.emphasizedDecelerate,
          switchOutCurve: PgMotion.emphasizedAccelerate,
          transitionBuilder: (child, anim) {
            if (reducedMotion) return child;
            return FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.14),
                  end: Offset.zero,
                ).animate(anim),
                child: child,
              ),
            );
          },
          child: Container(
            key: ValueKey(selected?.id ?? 'auto_match'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: accentColor.withValues(
                alpha: tokens.isDark ? 0.14 : 0.08,
              ),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: accentColor.withValues(alpha: 0.28),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.18),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: selected == null
                      ? Icon(
                          LucideIcons.keyRound,
                          size: 12,
                          color: accentColor,
                        )
                      : Text(
                          staffInitials(selected.displayName),
                          style: AppTextStyles.label.copyWith(
                            color: accentColor,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    selected == null
                        ? 'PIN Auto-Match • Enter 4–6 digits'
                        : '${selected.displayName} • ${shortRoleLabel(selected.role)}',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 11.5,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm + 2),

        // Animated PIN entry well with damped horizontal error shake
        AnimatedBuilder(
          animation: widget.shakeAnimation,
          builder: (context, child) {
            final t = widget.shakeAnimation.value;
            final dx = reducedMotion || t == 0
                ? 0.0
                : math.sin(t * math.pi * 6) * (1.0 - t) * 9.0;
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          child: GestureDetector(
            onTap: widget.onTapPinWell,
            behavior: HitTestBehavior.opaque,
            child: AnimatedContainer(
              duration: PgMotion.duration(context, PgMotion.fast),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: tokens.surfaceLowest,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: widget.hasError
                      ? tokens.danger
                      : (widget.isPinFocused || widget.pin.isNotEmpty
                            ? accentColor.withValues(alpha: 0.72)
                            : tokens.hairlineBorder),
                  width: widget.hasError || widget.isPinFocused ? 1.4 : 1.0,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: List.generate(slotCount, (index) {
                            final filled = index < widget.pin.length;
                            final isNext =
                                index == widget.pin.length && !_isLockedOut;
                            final showDigitChar =
                                filled &&
                                (!_obscurePin ||
                                    (_revealTailDigit &&
                                        index == widget.pin.length - 1));
                            final digitChar = filled
                                ? widget.pin[index]
                                : '';

                            return _PinDigitSlot(
                              key: ValueKey('pin_slot_$index'),
                              filled: filled,
                              isActiveNext: isNext && widget.isPinFocused,
                              showDigitChar: showDigitChar,
                              digitChar: digitChar,
                              hasError: widget.hasError,
                              accentColor: accentColor,
                            );
                          }),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: _obscurePin ? 'Show PIN' : 'Hide PIN',
                    child: InkWell(
                      key: const Key('login_pin_visibility_toggle'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() {
                        _obscurePin = !_obscurePin;
                        _revealTailDigit = false;
                      }),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: AnimatedSwitcher(
                          duration: PgMotion.duration(context, PgMotion.instant),
                          child: Icon(
                            _obscurePin
                                ? LucideIcons.eye
                                : LucideIcons.eyeOff,
                            key: ValueKey(_obscurePin),
                            size: 16,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        AnimatedSwitcher(
          duration: PgMotion.duration(context, PgMotion.fast),
          switchInCurve: PgMotion.emphasizedDecelerate,
          switchOutCurve: PgMotion.emphasizedAccelerate,
          child: _isLockedOut
              ? Padding(
                  key: ValueKey('pin_lockout_${widget.lockoutSecondsLeft}'),
                  padding: const EdgeInsets.only(top: AppSpacing.sm + 2),
                  child: LoginLockoutBanner(
                    secondsLeft: widget.lockoutSecondsLeft,
                  ),
                )
              : (widget.errorMessage != null &&
                        widget.errorMessage!.trim().isNotEmpty
                    ? Padding(
                        key: ValueKey('pin_err_${widget.errorMessage}'),
                        padding: const EdgeInsets.only(top: AppSpacing.sm + 2),
                        child: LoginErrorBanner(message: widget.errorMessage!),
                      )
                    : const SizedBox.shrink(key: ValueKey('pin_no_err'))),
        ),

        const SizedBox(height: AppSpacing.sm + 4),

        // Tactile 3x4 side numeric keypad
        _buildRow(context, [
          _KeySpec.digit('1'),
          _KeySpec.digit('2'),
          _KeySpec.digit('3'),
        ]),
        const SizedBox(height: AppSpacing.sm),
        _buildRow(context, [
          _KeySpec.digit('4'),
          _KeySpec.digit('5'),
          _KeySpec.digit('6'),
        ]),
        const SizedBox(height: AppSpacing.sm),
        _buildRow(context, [
          _KeySpec.digit('7'),
          _KeySpec.digit('8'),
          _KeySpec.digit('9'),
        ]),
        const SizedBox(height: AppSpacing.sm),
        _buildRow(context, [
          _KeySpec.action(
            keyName: 'pin_key_clear',
            actionId: 'clear',
            label: 'Clear',
            onTap: _isLockedOut || widget.isBusy ? null : widget.onClear,
          ),
          _KeySpec.digit('0'),
          _KeySpec.action(
            keyName: 'pin_key_backspace',
            actionId: 'backspace',
            icon: LucideIcons.delete,
            tooltip: 'Backspace',
            onTap: _isLockedOut || widget.isBusy ? null : widget.onBackspace,
          ),
        ]),

        const SizedBox(height: AppSpacing.md),
        PgButton(
          key: const Key('login_pin_submit_btn'),
          label: submitLabel,
          icon: LucideIcons.arrowRight,
          expand: true,
          isLoading: widget.isBusy,
          onPressed: (_isLockedOut || widget.pin.length < 4 || widget.isBusy)
              ? null
              : widget.onSubmit,
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(LucideIcons.keyboard, size: 12, color: tokens.textMuted),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                'Side Numpad & 0–9 ready • Enter to sign in',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textMuted,
                  fontSize: 10.8,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRow(BuildContext context, List<_KeySpec> specs) {
    return Row(
      children: [
        for (var i = 0; i < specs.length; i++) ...[
          if (i > 0) const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: _TactilePinKeyTile(
              key: Key(specs[i].keyName),
              label: specs[i].label,
              icon: specs[i].icon,
              tooltip: specs[i].tooltip,
              isHardwareActive: widget.activeHardwareKey == specs[i].actionId,
              onPressed: specs[i].isDigit
                  ? (_isLockedOut || widget.isBusy
                        ? null
                        : () => widget.onDigitPressed(specs[i].label!))
                  : specs[i].onTap,
            ),
          ),
        ],
      ],
    );
  }
}

class _PinDigitSlot extends StatelessWidget {
  const _PinDigitSlot({
    super.key,
    required this.filled,
    required this.isActiveNext,
    required this.showDigitChar,
    required this.digitChar,
    required this.hasError,
    required this.accentColor,
  });

  final bool filled;
  final bool isActiveNext;
  final bool showDigitChar;
  final String digitChar;
  final bool hasError;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reduced = PgMotion.reduced(context);

    final borderColor = hasError
        ? tokens.danger
        : (filled
              ? accentColor
              : (isActiveNext
                    ? accentColor.withValues(alpha: 0.65)
                    : tokens.hairlineBorder));

    final bgColor = hasError
        ? tokens.danger.withValues(alpha: 0.12)
        : (filled
              ? accentColor.withValues(alpha: tokens.isDark ? 0.18 : 0.10)
              : tokens.surfaceCard);

    final Widget inner;
    if (filled && showDigitChar) {
      inner = Text(
        digitChar,
        key: ValueKey('digit_$digitChar'),
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: hasError ? tokens.danger : tokens.textPrimary,
          fontFeatures: AppTextStyles.tabular,
        ),
      );
    } else if (filled) {
      inner = Container(
        key: const ValueKey('dot'),
        width: 11,
        height: 11,
        decoration: BoxDecoration(
          color: hasError ? tokens.danger : accentColor,
          shape: BoxShape.circle,
        ),
      );
    } else if (isActiveNext) {
      inner = _AnimatedPinCaret(
        key: const ValueKey('caret'),
        color: accentColor,
      );
    } else {
      inner = const SizedBox.shrink(key: ValueKey('empty'));
    }

    return AnimatedContainer(
      duration: PgMotion.duration(context, PgMotion.fast),
      curve: PgMotion.springFastCurve,
      width: 34,
      height: 40,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: borderColor,
          width: filled || isActiveNext ? 1.4 : 1.0,
        ),
      ),
      alignment: Alignment.center,
      child: AnimatedSwitcher(
        duration: reduced ? Duration.zero : const Duration(milliseconds: 170),
        switchInCurve: PgMotion.springFastCurve,
        switchOutCurve: PgMotion.standardEasing,
        transitionBuilder: (child, animation) {
          if (reduced) return child;
          return FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.72, end: 1.0).animate(animation),
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.28),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
          );
        },
        child: inner,
      ),
    );
  }
}

class _AnimatedPinCaret extends StatefulWidget {
  const _AnimatedPinCaret({super.key, required this.color});

  final Color color;

  @override
  State<_AnimatedPinCaret> createState() => _AnimatedPinCaretState();
}

class _AnimatedPinCaretState extends State<_AnimatedPinCaret>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = PgMotion.shouldAnimateAmbient(context);
    if (active && !_running) {
      _running = true;
      _ctrl.repeat(reverse: true);
    } else if (!active && _running) {
      _running = false;
      _ctrl.stop();
      _ctrl.value = 1.0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_running) {
      return Container(
        width: 2,
        height: 16,
        decoration: BoxDecoration(
          color: widget.color.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(2),
        ),
      );
    }
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return Opacity(
          opacity: 0.25 + (0.75 * _ctrl.value),
          child: Container(
            width: 2,
            height: 16,
            decoration: BoxDecoration(
              color: widget.color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        );
      },
    );
  }
}

class _KeySpec {
  const _KeySpec._({
    required this.keyName,
    required this.actionId,
    required this.isDigit,
    this.label,
    this.icon,
    this.tooltip,
    this.onTap,
  });

  factory _KeySpec.digit(String digit) => _KeySpec._(
    keyName: 'pin_key_$digit',
    actionId: digit,
    isDigit: true,
    label: digit,
  );

  factory _KeySpec.action({
    required String keyName,
    required String actionId,
    String? label,
    IconData? icon,
    String? tooltip,
    VoidCallback? onTap,
  }) => _KeySpec._(
    keyName: keyName,
    actionId: actionId,
    isDigit: false,
    label: label,
    icon: icon,
    tooltip: tooltip,
    onTap: onTap,
  );

  final String keyName;
  final String actionId;
  final bool isDigit;
  final String? label;
  final IconData? icon;
  final String? tooltip;
  final VoidCallback? onTap;
}

class _TactilePinKeyTile extends StatefulWidget {
  const _TactilePinKeyTile({
    super.key,
    this.label,
    this.icon,
    this.tooltip,
    this.isHardwareActive = false,
    required this.onPressed,
  });

  final String? label;
  final IconData? icon;
  final String? tooltip;
  final bool isHardwareActive;
  final VoidCallback? onPressed;

  @override
  State<_TactilePinKeyTile> createState() => _TactilePinKeyTileState();
}

class _TactilePinKeyTileState extends State<_TactilePinKeyTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final enabled = widget.onPressed != null;
    final isActionLabel = widget.label != null && widget.label!.length > 1;
    final hwActive = widget.isHardwareActive && enabled;

    final Color bgColor;
    if (hwActive) {
      bgColor = tokens.primaryTint;
    } else if (_hovered && enabled) {
      bgColor = tokens.surfaceHover;
    } else {
      bgColor = tokens.isDark ? tokens.surfaceLow : tokens.surfaceLow;
    }

    final Widget content = Center(
      child: widget.icon != null
          ? Icon(
              widget.icon,
              size: 18,
              color: hwActive
                  ? tokens.primary
                  : (enabled ? tokens.textSecondary : tokens.textMuted),
            )
          : Text(
              widget.label ?? '',
              style: TextStyle(
                fontSize: isActionLabel ? 12.5 : 19,
                fontWeight: isActionLabel ? FontWeight.w600 : FontWeight.w700,
                color: hwActive
                    ? tokens.primary
                    : (!enabled
                          ? tokens.textMuted
                          : (isActionLabel
                                ? tokens.textSecondary
                                : tokens.textPrimary)),
                fontFeatures: AppTextStyles.tabular,
              ),
            ),
    );

    final Widget tile = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PgPressable(
        enabled: enabled,
        onTap: widget.onPressed,
        pressedScale: 0.95,
        enableHoverTint: false,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedScale(
          scale: hwActive ? 0.94 : 1.0,
          duration: PgMotion.duration(context, PgMotion.instant),
          curve: PgMotion.springFastCurve,
          child: AnimatedContainer(
            duration: PgMotion.duration(context, PgMotion.instant),
            constraints: const BoxConstraints(minHeight: 49),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: hwActive
                    ? tokens.primary
                    : (_hovered && enabled
                          ? tokens.borderStrong
                          : tokens.hairlineBorder),
                width: hwActive ? 1.4 : 1.0,
              ),
            ),
            child: content,
          ),
        ),
      ),
    );

    if (widget.tooltip != null) {
      return Tooltip(message: widget.tooltip!, child: tile);
    }
    return tile;
  }
}

/// Inline security lockout banner displaying countdown seconds.
class LoginLockoutBanner extends StatelessWidget {
  const LoginLockoutBanner({super.key, required this.secondsLeft});

  final int secondsLeft;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      key: const Key('login_lockout_banner'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm + 2,
      ),
      decoration: BoxDecoration(
        color: tokens.danger.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.danger.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.shieldAlert, size: 17, color: tokens.danger),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sign-in temporarily locked',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.danger,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Too many failed attempts · Try again in ${secondsLeft}s',
                  style: AppTextStyles.monoSmall.copyWith(
                    color: tokens.textPrimary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Inline authentication error banner.
class LoginErrorBanner extends StatelessWidget {
  const LoginErrorBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm + 2,
      ),
      decoration: BoxDecoration(
        color: tokens.danger.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.danger.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.circleAlert, size: 16, color: tokens.danger),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: AppTextStyles.caption.copyWith(
                color: tokens.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
