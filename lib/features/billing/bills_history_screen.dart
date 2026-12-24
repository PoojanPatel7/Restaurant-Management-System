import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/widgets.dart';
import 'bill_form_dialog.dart';
import 'bill_printer_service.dart';

enum _DateRangeFilter {
  all('All'),
  today('Today'),
  last7Days('7 Days');

  const _DateRangeFilter(this.label);
  final String label;
}

enum _GstFilter {
  all('All Tax'),
  gstOnly('With GST'),
  nonGstOnly('Without GST');

  const _GstFilter(this.label);
  final String label;
}

class _FocusLedgerSearchIntent extends Intent {
  const _FocusLedgerSearchIntent();
}

/// Filterable bills ledger with full bill information display, live printable
/// receipt preview pane (desktop), thermal/A4 printing, and full CRUD operations.
class BillsHistoryScreen extends ConsumerStatefulWidget {
  const BillsHistoryScreen({super.key});

  @override
  ConsumerState<BillsHistoryScreen> createState() => _BillsHistoryScreenState();
}

class _BillsHistoryScreenState extends ConsumerState<BillsHistoryScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  _DateRangeFilter _dateFilter = _DateRangeFilter.all;
  OrderType? _orderTypeFilter;
  PaymentMode? _paymentModeFilter;
  _GstFilter _gstFilter = _GstFilter.all;
  String _searchQuery = '';
  String? _selectedBillId;
  PrinterPaperSize _previewPaperSize = PrinterPaperSize.mm80;
  bool _previewSizeInitialized = false;
  VoidCallback? _unregisterSearchShortcut;

  @override
  void initState() {
    super.initState();
    _unregisterSearchShortcut = PlateGridShortcutBus.registerSearch(() {
      if (mounted) _searchFocusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _unregisterSearchShortcut?.call();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  List<BillModel> _applyFilters(List<BillModel> all) {
    final now = DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day);
    final sevenDaysAgo = startOfToday.subtract(const Duration(days: 6));
    final q = _searchQuery.trim().toLowerCase();

    final filtered = all.where((bill) {
      final local = bill.createdAt.toLocal();
      switch (_dateFilter) {
        case _DateRangeFilter.today:
          if (local.isBefore(startOfToday)) return false;
        case _DateRangeFilter.last7Days:
          if (local.isBefore(sevenDaysAgo)) return false;
        case _DateRangeFilter.all:
          break;
      }

      if (_orderTypeFilter != null && bill.orderType != _orderTypeFilter) {
        return false;
      }
      if (_paymentModeFilter != null &&
          bill.paymentMode != _paymentModeFilter) {
        return false;
      }
      switch (_gstFilter) {
        case _GstFilter.gstOnly:
          if (!bill.gstEnabled) return false;
        case _GstFilter.nonGstOnly:
          if (bill.gstEnabled) return false;
        case _GstFilter.all:
          break;
      }

      if (q.isNotEmpty) {
        final matchBill = bill.billNumber.toLowerCase().contains(q);
        final matchTable = (bill.tableCode ?? '').toLowerCase().contains(q);
        final matchCust = bill.customerName.toLowerCase().contains(q);
        final matchPhone = bill.customerPhone.toLowerCase().contains(q);
        final matchCashier = bill.createdByName.toLowerCase().contains(q);
        final matchItem = bill.items.any(
          (i) => i.name.toLowerCase().contains(q),
        );
        if (!matchBill &&
            !matchTable &&
            !matchCust &&
            !matchPhone &&
            !matchCashier &&
            !matchItem) {
          return false;
        }
      }
      return true;
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    return filtered;
  }

  Future<void> _handleCreateBill() async {
    final created = await showBillFormDialog(context);
    if (created != null && mounted) {
      setState(() => _selectedBillId = created.id);
      PgToast.success(
        context,
        'Created ${created.billNumber} (${PgFormatters.inr(created.grandTotal)})',
        dedupeKey: 'bill_create_${created.id}',
      );
    }
  }

  Future<void> _handleEditBill(BillModel bill) async {
    if (bill.isVoided) {
      PgToast.warning(context, 'Voided bills cannot be edited.');
      return;
    }
    final updated = await showBillFormDialog(context, existing: bill);
    if (updated != null && mounted) {
      setState(() => _selectedBillId = updated.id);
      PgToast.success(
        context,
        'Updated ${updated.billNumber} (${PgFormatters.inr(updated.grandTotal)})',
        dedupeKey: 'bill_update_${updated.id}',
      );
    }
  }

  Future<void> _handleVoidBill(BillModel bill) async {
    if (bill.isVoided) return;
    final user = ref.read(currentUserProvider);
    if (user == null ||
        (user.role != UserRole.admin && !user.permissions.canVoidItem)) {
      PgToast.warning(
        context,
        'Only staff with Void permission can void bills.',
        dedupeKey: 'void_perm_denied',
      );
      return;
    }

    final reason = await PgConfirmDialog.showWithReason(
      context,
      title: 'Void ${bill.billNumber}?',
      message:
          'This marks ${bill.billNumber} (${PgFormatters.inr(bill.grandTotal)}) as VOIDED and records a critical audit log entry.',
      confirmLabel: 'Void Bill',
      hintText: 'Enter mandatory void reason',
      isDestructive: true,
    );
    if (reason == null || !mounted) return;

    try {
      await ref
          .read(appDataProvider.notifier)
          .voidBill(bill.id, reason: reason);
      if (!mounted) return;
      PgToast.success(
        context,
        'Voided ${bill.billNumber}.',
        dedupeKey: 'bill_void_${bill.id}',
      );
    } on LanMutationException catch (e) {
      if (!mounted) return;
      PgToast.error(context, e.message);
    }
  }

  Future<void> _handleDeleteBill(BillModel bill) async {
    final user = ref.read(currentUserProvider);
    if (user == null ||
        (user.role != UserRole.admin &&
            user.role != UserRole.manager &&
            !user.permissions.canVoidItem)) {
      PgToast.warning(
        context,
        'Only Admin, Manager, or Void-authorized staff can delete bills.',
        dedupeKey: 'delete_bill_perm_denied',
      );
      return;
    }

    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Delete ${bill.billNumber}?',
      message:
          'Permanently delete ${bill.billNumber} (${PgFormatters.inr(bill.grandTotal)})? This action cannot be undone and is logged in the audit trail.',
      confirmLabel: 'Delete Bill',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    try {
      await ref.read(appDataProvider.notifier).deleteBill(bill.id);
      if (!mounted) return;
      if (_selectedBillId == bill.id) {
        setState(() => _selectedBillId = null);
      }
      PgToast.success(
        context,
        'Deleted ${bill.billNumber}.',
        dedupeKey: 'bill_del_${bill.id}',
      );
    } on LanMutationException catch (e) {
      if (!mounted) return;
      PgToast.error(context, e.message);
    }
  }

  Future<void> _printBillDirectly(
    BillModel bill,
    RestaurantConfig config,
  ) async {
    try {
      await BillPrinterService.printBill(
        bill,
        config,
        paperSize: _previewPaperSize,
      );
    } catch (_) {
      if (mounted) {
        PgToast.warning(
          context,
          'Printer unavailable on this device. Use Share PDF from Print Preview.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final allBills = ref.watch(billsProvider);
    final config = ref.watch(restaurantConfigProvider);
    final user = ref.watch(currentUserProvider);

    if (!_previewSizeInitialized) {
      _previewPaperSize = config.printerPaperSize;
      _previewSizeInitialized = true;
    }

    final canViewBills =
        user != null &&
        (user.role == UserRole.admin ||
            user.role == UserRole.manager ||
            user.role == UserRole.cashier ||
            user.permissions.canMakeDirectBill ||
            user.permissions.canAccessReports);

    if (!canViewBills) {
      return ColoredBox(
        color: tokens.canvas,
        child: const PgEmptyState(
          icon: LucideIcons.shieldAlert,
          title: 'Bills Ledger Restricted',
          message:
              'Your account does not have permission to view billing history. Contact an Admin or Manager.',
        ),
      );
    }

    final canManageBills =
        user.role == UserRole.admin ||
        user.role == UserRole.manager ||
        user.role == UserRole.cashier ||
        user.permissions.canMakeDirectBill;
    final canVoid =
        user.role == UserRole.admin || user.permissions.canVoidItem;
    final canDelete =
        user.role == UserRole.admin ||
        user.role == UserRole.manager ||
        user.permissions.canVoidItem;

    final filtered = _applyFilters(allBills);
    final activeBills = filtered.where((b) => !b.isVoided).toList();
    final voidedCount = filtered.where((b) => b.isVoided).length;
    final totalSales = PgFormatters.roundMoney(
      activeBills.fold<double>(0, (s, b) => s + b.grandTotal),
    );
    final totalGst = PgFormatters.roundMoney(
      activeBills.fold<double>(0, (s, b) => s + b.totalTax),
    );

    final selectedBill = _selectedBillId == null
        ? (filtered.isNotEmpty ? filtered.first : null)
        : (filtered.where((b) => b.id == _selectedBillId).firstOrNull ??
              (filtered.isNotEmpty ? filtered.first : null));

    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.f4): _FocusLedgerSearchIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _FocusLedgerSearchIntent: CallbackAction<_FocusLedgerSearchIntent>(
            onInvoke: (_) {
              _searchFocusNode.requestFocus();
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          child: ColoredBox(
            color: tokens.canvas,
            child: LayoutBuilder(
              builder: (context, viewportConstraints) {
                final isSplit = viewportConstraints.maxWidth >= 1080;
                final pagePad = PgScreenMetrics.pagePaddingFor(
                  viewportConstraints.maxWidth,
                );
                final gap = PgScreenMetrics.gridGapFor(
                  viewportConstraints.maxWidth,
                );

                final ledgerContent = CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Container(
                        decoration: BoxDecoration(
                          color: tokens.surfaceLow,
                          border: Border(
                            bottom: BorderSide(color: tokens.hairlineBorder),
                          ),
                        ),
                        padding: pagePad,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              spacing: AppSpacing.md,
                              runSpacing: AppSpacing.sm,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Bills Ledger',
                                      style: AppTextStyles.h1.copyWith(
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      'Full invoice details, print preview & complete CRUD',
                                      style: AppTextStyles.caption.copyWith(
                                        color: tokens.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                                if (canManageBills)
                                  PgButton(
                                    key: const ValueKey('bills_create_btn'),
                                    label: 'New Bill',
                                    icon: LucideIcons.plus,
                                    onPressed: () =>
                                        unawaited(_handleCreateBill()),
                                  ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.md),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final cols = PgScreenMetrics.kpiColumnsFor(
                                  constraints.maxWidth,
                                );
                                final tileWidth =
                                    (constraints.maxWidth - gap * (cols - 1)) /
                                    cols;
                                return Wrap(
                                  spacing: gap,
                                  runSpacing: gap,
                                  children: [
                                    SizedBox(
                                      width: tileWidth,
                                      child: PgStatTile(
                                        label: 'Active Revenue',
                                        value: PgFormatters.inr(totalSales),
                                        numericValue: totalSales,
                                        valueFormatter: PgFormatters.inr,
                                        icon: LucideIcons.indianRupee,
                                        accentColor: tokens.primary,
                                      ),
                                    ),
                                    SizedBox(
                                      width: tileWidth,
                                      child: PgStatTile(
                                        label: 'Active Bills',
                                        value: '${activeBills.length}',
                                        icon: LucideIcons.receipt,
                                        accentColor: tokens.primary,
                                      ),
                                    ),
                                    SizedBox(
                                      width: tileWidth,
                                      child: PgStatTile(
                                        label: 'GST Collected',
                                        value: PgFormatters.inr(totalGst),
                                        numericValue: totalGst,
                                        valueFormatter: PgFormatters.inr,
                                        icon: LucideIcons.landmark,
                                        accentColor: tokens.tableBillingColor,
                                      ),
                                    ),
                                    SizedBox(
                                      width: tileWidth,
                                      child: PgStatTile(
                                        label: 'Voided Bills',
                                        value: '$voidedCount',
                                        icon: LucideIcons.ban,
                                        accentColor: tokens.danger,
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: AppSpacing.lg),
                            PgSearchField(
                              controller: _searchController,
                              focusNode: _searchFocusNode,
                              hintText:
                                  'Search bill #, item, table, customer, phone... (F4)',
                              onChanged: (v) =>
                                  setState(() => _searchQuery = v),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  for (final range in _DateRangeFilter.values) ...[
                                    _LedgerChip(
                                      label: range.label,
                                      selected: _dateFilter == range,
                                      onTap: () =>
                                          setState(() => _dateFilter = range),
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                  ],
                                  const _ChipDivider(),
                                  const SizedBox(width: AppSpacing.sm),
                                  _LedgerChip(
                                    label: 'All Types',
                                    selected: _orderTypeFilter == null,
                                    onTap: () =>
                                        setState(() => _orderTypeFilter = null),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  for (final type in OrderType.values) ...[
                                    _LedgerChip(
                                      label: type.label,
                                      selected: _orderTypeFilter == type,
                                      onTap: () => setState(
                                        () => _orderTypeFilter =
                                            _orderTypeFilter == type
                                                ? null
                                                : type,
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                  ],
                                  const _ChipDivider(),
                                  const SizedBox(width: AppSpacing.sm),
                                  _LedgerChip(
                                    label: 'All Modes',
                                    selected: _paymentModeFilter == null,
                                    onTap: () => setState(
                                      () => _paymentModeFilter = null,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  for (final mode in PaymentMode.values) ...[
                                    _LedgerChip(
                                      label: mode.label,
                                      selected: _paymentModeFilter == mode,
                                      onTap: () => setState(
                                        () => _paymentModeFilter =
                                            _paymentModeFilter == mode
                                                ? null
                                                : mode,
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                  ],
                                  const _ChipDivider(),
                                  const SizedBox(width: AppSpacing.sm),
                                  for (final tax in _GstFilter.values) ...[
                                    _LedgerChip(
                                      label: tax.label,
                                      selected: _gstFilter == tax,
                                      onTap: () =>
                                          setState(() => _gstFilter = tax),
                                    ),
                                    if (tax != _GstFilter.values.last)
                                      const SizedBox(width: AppSpacing.sm),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (filtered.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: PgEmptyState(
                          icon: LucideIcons.receiptText,
                          title: allBills.isEmpty
                              ? 'No bills recorded yet'
                              : 'No bills match your filters',
                          message: allBills.isEmpty
                              ? 'Settle a table, generate a direct bill, or click New Bill to create one.'
                              : 'Reset filters to inspect all invoices.',
                          actionLabel: allBills.isEmpty
                              ? (canManageBills ? 'Create Bill' : null)
                              : 'Reset Filters',
                          onAction: allBills.isEmpty
                              ? (canManageBills ? _handleCreateBill : null)
                              : () => setState(() {
                                  _dateFilter = _DateRangeFilter.all;
                                  _orderTypeFilter = null;
                                  _paymentModeFilter = null;
                                  _gstFilter = _GstFilter.all;
                                  _searchController.clear();
                                  _searchQuery = '';
                                }),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: pagePad,
                        sliver: SliverList.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) => SizedBox(height: gap),
                          itemBuilder: (context, index) {
                            final bill = filtered[index];
                            final isSelected =
                                isSplit && selectedBill?.id == bill.id;
                            return _BillLedgerCard(
                              bill: bill,
                              isSelected: isSelected,
                              canEdit: canManageBills && !bill.isVoided,
                              canVoid: canVoid,
                              canDelete: canDelete,
                              onTap: () {
                                setState(() => _selectedBillId = bill.id);
                                if (!isSplit) {
                                  unawaited(
                                    showReceiptPreviewDialog(
                                      context,
                                      bill: bill,
                                      config: config,
                                    ),
                                  );
                                }
                              },
                              onReprint: () => unawaited(
                                showReceiptPreviewDialog(
                                  context,
                                  bill: bill,
                                  config: config,
                                ),
                              ),
                              onEdit: () => unawaited(_handleEditBill(bill)),
                              onVoid: () => unawaited(_handleVoidBill(bill)),
                              onDelete: () => unawaited(_handleDeleteBill(bill)),
                            );
                          },
                        ),
                      ),
                  ],
                );

                if (!isSplit) {
                  return PgContentContainer(
                    maxWidth: 1440,
                    padding: EdgeInsets.zero,
                    child: ledgerContent,
                  );
                }

                return Row(
                  children: [
                    Expanded(flex: 7, child: ledgerContent),
                    Container(width: 1, color: tokens.hairlineBorder),
                    Expanded(
                      flex: 4,
                      child: _BillPreviewSidePane(
                        bill: selectedBill,
                        config: config,
                        paperSize: _previewPaperSize,
                        canEdit:
                            canManageBills &&
                            selectedBill != null &&
                            !selectedBill.isVoided,
                        canDelete: canDelete && selectedBill != null,
                        onPaperSizeChanged: (s) =>
                            setState(() => _previewPaperSize = s),
                        onPrint: selectedBill == null
                            ? null
                            : () => _printBillDirectly(selectedBill, config),
                        onFullPreview: selectedBill == null
                            ? null
                            : () => showReceiptPreviewDialog(
                                context,
                                bill: selectedBill,
                                config: config,
                              ),
                        onEdit: selectedBill == null
                            ? null
                            : () => _handleEditBill(selectedBill),
                        onDelete: selectedBill == null
                            ? null
                            : () => _handleDeleteBill(selectedBill),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _BillPreviewSidePane extends StatelessWidget {
  const _BillPreviewSidePane({
    required this.bill,
    required this.config,
    required this.paperSize,
    required this.canEdit,
    required this.canDelete,
    required this.onPaperSizeChanged,
    this.onPrint,
    this.onFullPreview,
    this.onEdit,
    this.onDelete,
  });

  final BillModel? bill;
  final RestaurantConfig config;
  final PrinterPaperSize paperSize;
  final bool canEdit;
  final bool canDelete;
  final ValueChanged<PrinterPaperSize> onPaperSizeChanged;
  final VoidCallback? onPrint;
  final VoidCallback? onFullPreview;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return ColoredBox(
      color: tokens.surfaceLow,
      child: bill == null
          ? const PgEmptyState(
              icon: LucideIcons.fileText,
              title: 'Select a Bill',
              message:
                  'Choose any invoice from the ledger to inspect full bill details and print.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            LucideIcons.printer,
                            size: 16,
                            color: tokens.primary,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              'Bill Display • ${bill!.billNumber}',
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.h3.copyWith(
                                color: tokens.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.xs + 2,
                        runSpacing: AppSpacing.xs,
                        children: [
                          for (final size in PrinterPaperSize.values)
                            _LedgerChip(
                              label: size == PrinterPaperSize.mm58
                                  ? '58mm'
                                  : size == PrinterPaperSize.mm80
                                  ? '80mm'
                                  : 'A4',
                              selected: paperSize == size,
                              onTap: () => onPaperSizeChanged(size),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Divider(),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Center(
                      child: ReceiptPaperPreview(
                        bill: bill!,
                        config: config,
                        paperSize: paperSize,
                      ),
                    ),
                  ),
                ),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PgButton(
                        label: 'Print Bill (${paperSize.wireValue.toUpperCase()})',
                        icon: LucideIcons.printer,
                        expand: true,
                        onPressed: onPrint,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.xs + 2,
                        runSpacing: AppSpacing.xs + 2,
                        children: [
                          PgButton(
                            label: 'Full Preview',
                            icon: LucideIcons.maximize2,
                            variant: PgButtonVariant.outline,
                            compact: true,
                            onPressed: onFullPreview,
                          ),
                          if (canEdit)
                            PgButton(
                              label: 'Edit',
                              icon: LucideIcons.pencil,
                              variant: PgButtonVariant.outline,
                              compact: true,
                              onPressed: onEdit,
                            ),
                          if (canDelete)
                            PgButton(
                              label: 'Delete',
                              icon: LucideIcons.trash2,
                              variant: PgButtonVariant.danger,
                              compact: true,
                              onPressed: onDelete,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _BillLedgerCard extends StatelessWidget {
  const _BillLedgerCard({
    required this.bill,
    required this.isSelected,
    required this.canEdit,
    required this.canVoid,
    required this.canDelete,
    required this.onTap,
    required this.onReprint,
    required this.onEdit,
    required this.onVoid,
    required this.onDelete,
  });

  final BillModel bill;
  final bool isSelected;
  final bool canEdit;
  final bool canVoid;
  final bool canDelete;
  final VoidCallback onTap;
  final VoidCallback onReprint;
  final VoidCallback onEdit;
  final VoidCallback onVoid;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final activeItems = bill.items.where((i) => !i.isVoided).toList();
    final itemCount = activeItems.fold<int>(0, (s, i) => s + i.qty);

    return PgCard(
      onTap: onTap,
      borderColor: bill.isVoided
          ? tokens.danger.withValues(alpha: 0.45)
          : (isSelected ? tokens.primary : null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    bill.billNumber,
                    style: AppTextStyles.monoMedium.copyWith(
                      color: bill.isVoided
                          ? tokens.danger
                          : tokens.textPrimary,
                      decoration: bill.isVoided
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                  PgBadge(
                    label: bill.tableCode != null && bill.tableCode!.isNotEmpty
                        ? '${bill.orderType.label} • ${bill.tableCode}'
                        : bill.orderType.label,
                    tone: bill.orderType == OrderType.table
                        ? PgBadgeTone.brand
                        : PgBadgeTone.neutral,
                  ),
                  PgBadge(
                    label: bill.paymentMode.label,
                    tone: PgBadgeTone.success,
                  ),
                  PgBadge(
                    label: bill.gstEnabled ? 'GST' : 'Non-GST',
                    tone: bill.gstEnabled
                        ? PgBadgeTone.brand
                        : PgBadgeTone.warning,
                  ),
                  if (bill.isVoided)
                    const PgBadge(
                      label: 'VOIDED',
                      tone: PgBadgeTone.danger,
                      showDot: true,
                    ),
                ],
              ),
              Text(
                PgFormatters.inr(bill.grandTotal),
                style: AppTextStyles.monoLarge.copyWith(
                  color: bill.isVoided ? tokens.textMuted : tokens.textPrimary,
                  decoration: bill.isVoided ? TextDecoration.lineThrough : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.lg,
            runSpacing: AppSpacing.xs,
            children: [
              Text(
                PgFormatters.dateTime(bill.createdAt),
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.textMuted,
                ),
              ),
              Text(
                '$itemCount item${itemCount == 1 ? '' : 's'}',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
              Text(
                'Cashier: ${bill.createdByName}',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
              if (bill.customerName.trim().isNotEmpty)
                Text(
                  'Guest: ${bill.customerName}'
                  '${bill.customerPhone.isNotEmpty ? ' (${bill.customerPhone})' : ''}',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              if (bill.paymentMode == PaymentMode.cash &&
                  bill.cashReceived > 0)
                Text(
                  'Cash: ${PgFormatters.inr(bill.cashReceived)} • Change: ${PgFormatters.inr(bill.changeDue)}',
                  style: AppTextStyles.monoSmall.copyWith(
                    color: tokens.textMuted,
                  ),
                ),
              if (bill.paymentMode == PaymentMode.split &&
                  bill.paymentBreakdown.isNotEmpty)
                Text(
                  bill.paymentBreakdown.entries
                      .where((e) => e.value > 0)
                      .map((e) => '${e.key.toUpperCase()} ${PgFormatters.inr(e.value)}')
                      .join(' · '),
                  style: AppTextStyles.monoSmall.copyWith(
                    color: tokens.textMuted,
                  ),
                ),
            ],
          ),
          // Full ordered items table inside every bill card
          if (activeItems.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm + 2),
            Container(
              padding: const EdgeInsets.all(AppSpacing.sm + 2),
              decoration: BoxDecoration(
                color: tokens.surfaceLow,
                borderRadius: AppRadius.controlBorder,
                border: Border.all(
                  color: tokens.hairlineBorder.withValues(alpha: 0.7),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final item in activeItems) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          PgVegIndicator(
                            dietaryType: item.dietaryType,
                            size: 11,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${item.qty}× ${item.name}'
                              '${item.variantName != null && item.variantName!.isNotEmpty ? ' (${item.variantName})' : ''}',
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.textPrimary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '@ ${PgFormatters.inr(item.effectiveUnitPrice, trimZeroDecimals: true)}'
                            '${bill.gstEnabled ? ' • ${item.gstPercent.toStringAsFixed(0)}%' : ''}',
                            style: AppTextStyles.monoSmall.copyWith(
                              fontSize: 10.5,
                              color: tokens.textMuted,
                            ),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 72,
                            child: Text(
                              PgFormatters.inr(item.lineSubtotal),
                              textAlign: TextAlign.right,
                              style: AppTextStyles.monoSmall.copyWith(
                                color: tokens.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const Divider(height: 12),
                  Wrap(
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.xs,
                    alignment: WrapAlignment.end,
                    children: [
                      Text(
                        'Sub: ${PgFormatters.inr(bill.subtotal)}',
                        style: AppTextStyles.monoSmall.copyWith(
                          fontSize: 11,
                          color: tokens.textSecondary,
                        ),
                      ),
                      if (bill.discountAmount > 0)
                        Text(
                          'Disc: -${PgFormatters.inr(bill.discountAmount)}',
                          style: AppTextStyles.monoSmall.copyWith(
                            fontSize: 11,
                            color: tokens.primary,
                          ),
                        ),
                      if (bill.gstEnabled) ...[
                        Text(
                          'CGST: ${PgFormatters.inr(bill.cgstAmount)}',
                          style: AppTextStyles.monoSmall.copyWith(
                            fontSize: 11,
                            color: tokens.textMuted,
                          ),
                        ),
                        Text(
                          'SGST: ${PgFormatters.inr(bill.sgstAmount)}',
                          style: AppTextStyles.monoSmall.copyWith(
                            fontSize: 11,
                            color: tokens.textMuted,
                          ),
                        ),
                      ],
                      Text(
                        'Total: ${PgFormatters.inr(bill.grandTotal)}',
                        style: AppTextStyles.monoSmall.copyWith(
                          fontSize: 11.5,
                          color: tokens.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (bill.notes.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs + 2),
            Text(
              'Note: ${bill.notes.trim()}',
              style: AppTextStyles.caption.copyWith(
                color: tokens.textSecondary,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
          if (bill.isVoided && bill.voidReason.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs + 2,
              ),
              decoration: BoxDecoration(
                color: tokens.danger.withValues(
                  alpha: tokens.isDark ? 0.16 : 0.10,
                ),
                borderRadius: AppRadius.controlBorder,
                border: Border.all(
                  color: tokens.danger.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                'Void Reason: ${bill.voidReason}',
                style: AppTextStyles.caption.copyWith(color: tokens.danger),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.end,
            children: [
              PgButton(
                label: 'Print / Preview',
                icon: LucideIcons.printer,
                variant: PgButtonVariant.outline,
                compact: true,
                onPressed: onReprint,
              ),
              if (canEdit)
                PgButton(
                  key: ValueKey('bill_edit_${bill.id}'),
                  label: 'Edit',
                  icon: LucideIcons.pencil,
                  variant: PgButtonVariant.outline,
                  compact: true,
                  onPressed: onEdit,
                ),
              if (canVoid && !bill.isVoided)
                PgButton(
                  label: 'Void Bill',
                  icon: LucideIcons.ban,
                  variant: PgButtonVariant.danger,
                  compact: true,
                  onPressed: onVoid,
                ),
              if (canDelete)
                PgButton(
                  key: ValueKey('bill_delete_${bill.id}'),
                  label: 'Delete',
                  icon: LucideIcons.trash2,
                  variant: PgButtonVariant.danger,
                  compact: true,
                  onPressed: onDelete,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LedgerChip extends StatelessWidget {
  const _LedgerChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final FutureOr<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PgAsyncInkWell(
      borderRadius: AppRadius.pillBorder,
      onTap: onTap,
      showProgressBar: false,
      child: Container(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? tokens.primary : tokens.surfaceHigh,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected ? tokens.primary : tokens.hairlineBorder,
          ),
        ),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            color: selected ? tokens.onPrimary : tokens.textSecondary,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _ChipDivider extends StatelessWidget {
  const _ChipDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 22,
      color: context.pgTokens.hairlineBorder,
    );
  }
}
