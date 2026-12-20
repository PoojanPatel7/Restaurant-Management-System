import 'package:flutter/material.dart';

import '../theme/plategrid_theme.dart';

enum PgButtonVariant { primary, secondary, outline, danger, ghost }

/// Standard PlateGrid button (`10px` radius, min `48dp` touch target).
class PgButton extends StatelessWidget {
  const PgButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = PgButtonVariant.primary,
    this.icon,
    this.trailingIcon,
    this.isLoading = false,
    this.expand = false,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final PgButtonVariant variant;
  final IconData? icon;
  final IconData? trailingIcon;
  final bool isLoading;
  final bool expand;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveOnPressed = isLoading ? null : onPressed;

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
      shape: const WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: AppRadius.controlBorder),
      ),
      side: WidgetStatePropertyAll(side),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return isDark ? AppColors.borderDark : AppColors.borderLight;
        }
        if (states.contains(WidgetState.pressed)) return pressedBg;
        return bg;
      }),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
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

    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (isLoading) ...[
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(fg),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
        ] else if (icon != null) ...[
          Icon(icon, size: 18),
          const SizedBox(width: AppSpacing.sm),
        ],
        Flexible(
          child: Text(label, overflow: TextOverflow.ellipsis, maxLines: 1),
        ),
        if (!isLoading && trailingIcon != null) ...[
          const SizedBox(width: AppSpacing.sm),
          Icon(trailingIcon, size: 18),
        ],
      ],
    );

    final button = ElevatedButton(
      onPressed: effectiveOnPressed,
      style: style,
      child: content,
    );

    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}
