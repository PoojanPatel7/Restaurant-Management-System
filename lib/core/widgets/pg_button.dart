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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveOnPressed = (isLoading || isSuccess) ? null : onPressed;
    final animDuration = PgMotion.duration(context, PgMotion.fast);

    Color bg;
    Color pressedBg;
    Color fg;
    BorderSide side = BorderSide.none;

    switch (variant) {
      case PgButtonVariant.primary:
        bg = AppColors.burntSaffron;
        pressedBg = AppColors.burntSaffronPressed;
        fg = AppColors.pureSurface;
      case PgButtonVariant.secondary:
        bg = AppColors.deepTeal;
        pressedBg = AppColors.obsidianSlate;
        fg = AppColors.pureSurface;
      case PgButtonVariant.danger:
        bg = AppColors.crimson;
        pressedBg = AppColors.obsidianSlate;
        fg = AppColors.pureSurface;
      case PgButtonVariant.outline:
        bg = isDark ? AppColors.elevatedObsidian : AppColors.pureSurface;
        pressedBg = isDark
            ? AppColors.subtleDarkFill
            : AppColors.subtleLightFill;
        fg = isDark ? AppColors.textDarkPrimary : AppColors.textLightPrimary;
        side = BorderSide(
          color: isDark ? AppColors.borderDark : AppColors.borderLight,
        );
      case PgButtonVariant.ghost:
        bg = Colors.transparent;
        pressedBg = isDark
            ? AppColors.subtleDarkFill
            : AppColors.subtleLightFill;
        fg = isDark ? AppColors.textDarkPrimary : AppColors.textLightSecondary;
    }

    if (isSuccess && variant != PgButtonVariant.secondary) {
      bg = AppColors.deepTeal;
      fg = AppColors.pureSurface;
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
                      ? AppColors.obsidianSlate
                      : AppColors.burntSaffron,
                  width: 2,
                )
              : side,
        );
      }),
      overlayColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.hovered)) {
          return fg.withValues(alpha: 0.08);
        }
        if (states.contains(WidgetState.focused)) {
          return fg.withValues(alpha: 0.12);
        }
        return null;
      }),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled) && !isLoading && !isSuccess) {
          return isDark ? AppColors.borderDark : AppColors.borderLight;
        }
        if (states.contains(WidgetState.pressed)) return pressedBg;
        return bg;
      }),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled) && !isLoading && !isSuccess) {
          return isDark
              ? AppColors.textDarkSecondary
              : AppColors.textLightMuted;
        }
        return fg;
      }),
      textStyle: WidgetStatePropertyAll(
        AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w600),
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
