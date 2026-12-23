import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import 'reports_calculator.dart';

/// Pure-Flutter proportional horizontal bar comparing Table / Direct Counter / Takeaway.
class ChannelSplitChart extends StatelessWidget {
  const ChannelSplitChart({
    super.key,
    required this.channels,
    this.currencySymbol = '₹',
  });

  final ChannelBreakdown channels;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final total = channels.grandTotal;
    final segments = <_ChartSegment>[
      _ChartSegment(
        label: 'Dine-In Table',
        count: channels.tableCount,
        amount: channels.tableTotal,
        color: tokens.chartOrders,
      ),
      _ChartSegment(
        label: 'Direct Counter',
        count: channels.directCounterCount,
        amount: channels.directCounterTotal,
        color: tokens.chartRevenue,
      ),
      _ChartSegment(
        label: 'Takeaway',
        count: channels.takeawayCount,
        amount: channels.takeawayTotal,
        color: tokens.chartCategory,
      ),
    ];

    return RepaintBoundary(
      child: PgFadeSlideIn(
        beginOffset: const Offset(0, 10),
        child: PgCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    LucideIcons.layers,
                    size: 18,
                    color: tokens.chartOrders,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Sales Channel Split',
                      style: AppTextStyles.h3.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    PgFormatters.inr(total, symbol: currencySymbol),
                    style: AppTextStyles.monoSmall.copyWith(
                      color: tokens.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Divider(color: tokens.hairlineBorder, height: 1),
              const SizedBox(height: AppSpacing.lg),
              Container(
                height: 16,
                decoration: BoxDecoration(
                  color: tokens.surfaceLowest,
                  borderRadius: AppRadius.pillBorder,
                  border: Border.all(color: tokens.hairlineBorder),
                ),
                child: ClipRRect(
                  borderRadius: AppRadius.pillBorder,
                  child: total <= 0
                      ? ColoredBox(color: tokens.surfaceHigh)
                      : Row(
                          children: [
                            for (final seg in segments)
                              if (seg.amount > 0)
                                Expanded(
                                  flex: ((seg.amount / total) * 1000)
                                      .round()
                                      .clamp(1, 1000),
                                  child: ColoredBox(color: seg.color),
                                ),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              for (final seg in segments) ...[
                _LegendBarRow(
                  label: seg.label,
                  meta: '${seg.count} bills',
                  amount: PgFormatters.inr(seg.amount, symbol: currencySymbol),
                  ratio: total <= 0 ? 0 : seg.amount / total,
                  color: seg.color,
                ),
                if (seg != segments.last) const SizedBox(height: AppSpacing.md),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Pure-Flutter distribution bars for Cash / UPI / Card tender buckets.
class PaymentDistributionChart extends StatelessWidget {
  const PaymentDistributionChart({
    super.key,
    required this.breakdown,
    this.currencySymbol = '₹',
  });

  final PaymentBreakdown breakdown;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final total = breakdown.totalCollected;
    final items = <_ChartSegment>[
      _ChartSegment(
        label: 'Cash',
        count: breakdown.cashBillCount,
        amount: breakdown.cash,
        color: tokens.chartRevenue,
      ),
      _ChartSegment(
        label: 'UPI',
        count: breakdown.upiBillCount,
        amount: breakdown.upi,
        color: tokens.chartOrders,
      ),
      _ChartSegment(
        label: 'Card',
        count: breakdown.cardBillCount,
        amount: breakdown.card,
        color: tokens.chartCategory,
      ),
    ];

    return RepaintBoundary(
      child: PgFadeSlideIn(
        beginOffset: const Offset(0, 10),
        child: PgCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    LucideIcons.wallet,
                    size: 18,
                    color: tokens.chartRevenue,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Payment Mode Distribution',
                      style: AppTextStyles.h3.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                  if (breakdown.splitBillCount > 0)
                    PgBadge(
                      label: '${breakdown.splitBillCount} split',
                      tone: PgBadgeTone.warning,
                      monospace: true,
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Divider(color: tokens.hairlineBorder, height: 1),
              const SizedBox(height: AppSpacing.lg),
              for (final item in items) ...[
                _LegendBarRow(
                  label: item.label,
                  meta: item.count == 1
                      ? '1 direct bill'
                      : '${item.count} direct',
                  amount: PgFormatters.inr(item.amount, symbol: currencySymbol),
                  ratio: total <= 0 ? 0 : item.amount / total,
                  color: item.color,
                ),
                if (item != items.last) const SizedBox(height: AppSpacing.md),
              ],
              if (breakdown.splitBillCount > 0) ...[
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Split bills are decomposed into their actual Cash, UPI, and Card tender amounts.',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Horizontal ranked Top 10 Dishes bar list.
class TopDishesChart extends StatelessWidget {
  const TopDishesChart({
    super.key,
    required this.dishes,
    this.currencySymbol = '₹',
  });

  final List<DishPerformance> dishes;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final maxRevenue = dishes.isEmpty
        ? 1.0
        : dishes.map((d) => d.revenue).reduce((a, b) => a > b ? a : b);

    return RepaintBoundary(
      child: PgFadeSlideIn(
        beginOffset: const Offset(0, 10),
        child: PgCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    LucideIcons.flame,
                    size: 18,
                    color: tokens.chartOrders,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Top 10 Dishes',
                      style: AppTextStyles.h3.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                  PgBadge(
                    label: '${dishes.length} ranked',
                    monospace: true,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Divider(color: tokens.hairlineBorder, height: 1),
              const SizedBox(height: AppSpacing.lg),
              if (dishes.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
                  child: PgEmptyState(
                    icon: LucideIcons.utensils,
                    title: 'No dish sales in range',
                    message:
                        'Settle a table or direct bill to see best-selling dishes here.',
                  ),
                )
              else
                for (var i = 0; i < dishes.length; i++) ...[
                  _DishRankRow(
                    rank: i + 1,
                    dish: dishes[i],
                    barRatio: maxRevenue <= 0 ? 0 : dishes[i].revenue / maxRevenue,
                    currencySymbol: currencySymbol,
                  ),
                  if (i < dishes.length - 1) const SizedBox(height: AppSpacing.md),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ChartSegment {
  const _ChartSegment({
    required this.label,
    required this.count,
    required this.amount,
    required this.color,
  });

  final String label;
  final int count;
  final double amount;
  final Color color;
}

class _LegendBarRow extends StatelessWidget {
  const _LegendBarRow({
    required this.label,
    required this.meta,
    required this.amount,
    required this.ratio,
    required this.color,
  });

  final String label;
  final String meta;
  final String amount;
  final double ratio;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final pct = (ratio.clamp(0, 1) * 100).toStringAsFixed(1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                label,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: tokens.textPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              '$pct%',
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.textSecondary,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Text(
              amount,
              style: AppTextStyles.mono.copyWith(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            Expanded(
              child: Container(
                height: 8,
                decoration: BoxDecoration(
                  color: tokens.surfaceLowest,
                  borderRadius: AppRadius.pillBorder,
                  border: Border.all(color: tokens.hairlineBorder),
                ),
                child: ClipRRect(
                  borderRadius: AppRadius.pillBorder,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: tokens.surfaceHigh),
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(
                          begin: 0.0,
                          end: ratio.clamp(0.0, 1.0),
                        ),
                        duration: PgMotion.duration(context, PgMotion.medium),
                        curve: PgMotion.emphasizedDecelerate,
                        builder: (context, animatedRatio, _) {
                          return FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: animatedRatio,
                            child: ColoredBox(color: color),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Text(
              meta,
              style: AppTextStyles.caption.copyWith(
                color: tokens.textSecondary,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _DishRankRow extends StatelessWidget {
  const _DishRankRow({
    required this.rank,
    required this.dish,
    required this.barRatio,
    required this.currencySymbol,
  });

  final int rank;
  final DishPerformance dish;
  final double barRatio;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final barColor = switch (rank) {
      1 => tokens.chartOrders,
      2 => tokens.chartRevenue,
      3 => tokens.chartCategory,
      _ => tokens.textSecondary,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: rank <= 3
                    ? barColor.withValues(alpha: 0.16)
                    : tokens.surfaceHigh,
                borderRadius: AppRadius.pillBorder,
                border: Border.all(
                  color: rank <= 3
                      ? barColor.withValues(alpha: 0.45)
                      : tokens.hairlineBorder,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                '$rank',
                style: AppTextStyles.monoSmall.copyWith(
                  color: rank <= 3 ? barColor : tokens.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                dish.name,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: tokens.textPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              '${dish.qty} sold',
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.textSecondary,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Text(
              PgFormatters.inr(dish.revenue, symbol: currencySymbol),
              style: AppTextStyles.mono.copyWith(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Padding(
          padding: const EdgeInsets.only(left: 32),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 7,
                  decoration: BoxDecoration(
                    color: tokens.surfaceLowest,
                    borderRadius: AppRadius.pillBorder,
                    border: Border.all(color: tokens.hairlineBorder),
                  ),
                  child: ClipRRect(
                    borderRadius: AppRadius.pillBorder,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(color: tokens.surfaceHigh),
                        TweenAnimationBuilder<double>(
                          tween: Tween<double>(
                            begin: 0.0,
                            end: barRatio.clamp(0.0, 1.0),
                          ),
                          duration: PgMotion.duration(context, PgMotion.medium),
                          curve: PgMotion.emphasizedDecelerate,
                          builder: (context, animatedRatio, _) {
                            return FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: animatedRatio,
                              child: ColoredBox(color: barColor),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                '${dish.sharePercent.toStringAsFixed(1)}%',
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.textSecondary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
