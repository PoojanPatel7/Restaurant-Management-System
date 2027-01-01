import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import 'apple_report_kit.dart';
import 'report_suite_engine.dart';

/// Page 1: Dedicated Apple-style Sales Report (`/reports/sales`).
class SalesReportScreen extends ConsumerWidget {
  const SalesReportScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final window = ref.watch(activeSuiteDateWindowProvider);
    final data = ReportSuiteEngine.computeSales(state, window);
    final meta = kAllReportPages[0];

    return AppleReportScaffold(
      reportKey: const Key('sales_report_screen'),
      meta: meta,
      heroBadge: '${data.billCount} Settled Bills',
      onExportCsv: () => copyReportCsvToClipboard(
        context,
        reportTitle: 'Sales Report',
        csvContent: ReportSuiteEngine.exportSalesCsv(data),
      ),
      bodyChildren: [
        AppleReportKpiGrid(
          metrics: [
            ReportKpiMetric(
              label: 'Net Sales Revenue',
              value: PgFormatters.inr(data.netSales),
              subtitle: 'Gross ${PgFormatters.inr(data.grossSales)} · Tax ${PgFormatters.inr(data.totalTax)}',
              icon: LucideIcons.trendingUp,
              accent: const Color(0xFF007AFF),
              deltaText: data.growthPercent != null
                  ? '${data.growthPercent! >= 0 ? "+" : ""}${data.growthPercent!.toStringAsFixed(1)}%'
                  : null,
              deltaPositive: (data.growthPercent ?? 0) >= 0,
            ),
            ReportKpiMetric(
              label: 'Average Order Value',
              value: PgFormatters.inr(data.aov),
              subtitle: '${data.avgItemsPerBill} items/bill · ${data.totalUnitsSold} total items',
              icon: LucideIcons.receipt,
              accent: const Color(0xFF34C759),
            ),
            ReportKpiMetric(
              label: 'Peak Window',
              value: '${data.peakDayLabel} · ${data.peakHourLabel}',
              subtitle: 'Highest revenue day & billing hour',
              icon: LucideIcons.clock,
              accent: const Color(0xFFFF9500),
            ),
            ReportKpiMetric(
              label: 'Discounts & Voids',
              value: PgFormatters.inr(data.totalDiscounts),
              subtitle: '${data.voidedCount} voided (${PgFormatters.inr(data.voidedValue)})',
              icon: LucideIcons.percent,
              accent: const Color(0xFFFF3B30),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Revenue Trend Chart
        AppleReportSectionCard(
          title: 'Revenue Trend',
          subtitle: window.spanDays > 45
              ? 'Month-by-month net collections across selected period'
              : (window.spanDays == 1
                    ? 'Hour-by-hour billing trajectory today'
                    : 'Day-by-day net sales performance'),
          trailing: AppleReportPill(
            label: PgFormatters.inrCompact(data.netSales),
            color: tokens.primary,
          ),
          child: AppleReportBarChart(
            points: data.trendSeries,
            primaryColor: const Color(0xFF007AFF),
            primaryLegend: 'Net Sales (₹)',
          ),
        ),
        const SizedBox(height: 16),

        // Payment Mix + Order Channel Split
        AppleReportTwoCol(
          left: AppleReportSectionCard(
            title: 'Payment Mode Breakdown',
            subtitle: 'Digital UPI, Cash & Card collection mix',
            child: AppleReportHorizontalBars(
              items: data.paymentMix,
              palette: const [
                Color(0xFF007AFF),
                Color(0xFF34C759),
                Color(0xFF5856D6),
              ],
            ),
          ),
          right: AppleReportSectionCard(
            title: 'Order Channel Split',
            subtitle: 'Dine-In Tables vs Takeaway vs Direct Counter',
            child: AppleReportHorizontalBars(
              items: data.channelMix,
              palette: const [
                Color(0xFF008771),
                Color(0xFFFF9500),
                Color(0xFFAF52DE),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Day-of-Week & Rush-Hour Charts
        AppleReportTwoCol(
          left: AppleReportSectionCard(
            title: 'Day-of-Week Performance',
            subtitle: 'Weekday vs Weekend sales curve',
            child: AppleReportBarChart(
              points: data.weekdaySeries,
              primaryColor: const Color(0xFF5856D6),
              height: 168,
            ),
          ),
          right: AppleReportSectionCard(
            title: 'Hourly Billing Rush (8 AM – 11 PM)',
            subtitle: 'Service peaks for smart shift scheduling',
            child: AppleReportBarChart(
              points: data.hourlySeries,
              primaryColor: const Color(0xFFFF9500),
              height: 168,
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Shift Mix & Cashier/Staff Leaderboard
        AppleReportTwoCol(
          left: AppleReportSectionCard(
            title: 'Service Shift Breakdown',
            subtitle: 'Breakfast · Lunch · Evening · Dinner contribution',
            child: AppleReportHorizontalBars(
              items: data.shiftMix,
              palette: const [
                Color(0xFFFF9500),
                Color(0xFF007AFF),
                Color(0xFFAF52DE),
                Color(0xFF34C759),
              ],
            ),
          ),
          right: AppleReportSectionCard(
            title: 'Staff Billing Leaderboard',
            subtitle: 'Top cashiers & waiters by settled bill revenue',
            child: data.staffLeaderboard.isEmpty
                ? Text(
                    'No settled staff bills in this timeframe.',
                    style: AppTextStyles.caption.copyWith(color: tokens.textMuted),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < data.staffLeaderboard.length && i < 8; i++) ...[
                        if (i > 0)
                          Divider(height: 16, color: tokens.hairlineBorder),
                        () {
                          final s = data.staffLeaderboard[i];
                          return Row(
                            children: [
                              Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  color: tokens.surfaceLowest,
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  '${i + 1}',
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      s.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.bodyMedium.copyWith(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      '${s.billCount} bills · Avg ${PgFormatters.inr(s.avgBill)}',
                                      style: AppTextStyles.caption.copyWith(
                                        fontSize: 11,
                                        color: tokens.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                PgFormatters.inr(s.revenue),
                                style: AppTextStyles.monoSmall.copyWith(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.textPrimary,
                                ),
                              ),
                            ],
                          );
                        }(),
                      ],
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 16),

        AppleReportInsightsCard(insights: data.insights),
      ],
    );
  }
}
