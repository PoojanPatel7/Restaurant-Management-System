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

enum _BillViewMode {
  table('Table'),
  cards('Cards');

  const _BillViewMode(this.label);
  final String label;
}

class _FocusLedgerSearchIntent extends Intent {
  const _FocusLedgerSearchIntent();
}

/// Filterable bills ledger styled with Apple HIG Light & Dark clarity:
/// borderless header, compact equal-height summary strip, clean segmented
/// date control + popup filter pills, calm invoice cards, and a macOS-style
/// live print preview inspector on desktop.
class BillsHistoryScreen extends ConsumerStatefulWidget {
  const BillsHistoryScreen({super.key});

  @override
  ConsumerState<BillsHistoryScreen> createState() => _BillsHistoryScreenState();
}

class _BillsHistoryScreenState extends ConsumerState<BillsHistoryScreen> {
  static const int _pageSize = 10;

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  _DateRangeFilter _dateFilter = _DateRangeFilter.all;
  OrderType? _orderTypeFilter;
  PaymentMode? _paymentModeFilter;
  _GstFilter _gstFilter = _GstFilter.all;
  _BillViewMode _viewMode = _BillViewMode.table;
  int _visibleBillLimit = _pageSize;
  String? _expandedCardBillId;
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

  bool get _hasActiveFilters =>
      _dateFilter != _DateRangeFilter.all ||
      _orderTypeFilter != null ||
      _paymentModeFilter != null ||
      _gstFilter != _GstFilter.all ||
      _searchQuery.trim().isNotEmpty;

  void _resetPagination() {
    _visibleBillLimit = _pageSize;
  }

