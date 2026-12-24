import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../reports_calculator.dart';
import 'reports_command_bar.dart';

/// Preserved GST vs Non-GST CA Export breakdown card styled in Carbon Ink.
class ReportsCaExportCard extends StatelessWidget {
  const ReportsCaExportCard({
    super.key,
    required this.summary,
    required this.config,
    required this.isExporting,
    required this.onExportAction,
  });

  final ReportSummary summary;
  final RestaurantConfig config;
  final bool isExporting;
  final ValueChanged<ReportExportAction> onExportAction;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final g = summary.gstSplit;
    final currency = config.currencySymbol;

    return Container(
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
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            runSpacing: AppSpacing.sm,
            spacing: AppSpacing.md,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.fileSpreadsheet,
                    size: 18,
                    color: tokens.primary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      'GST vs Non-GST CA Export',
                      style: AppTextStyles.h3.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              if (config.gstin.isNotEmpty)
                PgBadge(
                  label: 'GSTIN: ${config.gstin}',
                  tone: PgBadgeTone.success,
                  monospace: true,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCol = constraints.maxWidth >= PgBreakpoints.tabletMin;
              final gstBox = _TaxSplitBox(
                title: 'GST Bills',
                billCount: g.gstBillCount,
                subtotal: PgFormatters.inr(g.gstSubtotal, symbol: currency),
                discount: PgFormatters.inr(g.gstDiscount, symbol: currency),
                taxLine:
                    'CGST ${PgFormatters.inr(g.gstCgst, symbol: currency)} · SGST ${PgFormatters.inr(g.gstSgst, symbol: currency)}',
                total: PgFormatters.inr(g.gstGrandTotal, symbol: currency),
                accent: tokens.success,
                isGst: true,
              );
              final nonGstBox = _TaxSplitBox(
                title: 'Non-GST Bills',
                billCount: g.nonGstBillCount,
                subtotal: PgFormatters.inr(g.nonGstSubtotal, symbol: currency),
                discount: PgFormatters.inr(g.nonGstDiscount, symbol: currency),
                taxLine: 'GST Exempt / Not Charged',
                total: PgFormatters.inr(g.nonGstGrandTotal, symbol: currency),
                accent: tokens.textPrimary,
                isGst: false,
              );
              if (!twoCol) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    gstBox,
                    const SizedBox(height: AppSpacing.md),
                    nonGstBox,
                  ],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: gstBox),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(child: nonGstBox),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              PgButton(
                label: 'CA GST CSV',
                icon: LucideIcons.download,
                isLoading: isExporting,
                onPressed: () => onExportAction(ReportExportAction.billsCsv),
              ),
              PgButton(
                label: 'CA GST JSON',
                variant: PgButtonVariant.secondary,
                icon: LucideIcons.fileJson,
                isLoading: isExporting,
                onPressed: () => onExportAction(ReportExportAction.caJson),
              ),
              PgButton(
                label: 'P&L Summary CSV',
                variant: PgButtonVariant.outline,
                icon: LucideIcons.table,
                isLoading: isExporting,
                onPressed: () => onExportAction(ReportExportAction.summaryCsv),
              ),
              PgButton(
                label: 'P&L PDF Report',
                variant: PgButtonVariant.outline,
                icon: LucideIcons.fileText,
                isLoading: isExporting,
                onPressed: () => onExportAction(ReportExportAction.pnlPdf),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TaxSplitBox extends StatelessWidget {
  const _TaxSplitBox({
    required this.title,
    required this.billCount,
    required this.subtotal,
    required this.discount,
    required this.taxLine,
    required this.total,
    required this.accent,
    required this.isGst,
  });

  final String title;
  final int billCount;
  final String subtotal;
  final String discount;
  final String taxLine;
  final String total;
  final Color accent;
  final bool isGst;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tokens.isDark
            ? tokens.surfaceElevated.withValues(alpha: 0.45)
            : tokens.canvas,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              PgBadge(
                label: '$billCount bills',
                tone: isGst ? PgBadgeTone.success : PgBadgeTone.neutral,
                monospace: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            total,
            style: AppTextStyles.monoLarge.copyWith(
              color: accent,
              fontFeatures: AppTextStyles.tabular,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Subtotal $subtotal · Discount $discount',
            style: AppTextStyles.caption.copyWith(
              color: tokens.textSecondary,
              fontFeatures: AppTextStyles.tabular,
            ),
          ),
          Text(
            taxLine,
            style: AppTextStyles.monoSmall.copyWith(
              color: tokens.textMuted,
              fontFeatures: AppTextStyles.tabular,
            ),
          ),
        ],
      ),
    );
  }
}
