import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../reports_calculator.dart';

/// Export actions exposed by the Reports Command Bar popover menu.
enum ReportExportAction {
  pnlPdf('Export P&L PDF Report', LucideIcons.fileText),
  billsCsv('Export Bills CSV', LucideIcons.fileSpreadsheet),
  expensesCsv('Export Expenses CSV', LucideIcons.receipt),
  summaryCsv('Export P&L Summary CSV', LucideIcons.table),
  caJson('Export CA GST JSON', LucideIcons.fileJson);

  const ReportExportAction(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Crisp, single-band executive command toolbar for Reports & P&L.
class ReportsCommandBar extends StatelessWidget {
  const ReportsCommandBar({
    super.key,
    required this.summary,
    required this.config,
    required this.selectedPreset,
    required this.customRange,
    required this.isExporting,
    required this.onSelectPreset,
    required this.onSelectCustomRange,
    required this.onAddExpense,
    required this.onExportAction,
  });

  final ReportSummary summary;
  final RestaurantConfig config;
  final ReportDatePreset selectedPreset;
  final DateTimeRange? customRange;
  final bool isExporting;
  final ValueChanged<ReportDatePreset> onSelectPreset;
  final VoidCallback onSelectCustomRange;
  final VoidCallback onAddExpense;
  final ValueChanged<ReportExportAction> onExportAction;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    final titleSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Local Analytics & P&L',
          style: AppTextStyles.display.copyWith(
            fontSize: 24,
            color: tokens.textPrimary,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          '${config.name} · ${summary.range.displayLabel} · ${summary.totalBillCount} Bills · ${summary.kotCount} KOTs',
          style: AppTextStyles.caption.copyWith(
            color: tokens.textSecondary,
            fontSize: 13,
            fontFeatures: AppTextStyles.tabular,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );

    final filterPills = _SegmentedDatePills(
      selectedPreset: selectedPreset,
      customRange: customRange,
      onSelectPreset: onSelectPreset,
      onSelectCustomRange: onSelectCustomRange,
    );

    final actionsGroup = Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        PgButton(
          label: 'Add Expense',
          icon: LucideIcons.plus,
          compact: true,
          antiDoubleClick: false,
          showSuccessFeedback: false,
          onPressed: () {
            onAddExpense();
          },
        ),
        _ExportMenuButton(
          isExporting: isExporting,
          onSelected: onExportAction,
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktopSingleRow = constraints.maxWidth >= 1160;
          if (isDesktopSingleRow) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: titleSection),
                const SizedBox(width: AppSpacing.md),
                filterPills,
                const SizedBox(width: AppSpacing.md),
                actionsGroup,
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.sm,
                children: [
                  titleSection,
                  actionsGroup,
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Align(
                alignment: Alignment.centerLeft,
                child: filterPills,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SegmentedDatePills extends StatelessWidget {
  const _SegmentedDatePills({
    required this.selectedPreset,
    required this.customRange,
    required this.onSelectPreset,
    required this.onSelectCustomRange,
  });

  final ReportDatePreset selectedPreset;
  final DateTimeRange? customRange;
  final ValueChanged<ReportDatePreset> onSelectPreset;
  final VoidCallback onSelectCustomRange;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final animDuration = PgMotion.duration(context, PgMotion.fast);

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.surfaceLowest,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Wrap(
        spacing: 2,
        runSpacing: 2,
        children: [
          for (final preset in ReportDatePreset.values)
            () {
              final selected = selectedPreset == preset;
              final label =
                  preset == ReportDatePreset.custom && customRange != null
                      ? '${PgFormatters.dateShort(customRange!.start)} – ${PgFormatters.dateShort(customRange!.end)}'
                      : preset.label;
              return PgAsyncInkWell(
                onTap: () {
                  if (preset == ReportDatePreset.custom) {
                    onSelectCustomRange();
                  } else {
                    onSelectPreset(preset);
                  }
                },
                borderRadius: BorderRadius.circular(9),
                showProgressBar: false,
                child: AnimatedContainer(
                  duration: animDuration,
                  curve: PgMotion.standardEasing,
                  constraints: const BoxConstraints(minHeight: 34),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? (tokens.isDark
                              ? tokens.surfaceElevated
                              : tokens.surfaceCard)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: selected
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: tokens.isDark ? 0.32 : 0.08,
                              ),
                              blurRadius: 5,
                              offset: const Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (preset == ReportDatePreset.custom) ...[
                        Icon(
                          LucideIcons.calendar,
                          size: 13,
                          color: selected
                              ? tokens.primary
                              : tokens.textSecondary,
                        ),
                        const SizedBox(width: 5),
                      ],
                      Text(
                        label,
                        style: AppTextStyles.caption.copyWith(
                          color: selected
                              ? tokens.textPrimary
                              : tokens.textSecondary,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }(),
        ],
      ),
    );
  }
}

class _ExportMenuButton extends StatelessWidget {
  const _ExportMenuButton({
    required this.isExporting,
    required this.onSelected,
  });

  final bool isExporting;
  final ValueChanged<ReportExportAction> onSelected;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PopupMenuButton<ReportExportAction>(
      enabled: !isExporting,
      color: tokens.surfaceCard,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: tokens.border),
      ),
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final action in ReportExportAction.values)
          PopupMenuItem<ReportExportAction>(
            value: action,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(action.icon, size: 15, color: tokens.primary),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  action.label,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: tokens.textPrimary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        constraints: const BoxConstraints(minHeight: 38),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: tokens.surfaceCard,
          borderRadius: AppRadius.controlBorder,
          border: Border.all(color: tokens.border),
          boxShadow: tokens.cardShadow(reducedMotion: PgMotion.reduced(context)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isExporting)
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    tokens.textPrimary,
                  ),
                ),
              )
            else
              Icon(
                LucideIcons.download,
                size: 14.5,
                color: tokens.textPrimary,
              ),
            const SizedBox(width: 6),
            Text(
              'Export',
              style: AppTextStyles.caption.copyWith(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              LucideIcons.chevronDown,
              size: 14,
              color: tokens.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
