import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import 'apple_report_kit.dart';
import 'report_suite_engine.dart';

/// Page 7: Dedicated Apple-style Profit & Loss Statement (`/reports/pnl`).
class PnlReportScreen extends ConsumerWidget {
  const PnlReportScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final window = ref.watch(activeSuiteDateWindowProvider);
    final data = ReportSuiteEngine.computePnl(state, window);
    final meta = kAllReportPages[6];

    final isProfit = data.netProfit >= 0;

    return AppleReportScaffold(
      reportKey: const Key('pnl_report_screen'),
      meta: meta,
      heroBadge: 'Financial Grade ${data.healthGrade} (${data.healthScore}/100)',
      onExportCsv: () => copyReportCsvToClipboard(
        context,
        reportTitle: 'Profit & Loss Statement',
        csvContent: ReportSuiteEngine.exportPnlCsv(data),
      ),
      bodyChildren: [
        AppleReportKpiGrid(
          metrics: [
            ReportKpiMetric(
              label: 'Net Operating Revenue',
              value: PgFormatters.inr(data.netRevenue),
              subtitle: 'Excl. ${PgFormatters.inr(data.gstCollected)} pass-through GST',
              icon: LucideIcons.banknote,
              accent: const Color(0xFF007AFF),
            ),
            ReportKpiMetric(
              label: 'Gross Profit',
              value: PgFormatters.inr(data.grossProfit),
              subtitle: '${data.grossMarginPercent.toStringAsFixed(1)}% gross margin (COGS ${PgFormatters.inrCompact(data.cogsTotal)})',
              icon: LucideIcons.layers,
              accent: const Color(0xFF5856D6),
            ),
            ReportKpiMetric(
              label: 'Net Profit (EBITDA)',
              value: PgFormatters.inr(data.netProfit),
              subtitle: '${data.netMarginPercent.toStringAsFixed(1)}% net margin · OpEx ${PgFormatters.inrCompact(data.operatingExpenses)}',
              icon: LucideIcons.pieChart,
              accent: isProfit
                  ? const Color(0xFF34C759)
                  : const Color(0xFFFF3B30),
            ),
            ReportKpiMetric(
              label: 'Daily Break-Even',
              value: PgFormatters.inr(data.dailyBreakEven),
              subtitle: 'Avg daily revenue: ${PgFormatters.inr(data.avgDailyRevenue)}',
              icon: LucideIcons.target,
              accent: data.avgDailyRevenue >= data.dailyBreakEven
                  ? const Color(0xFF34C759)
                  : const Color(0xFFFF9500),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Dual Revenue vs Total Expenses Chart
        AppleReportSectionCard(
          title: 'Monthly Revenue vs Total Costs',
          subtitle: 'Compare net operating revenue against combined COGS + OpEx every month',
          child: AppleReportBarChart(
            points: [
              for (final m in data.monthlyRows)
                ReportChartPoint(
                  label: m.label,
                  shortLabel: m.label.split(' ').first,
                  value: m.revenue,
                  secondaryValue: m.cogs + m.opex,
                  count: m.billCount,
                ),
            ],
            primaryColor: const Color(0xFF34C759),
            secondaryColor: const Color(0xFFFF3B30),
            primaryLegend: 'Net Revenue (₹)',
            secondaryLegend: 'Total Costs (₹)',
          ),
        ),
        const SizedBox(height: 16),

        // Formal Income Statement (P&L) + Expense Structure
        AppleReportTwoCol(
          leftFlex: 3,
          rightFlex: 2,
          left: AppleReportSectionCard(
            title: 'Structured Income Statement (P&L)',
            subtitle: 'Standard restaurant accounting waterfall for ${window.label}',
            child: Column(
              children: [
                _PnlStatementRow(
                  label: 'Gross Food & Beverage Sales',
                  amount: data.grossSales,
                  isBold: true,
                ),
                _PnlStatementRow(
                  label: 'Less: Customer Discounts & Comps',
                  amount: -data.discounts,
                  isMuted: true,
                ),
                Divider(height: 18, color: tokens.hairlineBorder),
                _PnlStatementRow(
                  label: 'Net Operating Revenue (Ex-GST)',
                  amount: data.netRevenue,
                  isBold: true,
                  accent: tokens.primary,
                ),
                const SizedBox(height: 6),
                _PnlStatementRow(
                  label: 'Less: Cost of Goods Sold (Ingredients & Packaging)',
                  amount: -data.cogsTotal,
                  isMuted: true,
                ),
                Divider(height: 18, color: tokens.hairlineBorder),
                _PnlStatementRow(
                  label:
                      'Gross Profit (${data.grossMarginPercent.toStringAsFixed(1)}% Margin)',
                  amount: data.grossProfit,
                  isBold: true,
                ),
                const SizedBox(height: 6),
                _PnlStatementRow(
                  label:
                      'Less: Operating Expenses (Rent, Salaries, Utilities, Misc)',
                  amount: -data.operatingExpenses,
                  isMuted: true,
                ),
                Divider(height: 22, thickness: 1.2, color: tokens.borderStrong),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: (isProfit ? tokens.success : tokens.danger)
                        .withValues(alpha: tokens.isDark ? 0.20 : 0.10),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'NET OPERATING PROFIT (${data.netMarginPercent.toStringAsFixed(1)}%)',
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: isProfit ? tokens.success : tokens.danger,
                          ),
                        ),
                      ),
                      Text(
                        PgFormatters.inr(data.netProfit),
                        style: AppTextStyles.monoMedium.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: isProfit ? tokens.success : tokens.danger,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                _PnlStatementRow(
                  label: 'Memo: GST Collected (Tax Pass-Through Liability)',
                  amount: data.gstCollected,
                  isMuted: true,
                ),
                _PnlStatementRow(
                  label: 'Memo: Voided Bills Excluded',
                  amount: data.voidedValue,
                  isMuted: true,
                ),
              ],
            ),
          ),
          right: AppleReportSectionCard(
            title: 'Cost Allocation Breakdown',
            subtitle: 'COGS vs Operating Expense groups',
            child: AppleReportHorizontalBars(
              items: data.expenseGroups.take(8).toList(),
              palette: const [
                Color(0xFFFF9500),
                Color(0xFFFF3B30),
                Color(0xFF5856D6),
                Color(0xFF007AFF),
                Color(0xFF008771),
                Color(0xFFAF52DE),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Monthly P&L Breakdown Table
        AppleReportSectionCard(
          title: 'Month-by-Month Profit Ledger',
          subtitle: 'Net revenue, total costs, net profit, and margin % for each month',
          child: Column(
            children: [
              for (var i = 0; i < data.monthlyRows.length; i++) ...[
                if (i > 0) Divider(height: 14, color: tokens.hairlineBorder),
                () {
                  final m = data.monthlyRows[i];
                  final pos = m.netProfit >= 0;
                  return Row(
                    children: [
                      SizedBox(
                        width: 68,
                        child: Text(
                          m.label,
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: tokens.textPrimary,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          'Rev ${PgFormatters.inrCompact(m.revenue)} · Costs ${PgFormatters.inrCompact(m.cogs + m.opex)} (${m.billCount} bills)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 11.5,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      AppleReportPill(
                        label: '${m.marginPercent.toStringAsFixed(1)}%',
                        color: pos ? tokens.success : tokens.danger,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        PgFormatters.inr(m.netProfit),
                        style: AppTextStyles.monoSmall.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: pos ? tokens.success : tokens.danger,
                        ),
                      ),
                    ],
                  );
                }(),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        AppleReportInsightsCard(
          title: 'Executive Financial Survey & Health Report',
          insights: data.insights,
        ),
      ],
    );
  }
}

class _PnlStatementRow extends StatelessWidget {
  const _PnlStatementRow({
    required this.label,
    required this.amount,
    this.isBold = false,
    this.isMuted = false,
    this.accent,
  });

  final String label;
  final double amount;
  final bool isBold;
  final bool isMuted;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final fg = accent ??
        (isMuted ? tokens.textSecondary : tokens.textPrimary);
    final formatted = amount < 0
        ? '(${PgFormatters.inr(amount.abs())})'
        : PgFormatters.inr(amount);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: AppTextStyles.body.copyWith(
                fontSize: isBold ? 13.5 : 12.5,
                fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
                color: fg,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            formatted,
            style: AppTextStyles.monoSmall.copyWith(
              fontSize: isBold ? 13.5 : 12.5,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w600,
              color: amount < 0 ? tokens.danger : fg,
            ),
          ),
        ],
      ),
    );
  }
}