  void _resetFilters() {
    setState(() {
      _dateFilter = _DateRangeFilter.all;
      _orderTypeFilter = null;
      _paymentModeFilter = null;
      _gstFilter = _GstFilter.all;
      _searchController.clear();
      _searchQuery = '';
      _resetPagination();
    });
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
      setState(() {
        _selectedBillId = created.id;
        _expandedCardBillId = created.id;
      });
      PgToast.success(
        context,
        'Created ${created.billNumber} (${PgFormatters.inr(created.grandTotal)})',
        dedupeKey: 'bill_create_${created.id}',
      );
    }
  }

  Future<void> _handleEditBill(BillModel bill) async {
    if (bill.isVoided) {
      PgToast.warning(context, 'Voided bills are immutable and cannot be edited.');
      return;
    }
    if (ref.read(cloudStatusProvider).isPaired) {
      PgToast.warning(
        context,
        'Cloud invoices are immutable once issued. Void the bill with a reason instead.',
      );
      return;
    }
    final updated = await showBillFormDialog(context, existing: bill);
    if (updated != null && mounted) {
      setState(() {
        _selectedBillId = updated.id;
        _expandedCardBillId = updated.id;
      });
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
    } on SyncMutationException catch (e) {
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
      if (_selectedBillId == bill.id || _expandedCardBillId == bill.id) {
        setState(() {
          if (_selectedBillId == bill.id) _selectedBillId = null;
          if (_expandedCardBillId == bill.id) _expandedCardBillId = null;
        });
      }
      PgToast.success(
        context,
        'Deleted ${bill.billNumber}.',
        dedupeKey: 'bill_del_${bill.id}',
      );
    } on SyncMutationException catch (e) {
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

    final isCloudPaired = ref.watch(cloudStatusProvider).isPaired;
    final canManageBills =
        !isCloudPaired &&
        (user.role == UserRole.admin ||
            user.role == UserRole.manager ||
            user.role == UserRole.cashier ||
            user.permissions.canMakeDirectBill);
    final canVoid =
        user.role == UserRole.admin || user.permissions.canVoidItem;
    final canDelete =
        !isCloudPaired &&
        (user.role == UserRole.admin ||
            user.role == UserRole.manager ||
            user.permissions.canVoidItem);

    final filtered = _applyFilters(allBills);
    final activeBills = filtered.where((b) => !b.isVoided).toList();
    final voidedCount = filtered.where((b) => b.isVoided).length;
    final totalSales = PgFormatters.roundMoney(
      activeBills.fold<double>(0, (s, b) => s + b.grandTotal),
    );
    final totalGst = PgFormatters.roundMoney(
      activeBills.fold<double>(0, (s, b) => s + b.totalTax),
    );

    final visibleBills = filtered
        .take(_visibleBillLimit)
        .toList(growable: false);
    final hasMoreBills = filtered.length > visibleBills.length;
    final remainingBills = filtered.length - visibleBills.length;
    final nextLoadCount = remainingBills > _pageSize
        ? _pageSize
        : remainingBills;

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
                final isCompact = viewportConstraints.maxWidth < 640;

                final ledgerContent = CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          pagePad.left,
                          pagePad.top,
                          pagePad.right,
                          AppSpacing.sm,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // 1. Calm borderless Apple page header
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Bills',
                                        style: AppTextStyles.display.copyWith(
                                          color: tokens.textPrimary,
                                          fontSize: isCompact ? 22 : 26,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: -0.6,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        filtered.isEmpty
                                            ? 'Invoices, tax summary & receipt printing'
                                            : hasMoreBills
                                            ? 'Showing ${visibleBills.length} of ${filtered.length} invoices · ${activeBills.length} active · ${PgFormatters.inr(totalSales, trimZeroDecimals: true)}'
                                            : '${filtered.length} invoice${filtered.length == 1 ? '' : 's'} shown · ${activeBills.length} active · ${PgFormatters.inr(totalSales, trimZeroDecimals: true)}',
                                        style: AppTextStyles.caption.copyWith(
                                          color: tokens.textSecondary,
                                          fontSize: 13,
                                          fontFeatures: AppTextStyles.tabular,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                                if (canManageBills) ...[
                                  const SizedBox(width: AppSpacing.md),
                                  PgButton(
                                    key: const ValueKey('bills_create_btn'),
                                    label: 'New Bill',
                                    icon: LucideIcons.plus,
                                    compact: isCompact,
                                    onPressed: () =>
                                        unawaited(_handleCreateBill()),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: AppSpacing.lg),

                            // 2. Compact equal-height summary strip
                            _BillsSummaryStrip(
                              totalSales: totalSales,
                              activeCount: activeBills.length,
                              totalGst: totalGst,
                              voidedCount: voidedCount,
                              gap: gap,
                              wide: viewportConstraints.maxWidth >= 700,
                            ),
                            const SizedBox(height: AppSpacing.lg),

                            // 3. Clean Search + Date Segmented Control + Dropdown Filters + View Toggle
                            if (viewportConstraints.maxWidth >= 760)
                              Row(
                                children: [
                                  Expanded(
                                    child: PgSearchField(
                                      controller: _searchController,
                                      focusNode: _searchFocusNode,
                                      hintText:
                                          'Search bill #, dish, table, guest... (F4)',
                                      onChanged: (v) => setState(() {
                                        _searchQuery = v;
                                        _resetPagination();
                                      }),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.md),
                                  SizedBox(
                                    width: 248,
                                    child: _AppleSegmentedControl<
                                      _DateRangeFilter
                                    >(
                                      values: _DateRangeFilter.values,
                                      selected: _dateFilter,
                                      labelOf: (v) => v.label,
                                      onSelected: (v) => setState(() {
                                        _dateFilter = v;
                                        _resetPagination();
                                      }),
                                    ),
                                  ),
                                ],
                              )
                            else ...[
                              PgSearchField(
                                controller: _searchController,
                                focusNode: _searchFocusNode,
                                hintText:
                                    'Search bill #, dish, table, guest...',
                                onChanged: (v) => setState(() {
                                  _searchQuery = v;
                                  _resetPagination();
                                }),
                              ),
                              const SizedBox(height: AppSpacing.sm + 2),
                              _AppleSegmentedControl<_DateRangeFilter>(
                                values: _DateRangeFilter.values,
                                selected: _dateFilter,
                                labelOf: (v) => v.label,
                                onSelected: (v) => setState(() {
                                  _dateFilter = v;
                                  _resetPagination();
                                }),
                              ),
                            ],
                            const SizedBox(height: AppSpacing.sm + 4),
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.sm,
                              children: [
                                Wrap(
                                  spacing: AppSpacing.sm,
                                  runSpacing: AppSpacing.sm,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    _FilterDropdownPill<OrderType?>(
                                      label:
                                          _orderTypeFilter?.label ??
                                          'All Types',
                                      icon: LucideIcons.utensils,
                                      isActive: _orderTypeFilter != null,
                                      items: [
                                        const _FilterOption<OrderType?>(
                                          value: null,
                                          label: 'All Types',
                                        ),
                                        for (final type in OrderType.values)
                                          _FilterOption<OrderType?>(
                                            value: type,
                                            label: type.label,
                                          ),
                                      ],
                                      selected: _orderTypeFilter,
                                      onSelected: (v) => setState(() {
                                        _orderTypeFilter = v;
                                        _resetPagination();
                                      }),
                                    ),
                                    _FilterDropdownPill<PaymentMode?>(
                                      label:
                                          _paymentModeFilter?.label ??
                                          'All Payments',
                                      icon: LucideIcons.creditCard,
                                      isActive: _paymentModeFilter != null,
                                      items: [
                                        const _FilterOption<PaymentMode?>(
                                          value: null,
                                          label: 'All Payments',
                                        ),
                                        for (final mode in PaymentMode.values)
                                          _FilterOption<PaymentMode?>(
                                            value: mode,
                                            label: mode.label,
                                          ),
                                      ],
                                      selected: _paymentModeFilter,
                                      onSelected: (v) => setState(() {
                                        _paymentModeFilter = v;
                                        _resetPagination();
                                      }),
                                    ),
                                    _FilterDropdownPill<_GstFilter>(
                                      label: _gstFilter.label,
                                      icon: LucideIcons.percent,
                                      isActive: _gstFilter != _GstFilter.all,
                                      items: [
                                        for (final tax in _GstFilter.values)
                                          _FilterOption<_GstFilter>(
                                            value: tax,
                                            label: tax.label,
                                          ),
                                      ],
                                      selected: _gstFilter,
                                      onSelected: (v) => setState(() {
                                        _gstFilter = v;
                                        _resetPagination();
                                      }),
                                    ),
                                    if (_hasActiveFilters)
                                      PgAsyncInkWell(
                                        onTap: _resetFilters,
                                        borderRadius: AppRadius.pillBorder,
                                        showProgressBar: false,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 7,
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                LucideIcons.rotateCcw,
                                                size: 13,
                                                color: tokens.primary,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                'Reset',
                                                style: AppTextStyles.caption
                                                    .copyWith(
                                                      color: tokens.primary,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                _BillViewModeToggle(
                                  selected: _viewMode,
                                  onChanged: (mode) =>
                                      setState(() => _viewMode = mode),
                                ),
                              ],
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
                              ? 'Settle a table, generate a direct bill, or tap New Bill to create one.'
                              : 'Reset filters to inspect all invoices.',
                          actionLabel: allBills.isEmpty
                              ? (canManageBills ? 'Create Bill' : null)
                              : 'Reset Filters',
                          onAction: allBills.isEmpty
                              ? (canManageBills ? _handleCreateBill : null)
                              : _resetFilters,
                        ),
                      )
                    else ...[
                      if (_viewMode == _BillViewMode.table)
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            pagePad.left,
                            AppSpacing.sm,
                            pagePad.right,
                            AppSpacing.sm,
                          ),
                          sliver: SliverToBoxAdapter(
                            child: _BillsTableCard(
                              bills: visibleBills,
                              selectedBillId: isSplit ? selectedBill?.id : null,
                              canManageBills: canManageBills,
                              canVoid: canVoid,
                              canDelete: canDelete,
                              onSelectBill: (bill) {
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
                              onReprint: (bill) => unawaited(
                                showReceiptPreviewDialog(
                                  context,
                                  bill: bill,
                                  config: config,
                                ),
                              ),
                              onEdit: (bill) =>
                                  unawaited(_handleEditBill(bill)),
                              onVoid: (bill) =>
                                  unawaited(_handleVoidBill(bill)),
                              onDelete: (bill) =>
                                  unawaited(_handleDeleteBill(bill)),
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            pagePad.left,
                            AppSpacing.sm,
                            pagePad.right,
                            AppSpacing.sm,
                          ),
                          sliver: SliverList.separated(
                            itemCount: visibleBills.length,
                            separatorBuilder: (_, _) => SizedBox(height: gap),
                            itemBuilder: (context, index) {
                              final bill = visibleBills[index];
                              final isExpanded = _expandedCardBillId == bill.id;
                              final isSelected =
                                  isExpanded ||
                                  (isSplit && selectedBill?.id == bill.id);
                              return _BillLedgerCard(
                                bill: bill,
                                isSelected: isSelected,
                                isExpanded: isExpanded,
                                canEdit: canManageBills && !bill.isVoided,
                                canVoid: canVoid,
                                canDelete: canDelete && !bill.isVoided,
                                onTap: () {
                                  setState(() {
                                    _selectedBillId = bill.id;
                                    _expandedCardBillId = isExpanded
                                        ? null
                                        : bill.id;
                                  });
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
                                onDelete: () =>
                                    unawaited(_handleDeleteBill(bill)),
                              );
                            },
                          ),
                        ),
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          pagePad.left,
                          AppSpacing.sm,
                          pagePad.right,
                          pagePad.bottom + AppSpacing.md,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: _BillsPaginationFooter(
                            shownCount: visibleBills.length,
                            totalCount: filtered.length,
                            pageSize: _pageSize,
                            nextLoadCount: nextLoadCount,
                            onLoadMore: () => setState(
                              () => _visibleBillLimit += _pageSize,
                            ),
                            onShowAll: () => setState(
                              () => _visibleBillLimit = filtered.length,
                            ),
                            onShowLess: () => setState(
                              () => _visibleBillLimit = _pageSize,
                            ),
                          ),
                        ),
                      ),
                    ],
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
                    Container(width: 1, color: tokens.border),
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
                        canDelete:
                            canDelete &&
                            selectedBill != null &&
                            !selectedBill.isVoided,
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

class _BillsSummaryStrip extends StatelessWidget {
  const _BillsSummaryStrip({
    required this.totalSales,
    required this.activeCount,
    required this.totalGst,
    required this.voidedCount,
    required this.gap,
    required this.wide,
  });

  final double totalSales;
  final int activeCount;
  final double totalGst;
  final int voidedCount;
  final double gap;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    final cards = <Widget>[
      _CompactBillStatCard(
        label: 'Active Revenue',
        value: PgFormatters.inr(totalSales, trimZeroDecimals: true),
        icon: LucideIcons.indianRupee,
        accent: tokens.success,
      ),
      _CompactBillStatCard(
        label: 'Active Bills',
        value: '$activeCount',
        icon: LucideIcons.receipt,
        accent: tokens.primary,
      ),
      _CompactBillStatCard(
        label: 'GST Collected',
        value: PgFormatters.inr(totalGst, trimZeroDecimals: true),
        icon: LucideIcons.landmark,
        accent: tokens.tableBillingColor,
      ),
      _CompactBillStatCard(
        label: 'Voided',
        value: '$voidedCount',
        icon: LucideIcons.ban,
        accent: voidedCount > 0 ? tokens.danger : tokens.textMuted,
      ),
    ];

    if (wide) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              Expanded(child: cards[i]),
              if (i < cards.length - 1) SizedBox(width: gap),
            ],
          ],
        ),
      );
    }

    return Column(
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: cards[0]),
              SizedBox(width: gap),
              Expanded(child: cards[1]),
            ],
          ),
        ),
        SizedBox(height: gap),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: cards[2]),
              SizedBox(width: gap),
              Expanded(child: cards[3]),
            ],
          ),
        ),
      ],
    );
  }
}

