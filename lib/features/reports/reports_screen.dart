import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/local_file_helper.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import 'expense_form_dialog.dart';
import 'reports_calculator.dart';
import 'reports_charts.dart';

/// Offline Local Analytics, Profit & Loss, Cash Drawer Reconciliation,
/// Daily Expenses CRUD, and GST/Non-GST CA Export screen.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key, this.clock});

  /// Optional clock override for deterministic tests.
  final DateTime Function()? clock;

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  final TextEditingController _openingFloatCtrl = TextEditingController(
    text: '0',
  );

  ReportDatePreset _preset = ReportDatePreset.today;
  DateTimeRange? _customRange;
  double _openingFloat = 0;
  bool _isExporting = false;

  @override
  void dispose() {
    _openingFloatCtrl.dispose();
    super.dispose();
  }

  bool _canAccessReports(UserAccount? user) {
    if (user == null) return false;
    return user.role == UserRole.admin || user.permissions.canAccessReports;
  }

  Future<void> _selectCustomRange() async {
    final tokens = context.pgTokens;
    final now = (widget.clock?.call() ?? DateTime.now()).toLocal();
    final initial = _customRange ??
        DateTimeRange(
          start: now.subtract(const Duration(days: 6)),
          end: now,
        );
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 1),
      initialDateRange: initial,
      builder: (context, child) {
        return Theme(
          data: tokens.isDark ? PlateGridTheme.dark() : PlateGridTheme.light(),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
    if (picked != null && mounted) {
      setState(() {
        _customRange = picked;
        _preset = ReportDatePreset.custom;
      });
    }
  }

  Future<void> _upsertExpense({ExpenseItem? existing}) async {
    final user = ref.read(currentUserProvider);
    final config = ref.read(restaurantConfigProvider);
    final result = await showExpenseFormDialog(
      context,
      existing: existing,
      actor: user,
      currencySymbol: config.currencySymbol,
      initialDate: widget.clock?.call(),
    );
    if (result == null) return;

    final repo = ref.read(appDataProvider.notifier);
    try {
      await repo.upsertExpense(result);
      if (!repo.isClientMode) {
        await repo.logEvent(
          category: AuditCategory.billing,
          action: existing == null ? 'EXPENSE_ADDED' : 'EXPENSE_UPDATED',
          message:
              '${existing == null ? 'Added' : 'Updated'} expense "${result.title}" (${PgFormatters.inr(result.amount, symbol: config.currencySymbol)}).',
          metadata: {
            'expenseId': result.id,
            'category': result.category,
            'amount': result.amount,
            'paymentMode': result.paymentMode.wireValue,
          },
        );
      }
      if (!mounted) return;
      _showToast(
        existing == null ? 'Expense added.' : 'Expense updated.',
      );
    } catch (e) {
      if (!mounted) return;
      _showToast('Could not save expense: $e');
    }
  }

  Future<void> _deleteExpense(ExpenseItem item) async {
    final config = ref.read(restaurantConfigProvider);
    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Delete Expense?',
      message:
          'Remove "${item.title}" (${PgFormatters.inr(item.amount, symbol: config.currencySymbol)}) from daily expenses and recalculate Net Profit?',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirmed) return;

    final repo = ref.read(appDataProvider.notifier);
    try {
      await repo.deleteExpense(item.id);
      if (!repo.isClientMode) {
        await repo.logEvent(
          category: AuditCategory.billing,
          severity: AuditSeverity.warning,
          action: 'EXPENSE_DELETED',
          message:
              'Deleted expense "${item.title}" (${PgFormatters.inr(item.amount, symbol: config.currencySymbol)}).',
          metadata: {'expenseId': item.id, 'amount': item.amount},
        );
      }
      if (!mounted) return;
      _showToast('Expense removed.');
    } catch (e) {
      if (!mounted) return;
      _showToast('Could not delete expense: $e', isError: true);
    }
  }

  Future<void> _exportReport({
    required String content,
    required String filename,
    required String mimeType,
    required String label,
    bool shareAfter = false,
  }) async {
    setState(() => _isExporting = true);
    try {
      final bytes = Uint8List.fromList(utf8.encode(content));
      String? savedLocation;
      try {
        final uri = await FilePicker.saveFile(
          dialogTitle: 'Export $label',
          fileName: filename,
          bytes: bytes,
          mimeType: mimeType,
        );
        savedLocation = uri?.toString();
      } catch (_) {
        // Headless/desktop fallback writes cleanly to the system temp folder.
        savedLocation = await writeTempBytesFile(filename, bytes);
      }

      if (shareAfter &&
          savedLocation != null &&
          await localFileExists(savedLocation)) {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(savedLocation)],
            subject: label,
            text: 'PlateGrid Local export: $filename',
          ),
        );
      }

      if (savedLocation != null) {
        await ref.read(appDataProvider.notifier).logEvent(
          category: AuditCategory.billing,
          action: 'REPORT_EXPORTED',
          message: 'Exported $label as $filename.',
          metadata: {'filename': filename, 'mimeType': mimeType},
        );
      }
      if (!mounted) return;
      _showToast(
        savedLocation == null
            ? 'Export cancelled.'
            : '$label exported ($filename).',
        isInfo: savedLocation == null,
      );
    } catch (e) {
      if (!mounted) return;
      _showToast('Export failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  void _showToast(String message, {bool isError = false, bool isInfo = false}) {
    if (!mounted) return;
    if (isError) {
      PgToast.error(context, message);
    } else if (isInfo) {
      PgToast.info(context, message);
    } else {
      PgToast.success(context, message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final user = ref.watch(currentUserProvider);
    if (!_canAccessReports(user)) {
      return ColoredBox(
        color: tokens.canvas,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: PgCard(
                borderColor: tokens.dangerRed,
                child: const PgEmptyState(
                  icon: LucideIcons.shieldAlert,
                  title: 'Reports Access Restricted',
                  message:
                      'Your staff account does not have permission to view Profit & Loss, cash drawer reconciliation, or CA exports.',
                ),
              ),
            ),
          ),
        ),
      );
    }

    final config = ref.watch(restaurantConfigProvider);
    final bills = ref.watch(billsProvider);
    final kots = ref.watch(kotsProvider);
    final expenses = ref.watch(expensesProvider);
    final logs = ref.watch(logsProvider);

    final summary = ReportsCalculator.calculate(
      bills: bills,
      kots: kots,
      expenses: expenses,
      logs: logs,
      preset: _preset,
      customRange: _customRange,
      now: widget.clock?.call(),
      openingCashFloat: _openingFloat,
    );

    final currency = config.currencySymbol;

    return ColoredBox(
      color: tokens.canvas,
      child: SingleChildScrollView(
        child: PgContentContainer(
          maxWidth: 1440,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final innerWidth = constraints.maxWidth;
              final isWide = innerWidth >= 960;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(tokens, summary, config),
                  const SizedBox(height: AppSpacing.lg),
                  _buildKpiGrid(tokens, summary, currency, innerWidth),
                  const SizedBox(height: AppSpacing.lg),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: ChannelSplitChart(
                            channels: summary.channels,
                            currencySymbol: currency,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(
                          child: PaymentDistributionChart(
                            breakdown: summary.paymentBreakdown,
                            currencySymbol: currency,
                          ),
                        ),
                      ],
                    )
                  else ...[
                    ChannelSplitChart(
                      channels: summary.channels,
                      currencySymbol: currency,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    PaymentDistributionChart(
                      breakdown: summary.paymentBreakdown,
                      currencySymbol: currency,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 6,
                          child: TopDishesChart(
                            dishes: summary.topDishes,
                            currencySymbol: currency,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(
                          flex: 5,
                          child: _buildCashDrawerCard(
                            tokens,
                            summary,
                            currency,
                          ),
                        ),
                      ],
                    )
                  else ...[
                    _buildCashDrawerCard(tokens, summary, currency),
                    const SizedBox(height: AppSpacing.lg),
                    TopDishesChart(
                      dishes: summary.topDishes,
                      currencySymbol: currency,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  _buildCaExportCard(tokens, summary, config),
                  const SizedBox(height: AppSpacing.lg),
                  _buildExpensesCard(tokens, summary, currency),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    PgDesignTokens tokens,
    ReportSummary summary,
    RestaurantConfig config,
  ) {
    return PgCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            runSpacing: AppSpacing.md,
            spacing: AppSpacing.md,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Local Analytics & P&L',
                    style: AppTextStyles.h1.copyWith(
                      color: tokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${config.name} · ${summary.range.displayLabel} · 100% offline',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
              PgBadge(
                label: '${summary.auditEventCount} logs · ${summary.kotCount} KOTs',
                icon: LucideIcons.activity,
                monospace: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final preset in ReportDatePreset.values)
                _ReportPresetPill(
                  label: preset == ReportDatePreset.custom && _customRange != null
                      ? '${PgFormatters.dateShort(_customRange!.start)} – ${PgFormatters.dateShort(_customRange!.end)}'
                      : preset.label,
                  icon: preset == ReportDatePreset.custom
                      ? LucideIcons.calendar
                      : null,
                  selected: _preset == preset,
                  onTap: () {
                    if (preset == ReportDatePreset.custom) {
                      _selectCustomRange();
                    } else {
                      setState(() => _preset = preset);
                    }
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildKpiGrid(
    PgDesignTokens tokens,
    ReportSummary summary,
    String currency,
    double innerWidth,
  ) {
    final cols = innerWidth >= PgBreakpoints.desktopMin
        ? 4
        : (innerWidth >= 520 ? 2 : 1);
    final gap = PgScreenMetrics.gridGapFor(innerWidth);
    final tileWidth = cols == 1
        ? innerWidth
        : (innerWidth - gap * (cols - 1)) / cols;

    final tiles = <Widget>[
      PgStatTile(
        label: 'Gross Sales',
        value: PgFormatters.inr(summary.grossSales, symbol: currency),
        subtitle:
            '${summary.totalBillCount} bills (${summary.voidedBillCount} voided)',
        icon: LucideIcons.indianRupee,
        accentColor: tokens.electricApricot,
      ),
      PgStatTile(
        label: 'Net Sales',
        value: PgFormatters.inr(summary.netSales, symbol: currency),
        subtitle:
            'Excl. ${PgFormatters.inr(summary.voidedAmount, symbol: currency)} voided',
        icon: LucideIcons.trendingUp,
        accentColor: tokens.neonCyan,
      ),
      PgStatTile(
        label: 'Table vs Direct Bills',
        value:
            '${summary.channels.tableCount} / ${summary.channels.directAndTakeawayCount}',
        subtitle:
            '${PgFormatters.inrCompact(summary.channels.tableTotal, symbol: currency)} dine-in · ${PgFormatters.inrCompact(summary.channels.directAndTakeawayTotal, symbol: currency)} direct',
        icon: LucideIcons.receipt,
        accentColor: tokens.electricApricot,
      ),
      PgStatTile(
        label: 'Average Order Value',
        value: PgFormatters.inr(summary.aov, symbol: currency),
        subtitle: '${summary.activeBillCount} settled bills',
        icon: LucideIcons.barChart3,
        accentColor: tokens.cyberViolet,
      ),
      PgStatTile(
        label: 'Total Discounts',
        value: PgFormatters.inr(summary.totalDiscounts, symbol: currency),
        subtitle: 'Applied across active bills',
        icon: LucideIcons.percent,
        accentColor: tokens.amberWarn,
      ),
      PgStatTile(
        label: 'GST Collected',
        value: PgFormatters.inr(summary.totalTax, symbol: currency),
        subtitle:
            'CGST ${PgFormatters.inrCompact(summary.totalCgst, symbol: currency)} · SGST ${PgFormatters.inrCompact(summary.totalSgst, symbol: currency)}',
        icon: LucideIcons.fileText,
        accentColor: tokens.neonCyan,
      ),
      PgStatTile(
        label: 'Daily Expenses',
        value: PgFormatters.inr(summary.totalExpenses, symbol: currency),
        subtitle: '${summary.expenseCount} recorded entries',
        icon: LucideIcons.wallet,
        accentColor: tokens.dangerRed,
      ),
      PgStatTile(
        label: 'Net Profit (P&L)',
        value: PgFormatters.inr(summary.netProfit, symbol: currency),
        subtitle: 'Net Sales − Expenses',
        icon: summary.netProfit >= 0
            ? LucideIcons.checkCircle2
            : LucideIcons.alertTriangle,
        accentColor: summary.netProfit >= 0
            ? tokens.neonCyan
            : tokens.dangerRed,
      ),
    ];

    if (cols == 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < tiles.length; i++) ...[
            tiles[i],
            if (i < tiles.length - 1) SizedBox(height: gap),
          ],
        ],
      );
    }

    return Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [
        for (final tile in tiles)
          SizedBox(
            width: tileWidth.clamp(220.0, 600.0),
            child: tile,
          ),
      ],
    );
  }

  Widget _buildCashDrawerCard(
    PgDesignTokens tokens,
    ReportSummary summary,
    String currency,
  ) {
    final p = summary.paymentBreakdown;
    return PgCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                LucideIcons.calculator,
                size: 18,
                color: tokens.electricApricot,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Cash Drawer Reconciliation',
                  style: AppTextStyles.h3.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _openingFloatCtrl,
            style: AppTextStyles.mono.copyWith(color: tokens.textPrimary),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
            ],
            decoration: InputDecoration(
              labelText: 'Opening Drawer Float ($currency)',
              prefixText: '$currency ',
              helperText: 'Optional starting cash counted at shift open',
            ),
            onChanged: (v) {
              setState(() {
                _openingFloat = double.tryParse(v.trim()) ?? 0;
              });
            },
          ),
          const SizedBox(height: AppSpacing.lg),
          _ReconRow(
            label: 'Cash Sales (incl. split cash)',
            amount: PgFormatters.inr(p.cash, symbol: currency),
            color: tokens.neonCyan,
          ),
          const SizedBox(height: AppSpacing.sm),
          _ReconRow(
            label: 'UPI Collections',
            amount: PgFormatters.inr(p.upi, symbol: currency),
            color: tokens.textSecondary,
          ),
          const SizedBox(height: AppSpacing.sm),
          _ReconRow(
            label: 'Card Collections',
            amount: PgFormatters.inr(p.card, symbol: currency),
            color: tokens.textSecondary,
          ),
          const SizedBox(height: AppSpacing.sm),
          _ReconRow(
            label: 'Cash Expenses Out',
            amount: '-${PgFormatters.inr(p.cashExpenses, symbol: currency)}',
            color: tokens.dangerRed,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Divider(color: tokens.hairlineBorder),
          ),
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: tokens.surfaceLow,
              borderRadius: AppRadius.controlBorder,
              border: Border.all(color: tokens.neonCyan.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Expected Cash in Drawer',
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'Float + Cash Sales − Cash Expenses',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  PgFormatters.inr(p.expectedCashInDrawer, symbol: currency),
                  style: AppTextStyles.monoMedium.copyWith(
                    color: tokens.neonCyan,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCaExportCard(
    PgDesignTokens tokens,
    ReportSummary summary,
    RestaurantConfig config,
  ) {
    final g = summary.gstSplit;
    final currency = config.currencySymbol;
    final stamp = PgFormatters.fileTimestamp(DateTime.now());

    return PgCard(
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
                    color: tokens.neonCyan,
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
                accent: tokens.neonCyan,
                isGst: true,
              );
              final nonGstBox = _TaxSplitBox(
                title: 'Non-GST Bills',
                billCount: g.nonGstBillCount,
                subtotal: PgFormatters.inr(g.nonGstSubtotal, symbol: currency),
                discount: PgFormatters.inr(g.nonGstDiscount, symbol: currency),
                taxLine: 'GST Exempt / Not Charged',
                total: PgFormatters.inr(g.nonGstGrandTotal, symbol: currency),
                accent: tokens.textSecondary,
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
              return Row(
                children: [
                  Expanded(child: gstBox),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: nonGstBox),
                ],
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
                isLoading: _isExporting,
                onPressed: () => _exportReport(
                  content: ReportsCalculator.buildGstCaCsv(
                    summary,
                    config: config,
                  ),
                  filename: 'plategrid_ca_gst_$stamp.csv',
                  mimeType: 'text/csv',
                  label: 'CA GST CSV',
                ),
              ),
              PgButton(
                label: 'CA GST JSON',
                variant: PgButtonVariant.secondary,
                icon: LucideIcons.fileJson,
                isLoading: _isExporting,
                onPressed: () => _exportReport(
                  content: ReportsCalculator.buildGstCaJson(
                    summary,
                    config: config,
                  ),
                  filename: 'plategrid_ca_gst_$stamp.json',
                  mimeType: 'application/json',
                  label: 'CA GST JSON',
                ),
              ),
              PgButton(
                label: 'P&L Summary CSV',
                variant: PgButtonVariant.outline,
                icon: LucideIcons.fileText,
                isLoading: _isExporting,
                onPressed: () => _exportReport(
                  content: ReportsCalculator.buildSalesSummaryCsv(
                    summary,
                    config: config,
                  ),
                  filename: 'plategrid_pnl_summary_$stamp.csv',
                  mimeType: 'text/csv',
                  label: 'P&L Summary CSV',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildExpensesCard(
    PgDesignTokens tokens,
    ReportSummary summary,
    String currency,
  ) {
    return PgCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            runSpacing: AppSpacing.sm,
            spacing: AppSpacing.md,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Daily Expenses',
                    style: AppTextStyles.h3.copyWith(
                      color: tokens.textPrimary,
                    ),
                  ),
                  Text(
                    'Total ${PgFormatters.inr(summary.totalExpenses, symbol: currency)} across ${summary.expenseCount} entries · Live P&L impact',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
              PgButton(
                label: 'Add Expense',
                icon: LucideIcons.plus,
                onPressed: () => _upsertExpense(),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          if (summary.expensesByCategory.isNotEmpty) ...[
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final entry in summary.expensesByCategory.entries)
                  PgBadge(
                    label:
                        '${entry.key}: ${PgFormatters.inr(entry.value, symbol: currency)}',
                    tone: PgBadgeTone.neutral,
                    monospace: true,
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          if (summary.expensesInRange.isEmpty)
            const PgEmptyState(
              icon: LucideIcons.wallet,
              title: 'No expenses logged in this range',
              message:
                  'Record daily supplies, dairy, gas, or wages to track true Net Profit.',
            )
          else
            for (var i = 0; i < summary.expensesInRange.length; i++) ...[
              _ExpenseRow(
                item: summary.expensesInRange[i],
                currencySymbol: currency,
                onEdit: () =>
                    _upsertExpense(existing: summary.expensesInRange[i]),
                onDelete: () => _deleteExpense(summary.expensesInRange[i]),
              ),
              if (i < summary.expensesInRange.length - 1)
                Divider(color: tokens.hairlineBorder),
            ],
        ],
      ),
    );
  }
}

class _ReconRow extends StatelessWidget {
  const _ReconRow({
    required this.label,
    required this.amount,
    required this.color,
  });

  final String label;
  final String amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: AppTextStyles.body.copyWith(color: tokens.textSecondary),
          ),
        ),
        Text(
          amount,
          style: AppTextStyles.mono.copyWith(
            color: color,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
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
        color: tokens.surfaceLow,
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.hairlineBorder),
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
            style: AppTextStyles.monoLarge.copyWith(color: accent),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Subtotal $subtotal · Discount $discount',
            style: AppTextStyles.caption.copyWith(color: tokens.textSecondary),
          ),
          Text(
            taxLine,
            style: AppTextStyles.monoSmall.copyWith(color: tokens.textMuted),
          ),
        ],
      ),
    );
  }
}

class _ExpenseRow extends StatelessWidget {
  const _ExpenseRow({
    required this.item,
    required this.currencySymbol,
    required this.onEdit,
    required this.onDelete,
  });

  final ExpenseItem item;
  final String currencySymbol;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Wrap(
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 180, maxWidth: 460),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    PgBadge(label: item.category, tone: PgBadgeTone.neutral),
                    PgBadge(
                      label: item.paymentMode.label,
                      tone: item.paymentMode == PaymentMode.cash
                          ? PgBadgeTone.warning
                          : PgBadgeTone.success,
                    ),
                    Text(
                      PgFormatters.date(item.date),
                      style: AppTextStyles.monoSmall.copyWith(
                        color: tokens.textMuted,
                      ),
                    ),
                  ],
                ),
                if (item.notes.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    item.notes,
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                PgFormatters.inr(item.amount, symbol: currencySymbol),
                style: AppTextStyles.monoMedium.copyWith(
                  color: tokens.dangerRed,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              IconButton(
                tooltip: 'Edit expense',
                constraints: const BoxConstraints(
                  minWidth: AppSpacing.minTouchTarget,
                  minHeight: AppSpacing.minTouchTarget,
                ),
                onPressed: onEdit,
                icon: Icon(
                  LucideIcons.pencil,
                  size: 18,
                  color: tokens.textSecondary,
                ),
              ),
              IconButton(
                tooltip: 'Delete expense',
                constraints: const BoxConstraints(
                  minWidth: AppSpacing.minTouchTarget,
                  minHeight: AppSpacing.minTouchTarget,
                ),
                onPressed: onDelete,
                icon: Icon(
                  LucideIcons.trash2,
                  size: 18,
                  color: tokens.dangerRed,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ReportPresetPill extends StatelessWidget {
  const _ReportPresetPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final selectedFg = tokens.isDark ? AppColors.carbonInk : Colors.white;
    return Material(
      color: selected ? tokens.electricApricot : tokens.surfaceHigh,
      borderRadius: AppRadius.pillBorder,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.pillBorder,
        child: Container(
          constraints: const BoxConstraints(
            minHeight: AppSpacing.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: selected ? tokens.electricApricot : tokens.hairlineBorder,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 14,
                  color: selected ? selectedFg : tokens.textPrimary,
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
              Text(
                label,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: selected ? selectedFg : tokens.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
