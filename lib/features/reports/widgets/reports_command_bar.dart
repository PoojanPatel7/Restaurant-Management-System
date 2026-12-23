import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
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
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Local Analytics & P&L',
              style: AppTextStyles.h1.copyWith(
                fontSize: 20,
                color: tokens.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 4,
              ),
              decoration: BoxDecoration(
                color: tokens.surfaceDefault,
                borderRadius: AppRadius.pillBorder,
                border: Border.all(color: tokens.hairlineBorder),
              ),
              child: Text(
                '${summary.totalBillCount} Bills • ${summary.kotCount} KOTs',
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          '${config.name} • ${summary.range.displayLabel} • 100% Offline Analytics',
          style: AppTextStyles.caption.copyWith(
            color: tokens.textSecondary,
            fontSize: 12,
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
        _AddExpenseActionButton(onPressed: onAddExpense),
        _ExportMenuButton(
          isExporting: isExporting,
          onSelected: onExportAction,
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: tokens.surfaceLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktopSingleRow = constraints.maxWidth >= 1120;
          if (isDesktopSingleRow) {
            return Row(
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
              filterPills,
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

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final preset in ReportDatePreset.values)
          () {
            final selected = selectedPreset == preset;
            final label =
                preset == ReportDatePreset.custom && customRange != null
                    ? '${PgFormatters.dateShort(customRange!.start)} – ${PgFormatters.dateShort(customRange!.end)}'
                    : preset.label;
            return Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () {
                  if (preset == ReportDatePreset.custom) {
                    onSelectCustomRange();
                  } else {
                    onSelectPreset(preset);
                  }
                },
                borderRadius: AppRadius.pillBorder,
                child: AnimatedContainer(
                  duration: animDuration,
                  curve: PgMotion.standardEasing,
                  constraints: const BoxConstraints(minHeight: 38),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? tokens.electricApricot
                        : tokens.surfaceDefault,
                    borderRadius: AppRadius.pillBorder,
                    border: Border.all(
                      color: selected
                          ? tokens.electricApricot
                          : tokens.hairlineBorder,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (preset == ReportDatePreset.custom) ...[
                        Icon(
                          LucideIcons.calendar,
                          size: 13,
                          color: selected ? Colors.white : tokens.textSecondary,
                        ),
                        const SizedBox(width: 5),
                      ],
                      Text(
                        label,
                        style: AppTextStyles.caption.copyWith(
                          color: selected ? Colors.white : tokens.textSecondary,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }(),
      ],
    );
  }
}

class _AddExpenseActionButton extends StatelessWidget {
  const _AddExpenseActionButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Material(
      color: tokens.electricApricot.withValues(alpha: 0.12),
      borderRadius: AppRadius.controlBorder,
      child: InkWell(
        onTap: onPressed,
        borderRadius: AppRadius.controlBorder,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: AppRadius.controlBorder,
            border: Border.all(color: tokens.electricApricot),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.plus,
                size: 15,
                color: tokens.electricApricot,
              ),
              const SizedBox(width: 6),
              Text(
                'Add Expense',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.electricApricot,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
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
      color: tokens.surfaceHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.controlBorder,
        side: BorderSide(color: tokens.hairlineBorder),
      ),
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final action in ReportExportAction.values)
          PopupMenuItem<ReportExportAction>(
            value: action,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(action.icon, size: 15, color: tokens.electricApricot),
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
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        decoration: BoxDecoration(
          color: tokens.surfaceHigh,
          borderRadius: AppRadius.controlBorder,
          border: Border.all(color: tokens.hairlineBorder),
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
                size: 15,
                color: tokens.textPrimary,
              ),
            const SizedBox(width: 6),
            Text(
              'Export PDF / CSV',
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
