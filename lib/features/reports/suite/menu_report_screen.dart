import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import 'apple_report_kit.dart';
import 'report_suite_engine.dart';

/// Page 6: Dedicated Apple-style Menu Engineering Report (`/reports/menu`).
class MenuReportScreen extends ConsumerStatefulWidget {
  const MenuReportScreen({super.key});

  @override
  ConsumerState<MenuReportScreen> createState() => _MenuReportScreenState();
}

class _MenuReportScreenState extends ConsumerState<MenuReportScreen> {
  MenuBcgQuadrant? _quadrantFilter;

  Color _quadColor(MenuBcgQuadrant q, PgDesignTokens tokens) => switch (q) {
        MenuBcgQuadrant.star => const Color(0xFF34C759),
        MenuBcgQuadrant.plowhorse => const Color(0xFF007AFF),
        MenuBcgQuadrant.puzzle => const Color(0xFFFF9500),
        MenuBcgQuadrant.dog => tokens.danger,
      };

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final window = ref.watch(activeSuiteDateWindowProvider);
    final data = ReportSuiteEngine.computeMenu(state, window);
    final meta = kAllReportPages[5];

    final filtered = _quadrantFilter == null
        ? data.rows
        : data.rows.where((r) => r.quadrant == _quadrantFilter).toList();

    return AppleReportScaffold(
      reportKey: const Key('menu_report_screen'),
      meta: meta,
      heroBadge: '${data.totalDishes} Menu Dishes',
      onExportCsv: () => copyReportCsvToClipboard(
        context,
        reportTitle: 'Menu Engineering Report',
        csvContent: ReportSuiteEngine.exportMenuCsv(data),
      ),
      bodyChildren: [
        AppleReportKpiGrid(
          metrics: [
            ReportKpiMetric(
              label: 'Menu Stars',
              value: '${data.starCount}',
              subtitle: 'High popularity & high value heroes',
              icon: LucideIcons.star,
              accent: const Color(0xFF34C759),
            ),
            ReportKpiMetric(
              label: 'Plowhorses',
              value: '${data.plowhorseCount}',
              subtitle: 'Crowd favorites · gentle +5% price room',
              icon: LucideIcons.flame,
              accent: const Color(0xFF007AFF),
            ),
            ReportKpiMetric(
              label: 'Puzzles',
              value: '${data.puzzleCount}',
              subtitle: 'High-margin gems · boost visibility',
              icon: LucideIcons.sparkles,
              accent: const Color(0xFFFF9500),
            ),
            ReportKpiMetric(
              label: 'Dogs & Unsold',
              value: '${data.dogCount}',
              subtitle: '${data.unsoldDishesCount} dishes had 0 orders',
              icon: LucideIcons.trendingDown,
              accent: const Color(0xFFFF3B30),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Category Revenue Breakdown + Dietary & Upsell Mix
        AppleReportTwoCol(
          leftFlex: 3,
          rightFlex: 2,
          left: AppleReportSectionCard(
            title: 'Revenue by Menu Category',
            subtitle: 'Contribution & unit volume across every category',
            child: AppleReportHorizontalBars(
              items: [
                for (final c in data.categories)
                  ReportProportionItem(
                    label: c.categoryName,
                    subtitle: '${c.dishCount} dishes · ${c.unitsSold} portions sold',
                    value: c.revenue,
                    sharePercent: c.sharePercent,
                    count: c.unitsSold,
                  ),
              ],
              palette: const [
                Color(0xFFAF52DE),
                Color(0xFF007AFF),
                Color(0xFF34C759),
                Color(0xFFFF9500),
                Color(0xFF5856D6),
                Color(0xFF008771),
              ],
            ),
          ),
          right: AppleReportSectionCard(
            title: 'Dietary & Modifier Attach Survey',
            subtitle: 'Veg / Non-Veg / Egg mix + Add-on upsell effectiveness',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppleReportHorizontalBars(
                  items: data.dietaryMix,
                  palette: const [
                    Color(0xFF34C759),
                    Color(0xFFFF3B30),
                    Color(0xFFFF9500),
                  ],
                ),
                const SizedBox(height: 16),
                Divider(color: tokens.hairlineBorder),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _MiniStatBox(
                        label: 'Add-On Attach',
                        value: '${data.addOnAttachPercent.toStringAsFixed(1)}%',
                        color: tokens.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _MiniStatBox(
                        label: 'Variant Picks',
                        value: '${data.variantUsagePercent.toStringAsFixed(1)}%',
                        color: const Color(0xFFAF52DE),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Full BCG Menu Engineering Directory
        AppleReportSectionCard(
          title: 'Dish Performance & BCG Quadrant Matrix (${filtered.length})',
          subtitle: 'Filter by Stars, Plowhorses, Puzzles, or Dogs for pricing & menu placement',
          trailing: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              GestureDetector(
                onTap: () => setState(() => _quadrantFilter = null),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: _quadrantFilter == null
                        ? tokens.primary
                        : tokens.surfaceLowest,
                    borderRadius: AppRadius.pillBorder,
                  ),
                  child: Text(
                    'All',
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: _quadrantFilter == null
                          ? Colors.white
                          : tokens.textSecondary,
                    ),
                  ),
                ),
              ),
              for (final q in MenuBcgQuadrant.values)
                GestureDetector(
                  onTap: () => setState(() => _quadrantFilter = q),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: _quadrantFilter == q
                          ? _quadColor(q, tokens)
                          : tokens.surfaceLowest,
                      borderRadius: AppRadius.pillBorder,
                    ),
                    child: Text(
                      q.label,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: _quadrantFilter == q
                            ? Colors.white
                            : tokens.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      'No dishes in this quadrant.',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textMuted,
                      ),
                    ),
                  ),
                )
              : Column(
                  children: [
                    for (var i = 0; i < filtered.length; i++) ...[
                      if (i > 0) Divider(height: 14, color: tokens.hairlineBorder),
                      () {
                        final r = filtered[i];
                        final qc = _quadColor(r.quadrant, tokens);
                        return Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        r.item.name,
                                        style: AppTextStyles.bodyMedium
                                            .copyWith(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: tokens.textPrimary,
                                            ),
                                      ),
                                      AppleReportPill(
                                        label: r.quadrant.label,
                                        color: qc,
                                      ),
                                    ],
                                  ),
                                  Text(
                                    '${r.categoryName} · ${r.item.dietaryType.label} · ${r.unitsSold} sold · Menu ${PgFormatters.inr(r.item.price)}',
                                    style: AppTextStyles.caption.copyWith(
                                      fontSize: 11.5,
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  PgFormatters.inr(r.revenue),
                                  style: AppTextStyles.monoSmall.copyWith(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                                Text(
                                  '${r.sharePercent.toStringAsFixed(1)}% share',
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 10.5,
                                    color: tokens.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        );
                      }(),
                    ],
                  ],
                ),
        ),
        const SizedBox(height: 16),

        AppleReportInsightsCard(insights: data.insights),
      ],
    );
  }
}

class _MiniStatBox extends StatelessWidget {
  const _MiniStatBox({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.surfaceLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTextStyles.caption.copyWith(
              fontSize: 11,
              color: tokens.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: AppTextStyles.h3.copyWith(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: color,
              fontFeatures: AppTextStyles.tabular,
            ),
          ),
        ],
      ),
    );
  }
}
