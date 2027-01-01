import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import 'apple_report_kit.dart';
import 'report_suite_engine.dart';

/// Page 3: Dedicated Apple-style GST & Tax Filing Report (`/reports/gst`).
class GstReportScreen extends ConsumerStatefulWidget {
  const GstReportScreen({super.key});

  @override
  ConsumerState<GstReportScreen> createState() => _GstReportScreenState();
}

class _GstReportScreenState extends ConsumerState<GstReportScreen> {
  String _filterMode = 'all'; // all | gst | exempt

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final window = ref.watch(activeSuiteDateWindowProvider);
    final data = ReportSuiteEngine.computeGst(state, window);
    final meta = kAllReportPages[2];

    final filteredRegister = data.registerBills.where((b) {
      if (_filterMode == 'gst') return b.gstEnabled;
      if (_filterMode == 'exempt') return !b.gstEnabled;
      return true;
    }).toList();

    return AppleReportScaffold(
      reportKey: const Key('gst_report_screen'),
      meta: meta,
      heroBadge: '${data.gstInvoicesCount} GST Invoices',
      onExportCsv: () => copyReportCsvToClipboard(
        context,
        reportTitle: 'GSTR-1 Tax Register',
        csvContent: ReportSuiteEngine.exportGstCsv(data),
      ),
      bodyChildren: [
        AppleReportKpiGrid(
          metrics: [
            ReportKpiMetric(
              label: 'Taxable Turnover',
              value: PgFormatters.inr(data.taxableTurnover),
              subtitle: '${data.gstInvoicesCount} taxable bills · ${data.nonGstInvoicesCount} exempt',
              icon: LucideIcons.fileSpreadsheet,
              accent: const Color(0xFF007AFF),
            ),
            ReportKpiMetric(
              label: 'Total GST Collected',
              value: PgFormatters.inr(data.totalGstCollected),
              subtitle: 'Output liability across all slabs',
              icon: LucideIcons.landmark,
              accent: const Color(0xFF5856D6),
            ),
            ReportKpiMetric(
              label: 'CGST (Central)',
              value: PgFormatters.inr(data.cgstTotal),
              subtitle: '50% Central GST share',
              icon: LucideIcons.building2,
              accent: const Color(0xFF008771),
            ),
            ReportKpiMetric(
              label: 'SGST (State)',
              value: PgFormatters.inr(data.sgstTotal),
              subtitle: '50% State GST share',
              icon: LucideIcons.mapPin,
              accent: const Color(0xFF34C759),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Tax Slab Breakdown Table + Filing Readiness Checklist
        AppleReportTwoCol(
          leftFlex: 3,
          rightFlex: 2,
          left: AppleReportSectionCard(
            title: 'GST Rate Slab Breakdown (GSTR-1 Ready)',
            subtitle: 'Taxable base, CGST & SGST split per GST percentage slab',
            child: data.slabs.isEmpty
                ? Text(
                    'No invoices found in this timeframe.',
                    style: AppTextStyles.caption.copyWith(color: tokens.textMuted),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < data.slabs.length; i++) ...[
                        if (i > 0)
                          Divider(height: 16, color: tokens.hairlineBorder),
                        () {
                          final s = data.slabs[i];
                          return Row(
                            children: [
                              AppleReportPill(
                                label: s.ratePercent == 0
                                    ? '0% Exempt'
                                    : '${s.ratePercent.toStringAsFixed(s.ratePercent % 1 == 0 ? 0 : 1)}% GST',
                                color: s.ratePercent == 0
                                    ? tokens.textSecondary
                                    : const Color(0xFF5856D6),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Taxable: ${PgFormatters.inr(s.taxableAmount)}',
                                      style: AppTextStyles.bodyMedium.copyWith(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      'CGST ${PgFormatters.inr(s.cgst)} · SGST ${PgFormatters.inr(s.sgst)} · ${s.itemUnits} items',
                                      style: AppTextStyles.caption.copyWith(
                                        fontSize: 11.5,
                                        color: tokens.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                PgFormatters.inr(s.totalTax),
                                style: AppTextStyles.monoSmall.copyWith(
                                  fontSize: 13,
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
          right: AppleReportSectionCard(
            title: 'CA Filing Compliance Checklist',
            subtitle: 'Pre-flight audit for GST return export',
            child: Column(
              children: [
                for (var i = 0; i < data.checklist.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  () {
                    final item = data.checklist[i];
                    final col =
                        item.passed ? tokens.success : const Color(0xFFFF9500);
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          item.passed
                              ? LucideIcons.checkCircle2
                              : LucideIcons.alertCircle,
                          size: 16,
                          color: col,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.label,
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.textPrimary,
                                ),
                              ),
                              Text(
                                item.detail,
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 11.5,
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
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

        // Monthly GST Collection Trend
        AppleReportSectionCard(
          title: 'Monthly GST Liability Trend',
          subtitle: 'Month-wise total tax collected for monthly/quarterly filing',
          child: AppleReportBarChart(
            points: data.monthlySeries,
            primaryColor: const Color(0xFF5856D6),
            primaryLegend: 'GST Collected (₹)',
          ),
        ),
        const SizedBox(height: 16),

        // Bill-Wise GST Invoice Register
        AppleReportSectionCard(
          title: 'GST Invoice Register (${filteredRegister.length})',
          subtitle: 'Latest 50 settled invoices (Export CSV includes full register)',
          trailing: Wrap(
            spacing: 6,
            children: [
              for (final opt in const [
                ('all', 'All'),
                ('gst', 'Taxable'),
                ('exempt', 'Non-GST'),
              ])
                GestureDetector(
                  onTap: () => setState(() => _filterMode = opt.$1),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: _filterMode == opt.$1
                          ? tokens.primary
                          : tokens.surfaceLowest,
                      borderRadius: AppRadius.pillBorder,
                    ),
                    child: Text(
                      opt.$2,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: _filterMode == opt.$1
                            ? Colors.white
                            : tokens.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          child: filteredRegister.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      'No matching invoices.',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textMuted,
                      ),
                    ),
                  ),
                )
              : Column(
                  children: [
                    for (var i = 0; i < filteredRegister.length && i < 50; i++) ...[
                      if (i > 0) Divider(height: 14, color: tokens.hairlineBorder),
                      () {
                        final b = filteredRegister[i];
                        final taxable = (b.subtotal - b.discountAmount)
                            .clamp(0.0, double.infinity);
                        return Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    b.billNumber,
                                    style: AppTextStyles.monoSmall.copyWith(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    '${PgFormatters.dateTime(b.createdAt)} · ${b.orderType.label}',
                                    style: AppTextStyles.caption.copyWith(
                                      fontSize: 11,
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Text(
                                b.gstEnabled
                                    ? 'Tax ${PgFormatters.inr(b.totalTax)}'
                                    : 'Exempt',
                                textAlign: TextAlign.right,
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 11.5,
                                  color: b.gstEnabled
                                      ? const Color(0xFF5856D6)
                                      : tokens.textMuted,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  PgFormatters.inr(b.grandTotal),
                                  style: AppTextStyles.monoSmall.copyWith(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                                Text(
                                  'Base ${PgFormatters.inr(taxable)}',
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
