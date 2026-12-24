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
import 'reports_pdf_service.dart';
import 'widgets/reports_ca_export_card.dart';
import 'widgets/reports_cash_drawer_dialog.dart';
import 'widgets/reports_command_bar.dart';
import 'widgets/reports_expenses_ledger_card.dart';
import 'widgets/reports_kpi_row.dart';
import 'widgets/reports_top_dishes_card.dart';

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
  ReportDatePreset _preset = ReportDatePreset.today;
  DateTimeRange? _customRange;
  double _openingFloat = 0;
  double? _countedCash;
  bool _isExporting = false;

  bool _canAccessReports(UserAccount? user) {
    if (user == null) return false;
    return user.role == UserRole.admin || user.permissions.canAccessReports;
  }

  Future<void> _selectCustomRange() async {
    final tokens = context.pgTokens;
    final now = (widget.clock?.call() ?? DateTime.now()).toLocal();
    final initial = _customRange ??
        DateTimeRange(
          start: DateTime(now.year, now.month, now.day - 6),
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

  Future<void> _openCashDrawerDialog(
    ReportSummary summary,
    String currency,
  ) async {
    final result = await showCashDrawerDialog(
      context,
      summary: summary,
      currencySymbol: currency,
      openingFloat: _openingFloat,
      countedCash: _countedCash,
    );
    if (result != null && mounted) {
      setState(() {
        _openingFloat = result.openingFloat;
        _countedCash = result.countedCash;
      });
      PgToast.success(context, 'Cash drawer float updated.');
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
      PgToast.success(
        context,
        existing == null ? 'Expense added.' : 'Expense updated.',
      );
    } catch (e) {
      if (!mounted) return;
      PgToast.error(context, 'Could not save expense: $e');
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
      PgToast.success(context, 'Expense removed.');
    } catch (e) {
      if (!mounted) return;
      PgToast.error(context, 'Could not delete expense: $e');
    }
  }

  Future<void> _handleExportAction(
    ReportExportAction action,
    ReportSummary summary,
    RestaurantConfig config,
  ) async {
    final stamp = PgFormatters.fileTimestamp(
      widget.clock?.call() ?? DateTime.now(),
    );
    switch (action) {
      case ReportExportAction.pnlPdf:
        await _exportBinary(
          buildBytes: () => ReportsPdfService.buildPnlReportPdf(
            summary,
            config: config,
          ),
          filename: 'plategrid_pnl_report_$stamp.pdf',
          mimeType: 'application/pdf',
          label: 'Executive P&L PDF',
        );
      case ReportExportAction.billsCsv:
        await _exportBytes(
          bytes: Uint8List.fromList(
            utf8.encode(ReportsCalculator.buildGstCaCsv(summary, config: config)),
          ),
          filename: 'plategrid_ca_gst_$stamp.csv',
          mimeType: 'text/csv',
          label: 'CA GST CSV',
        );
      case ReportExportAction.expensesCsv:
        await _exportBytes(
          bytes: Uint8List.fromList(
            utf8.encode(
              ReportsCalculator.buildExpensesCsv(summary, config: config),
            ),
          ),
          filename: 'plategrid_expenses_$stamp.csv',
          mimeType: 'text/csv',
          label: 'Expenses CSV',
        );
      case ReportExportAction.summaryCsv:
        await _exportBytes(
          bytes: Uint8List.fromList(
            utf8.encode(
              ReportsCalculator.buildSalesSummaryCsv(summary, config: config),
            ),
          ),
          filename: 'plategrid_pnl_summary_$stamp.csv',
          mimeType: 'text/csv',
          label: 'P&L Summary CSV',
        );
      case ReportExportAction.caJson:
        await _exportBytes(
          bytes: Uint8List.fromList(
            utf8.encode(
              ReportsCalculator.buildGstCaJson(summary, config: config),
            ),
          ),
          filename: 'plategrid_ca_gst_$stamp.json',
          mimeType: 'application/json',
          label: 'CA GST JSON',
        );
    }
  }

  Future<void> _exportBinary({
    required Future<Uint8List> Function() buildBytes,
    required String filename,
    required String mimeType,
    required String label,
  }) async {
    final toast = PgToast.loading(context, 'Generating $label...');
    setState(() => _isExporting = true);
    try {
      final bytes = await buildBytes();
      await _persistExportBytes(
        bytes: bytes,
        filename: filename,
        mimeType: mimeType,
        label: label,
        toast: toast,
      );
    } catch (e) {
      if (mounted) {
        toast.resolveError('Export failed: $e');
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _exportBytes({
    required Uint8List bytes,
    required String filename,
    required String mimeType,
    required String label,
  }) async {
    final toast = PgToast.loading(context, 'Exporting $label...');
    setState(() => _isExporting = true);
    try {
      await _persistExportBytes(
        bytes: bytes,
        filename: filename,
        mimeType: mimeType,
        label: label,
        toast: toast,
      );
    } catch (e) {
      if (mounted) {
        toast.resolveError('Export failed: $e');
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _persistExportBytes({
    required Uint8List bytes,
    required String filename,
    required String mimeType,
    required String label,
    required PgToastHandle toast,
    bool shareAfter = false,
  }) async {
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
    if (savedLocation == null) {
      toast.dismiss();
      PgToast.info(context, 'Export cancelled.');
    } else {
      toast.resolveSuccess('$label exported ($filename).');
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
                borderColor: tokens.danger.withValues(alpha: 0.45),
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
              final isDesktopSplit = innerWidth >= 1024;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ReportsCommandBar(
                    summary: summary,
                    config: config,
                    selectedPreset: _preset,
                    customRange: _customRange,
                    isExporting: _isExporting,
                    onSelectPreset: (preset) => setState(() => _preset = preset),
                    onSelectCustomRange: _selectCustomRange,
                    onAddExpense: () => _upsertExpense(),
                    onExportAction: (action) =>
                        _handleExportAction(action, summary, config),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  ReportsKpiRow(
                    summary: summary,
                    currencySymbol: currency,
                    innerWidth: innerWidth,
                    countedCash: _countedCash,
                    onTapCashDrawer: () {
                      _openCashDrawerDialog(summary, currency);
                    },
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  if (isDesktopSplit)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 65,
                          child: RevenueProfitTrendChart(
                            summary: summary,
                            currencySymbol: currency,
                            fixedHeight: 368,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(
                          flex: 35,
                          child: ChannelPaymentMixCard(
                            channels: summary.channels,
                            breakdown: summary.paymentBreakdown,
                            currencySymbol: currency,
                            fixedHeight: 368,
                          ),
                        ),
                      ],
                    )
                  else ...[
                    RevenueProfitTrendChart(
                      summary: summary,
                      currencySymbol: currency,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    ChannelPaymentMixCard(
                      channels: summary.channels,
                      breakdown: summary.paymentBreakdown,
                      currencySymbol: currency,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  if (isDesktopSplit)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 55,
                          child: ReportsTopDishesCard(
                            dishes: summary.topDishes,
                            currencySymbol: currency,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(
                          flex: 45,
                          child: ReportsExpensesLedgerCard(
                            summary: summary,
                            currencySymbol: currency,
                            onAddExpense: () {
                              _upsertExpense();
                            },
                            onEditExpense: (item) {
                              _upsertExpense(existing: item);
                            },
                            onDeleteExpense: (item) {
                              _deleteExpense(item);
                            },
                          ),
                        ),
                      ],
                    )
                  else ...[
                    ReportsTopDishesCard(
                      dishes: summary.topDishes,
                      currencySymbol: currency,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    ReportsExpensesLedgerCard(
                      summary: summary,
                      currencySymbol: currency,
                      onAddExpense: () {
                        _upsertExpense();
                      },
                      onEditExpense: (item) {
                        _upsertExpense(existing: item);
                      },
                      onDeleteExpense: (item) {
                        _deleteExpense(item);
                      },
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  ReportsCaExportCard(
                    summary: summary,
                    config: config,
                    isExporting: _isExporting,
                    onExportAction: (action) =>
                        _handleExportAction(action, summary, config),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
