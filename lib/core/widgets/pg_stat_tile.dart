import 'package:flutter/material.dart';

import '../theme/plategrid_theme.dart';
import 'pg_card.dart';
import 'pg_motion_widgets.dart';

/// KPI summary tile rendering its metric with tabular `JetBrains Mono`.
///
/// Optionally animates numeric changes via [PgAnimatedNumber] when
/// [numericValue] and [valueFormatter] are provided, and displays a trend pill
/// when [trendLabel] is set.
class PgStatTile extends StatelessWidget {
  const PgStatTile({
    super.key,
    required this.label,
    required this.value,
    this.subtitle,
    this.icon,
    this.accentColor = AppColors.burntSaffron,
    this.onTap,
    this.isDark,
    this.numericValue,
    this.valueFormatter,
    this.trendLabel,
    this.trendPositive,
  });

  final String label;
  final String value;
  final String? subtitle;
  final IconData? icon;
  final Color accentColor;
  final VoidCallback? onTap;
  final bool? isDark;
  final double? numericValue;
  final String Function(double)? valueFormatter;
  final String? trendLabel;
  final bool? trendPositive;

  @override
  Widget build(BuildContext context) {
    final dark = isDark ?? Theme.of(context).brightness == Brightness.dark;
    final labelColor = dark
        ? AppColors.textDarkSecondary
        : AppColors.textLightSecondary;
    final valueColor = dark
        ? AppColors.textDarkPrimary
        : AppColors.textLightPrimary;
    final valueStyle = AppTextStyles.monoLarge.copyWith(color: valueColor);

    final Widget valueWidget =
        (numericValue != null && valueFormatter != null)
        ? PgAnimatedNumber(
            value: numericValue!,
            formatter: valueFormatter!,
            style: valueStyle,
          )
        : Text(
            value,
            style: valueStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );

    return PgCard(
      onTap: onTap,
      isDark: dark,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: AppTextStyles.caption.copyWith(color: labelColor),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (icon != null)
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: dark ? 0.2 : 0.12),
                    borderRadius: AppRadius.controlBorder,
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 17, color: accentColor),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          valueWidget,
          if ((subtitle != null && subtitle!.isNotEmpty) ||
              (trendLabel != null && trendLabel!.isNotEmpty)) ...[
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                if (subtitle != null && subtitle!.isNotEmpty)
                  Expanded(
                    child: Text(
                      subtitle!,
                      style: AppTextStyles.caption.copyWith(
                        color: dark
                            ? AppColors.textDarkSecondary
                            : AppColors.textLightMuted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  )
                else
                  const Spacer(),
                if (trendLabel != null && trendLabel!.isNotEmpty)
                  _TrendPill(
                    label: trendLabel!,
                    positive: trendPositive ?? true,
                    isDark: dark,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _TrendPill extends StatelessWidget {
  const _TrendPill({
    required this.label,
    required this.positive,
    required this.isDark,
  });

  final String label;
  final bool positive;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final color = positive ? AppColors.deepTeal : AppColors.crimson;
    final bg = positive
        ? (isDark ? AppColors.deepTeal.withValues(alpha: 0.2) : AppColors.deepTealSoft)
        : (isDark ? AppColors.crimson.withValues(alpha: 0.2) : AppColors.crimsonSoft);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppRadius.pillBorder,
      ),
      child: Text(
        label,
        style: AppTextStyles.monoSmall.copyWith(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
