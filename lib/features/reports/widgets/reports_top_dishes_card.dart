import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../reports_calculator.dart';

/// 55%-width leaderboard card displaying Top Performing Dishes ranked by revenue.
class ReportsTopDishesCard extends StatefulWidget {
  const ReportsTopDishesCard({
    super.key,
    required this.dishes,
    this.currencySymbol = '₹',
  });

  final List<DishPerformance> dishes;
  final String currencySymbol;

  @override
  State<ReportsTopDishesCard> createState() => _ReportsTopDishesCardState();
}

class _ReportsTopDishesCardState extends State<ReportsTopDishesCard> {
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final dishes = widget.dishes;
    final maxRevenue = dishes.isEmpty
        ? 1.0
        : dishes.map((d) => d.revenue).reduce((a, b) => a > b ? a : b);
    final visibleCount = _showAll ? dishes.length : dishes.take(5).length;
    final visibleDishes = dishes.take(visibleCount).toList(growable: false);

    return RepaintBoundary(
      child: PgFadeSlideIn(
        beginOffset: const Offset(0, 10),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: tokens.surfaceCard,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.border),
            boxShadow: tokens.cardShadow(
              reducedMotion: PgMotion.reduced(context),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    LucideIcons.flame,
                    size: 17,
                    color: tokens.primary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Top Performing Dishes',
                      style: AppTextStyles.h3.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                  PgBadge(
                    label: 'Top ${dishes.length} ranked',
                    monospace: true,
                  ),
                  if (dishes.length > 5) ...[
                    const SizedBox(width: AppSpacing.sm),
                    PgAsyncInkWell(
                      borderRadius: AppRadius.controlBorder,
                      showProgressBar: false,
                      onTap: () => setState(() => _showAll = !_showAll),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 32),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          _showAll ? 'Show Top 5' : 'Show All',
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Divider(color: tokens.border, height: 1),
              const SizedBox(height: AppSpacing.md),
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
                for (var i = 0; i < visibleDishes.length; i++) ...[
                  _DishLeaderboardRow(
                    rank: visibleDishes[i].rank > 0
                        ? visibleDishes[i].rank
                        : i + 1,
                    dish: visibleDishes[i],
                    barRatio: maxRevenue <= 0
                        ? 0
                        : visibleDishes[i].revenue / maxRevenue,
                    currencySymbol: widget.currencySymbol,
                  ),
                  if (i < visibleDishes.length - 1)
                    const SizedBox(height: AppSpacing.md),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DishLeaderboardRow extends StatelessWidget {
  const _DishLeaderboardRow({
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
    final isTopThree = rank <= 3;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 30,
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
              margin: const EdgeInsets.only(right: 10),
              decoration: BoxDecoration(
                color: isTopThree ? tokens.primaryTint : tokens.surfaceLowest,
                borderRadius: BorderRadius.circular(7),
              ),
              alignment: Alignment.center,
              child: Text(
                '#$rank',
                style: AppTextStyles.monoSmall.copyWith(
                  color: isTopThree ? tokens.primary : tokens.textSecondary,
                  fontWeight: FontWeight.w700,
                  fontSize: 10.5,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dish.name,
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${dish.qty} sold • ${PgFormatters.inr(dish.revenue, symbol: currencySymbol, trimZeroDecimals: true)}',
                    style: AppTextStyles.monoSmall.copyWith(
                      color: tokens.textMuted,
                      fontSize: 11,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              '${dish.sharePercent.toStringAsFixed(1)}% share',
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.textSecondary,
                fontSize: 11.5,
                fontFeatures: AppTextStyles.tabular,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          height: 5,
          decoration: BoxDecoration(
            color: tokens.surfaceLowest,
            borderRadius: AppRadius.pillBorder,
          ),
          child: ClipRRect(
            borderRadius: AppRadius.pillBorder,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0.0, end: barRatio.clamp(0.0, 1.0)),
              duration: PgMotion.duration(context, PgMotion.medium),
              curve: PgMotion.emphasizedDecelerate,
              builder: (context, animatedRatio, _) {
                return Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: animatedRatio,
                    child: Container(
                      decoration: BoxDecoration(
                        color: tokens.primary,
                        borderRadius: AppRadius.pillBorder,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
