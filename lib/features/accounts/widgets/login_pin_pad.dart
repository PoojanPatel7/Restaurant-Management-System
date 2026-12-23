import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';

/// Quick PIN slot indicators, inline error/lockout feedback, and tactile 3×4
/// numeric keypad.
class LoginPinPad extends StatelessWidget {
  const LoginPinPad({
    super.key,
    required this.pin,
    required this.selectedUser,
    required this.isBusy,
    required this.hasError,
    required this.errorMessage,
    required this.lockoutSecondsLeft,
    required this.shakeAnimation,
    required this.onDigitPressed,
    required this.onClear,
    required this.onBackspace,
    required this.onSubmit,
  });

  final String pin;
  final UserAccount? selectedUser;
  final bool isBusy;
  final bool hasError;
  final String? errorMessage;
  final int lockoutSecondsLeft;
  final Animation<double> shakeAnimation;
  final ValueChanged<String> onDigitPressed;
  final VoidCallback onClear;
  final VoidCallback onBackspace;
  final VoidCallback onSubmit;

  bool get _isLockedOut => lockoutSecondsLeft > 0;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reducedMotion = PgMotion.reduced(context);
    final slotCount = math.max(4, math.min(6, pin.length < 4 ? 4 : pin.length));
    final firstName = selectedUser?.displayName.split(' ').first;
    final submitLabel = selectedUser == null
        ? 'Sign In with PIN'
        : 'Unlock Terminal · $firstName';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Prompt header
        Text(
          selectedUser == null
              ? 'Enter Staff PIN (4–6 Digits)'
              : 'Enter 4–6 Digit PIN for ${selectedUser!.displayName}',
          style: AppTextStyles.caption.copyWith(
            color: tokens.textSecondary,
            fontWeight: FontWeight.w600,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.sm),

        // Animated PIN slots with damped horizontal error shake
        AnimatedBuilder(
          animation: shakeAnimation,
          builder: (context, child) {
            final t = shakeAnimation.value;
            final dx = reducedMotion || t == 0
                ? 0.0
                : math.sin(t * math.pi * 6) * (1.0 - t) * 9.0;
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(slotCount, (index) {
                final filled = index < pin.length;
                final isActiveNext = index == pin.length && !_isLockedOut;
                final borderColor = hasError
                    ? tokens.dangerRed
                    : (filled || isActiveNext
                          ? tokens.electricApricot
                          : tokens.hairlineBorder);

                return AnimatedContainer(
                  duration: PgMotion.duration(context, PgMotion.fast),
                  curve: PgMotion.standardEasing,
                  width: 48,
                  height: 52,
                  margin: const EdgeInsets.symmetric(horizontal: 5),
                  decoration: BoxDecoration(
                    color: tokens.surfaceLow,
                    borderRadius: AppRadius.controlBorder,
                    border: Border.all(
                      color: borderColor,
                      width: (hasError || filled || isActiveNext) ? 1.5 : 1.0,
                    ),
                    boxShadow: filled && !hasError
                        ? tokens.glowShadow(
                            tokens.electricApricot,
                            intensity: 0.25,
                            reducedMotion: reducedMotion,
                          )
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: filled
                      ? AnimatedScale(
                          scale: 1.0,
                          duration: PgMotion.duration(context, PgMotion.instant),
                          child: Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: hasError
                                  ? tokens.dangerRed
                                  : tokens.electricApricot,
                              shape: BoxShape.circle,
                              boxShadow: tokens.glowShadow(
                                hasError
                                    ? tokens.dangerRed
                                    : tokens.electricApricot,
                                intensity: 0.45,
                                reducedMotion: reducedMotion,
                              ),
                            ),
                          ),
                        )
                      : isActiveNext
                      ? Container(
                          width: 2,
                          height: 18,
                          decoration: BoxDecoration(
                            color: tokens.electricApricot.withValues(alpha: 0.8),
                            borderRadius: AppRadius.pillBorder,
                          ),
                        )
                      : null,
                );
              }),
            ),
          ),
        ),

        if (_isLockedOut) ...[
          const SizedBox(height: AppSpacing.md),
          LoginLockoutBanner(secondsLeft: lockoutSecondsLeft),
        ] else if (errorMessage != null && errorMessage!.trim().isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          LoginErrorBanner(message: errorMessage!),
        ],

        const SizedBox(height: AppSpacing.md),

        // Tactile 3x4 numeric keypad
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
            label: 'Clear',
            onTap: _isLockedOut || isBusy ? null : onClear,
          ),
          _KeySpec.digit('0'),
          _KeySpec.action(
            keyName: 'pin_key_backspace',
            icon: LucideIcons.delete,
            tooltip: 'Backspace',
            onTap: _isLockedOut || isBusy ? null : onBackspace,
          ),
        ]),

        const SizedBox(height: AppSpacing.md),
        PgButton(
          key: const Key('login_pin_submit_btn'),
          label: submitLabel,
          icon: LucideIcons.arrowRight,
          expand: true,
          isLoading: isBusy,
          onPressed: (_isLockedOut || pin.length < 4 || isBusy)
              ? null
              : onSubmit,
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
              onPressed: specs[i].isDigit
                  ? (_isLockedOut || isBusy
                        ? null
                        : () => onDigitPressed(specs[i].label!))
                  : specs[i].onTap,
            ),
          ),
        ],
      ],
    );
  }
}

