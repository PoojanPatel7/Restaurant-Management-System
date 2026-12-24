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
import 'bill_printer_service.dart';

enum _DateRangeFilter {
  today('Today'),
  last7Days('7 Days'),
  all('All');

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

/// Filterable bills ledger supporting thermal/A4 reprint and permission-guarded voiding.
class BillsHistoryScreen extends ConsumerStatefulWidget {
  const BillsHistoryScreen({super.key});

  @override
  ConsumerState<BillsHistoryScreen> createState() => _BillsHistoryScreenState();
}

class _BillsHistoryScreenState extends ConsumerState<BillsHistoryScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  _DateRangeFilter _dateFilter = _DateRangeFilter.today;
  OrderType? _orderTypeFilter;
  PaymentMode? _paymentModeFilter;
  _GstFilter _gstFilter = _GstFilter.all;
  String _searchQuery = '';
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
        if (!matchBill &&
            !matchTable &&
            !matchCust &&
            !matchPhone &&
            !matchCashier) {
          return false;
        }
      }
      return true;
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    return filtered;
  }

  Future<void> _handleVoidBill(BillModel bill) async {
    if (bill.isVoided) return;
    final user = ref.read(currentUserProvider);
    if (user == null || !user.permissions.canVoidItem) {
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

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final allBills = ref.watch(billsProvider);
    final config = ref.watch(restaurantConfigProvider);
    final user = ref.watch(currentUserProvider);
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

    final canVoid = user.permissions.canVoidItem;

    final filtered = _applyFilters(allBills);
    final activeBills = filtered.where((b) => !b.isVoided).toList();
    final voidedCount = filtered.where((b) => b.isVoided).length;
    final totalSales = PgFormatters.roundMoney(
      activeBills.fold<double>(0, (s, b) => s + b.grandTotal),
    );
    final totalGst = PgFormatters.roundMoney(
      activeBills.fold<double>(0, (s, b) => s + b.totalTax),
    );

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
            child: PgContentContainer(
              maxWidth: 1440,
              padding: EdgeInsets.zero,
              child: LayoutBuilder(
                builder: (context, viewportConstraints) {
                  final pagePad = PgScreenMetrics.pagePaddingFor(
                    viewportConstraints.maxWidth,
                  );
                  final gap = PgScreenMetrics.gridGapFor(
                    viewportConstraints.maxWidth,
                  );
                  return CustomScrollView(
                    slivers: [
                      // Filter & KPI Header.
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
                              LayoutBuilder(
                                builder: (context, constraints) {
                                  final cols = PgScreenMetrics.kpiColumnsFor(
                                    constraints.maxWidth,
                                  );
                                  final tileWidth =
                                      (constraints.maxWidth -
                                          gap * (cols - 1)) /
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
                                          accentColor: tokens.secondary,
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
                                          accentColor: tokens.info,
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
                                    'Search bill #, table, customer, phone... (F4)',
                                onChanged: (v) =>
                                    setState(() => _searchQuery = v),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    for (final range
                                        in _DateRangeFilter.values) ...[
                                      _LedgerChip(
                                        label: range.label,
                                        selected: _dateFilter == range,
                                        onTap: () => setState(
                                          () => _dateFilter = range,
                                        ),
                                      ),
                                      const SizedBox(width: AppSpacing.sm),
                                    ],
                                    const _ChipDivider(),
                                    const SizedBox(width: AppSpacing.sm),
                                    _LedgerChip(
                                      label: 'All Types',
                                      selected: _orderTypeFilter == null,
                                      onTap: () => setState(
                                        () => _orderTypeFilter = null,
                                      ),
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
                            title: 'No bills match your filters',
                            message:
                                'Switch date range to "All" or reset filters to inspect older invoices.',
                            actionLabel: 'Reset Filters',
                            onAction: () => setState(() {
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
                            separatorBuilder: (_, _) =>
                                SizedBox(height: gap),
                            itemBuilder: (context, index) {
                              final bill = filtered[index];
                              return _BillLedgerCard(
                                bill: bill,
                                canVoid: canVoid,
                                onReprint: () => showReceiptPreviewDialog(
                                  context,
                                  bill: bill,
                                  config: config,
                                ),
                                onVoid: () => _handleVoidBill(bill),
                              );
                            },
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BillLedgerCard extends StatelessWidget {
  const _BillLedgerCard({
    required this.bill,
    required this.canVoid,
    required this.onReprint,
    required this.onVoid,
  });

  final BillModel bill;
  final bool canVoid;
  final FutureOr<void> Function() onReprint;
  final FutureOr<void> Function() onVoid;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final itemCount = bill.items
        .where((i) => !i.isVoided)
        .fold<int>(0, (s, i) => s + i.qty);

    return PgCard(
      borderColor: bill.isVoided
          ? tokens.danger.withValues(alpha: 0.45)
          : null,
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
              if (bill.discountAmount > 0)
                Text(
                  'Discount: -${PgFormatters.inr(bill.discountAmount)}',
                  style: AppTextStyles.monoSmall.copyWith(
                    color: tokens.primary,
                  ),
                ),
              if (bill.gstEnabled)
                Text(
                  'Tax: ${PgFormatters.inr(bill.totalTax)}',
                  style: AppTextStyles.monoSmall.copyWith(
                    color: tokens.textMuted,
                  ),
                ),
            ],
          ),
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
                label: 'Reprint',
                icon: LucideIcons.printer,
                variant: PgButtonVariant.outline,
                compact: true,
                onPressed: onReprint,
              ),
              if (canVoid && !bill.isVoided)
                PgButton(
                  label: 'Void Bill',
                  icon: LucideIcons.ban,
                  variant: PgButtonVariant.danger,
                  compact: true,
                  onPressed: onVoid,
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
