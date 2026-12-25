import 'dart:async';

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
    this.accentColor,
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
  final Color? accentColor;
  final FutureOr<void> Function()? onTap;
  final bool? isDark;
  final double? numericValue;
  final String Function(double)? valueFormatter;
  final String? trendLabel;
  final bool? trendPositive;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final dark = isDark ?? tokens.isDark;
    final effectiveAccent = accentColor ?? tokens.primary;
    final labelColor = tokens.textSecondary;
    final valueColor = tokens.textPrimary;

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxWidth.isFinite && constraints.maxWidth < 190;
        final valueStyle = AppTextStyles.monoLarge.copyWith(
          color: valueColor,
          fontSize: compact ? 20 : 24,
        );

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
          padding: EdgeInsets.all(compact ? AppSpacing.md : AppSpacing.lg),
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
                      width: compact ? 30 : 34,
                      height: compact ? 30 : 34,
                      decoration: BoxDecoration(
                        color: effectiveAccent.withValues(
                          alpha: dark ? 0.18 : 0.12,
                        ),
                        borderRadius: AppRadius.controlBorder,
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        icon,
                        size: compact ? 15 : 17,
                        color: effectiveAccent,
                      ),
                    ),
                ],
              ),
              SizedBox(height: compact ? AppSpacing.sm : AppSpacing.md),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: valueWidget,
              ),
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
                            color: tokens.textMuted,
                            fontSize: compact ? 11 : 12,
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
      },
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
    final tokens = context.pgTokens;
    final color = positive ? tokens.success : tokens.danger;
    final bg = color.withValues(alpha: isDark ? 0.18 : 0.11);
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
