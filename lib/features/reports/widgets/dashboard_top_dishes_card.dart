import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../reports_calculator.dart';
import 'dashboard_graph_range_selector.dart';

/// Ranked Top 5 Selling Dishes card with independent `Today | 7D | 30D | Custom`
/// range selection and smooth animated list & proportion bar transitions.
///
/// Deliberately avoids internal [LayoutBuilder] so it pairs cleanly inside
/// [IntrinsicHeight] rows on desktop.
class DashboardTopDishesCard extends StatefulWidget {
  const DashboardTopDishesCard({
    super.key,
    required this.snapshot,
    required this.currencySymbol,
    this.bills = const [],
    this.onOpenReports,
    this.onOpenMenu,
  });

  final DashboardSnapshot snapshot;
  final String currencySymbol;
  final List<BillModel> bills;
  final VoidCallback? onOpenReports;
  final VoidCallback? onOpenMenu;

  @override
  State<DashboardTopDishesCard> createState() => _DashboardTopDishesCardState();
}

class _DashboardTopDishesCardState extends State<DashboardTopDishesCard> {
  DashboardGraphRange _range = const DashboardGraphRange(
    preset: DashboardGraphPreset.today,
  );

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final data = ReportsCalculator.calculateMixAndDishesForRange(
      bills: widget.bills,
      range: _range.resolve(widget.snapshot.asOf),
      now: widget.snapshot.asOf,
    );
    final dishes = data.topDishes;
    final maxRevenue = dishes.isEmpty
        ? 0.0
        : dishes.fold<double>(
            0.0,
            (m, d) => d.revenue > m ? d.revenue : m,
          );

    return PgFadeSlideIn(
      beginOffset: const Offset(0, 8),
      child: PgCard(
        padding: const EdgeInsets.all(AppSpacing.lg + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.award,
                      size: 17,
                      color: tokens.secondary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: Text(
                        'Top Selling Dishes',
                        style: AppTextStyles.h3.copyWith(
                          color: tokens.textPrimary,
                          fontSize: 15,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                DashboardGraphRangeSelector(
                  keyPrefix: 'dishes_range',
                  value: _range,
                  referenceNow: widget.snapshot.asOf,
                  onChanged: (next) => setState(() => _range = next),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md + 2),
            AnimatedSwitcher(
              duration: PgMotion.duration(context, const Duration(milliseconds: 260)),
              switchInCurve: PgMotion.emphasizedDecelerate,
              switchOutCurve: PgMotion.emphasizedAccelerate,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.04),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              ),
              child: dishes.isEmpty
                  ? Padding(
                      key: ValueKey('empty_${_range.preset.name}'),
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.xl,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            LucideIcons.utensilsCrossed,
                            size: 26,
                            color: tokens.textMuted,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            'No dish sales in ${_range.labelFor(widget.snapshot.asOf).toLowerCase()}',
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: tokens.textSecondary,
                              fontSize: 13.5,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Try switching to 7D or 30D to view best sellers.',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.textMuted,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    )
                  : Column(
                      key: ValueKey(
                        'list_${_range.preset.name}_${dishes.map((d) => '${d.menuItemId}:${d.qty}').join(',')}',
                      ),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < dishes.length; i++) ...[
                          _TopDishRow(
                            rank: i + 1,
                            dish: dishes[i],
                            ratio: maxRevenue > 0
                                ? (dishes[i].revenue / maxRevenue).clamp(
                                    0.0,
                                    1.0,
                                  )
                                : 0.0,
                            currencySymbol: widget.currencySymbol,
                          ),
                          if (i < dishes.length - 1) const SizedBox(height: 12),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopDishRow extends StatelessWidget {
  const _TopDishRow({
    required this.rank,
    required this.dish,
    required this.ratio,
    required this.currencySymbol,
  });

  final int rank;
  final DishPerformance dish;
  final double ratio;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final isFirst = rank == 1;
    final barColor = isFirst ? tokens.secondary : tokens.primary;
    final trackColor = tokens.isDark
        ? tokens.surfaceElevated
        : tokens.surfaceLowest;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: isFirst ? tokens.secondaryTint : trackColor,
                borderRadius: BorderRadius.circular(6),
              ),
              alignment: Alignment.center,
              child: Text(
                '#$rank',
                style: AppTextStyles.monoSmall.copyWith(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: isFirst ? tokens.secondary : tokens.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                dish.name,
                style: AppTextStyles.body.copyWith(
                  color: tokens.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: trackColor,
                borderRadius: AppRadius.pillBorder,
              ),
              child: Text(
                '${dish.qty} sold',
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.textSecondary,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              PgFormatters.inr(
                dish.revenue,
                symbol: currencySymbol,
                trimZeroDecimals: true,
              ),
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.only(left: 31),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 5,
              child: Stack(
                children: [
                  ColoredBox(
                    color: trackColor,
                    child: const SizedBox.expand(),
                  ),
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0.0, end: ratio),
                    duration: PgMotion.duration(
                      context,
                      const Duration(milliseconds: 420),
                    ),
                    curve: Curves.easeOutCubic,
                    builder: (context, val, _) => FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: val.clamp(0.0, 1.0),
                      child: ColoredBox(
                        color: barColor,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