class _KeySpec {
  const _KeySpec._({
    required this.keyName,
    required this.isDigit,
    this.label,
    this.icon,
    this.tooltip,
    this.onTap,
  });

  factory _KeySpec.digit(String digit) =>
      _KeySpec._(keyName: 'pin_key_$digit', isDigit: true, label: digit);

  factory _KeySpec.action({
    required String keyName,
    String? label,
    IconData? icon,
    String? tooltip,
    VoidCallback? onTap,
  }) => _KeySpec._(
    keyName: keyName,
    isDigit: false,
    label: label,
    icon: icon,
    tooltip: tooltip,
    onTap: onTap,
  );

  final String keyName;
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
    required this.onPressed,
  });

  final String? label;
  final IconData? icon;
  final String? tooltip;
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

    final Widget content = Center(
      child: widget.icon != null
          ? Icon(
              widget.icon,
              size: 19,
              color: enabled ? tokens.textSecondary : tokens.textMuted,
            )
          : Text(
              widget.label ?? '',
              style: TextStyle(
                fontSize: widget.label != null && widget.label!.length > 1
                    ? 13
                    : 19,
                fontWeight: widget.label != null && widget.label!.length > 1
                    ? FontWeight.w600
                    : FontWeight.w700,
                color: !enabled
                    ? tokens.textMuted
                    : (widget.label != null && widget.label!.length > 1
                          ? tokens.textSecondary
                          : tokens.textPrimary),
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
        pressedScale: 0.96,
        child: AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.instant),
          constraints: const BoxConstraints(minHeight: 52),
          decoration: BoxDecoration(
            color: _hovered && enabled
                ? tokens.surfaceHighest
                : tokens.surfaceHigh,
            borderRadius: AppRadius.controlBorder,
            border: Border.all(
              color: _hovered && enabled
                  ? tokens.electricApricot.withValues(alpha: 0.72)
                  : tokens.hairlineBorder,
            ),
          ),
          child: content,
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
        color: tokens.dangerRed.withValues(alpha: 0.12),
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.dangerRed.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.shieldAlert, size: 17, color: tokens.dangerRed),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sign-in temporarily locked',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.dangerRed,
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
        color: tokens.dangerRed.withValues(alpha: 0.12),
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.dangerRed.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.circleAlert, size: 16, color: tokens.dangerRed),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: AppTextStyles.caption.copyWith(
                color: tokens.dangerRed,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
