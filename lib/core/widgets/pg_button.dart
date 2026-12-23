import 'package:flutter/material.dart';

import '../theme/plategrid_theme.dart';
import 'pg_motion_widgets.dart';

enum PgButtonVariant { primary, secondary, outline, danger, ghost }

/// Standard PlateGrid button (`10px` radius, min `48dp` touch target)
/// with spring press detent and `idle -> loading -> success` morphing.
class PgButton extends StatelessWidget {
  const PgButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = PgButtonVariant.primary,
    this.icon,
    this.trailingIcon,
    this.isLoading = false,
    this.isSuccess = false,
    this.expand = false,
    this.compact = false,
    this.enableHaptics = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final PgButtonVariant variant;
  final IconData? icon;
  final IconData? trailingIcon;
  final bool isLoading;
  final bool isSuccess;
  final bool expand;
  final bool compact;
  final bool enableHaptics;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final colors = context.pgColors;
    final reducedMotion = PgMotion.reduced(context);
    final effectiveOnPressed = (isLoading || isSuccess) ? null : onPressed;
    final animDuration = PgMotion.duration(context, PgMotion.fast);

    Color bg;
    Color pressedBg;
    Color fg;
    BorderSide side = BorderSide.none;

    final buttonFg = tokens.isDark ? AppColors.carbonInk : const Color(0xFFFFFFFF);
    switch (variant) {
      case PgButtonVariant.primary:
        bg = tokens.electricApricot;
        pressedBg = AppColors.electricApricotPressed;
        fg = buttonFg;
      case PgButtonVariant.secondary:
        bg = tokens.neonCyan;
        pressedBg = AppColors.neonCyanPressed;
        fg = buttonFg;
      case PgButtonVariant.danger:
        bg = tokens.dangerRed;
        pressedBg = const Color(0xFFD62445);
        fg = const Color(0xFFFFFFFF);
      case PgButtonVariant.outline:
        bg = tokens.surfaceDefault;
        pressedBg = tokens.surfaceHigh;
        fg = tokens.textPrimary;
        side = BorderSide(color: tokens.hairlineBorder);
      case PgButtonVariant.ghost:
        bg = Colors.transparent;
        pressedBg = tokens.surfaceHigh;
        fg = tokens.textSecondary;
    }

    if (isSuccess && variant != PgButtonVariant.secondary) {
      bg = tokens.neonCyan;
      fg = buttonFg;
      side = BorderSide.none;
    }

    final style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(
        Size(expand ? double.infinity : 0, AppSpacing.minTouchTarget),
      ),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(
          horizontal: compact ? AppSpacing.md : AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
      ),
      elevation: const WidgetStatePropertyAll(0),
      animationDuration: animDuration,
      shape: WidgetStateProperty.resolveWith((states) {
        final focused = states.contains(WidgetState.focused);
        return RoundedRectangleBorder(
          borderRadius: AppRadius.controlBorder,
          side: focused
              ? BorderSide(
                  color: variant == PgButtonVariant.primary
                      ? colors.onSurface
                      : tokens.electricApricot,
                  width: 2,
                )
              : side,
        );
      }),
      overlayColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.hovered)) {
          return fg.withValues(alpha: 0.09);
        }
        if (states.contains(WidgetState.focused)) {
          return fg.withValues(alpha: 0.14);
        }
        return null;
      }),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled) && !isLoading && !isSuccess) {
          return tokens.surfaceHighest;
        }
        if (states.contains(WidgetState.pressed)) return pressedBg;
        return bg;
      }),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled) && !isLoading && !isSuccess) {
          return tokens.textMuted;
        }
        return fg;
      }),
      shadowColor: WidgetStatePropertyAll(
        variant == PgButtonVariant.primary && !reducedMotion
            ? tokens.electricApricot.withValues(alpha: 0.32)
            : Colors.transparent,
      ),
      textStyle: WidgetStatePropertyAll(
        AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w700),
      ),
    );

    final Widget leadingWidget;
    if (isLoading) {
      leadingWidget = SizedBox(
        key: const ValueKey('pg_btn_loading'),
        width: 18,
        height: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          valueColor: AlwaysStoppedAnimation<Color>(fg),
        ),
      );
    } else if (isSuccess) {
      leadingWidget = PgAnimatedCheckmark(
        key: const ValueKey('pg_btn_success'),
        color: fg,
        size: 18,
        strokeWidth: 2.3,
      );
    } else if (icon != null) {
      leadingWidget = Icon(
        icon,
        key: ValueKey('pg_btn_icon_${icon!.codePoint}'),
        size: 18,
      );
    } else {
      leadingWidget = const SizedBox.shrink(key: ValueKey('pg_btn_empty'));
    }

    final hasLeading = isLoading || isSuccess || icon != null;

    final content = AnimatedSize(
      duration: animDuration,
      curve: PgMotion.emphasizedDecelerate,
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedSwitcher(
            duration: PgMotion.duration(context, PgMotion.instant),
            child: hasLeading
                ? Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.sm),
                    child: leadingWidget,
                  )
                : const SizedBox.shrink(),
          ),
          Flexible(
            child: Text(label, overflow: TextOverflow.ellipsis, maxLines: 1),
          ),
          if (!isLoading && !isSuccess && trailingIcon != null) ...[
            const SizedBox(width: AppSpacing.sm),
            Icon(trailingIcon, size: 18),
          ],
        ],
      ),
    );

    final button = PgPressable(
      enabled: effectiveOnPressed != null,
      passThroughPointers: true,
      enableHoverTint: false,
      enableHaptics: enableHaptics,
      borderRadius: AppRadius.controlBorder,
      child: ElevatedButton(
        onPressed: effectiveOnPressed,
        style: style,
        child: content,
      ),
    );

    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}
