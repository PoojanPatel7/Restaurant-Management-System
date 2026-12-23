import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../reports_calculator.dart';

/// 45%-width Daily Expenses Ledger card with color-coded category badges,
/// edit/delete CRUD actions, and a sticky summary footer.
class ReportsExpensesLedgerCard extends StatefulWidget {
  const ReportsExpensesLedgerCard({
    super.key,
    required this.summary,
    required this.currencySymbol,
    required this.onAddExpense,
    required this.onEditExpense,
    required this.onDeleteExpense,
  });

  final ReportSummary summary;
  final String currencySymbol;
  final VoidCallback onAddExpense;
  final ValueChanged<ExpenseItem> onEditExpense;
  final ValueChanged<ExpenseItem> onDeleteExpense;

  @override
  State<ReportsExpensesLedgerCard> createState() =>
      _ReportsExpensesLedgerCardState();
}

class _ReportsExpensesLedgerCardState extends State<ReportsExpensesLedgerCard> {
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final expenses = widget.summary.expensesInRange;
    final visibleCount = _showAll ? expenses.length : expenses.take(5).length;
    final visibleExpenses = expenses
        .take(visibleCount)
        .toList(growable: false);

    return PgFadeSlideIn(
      beginOffset: const Offset(0, 10),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.lg),
        decoration: BoxDecoration(
          color: tokens.surfaceDefault,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tokens.hairlineBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  LucideIcons.wallet,
                  size: 17,
                  color: tokens.cyberViolet,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Daily Expenses Ledger',
                    style: AppTextStyles.h3.copyWith(
                      color: tokens.textPrimary,
                    ),
                  ),
                ),
                if (expenses.length > 5) ...[
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                    ),
                    onPressed: () => setState(() => _showAll = !_showAll),
                    child: Text(
                      _showAll ? 'Show Latest' : 'View All (${expenses.length})',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                        fontWeight: FontWeight.w600,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                Material(
                  color: tokens.electricApricot.withValues(alpha: 0.12),
                  borderRadius: AppRadius.controlBorder,
                  child: InkWell(
                    onTap: widget.onAddExpense,
                    borderRadius: AppRadius.controlBorder,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: AppRadius.controlBorder,
                        border: Border.all(
                          color: tokens.electricApricot.withValues(alpha: 0.65),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.plus,
                            size: 13,
                            color: tokens.electricApricot,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Log Expense',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.electricApricot,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Divider(color: tokens.hairlineBorder, height: 1),
            const SizedBox(height: AppSpacing.md),
            if (expenses.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
                child: Column(
                  children: [
                    const PgEmptyState(
                      icon: LucideIcons.wallet,
                      title: 'No expenses logged in this range',
                      message:
                          'Record daily supplies, packaging, utilities, or wages to track true Net Profit.',
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    PgButton(
                      label: '+ Log First Expense',
                      variant: PgButtonVariant.outline,
                      onPressed: widget.onAddExpense,
                    ),
                  ],
                ),
              )
            else ...[
              for (var i = 0; i < visibleExpenses.length; i++) ...[
                _LedgerExpenseRow(
                  item: visibleExpenses[i],
                  currencySymbol: widget.currencySymbol,
                  isSingleDay: _isSingleDay(widget.summary.range),
                  onEdit: () => widget.onEditExpense(visibleExpenses[i]),
                  onDelete: () => widget.onDeleteExpense(visibleExpenses[i]),
                ),
                if (i < visibleExpenses.length - 1)
                  Divider(color: tokens.hairlineBorder, height: 1),
              ],
            ],
            const SizedBox(height: AppSpacing.md),
            Container(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: tokens.hairlineBorder)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Total Expenses (${widget.summary.preset.label})',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    '${PgFormatters.inr(widget.summary.totalExpenses, symbol: widget.currencySymbol, trimZeroDecimals: true)} • ${widget.summary.expenseCount} ${widget.summary.expenseCount == 1 ? 'Entry' : 'Entries'}',
                    style: AppTextStyles.monoSmall.copyWith(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static bool _isSingleDay(ReportDateRange range) {
    final s = range.start;
    final e = range.end;
    return s.year == e.year && s.month == e.month && s.day == e.day;
  }
}

class _LedgerExpenseRow extends StatelessWidget {
  const _LedgerExpenseRow({
    required this.item,
    required this.currencySymbol,
    required this.isSingleDay,
    required this.onEdit,
    required this.onDelete,
  });

  final ExpenseItem item;
  final String currencySymbol;
  final bool isSingleDay;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  Color _categoryColor(PgDesignTokens tokens, String category) {
    final c = category.trim().toLowerCase();
    if (c.contains('ingredient') || c.contains('dairy') || c.contains('produce')) {
      return tokens.electricApricot;
    }
    if (c.contains('packag')) {
      return tokens.neonCyan;
    }
    if (c.contains('utilit') || c.contains('maint')) {
      return tokens.cyberViolet;
    }
    return tokens.amberWarn;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final catColor = _categoryColor(tokens, item.category);
    final timestampLabel = isSingleDay
        ? PgFormatters.time(item.date)
        : '${PgFormatters.dateShort(item.date)} • ${PgFormatters.time(item.date)}';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: catColor.withValues(alpha: 0.14),
              borderRadius: AppRadius.pillBorder,
              border: Border.all(color: catColor.withValues(alpha: 0.38)),
            ),
            child: Text(
              item.category,
              style: AppTextStyles.label.copyWith(
                color: catColor,
                fontSize: 10.5,
                letterSpacing: 0.3,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (item.notes.isNotEmpty)
                  Text(
                    item.notes,
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textSecondary,
                      fontSize: 11,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '-${PgFormatters.inr(item.amount, symbol: currencySymbol, trimZeroDecimals: true)}',
                style: AppTextStyles.mono.copyWith(
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
              Text(
                timestampLabel,
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.textMuted,
                  fontSize: 10.5,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
            ],
          ),
          const SizedBox(width: 2),
          IconButton(
            tooltip: 'Edit expense',
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
            onPressed: onEdit,
            icon: Icon(
              LucideIcons.pencil,
              size: 16,
              color: tokens.textSecondary,
            ),
          ),
          IconButton(
            tooltip: 'Delete expense',
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
            onPressed: onDelete,
            icon: Icon(
              LucideIcons.trash2,
              size: 16,
              color: tokens.dangerRed,
            ),
          ),
        ],
      ),
    );
  }
}
