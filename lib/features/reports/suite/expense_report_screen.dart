import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../expense_form_dialog.dart';
import 'apple_report_kit.dart';
import 'report_suite_engine.dart';

/// Page 2: Dedicated Apple-style Expense Report (`/reports/expenses`).
class ExpenseReportScreen extends ConsumerStatefulWidget {
  const ExpenseReportScreen({super.key});

  @override
  ConsumerState<ExpenseReportScreen> createState() =>
      _ExpenseReportScreenState();
}

class _ExpenseReportScreenState extends ConsumerState<ExpenseReportScreen> {
  String _selectedCategory = 'All';
  String _searchQuery = '';

  Future<void> _openAddExpense() async {
    final user = ref.read(currentUserProvider);
    final config = ref.read(restaurantConfigProvider);
    final result = await showExpenseFormDialog(
      context,
      actor: user,
      currencySymbol: config.currencySymbol,
    );
    if (result == null || !mounted) return;
    try {
      await ref.read(appDataProvider.notifier).upsertExpense(result);
      if (mounted) {
        PgToast.success(context, 'Expense logged: ${result.title}');
      }
    } catch (e) {
      if (mounted) PgToast.error(context, 'Failed to add expense: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final window = ref.watch(activeSuiteDateWindowProvider);
    final data = ReportSuiteEngine.computeExpenses(state, window);
    final meta = kAllReportPages[1];

    final categoryOptions = [
      'All',
      ...data.categories.map((c) => c.category),
    ];
    final q = _searchQuery.trim().toLowerCase();
    final filteredLedger = data.allExpenses.where((e) {
      if (_selectedCategory != 'All' &&
          e.category.trim() != _selectedCategory) {
        return false;
      }
      if (q.isNotEmpty &&
          !e.title.toLowerCase().contains(q) &&
          !e.category.toLowerCase().contains(q) &&
          !e.notes.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();

    return AppleReportScaffold(
      reportKey: const Key('expense_report_screen'),
      meta: meta,
      heroBadge: '${data.expenseCount} Entries',
      extraActions: [
        PgButton(
          key: const Key('expense_report_add_btn'),
          label: 'Add Expense',
          icon: LucideIcons.plus,
          compact: true,
          onPressed: _openAddExpense,
        ),
      ],
      onExportCsv: () => copyReportCsvToClipboard(
        context,
        reportTitle: 'Expense Report',
        csvContent: ReportSuiteEngine.exportExpensesCsv(data),
      ),
      bodyChildren: [
        AppleReportKpiGrid(
          metrics: [
            ReportKpiMetric(
              label: 'Total Operating Spend',
              value: PgFormatters.inr(data.totalExpenses),
              subtitle: '${data.expenseCount} logged vouchers',
              icon: LucideIcons.wallet,
              accent: const Color(0xFFFF3B30),
              deltaText: data.growthPercent != null
                  ? '${data.growthPercent! >= 0 ? "+" : ""}${data.growthPercent!.toStringAsFixed(1)}%'
                  : null,
              deltaPositive: (data.growthPercent ?? 0) <= 0,
            ),
            ReportKpiMetric(
              label: 'Expense-to-Sales Ratio',
              value: '${data.expenseToSalesRatio.toStringAsFixed(1)}%',
              subtitle: 'Target benchmark: 60% – 72%',
              icon: LucideIcons.gauge,
              accent: data.expenseToSalesRatio <= 72
                  ? const Color(0xFF34C759)
                  : const Color(0xFFFF9500),
            ),
            ReportKpiMetric(
              label: 'Daily Burn Rate',
              value: PgFormatters.inr(data.dailyBurnRate),
              subtitle: 'Average cost per operating day',
              icon: LucideIcons.flame,
              accent: const Color(0xFFFF9500),
            ),
            ReportKpiMetric(
              label: 'Top Spend Category',
              value: data.categories.isNotEmpty
                  ? data.categories.first.category
                  : '—',
              subtitle: data.categories.isNotEmpty
                  ? '${PgFormatters.inr(data.categories.first.amount)} (${data.categories.first.sharePercent.toStringAsFixed(1)}%)'
                  : 'No spend recorded',
              icon: LucideIcons.layers,
              accent: const Color(0xFF5856D6),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Monthly Expense Trend
        AppleReportSectionCard(
          title: 'Monthly Spend Trajectory',
          subtitle: 'Track supplier inflation, rent cycles & seasonal surges',
          child: AppleReportBarChart(
            points: data.monthlySeries,
            primaryColor: const Color(0xFFFF3B30),
            primaryLegend: 'Monthly Expenses (₹)',
          ),
        ),
        const SizedBox(height: 16),

        // Category Breakdown + Payment Mode
        AppleReportTwoCol(
          leftFlex: 3,
          rightFlex: 2,
          left: AppleReportSectionCard(
            title: 'Spend by Category',
            subtitle: 'Ingredients, Salaries, Rent, Utilities, Packaging & more',
            child: AppleReportHorizontalBars(
              items: [
                for (final c in data.categories)
                  ReportProportionItem(
                    label: c.category,
                    subtitle: '${c.count} entries · Avg ${PgFormatters.inr(c.avgEntry)}',
                    value: c.amount,
                    sharePercent: c.sharePercent,
                    count: c.count,
                  ),
              ],
              palette: const [
                Color(0xFFFF3B30),
                Color(0xFFFF9500),
                Color(0xFF5856D6),
                Color(0xFF007AFF),
                Color(0xFF008771),
                Color(0xFFAF52DE),
              ],
            ),
          ),
          right: AppleReportSectionCard(
            title: 'Payment Tender & Top Outflows',
            subtitle: 'How operating costs are paid',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppleReportHorizontalBars(
                  items: data.paymentMix,
                  palette: const [
                    Color(0xFF34C759),
                    Color(0xFF007AFF),
                    Color(0xFF5856D6),
                  ],
                ),
                if (data.topExpenses.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Divider(color: tokens.hairlineBorder),
                  const SizedBox(height: 10),
                  Text(
                    'LARGEST SINGLE OUTFLOWS',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 10.5,
                      color: tokens.textMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final e in data.topExpenses.take(5))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${e.title} (${e.category})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 12,
                                color: tokens.textPrimary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            PgFormatters.inr(e.amount),
                            style: AppTextStyles.monoSmall.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: tokens.danger,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Searchable Expense Ledger
        AppleReportSectionCard(
          title: 'Expense Ledger (${filteredLedger.length})',
          subtitle: 'Filter by category or search vendor/title (showing latest 50)',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 240,
                    child: TextField(
                      onChanged: (v) => setState(() => _searchQuery = v),
                      style: AppTextStyles.body.copyWith(fontSize: 13),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Search expense or vendor...',
                        prefixIcon: Icon(
                          LucideIcons.search,
                          size: 14,
                          color: tokens.textMuted,
                        ),
                        filled: true,
                        fillColor: tokens.surfaceLowest,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: AppRadius.pillBorder,
                          borderSide: BorderSide(color: tokens.hairlineBorder),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: AppRadius.pillBorder,
                          borderSide: BorderSide(color: tokens.hairlineBorder),
                        ),
                      ),
                    ),
                  ),
                  for (final cat in categoryOptions.take(8))
                    PgPressable(
                      onTap: () => setState(() => _selectedCategory = cat),
                      borderRadius: AppRadius.pillBorder,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _selectedCategory == cat
                              ? tokens.primary
                              : tokens.surfaceLowest,
                          borderRadius: AppRadius.pillBorder,
                          border: Border.all(
                            color: _selectedCategory == cat
                                ? tokens.primary
                                : tokens.hairlineBorder,
                          ),
                        ),
                        child: Text(
                          cat,
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: _selectedCategory == cat
                                ? Colors.white
                                : tokens.textSecondary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              if (filteredLedger.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      'No matching expenses found.',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textMuted,
                      ),
                    ),
                  ),
                )
              else
                for (var i = 0; i < filteredLedger.length && i < 50; i++) ...[
                  if (i > 0) Divider(height: 14, color: tokens.hairlineBorder),
                  () {
                    final e = filteredLedger[i];
                    return Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                e.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.textPrimary,
                                ),
                              ),
                              Text(
                                '${PgFormatters.date(e.date)} · ${e.category} · ${e.paymentMode.label}',
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 11.5,
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          PgFormatters.inr(e.amount),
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
        const SizedBox(height: 16),

        AppleReportInsightsCard(insights: data.insights),
      ],
    );
  }
}
