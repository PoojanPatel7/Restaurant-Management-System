import 'package:flutter/material.dart';

import '../theme/plategrid_theme.dart';

enum PgBadgeTone { neutral, brand, success, warning, danger }

/// Pill status badge (`999px` radius) with optional leading indicator dot.
class PgBadge extends StatelessWidget {
  const PgBadge({
    super.key,
    required this.label,
    this.tone = PgBadgeTone.neutral,
    this.showDot = false,
    this.icon,
    this.monospace = false,
  });

  final String label;
  final PgBadgeTone tone;
  final bool showDot;
  final IconData? icon;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final (Color bg, Color fg, Color border) = switch (tone) {
      PgBadgeTone.brand => (
        isDark
            ? AppColors.burntSaffron.withValues(alpha: 0.2)
            : AppColors.burntSaffronSoft,
        AppColors.burntSaffron,
        AppColors.burntSaffron.withValues(alpha: 0.35),
      ),
      PgBadgeTone.success => (
        isDark
            ? AppColors.deepTeal.withValues(alpha: 0.22)
            : AppColors.deepTealSoft,
        AppColors.deepTeal,
        AppColors.deepTeal.withValues(alpha: 0.35),
      ),
      PgBadgeTone.warning => (
        isDark
            ? AppColors.warmAmber.withValues(alpha: 0.22)
            : AppColors.warmAmberSoft,
        isDark ? AppColors.warmAmber : AppColors.burntSaffronPressed,
        AppColors.warmAmber.withValues(alpha: 0.4),
      ),
      PgBadgeTone.danger => (
        isDark
            ? AppColors.crimson.withValues(alpha: 0.22)
            : AppColors.crimsonSoft,
        AppColors.crimson,
        AppColors.crimson.withValues(alpha: 0.35),
      ),
      PgBadgeTone.neutral => (
        isDark ? AppColors.subtleDarkFill : AppColors.subtleLightFill,
        isDark ? AppColors.textDarkSecondary : AppColors.textLightSecondary,
        isDark ? AppColors.borderDark : AppColors.borderLight,
      ),
    };

    final textStyle = (monospace ? AppTextStyles.monoSmall : AppTextStyles.label)
        .copyWith(color: fg, fontWeight: FontWeight.w600);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md - 2,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: AppSpacing.xs + 2),
          ] else if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: AppSpacing.xs),
          ],
          Flexible(
            child: Text(
              label,
              style: textStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
