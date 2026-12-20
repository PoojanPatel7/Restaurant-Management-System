import 'package:flutter/material.dart';

import '../theme/plategrid_theme.dart';
import 'pg_card.dart';

/// KPI summary tile rendering its metric with tabular `JetBrains Mono`.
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
  });

  final String label;
  final String value;
  final String? subtitle;
  final IconData? icon;
  final Color accentColor;
  final VoidCallback? onTap;
  final bool? isDark;

  @override
  Widget build(BuildContext context) {
    final dark = isDark ?? Theme.of(context).brightness == Brightness.dark;
    final labelColor = dark
        ? AppColors.textDarkSecondary
        : AppColors.textLightSecondary;
    final valueColor = dark
        ? AppColors.textDarkPrimary
        : AppColors.textLightPrimary;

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
          Text(
            value,
            style: AppTextStyles.monoLarge.copyWith(color: valueColor),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              subtitle!,
              style: AppTextStyles.caption.copyWith(
                color: dark
                    ? AppColors.textDarkSecondary
                    : AppColors.textLightMuted,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}