class _CompactBillStatCard extends StatelessWidget {
  const _CompactBillStatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PgCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md + 2,
        vertical: AppSpacing.md,
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 16, color: accent),
          ),
          const SizedBox(width: AppSpacing.sm + 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                    fontSize: 11.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 1),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: AppTextStyles.monoMedium.copyWith(
                      color: tokens.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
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
                  'Choose any invoice from the list to preview and print.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Inspector header
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.lg,
                    AppSpacing.lg,
                    AppSpacing.md,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  bill!.billNumber,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.h2.copyWith(
                                    color: tokens.textPrimary,
                                    fontFeatures: AppTextStyles.tabular,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  PgFormatters.dateTime(bill!.createdAt),
                                  style: AppTextStyles.caption.copyWith(
                                    color: tokens.textSecondary,
                                    fontFeatures: AppTextStyles.tabular,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          PgBadge(
                            label: bill!.isVoided
                                ? 'VOIDED'
                                : 'Paid · ${bill!.paymentMode.label}',
                            tone: bill!.isVoided
                                ? PgBadgeTone.danger
                                : PgBadgeTone.success,
                            showDot: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _AppleSegmentedControl<PrinterPaperSize>(
                        values: PrinterPaperSize.values,
                        selected: paperSize,
                        labelOf: (size) => size == PrinterPaperSize.mm58
                            ? '58mm'
                            : size == PrinterPaperSize.mm80
                            ? '80mm'
                            : 'A4',
                        onSelected: onPaperSizeChanged,
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: tokens.border),
                // Calm receipt preview stage
                Expanded(
                  child: ColoredBox(
                    color: tokens.canvas,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(AppSpacing.xl),
                      child: Center(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: tokens.isDark ? 0.45 : 0.10,
                                ),
                                blurRadius: 20,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: ReceiptPaperPreview(
                              bill: bill!,
                              config: config,
                              paperSize: paperSize,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Divider(height: 1, color: tokens.border),
                // Clean pinned inspector action dock
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PgButton(
                        label:
                            'Print Bill (${paperSize.wireValue.toUpperCase()})',
                        icon: LucideIcons.printer,
                        expand: true,
                        onPressed: onPrint,
                      ),
                      const SizedBox(height: AppSpacing.sm + 2),
                      Row(
                        children: [
                          Expanded(
                            child: PgButton(
                              label: 'Preview',
                              icon: LucideIcons.maximize2,
                              variant: PgButtonVariant.outline,
                              compact: true,
                              onPressed: onFullPreview,
                            ),
                          ),
                          if (canEdit) ...[
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: PgButton(
                                label: 'Edit',
                                icon: LucideIcons.pencil,
                                variant: PgButtonVariant.outline,
                                compact: true,
                                onPressed: onEdit,
                              ),
                            ),
                          ],
                          if (canDelete) ...[
                            const SizedBox(width: AppSpacing.sm),
                            _SubtleIconActionButton(
                              tooltip: 'Delete bill',
                              icon: LucideIcons.trash2,
                              color: tokens.danger,
                              onTap: onDelete,
                            ),
                          ],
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
    required this.isExpanded,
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
  final bool isExpanded;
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
    final channelLabel = bill.tableCode != null && bill.tableCode!.isNotEmpty
        ? '${bill.orderType.label} · ${bill.tableCode}'
        : bill.orderType.label;

    final firstItemPreview = activeItems.isEmpty
        ? null
        : (activeItems.length == 1
              ? '${activeItems.first.qty}× ${activeItems.first.name}'
              : '${activeItems.first.qty}× ${activeItems.first.name} +${activeItems.length - 1} more');

    final compactMetaParts = <String>[
      PgFormatters.dateTime(bill.createdAt),
      '$itemCount item${itemCount == 1 ? '' : 's'}',
      if (bill.customerName.trim().isNotEmpty)
        bill.customerName.trim()
      else
        ?firstItemPreview,
    ];

    final fullMetaParts = <String>[
      'By ${bill.createdByName}',
      if (bill.customerName.trim().isNotEmpty)
        'Guest: ${bill.customerName.trim()}'
            '${bill.customerPhone.trim().isNotEmpty ? ' (${bill.customerPhone.trim()})' : ''}',
    ];

    return PgCard(
      onTap: onTap,
      isSelected: (isSelected || isExpanded) && !bill.isVoided,
      borderColor: bill.isVoided
          ? tokens.danger.withValues(alpha: 0.45)
          : (isExpanded || isSelected ? tokens.primary : null),
      padding: EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: isExpanded ? AppSpacing.lg : AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Always-visible compact summary header
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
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
                            fontWeight: FontWeight.w700,
                            decoration: bill.isVoided
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        PgBadge(
                          label: channelLabel,
                          tone: bill.orderType == OrderType.table
                              ? PgBadgeTone.brand
                              : PgBadgeTone.neutral,
                        ),
                        if (bill.isVoided)
                          const PgBadge(
                            label: 'VOIDED',
                            tone: PgBadgeTone.danger,
                            showDot: true,
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      compactMetaParts.join('  ·  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                        fontSize: 12,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    PgFormatters.inr(bill.grandTotal),
                    style: AppTextStyles.monoLarge.copyWith(
                      fontSize: isExpanded ? 20 : 17,
                      fontWeight: FontWeight.w700,
                      color: bill.isVoided
                          ? tokens.textMuted
                          : tokens.textPrimary,
                      decoration: bill.isVoided
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${bill.paymentMode.label} · ${bill.gstEnabled ? 'GST' : 'Non-GST'}',
                    style: AppTextStyles.caption.copyWith(
                      color: bill.isVoided
                          ? tokens.danger
                          : (bill.gstEnabled
                                ? tokens.success
                                : tokens.secondary),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: AppSpacing.sm),
              Icon(
                isExpanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                size: 16,
                color: isExpanded ? tokens.primary : tokens.textMuted,
              ),
            ],
          ),

          // Full info card — only mounted when this card is selected/expanded
          AnimatedSize(
            duration: PgMotion.duration(context, PgMotion.fast),
            curve: PgMotion.standardEasing,
            alignment: Alignment.topCenter,
            child: !isExpanded
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: AppSpacing.sm + 2),
                      Text(
                        fullMetaParts.join('  ·  '),
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                          fontSize: 12,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                      ),
                      if ((bill.paymentMode == PaymentMode.cash &&
                              bill.cashReceived > 0) ||
                          (bill.paymentMode == PaymentMode.split &&
                              bill.paymentBreakdown.isNotEmpty)) ...[
                        const SizedBox(height: AppSpacing.xs + 2),
                        Text(
                          bill.paymentMode == PaymentMode.cash
                              ? 'Cash Received: ${PgFormatters.inr(bill.cashReceived)}  ·  Change: ${PgFormatters.inr(bill.changeDue)}'
                              : bill.paymentBreakdown.entries
                                    .where((e) => e.value > 0)
                                    .map(
                                      (e) =>
                                          '${e.key.toUpperCase()} ${PgFormatters.inr(e.value)}',
                                    )
                                    .join('  ·  '),
                          style: AppTextStyles.monoSmall.copyWith(
                            fontSize: 11,
                            color: tokens.textMuted,
                          ),
                        ),
                      ],
                      if (activeItems.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.md),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.sm + 2,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.isDark
                                ? tokens.surfaceElevated.withValues(alpha: 0.45)
                                : tokens.canvas,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final item in activeItems)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 3,
                                  ),
                                  child: Row(
                                    children: [
                                      PgVegIndicator(
                                        dietaryType: item.dietaryType,
                                        size: 11,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${item.qty}× ${item.name}'
                                          '${item.variantName != null && item.variantName!.isNotEmpty ? ' (${item.variantName})' : ''}',
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTextStyles.caption.copyWith(
                                            color: tokens.textPrimary,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '@ ${PgFormatters.inr(item.effectiveUnitPrice, trimZeroDecimals: true)}'
                                        '${bill.gstEnabled ? ' · ${item.gstPercent.toStringAsFixed(0)}%' : ''}',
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
                                          style: AppTextStyles.monoSmall
                                              .copyWith(
                                                color: tokens.textPrimary,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                ),
                                child: Divider(height: 1, color: tokens.border),
                              ),
                              Wrap(
                                spacing: AppSpacing.md,
                                runSpacing: AppSpacing.xs,
                                alignment: WrapAlignment.end,
                                children: [
                                  Text(
                                    'Sub ${PgFormatters.inr(bill.subtotal)}',
                                    style: AppTextStyles.monoSmall.copyWith(
                                      fontSize: 11,
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                  if (bill.discountAmount > 0)
                                    Text(
                                      'Disc -${PgFormatters.inr(bill.discountAmount)}',
                                      style: AppTextStyles.monoSmall.copyWith(
                                        fontSize: 11,
                                        color: tokens.success,
                                      ),
                                    ),
                                  if (bill.gstEnabled) ...[
                                    Text(
                                      'CGST ${PgFormatters.inr(bill.cgstAmount)}',
                                      style: AppTextStyles.monoSmall.copyWith(
                                        fontSize: 11,
                                        color: tokens.textMuted,
                                      ),
                                    ),
                                    Text(
                                      'SGST ${PgFormatters.inr(bill.sgstAmount)}',
                                      style: AppTextStyles.monoSmall.copyWith(
                                        fontSize: 11,
                                        color: tokens.textMuted,
                                      ),
                                    ),
                                  ],
                                  Text(
                                    'Total ${PgFormatters.inr(bill.grandTotal)}',
                                    style: AppTextStyles.monoSmall.copyWith(
                                      fontSize: 11.5,
                                      color: tokens.textPrimary,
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
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          'Note: ${bill.notes.trim()}',
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textSecondary,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                      if (bill.isVoided &&
                          bill.voidReason.trim().isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.xs + 3,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.danger.withValues(
                              alpha: tokens.isDark ? 0.16 : 0.09,
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            'Void Reason: ${bill.voidReason}',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.danger,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      Divider(height: 1, color: tokens.border),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _CardInlineAction(
                            label: 'Print / Preview',
                            icon: LucideIcons.printer,
                            color: tokens.primary,
                            onTap: onReprint,
                          ),
                          if (canEdit)
                            _CardInlineAction(
                              key: ValueKey('bill_edit_${bill.id}'),
                              label: 'Edit',
                              icon: LucideIcons.pencil,
                              color: tokens.textPrimary,
                              onTap: onEdit,
                            ),
                          if (canVoid && !bill.isVoided)
                            _CardInlineAction(
                              label: 'Void Bill',
                              icon: LucideIcons.ban,
                              color: tokens.danger,
                              tinted: true,
                              onTap: onVoid,
                            ),
                          if (canDelete)
                            _CardInlineAction(
                              key: ValueKey('bill_delete_${bill.id}'),
                              label: 'Delete',
                              icon: LucideIcons.trash2,
                              color: tokens.danger,
                              tinted: true,
                              onTap: onDelete,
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

class _BillViewModeToggle extends StatelessWidget {
  const _BillViewModeToggle({required this.selected, required this.onChanged});

  final _BillViewMode selected;
  final ValueChanged<_BillViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.surfaceLowest,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildSegment(
            context,
            mode: _BillViewMode.table,
            key: const ValueKey('bills_view_table'),
            icon: LucideIcons.table,
            tokens: tokens,
          ),
          _buildSegment(
            context,
            mode: _BillViewMode.cards,
            key: const ValueKey('bills_view_cards'),
            icon: LucideIcons.layoutGrid,
            tokens: tokens,
          ),
        ],
      ),
    );
  }

  Widget _buildSegment(
    BuildContext context, {
    required _BillViewMode mode,
    required Key key,
    required IconData icon,
    required PgDesignTokens tokens,
  }) {
    final isActive = selected == mode;
    return PgAsyncInkWell(
      key: key,
      onTap: () => onChanged(mode),
      debounceCooldown: Duration.zero,
      borderRadius: BorderRadius.circular(8),
      showProgressBar: false,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        curve: PgMotion.standardEasing,
        constraints: const BoxConstraints(minHeight: 32),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: isActive
              ? (tokens.isDark ? tokens.surfaceElevated : tokens.surfaceCard)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: isActive
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: tokens.isDark ? 0.34 : 0.08,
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
            Icon(
              icon,
              size: 13.5,
              color: isActive ? tokens.textPrimary : tokens.textSecondary,
            ),
            const SizedBox(width: 5),
            Text(
              mode.label,
              style: AppTextStyles.caption.copyWith(
                color: isActive ? tokens.textPrimary : tokens.textSecondary,
                fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BillsTableCard extends StatelessWidget {
  const _BillsTableCard({
    required this.bills,
    required this.selectedBillId,
    required this.canManageBills,
    required this.canVoid,
    required this.canDelete,
    required this.onSelectBill,
    required this.onReprint,
    required this.onEdit,
    required this.onVoid,
    required this.onDelete,
  });

  final List<BillModel> bills;
  final String? selectedBillId;
  final bool canManageBills;
  final bool canVoid;
  final bool canDelete;
  final ValueChanged<BillModel> onSelectBill;
  final ValueChanged<BillModel> onReprint;
  final ValueChanged<BillModel> onEdit;
  final ValueChanged<BillModel> onVoid;
  final ValueChanged<BillModel> onDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    return PgCard(
      padding: EdgeInsets.zero,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 680;
          return ClipRRect(
            borderRadius: BorderRadius.circular(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Table header bar
                Container(
                  color: tokens.surfaceLow,
                  padding: EdgeInsets.symmetric(
                    horizontal: wide ? AppSpacing.lg : AppSpacing.md,
                    vertical: 10,
                  ),
                  child: wide
                      ? Row(
                          children: [
                            Expanded(
                              flex: 22,
                              child: _tableHeaderLabel('BILL #', tokens),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              flex: 32,
                              child: _tableHeaderLabel('GUEST & ITEMS', tokens),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              flex: 16,
                              child: _tableHeaderLabel('PAYMENT', tokens),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              flex: 15,
                              child: _tableHeaderLabel(
                                'TOTAL',
                                tokens,
                                align: TextAlign.right,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            SizedBox(
                              width: 132,
                              child: _tableHeaderLabel(
                                'ACTIONS',
                                tokens,
                                align: TextAlign.right,
                              ),
                            ),
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(
                              child: _tableHeaderLabel('INVOICE', tokens),
                            ),
                            _tableHeaderLabel(
                              'TOTAL',
                              tokens,
                              align: TextAlign.right,
                            ),
                          ],
                        ),
                ),
                Divider(height: 1, color: tokens.border),
                for (var i = 0; i < bills.length; i++) ...[
                  _BillTableRow(
                    bill: bills[i],
                    wide: wide,
                    isSelected: selectedBillId == bills[i].id,
                    canEdit: canManageBills && !bills[i].isVoided,
                    canVoid: canVoid && !bills[i].isVoided,
                    canDelete: canDelete && !bills[i].isVoided,
                    onTap: () => onSelectBill(bills[i]),
                    onReprint: () => onReprint(bills[i]),
                    onEdit: () => onEdit(bills[i]),
                    onVoid: () => onVoid(bills[i]),
                    onDelete: () => onDelete(bills[i]),
                  ),
                  if (i < bills.length - 1)
                    Divider(height: 1, color: tokens.border),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _tableHeaderLabel(
    String text,
    PgDesignTokens tokens, {
    TextAlign align = TextAlign.left,
  }) {
    return Text(
      text,
      textAlign: align,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTextStyles.label.copyWith(
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.6,
        color: tokens.textMuted,
      ),
    );
  }
}

class _BillTableRow extends StatefulWidget {
  const _BillTableRow({
    required this.bill,
    required this.wide,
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
  final bool wide;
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
  State<_BillTableRow> createState() => _BillTableRowState();
}

class _BillTableRowState extends State<_BillTableRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final bill = widget.bill;
    final activeItems = bill.items.where((i) => !i.isVoided).toList();
    final channelLabel = bill.tableCode != null && bill.tableCode!.isNotEmpty
        ? '${bill.orderType.label} · ${bill.tableCode}'
        : bill.orderType.label;
    final itemsSummary = activeItems.isEmpty
        ? 'No items'
        : (activeItems.length == 1
              ? '${activeItems.first.qty}× ${activeItems.first.name}'
              : '${activeItems.first.qty}× ${activeItems.first.name} +${activeItems.length - 1} more');
    final guestName = bill.customerName.trim();

    final rowBg = bill.isVoided
        ? (widget.isSelected
              ? tokens.danger.withValues(alpha: tokens.isDark ? 0.16 : 0.09)
              : (_hovered
                    ? tokens.danger.withValues(
                        alpha: tokens.isDark ? 0.10 : 0.05,
                      )
                    : Colors.transparent))
        : (widget.isSelected
              ? tokens.primaryTint
              : (_hovered ? tokens.surfaceHover : Colors.transparent));

    final actionButtons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _TableRowIconButton(
          tooltip: 'Print / Preview',
          icon: LucideIcons.printer,
          color: tokens.primary,
          onTap: widget.onReprint,
        ),
        if (widget.canEdit) ...[
          const SizedBox(width: 2),
          _TableRowIconButton(
            key: ValueKey('bill_edit_${bill.id}'),
            tooltip: 'Edit bill',
            icon: LucideIcons.pencil,
            color: tokens.textPrimary,
            onTap: widget.onEdit,
          ),
        ],
        if (widget.canVoid) ...[
          const SizedBox(width: 2),
          _TableRowIconButton(
            tooltip: 'Void bill',
            icon: LucideIcons.ban,
            color: tokens.danger,
            onTap: widget.onVoid,
          ),
        ],
        if (widget.canDelete) ...[
          const SizedBox(width: 2),
          _TableRowIconButton(
            key: ValueKey('bill_delete_${bill.id}'),
            tooltip: 'Delete bill',
            icon: LucideIcons.trash2,
            color: tokens.danger,
            onTap: widget.onDelete,
          ),
        ],
      ],
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.instant),
          color: rowBg,
          padding: EdgeInsets.symmetric(
            horizontal: widget.wide ? AppSpacing.lg : AppSpacing.md,
            vertical: widget.wide ? 12 : 11,
          ),
          child: widget.wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // BILL #
                    Expanded(
                      flex: 22,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  bill.billNumber,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.monoSmall.copyWith(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: bill.isVoided
                                        ? tokens.danger
                                        : tokens.textPrimary,
                                    decoration: bill.isVoided
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                              ),
                              if (bill.isVoided) ...[
                                const SizedBox(width: 6),
                                Text(
                                  'VOID',
                                  style: AppTextStyles.label.copyWith(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.danger,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$channelLabel · ${PgFormatters.dateTime(bill.createdAt)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11,
                              color: tokens.textSecondary,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    // GUEST & ITEMS
                    Expanded(
                      flex: 32,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (guestName.isNotEmpty)
                            Text(
                              guestName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.bodyMedium.copyWith(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.textPrimary,
                              ),
                            ),
                          Text(
                            itemsSummary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: guestName.isNotEmpty ? 11.5 : 12.5,
                              color: guestName.isNotEmpty
                                  ? tokens.textSecondary
                                  : tokens.textPrimary,
                              fontWeight: guestName.isNotEmpty
                                  ? FontWeight.w400
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    // PAYMENT
                    Expanded(
                      flex: 16,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            bill.paymentMode.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: tokens.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            bill.gstEnabled ? 'GST' : 'Non-GST',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: bill.isVoided
                                  ? tokens.danger
                                  : (bill.gstEnabled
                                        ? tokens.success
                                        : tokens.secondary),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    // TOTAL
                    Expanded(
                      flex: 15,
                      child: Text(
                        PgFormatters.inr(bill.grandTotal),
                        textAlign: TextAlign.right,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.mono.copyWith(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: bill.isVoided
                              ? tokens.textMuted
                              : tokens.textPrimary,
                          decoration: bill.isVoided
                              ? TextDecoration.lineThrough
                              : null,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    // ACTIONS
                    SizedBox(
                      width: 132,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: actionButtons,
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                bill.billNumber,
                                style: AppTextStyles.monoSmall.copyWith(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: bill.isVoided
                                      ? tokens.danger
                                      : tokens.textPrimary,
                                  decoration: bill.isVoided
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              Text(
                                '· $channelLabel',
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 11,
                                  color: tokens.textSecondary,
                                ),
                              ),
                              if (bill.isVoided)
                                Text(
                                  'VOID',
                                  style: AppTextStyles.label.copyWith(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.danger,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          PgFormatters.inr(bill.grandTotal),
                          style: AppTextStyles.mono.copyWith(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: bill.isVoided
                                ? tokens.textMuted
                                : tokens.textPrimary,
                            decoration: bill.isVoided
                                ? TextDecoration.lineThrough
                                : null,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Text(
                            [
                              PgFormatters.time(bill.createdAt),
                              if (guestName.isNotEmpty) guestName,
                              itemsSummary,
                            ].join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11.5,
                              color: tokens.textSecondary,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        actionButtons,
                      ],
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _TableRowIconButton extends StatelessWidget {
  const _TableRowIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: SizedBox(
          width: 30,
          height: 30,
          child: Center(child: Icon(icon, size: 14.5, color: color)),
        ),
      ),
    );
  }
}

class _BillsPaginationFooter extends StatelessWidget {
  const _BillsPaginationFooter({
    required this.shownCount,
    required this.totalCount,
    required this.pageSize,
    required this.nextLoadCount,
    required this.onLoadMore,
    required this.onShowAll,
    required this.onShowLess,
  });

  final int shownCount;
  final int totalCount;
  final int pageSize;
  final int nextLoadCount;
  final VoidCallback onLoadMore;
  final VoidCallback onShowAll;
  final VoidCallback onShowLess;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final hasMore = totalCount > shownCount;
    final canCollapse = !hasMore && totalCount > pageSize;

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.sm,
        children: [
          Text(
            'Showing $shownCount of $totalCount bill${totalCount == 1 ? '' : 's'}',
            style: AppTextStyles.caption.copyWith(
              color: tokens.textSecondary,
              fontSize: 12.5,
              fontFeatures: AppTextStyles.tabular,
            ),
          ),
          if (hasMore)
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                PgAsyncInkWell(
                  key: const ValueKey('bills_load_more_btn'),
                  onTap: onLoadMore,
                  debounceCooldown: Duration.zero,
                  borderRadius: AppRadius.pillBorder,
                  showProgressBar: false,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 34),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.primaryTint,
                      borderRadius: AppRadius.pillBorder,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.chevronDown,
                          size: 14,
                          color: tokens.primary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Load $nextLoadCount More',
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.primary,
                            fontWeight: FontWeight.w600,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                TextButton(
                  key: const ValueKey('bills_show_all_btn'),
                  onPressed: onShowAll,
                  child: Text(
                    'Show All',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            )
          else if (canCollapse)
            TextButton(
              onPressed: onShowLess,
              child: Text(
                'Show Less',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CardInlineAction extends StatelessWidget {
  const _CardInlineAction({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
    this.tinted = false,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final bool tinted;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PgAsyncInkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      showProgressBar: false,
      child: Container(
        constraints: const BoxConstraints(minHeight: 34),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: tinted
              ? color.withValues(alpha: tokens.isDark ? 0.14 : 0.08)
              : (tokens.isDark
                    ? tokens.surfaceElevated.withValues(alpha: 0.7)
                    : tokens.canvas),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: AppTextStyles.caption.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SubtleIconActionButton extends StatelessWidget {
  const _SubtleIconActionButton({
    required this.tooltip,
    required this.icon,
    required this.color,
    this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Tooltip(
      message: tooltip,
      child: PgAsyncInkWell(
        onTap: onTap,
        borderRadius: AppRadius.controlBorder,
        showProgressBar: false,
        child: Container(
          width: AppSpacing.minTouchTarget,
          height: AppSpacing.minTouchTarget,
          decoration: BoxDecoration(
            color: color.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
            borderRadius: AppRadius.controlBorder,
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 17, color: color),
        ),
      ),
    );
  }
}

class _AppleSegmentedControl<T> extends StatelessWidget {
  const _AppleSegmentedControl({
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
  });

  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.surfaceLowest,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        children: [
          for (final v in values)
            Expanded(
              child: PgAsyncInkWell(
                onTap: () => onSelected(v),
                debounceCooldown: Duration.zero,
                borderRadius: BorderRadius.circular(8),
                showProgressBar: false,
                child: AnimatedContainer(
                  duration: PgMotion.duration(context, PgMotion.fast),
                  curve: PgMotion.standardEasing,
                  constraints: const BoxConstraints(minHeight: 34),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: v == selected
                        ? (tokens.isDark
                              ? tokens.surfaceElevated
                              : tokens.surfaceCard)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: v == selected
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: tokens.isDark ? 0.34 : 0.08,
                              ),
                              blurRadius: 5,
                              offset: const Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    labelOf(v),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      color: v == selected
                          ? tokens.textPrimary
                          : tokens.textSecondary,
                      fontWeight: v == selected
                          ? FontWeight.w600
                          : FontWeight.w500,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FilterOption<T> {
  const _FilterOption({required this.value, required this.label});
  final T value;
  final String label;
}

class _FilterDropdownPill<T> extends StatelessWidget {
  const _FilterDropdownPill({
    required this.label,
    required this.icon,
    required this.isActive,
    required this.items,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final IconData icon;
  final bool isActive;
  final List<_FilterOption<T>> items;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final fg = isActive ? tokens.primary : tokens.textSecondary;
    final bg = isActive
        ? tokens.primaryTint
        : (tokens.isDark ? tokens.surfaceCard : tokens.surfaceCard);

    return PopupMenuButton<T>(
      tooltip: label,
      initialValue: selected,
      onSelected: onSelected,
      position: PopupMenuPosition.under,
      itemBuilder: (context) => [
        for (final opt in items)
          PopupMenuItem<T>(
            value: opt.value,
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  child: opt.value == selected
                      ? Icon(LucideIcons.check, size: 15, color: tokens.primary)
                      : null,
                ),
                const SizedBox(width: 6),
                Text(
                  opt.label,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: opt.value == selected
                        ? tokens.primary
                        : tokens.textPrimary,
                    fontWeight: opt.value == selected
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
      ],
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: isActive
                ? tokens.primary.withValues(alpha: 0.35)
                : tokens.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: fg),
            const SizedBox(width: 6),
            Text(
              label,
              style: AppTextStyles.caption.copyWith(
                color: isActive ? tokens.primary : tokens.textPrimary,
                fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
            const SizedBox(width: 4),
            Icon(LucideIcons.chevronDown, size: 13.5, color: fg),
          ],
        ),
      ),
    );
  }
}
