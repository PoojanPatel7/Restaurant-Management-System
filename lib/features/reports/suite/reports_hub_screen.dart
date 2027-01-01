import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import 'apple_report_kit.dart';
import 'report_suite_engine.dart';

/// Main Apple-style Reports Command Hub (`/reports`) linking to all 7 dedicated
/// separate analytics pages: Sales, Expenses, GST, All Tables, Stock, Menu & P&L.
class ReportsHubScreen extends ConsumerWidget {
  const ReportsHubScreen({super.key, this.onNavigate});

  final ValueChanged<String>? onNavigate;

  void _openRoute(BuildContext context, String route) {
    if (onNavigate != null) {
      onNavigate!(route);
      return;
    }
    GoRouter.maybeOf(context)?.go(route);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final user = state.currentUser;
    final canAccess =
        user != null &&
        (user.role == UserRole.admin || user.permissions.canAccessReports);

    if (!canAccess) {
      return Scaffold(
        key: const Key('reports_hub_screen'),
        backgroundColor: tokens.canvas,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(LucideIcons.lock, size: 36, color: tokens.textMuted),
                const SizedBox(height: 12),
                Text(
                  'Reports Access Restricted',
                  style: AppTextStyles.h2.copyWith(color: tokens.textPrimary),
                ),
                const SizedBox(height: 6),
                Text(
                  'Ask an Admin to enable Reports permission for your account.',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final activePreset = ref.watch(suiteReportRangeProvider);
    final window = ref.watch(activeSuiteDateWindowProvider);

    final sales = ReportSuiteEngine.computeSales(state, window);
    final expenses = ReportSuiteEngine.computeExpenses(state, window);
    final gst = ReportSuiteEngine.computeGst(state, window);
    final tables = ReportSuiteEngine.computeTables(state, window);
    final stock = ReportSuiteEngine.computeStock(state, window);
    final menu = ReportSuiteEngine.computeMenu(state, window);
    final pnl = ReportSuiteEngine.computePnl(state, window);

    final previewValues = <String, (String headline, String caption)>{
      'sales': (
        PgFormatters.inrCompact(sales.netSales),
        '${sales.billCount} bills · Avg ${PgFormatters.inr(sales.aov)}',
      ),
      'expenses': (
        PgFormatters.inrCompact(expenses.totalExpenses),
        '${expenses.expenseCount} entries · ${expenses.expenseToSalesRatio.toStringAsFixed(1)}% of sales',
      ),
      'gst': (
        PgFormatters.inrCompact(gst.totalGstCollected),
        '${gst.gstInvoicesCount} GST bills · ${gst.slabs.length} slabs',
      ),
      'tables': (
        PgFormatters.inrCompact(tables.totalDineInRevenue),
        '${tables.totalTables} tables · Top ${tables.topTableCode}',
      ),
      'stock': (
        '${stock.inStockCount}/${stock.totalSkus} Live',
        stock.outOfStockCount > 0
            ? '${stock.outOfStockCount} out of stock · ${stock.foodCostRatioPercent.toStringAsFixed(1)}% COGS'
            : '${stock.totalUnitsConsumed} portions moved',
      ),
      'menu': (
        '${menu.starCount} Stars',
        '${menu.totalDishes} dishes · ${menu.totalUnitsSold} sold',
      ),
      'pnl': (
        PgFormatters.inrCompact(pnl.netProfit),
        '${pnl.netMarginPercent.toStringAsFixed(1)}% net margin · Grade ${pnl.healthGrade}',
      ),
    };

    return Scaffold(
      key: const Key('reports_hub_screen'),
      backgroundColor: tokens.canvas,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final pad = PgScreenMetrics.pagePaddingFor(constraints.maxWidth);
            return SingleChildScrollView(
              padding: pad.copyWith(top: 16, bottom: 44),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1220),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Apple Executive Reports Header
                      Container(
                        padding: const EdgeInsets.all(22),
                        decoration: BoxDecoration(
                          color: tokens.surfaceCard,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: tokens.hairlineBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              spacing: 14,
                              runSpacing: 12,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 46,
                                      height: 46,
                                      decoration: BoxDecoration(
                                        color: tokens.primary.withValues(
                                          alpha: tokens.isDark ? 0.22 : 0.12,
                                        ),
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      alignment: Alignment.center,
                                      child: Icon(
                                        LucideIcons.barChart3,
                                        size: 22,
                                        color: tokens.primary,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Flexible(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 4,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            children: [
                                              Text(
                                                'Reports & Restaurant Intelligence',
                                                style: AppTextStyles.h2
                                                    .copyWith(
                                                      color: tokens.textPrimary,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                              ),
                                              AppleReportPill(
                                                label:
                                                    'Health ${pnl.healthGrade} (${pnl.healthScore}/100)',
                                                color: pnl.netProfit >= 0
                                                    ? tokens.success
                                                    : tokens.danger,
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '7 dedicated analytics suites for ${state.config.name} · ${window.label}',
                                            style: AppTextStyles.caption
                                                .copyWith(
                                                  color: tokens.textSecondary,
                                                  fontSize: 12.5,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            AppleReportTimeframeBar(
                              selected: activePreset,
                              onSelect: (next) async {
                                if (next == SuiteReportRange.custom) {
                                  final picked = await showDateRangePicker(
                                    context: context,
                                    firstDate: DateTime(2020),
                                    lastDate: DateTime(2030),
                                    initialDateRange: DateTimeRange(
                                      start: window.start,
                                      end: window.end,
                                    ),
                                  );
                                  if (picked != null) {
                                    ref
                                        .read(
                                          suiteCustomDateRangeProvider.notifier,
                                        )
                                        .state = picked;
                                    ref
                                        .read(suiteReportRangeProvider.notifier)
                                        .state = SuiteReportRange.custom;
                                  }
                                } else {
                                  ref
                                      .read(suiteReportRangeProvider.notifier)
                                      .state = next;
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),

                      // Executive 4-KPI Pulse Strip
                      AppleReportKpiGrid(
                        metrics: [
                          ReportKpiMetric(
                            label: 'Net Sales',
                            value: PgFormatters.inr(sales.netSales),
                            subtitle:
                                '${sales.billCount} bills · AOV ${PgFormatters.inr(sales.aov)}',
                            icon: LucideIcons.trendingUp,
                            accent: const Color(0xFF007AFF),
                            deltaText: sales.growthPercent != null
                                ? '${sales.growthPercent! >= 0 ? "+" : ""}${sales.growthPercent!.toStringAsFixed(1)}%'
                                : null,
                            deltaPositive: (sales.growthPercent ?? 0) >= 0,
                          ),
                          ReportKpiMetric(
                            label: 'Total Expenses',
                            value: PgFormatters.inr(expenses.totalExpenses),
                            subtitle:
                                '${expenses.expenseToSalesRatio.toStringAsFixed(1)}% of sales · ${expenses.expenseCount} items',
                            icon: LucideIcons.wallet,
                            accent: const Color(0xFFFF3B30),
                          ),
                          ReportKpiMetric(
                            label: 'Net Operating Profit',
                            value: PgFormatters.inr(pnl.netProfit),
                            subtitle:
                                '${pnl.netMarginPercent.toStringAsFixed(1)}% net margin · Gross ${pnl.grossMarginPercent.toStringAsFixed(1)}%',
                            icon: LucideIcons.pieChart,
                            accent: pnl.netProfit >= 0
                                ? const Color(0xFF34C759)
                                : const Color(0xFFFF3B30),
                          ),
                          ReportKpiMetric(
                            label: 'GST Collected',
                            value: PgFormatters.inr(gst.totalGstCollected),
                            subtitle:
                                'CGST ${PgFormatters.inrCompact(gst.cgstTotal)} · SGST ${PgFormatters.inrCompact(gst.sgstTotal)}',
                            icon: LucideIcons.landmark,
                            accent: const Color(0xFF5856D6),
                          ),
                        ],
                      ),
                      const SizedBox(height: 22),

                      // 7 Dedicated Report Pages Grid
                      Padding(
                        padding: const EdgeInsets.only(left: 4, bottom: 10),
                        child: Text(
                          'ALL 7 REPORT SUITES',
                          style: AppTextStyles.label.copyWith(
                            fontSize: 11.5,
                            letterSpacing: 0.7,
                            color: tokens.textMuted,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      LayoutBuilder(
                        builder: (ctx, c) {
                          final cols = c.maxWidth >= 980
                              ? 3
                              : (c.maxWidth >= 600 ? 2 : 1);
                          const gap = 14.0;
                          final w = (c.maxWidth - gap * (cols - 1)) / cols;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: [
                              for (var i = 0; i < kAllReportPages.length; i++)
                                () {
                                  final meta = kAllReportPages[i];
                                  final preview = previewValues[meta.id]!;
                                  return _ReportHubDirectoryCard(
                                    key: Key('reports_hub_card_${meta.id}'),
                                    width: w,
                                    indexNumber: i + 1,
                                    meta: meta,
                                    metricHeadline: preview.$1,
                                    metricCaption: preview.$2,
                                    onTap: () => _openRoute(context, meta.route),
                                  );
                                }(),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 20),

                      // Quick Executive Survey Pulse
                      AppleReportInsightsCard(
                        title: 'Executive Restaurant Health Pulse',
                        insights: [
                          if (pnl.insights.isNotEmpty) pnl.insights.first,
                          if (sales.insights.isNotEmpty) sales.insights.first,
                          if (menu.insights.isNotEmpty) menu.insights.first,
                          if (stock.insights.isNotEmpty) stock.insights.first,
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ReportHubDirectoryCard extends StatefulWidget {
  const _ReportHubDirectoryCard({
    super.key,
    required this.width,
    required this.indexNumber,
    required this.meta,
    required this.metricHeadline,
    required this.metricCaption,
    required this.onTap,
  });

  final double width;
  final int indexNumber;
  final ReportNavMeta meta;
  final String metricHeadline;
  final String metricCaption;
  final VoidCallback onTap;

  @override
  State<_ReportHubDirectoryCard> createState() =>
      _ReportHubDirectoryCardState();
}

class _ReportHubDirectoryCardState extends State<_ReportHubDirectoryCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final m = widget.meta;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: PgMotion.duration(context, const Duration(milliseconds: 160)),
          curve: Curves.easeOutCubic,
          width: widget.width,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: tokens.surfaceCard,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: _hovered
                  ? m.accent.withValues(alpha: 0.48)
                  : tokens.hairlineBorder,
              width: _hovered ? 1.3 : 1.0,
            ),
            boxShadow: _hovered
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: tokens.isDark ? 0.28 : 0.06,
                      ),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : const [],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: m.accent.withValues(
                        alpha: tokens.isDark ? 0.22 : 0.12,
                      ),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    alignment: Alignment.center,
                    child: Icon(m.icon, size: 18, color: m.accent),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${widget.indexNumber}. ${m.title}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: tokens.textPrimary,
                          ),
                        ),
                        Text(
                          widget.metricCaption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 11.5,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 16,
                    color: _hovered ? m.accent : tokens.textMuted,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                widget.metricHeadline,
                style: AppTextStyles.h2.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: tokens.textPrimary,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                m.subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(
                  fontSize: 12,
                  color: tokens.textSecondary,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
