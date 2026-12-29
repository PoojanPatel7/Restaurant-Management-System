import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/navigation/app_router.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import '../billing/bill_calculator.dart';
import '../billing/bill_printer_service.dart';
import '../billing/table_settlement_sheet.dart';
import '../customer_qr/customer_qr_service.dart';
import '../customer_qr/waiter_verification_screen.dart';
import '../waiter_orders/waiter_add_order_sheet.dart';
import 'qr_studio_screen.dart';
import 'table_form_dialog.dart';
import 'widgets/floor_dot_canvas.dart';
import 'widgets/floor_mobile_tables_view.dart';
import 'widgets/floor_slim_toolbar.dart';
import 'widgets/pre_book_table_dialog.dart';
import 'widgets/table_live_snapshot.dart';
import 'widgets/table_order_inspector.dart';

export 'widgets/table_live_snapshot.dart';

class _AddOrderF2Intent extends Intent {
  const _AddOrderF2Intent();
}

/// PlateGrid Local — Minimalist, High-Readability Live Floor Plan.
///
/// Acts as the state & provider coordinator uniting:
/// - [FloorSlimToolbar]: Dynamic zone pills, clickable color-dot filter legend, search, and `+ Add Table`
/// - [FloorDotCanvas]: `#0D131F` architectural dot-grid with auto-scaling 8..60+ table flow
/// - [TableOrderInspector]: Docked right-hand order inspector (desktop) / spring sheet (tablet/mobile)
class FloorPlanScreen extends ConsumerStatefulWidget {
  const FloorPlanScreen({
    super.key,
    this.onOpenWaiterOrder,
    this.onOpenWaiterVerify,
    this.onOpenSettlement,
    this.onOpenQrStudio,
  });

  final void Function(TableModel table)? onOpenWaiterOrder;
  final void Function(TableModel table, TableSession? session)? onOpenWaiterVerify;
  final void Function(TableModel table, TableSession? session)? onOpenSettlement;
  final void Function(TableModel table)? onOpenQrStudio;

  @override
  ConsumerState<FloorPlanScreen> createState() => _FloorPlanScreenState();
}

class _FloorPlanScreenState extends ConsumerState<FloorPlanScreen> {
  static const List<String> _preferredZoneOrder = <String>[
    'Main Hall',
    'Outdoor',
    'AC Lounge',
  ];

  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _rushCheckTimer;
  VoidCallback? _unregisterSearchShortcut;
  DateTime _now = DateTime.now();

  String _selectedZone = 'All';
  FloorVisualState? _spotlightFilter;
  String _searchQuery = '';
  String? _selectedTableId;
  bool _didAutoSelectInitial = false;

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
    _rushCheckTimer?.cancel();
    _searchCtrl.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _syncRushTimer({required bool hasActiveTable}) {
    if (PgMotion.isTestEnvironment) return;
    if (hasActiveTable && _rushCheckTimer == null) {
      _rushCheckTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted) setState(() => _now = DateTime.now());
      });
    } else if (!hasActiveTable && _rushCheckTimer != null) {
      _rushCheckTimer?.cancel();
      _rushCheckTimer = null;
    }
  }

  List<String> _buildZones(List<TableModel> tables) {
    final unique = <String>{};
    for (final t in tables) {
      final z = t.zone.trim();
      if (z.isNotEmpty) unique.add(z);
    }
    final ordered = <String>[];
    for (final pref in _preferredZoneOrder) {
      if (unique.remove(pref)) ordered.add(pref);
    }
    final rest = unique.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    ordered.addAll(rest);
    return ordered;
  }

  Future<void> _toggleKotItemServed(String kotId, int itemIndex) async {
    try {
      await ref
          .read(appDataProvider.notifier)
          .toggleKotItemServed(kotId, itemIndex);
    } on SyncMutationException catch (e) {
      if (mounted) PgToast.error(context, e.message);
    }
  }

  Future<void> _serveReadyForTable(TableLiveSnapshot snapshot) async {
    final repo = ref.read(appDataProvider.notifier);
    try {
      for (final kot in snapshot.linkedKots) {
        if (kot.hasItemsReadyForPickup) {
          await repo.serveReadyItemsForKot(kot.id);
        }
      }
      if (mounted) {
        PgToast.success(
          context,
          'Served ready items for Table ${snapshot.table.code}.',
          dedupeKey: 'floor_served_ready_${snapshot.table.id}',
        );
      }
    } on SyncMutationException catch (e) {
      if (mounted) PgToast.error(context, e.message);
    }
  }

  Future<void> _serveReadyForAlert(ReadyPickupAlert alert) async {
    try {
      await ref
          .read(appDataProvider.notifier)
          .serveReadyItemsForKot(alert.kot.id);
      if (mounted) {
        PgToast.success(
          context,
          alert.cookingItems.isNotEmpty
              ? 'Served ready items for ${alert.tableLabel} (${alert.cookingItems.length} still cooking).'
              : 'Served ${alert.tableLabel} (${alert.kot.kotNumber}).',
          dedupeKey: 'floor_alert_served_${alert.kot.id}',
        );
      }
    } on SyncMutationException catch (e) {
      if (mounted) PgToast.error(context, e.message);
    }
  }

  void _handleTableTap(
    TableLiveSnapshot snapshot, {
    required bool useBottomSheet,
    required bool canManageTables,
    required bool canCloseSession,
    required bool canVerify,
    required String currencySymbol,
    required List<String> zones,
    required List<TableLiveSnapshot> visible,
  }) {
    setState(() => _selectedTableId = snapshot.table.id);
    if (!useBottomSheet) return;

    showPgBottomSheet<void>(
      context: context,
      builder: (sheetCtx) {
        final height = (MediaQuery.sizeOf(sheetCtx).height * 0.86).clamp(
          420.0,
          760.0,
        );
        return SizedBox(
          height: height,
          child: Consumer(
            builder: (_, modalRef, _) {
              final tables = modalRef.watch(tablesProvider);
              final sessions = modalRef.watch(sessionsProvider);
              final kots = modalRef.watch(kotsProvider);
              final latestTable =
                  tables.where((t) => t.id == snapshot.table.id).firstOrNull ??
                  snapshot.table;
              final latestSnap = TableLiveSnapshot.compute(
                table: latestTable,
                sessions: sessions,
                kots: kots,
                now: DateTime.now(),
              );
              final hasTransferTargets = tables.any(
                (t) =>
                    t.id != latestTable.id && t.status == TableStatus.free,
              );

              return TableOrderInspector(
                snapshot: latestSnap,
                visibleSnapshots: visible,
                currencySymbol: currencySymbol,
                canManageTables: canManageTables,
                canCloseSession: canCloseSession,
                canVerifyCustomerSession: canVerify,
                hasTransferTargets: hasTransferTargets,
                isModalSheet: true,
                onSelectTable: (s) {
                  setState(() => _selectedTableId = s.table.id);
                },
                onVerifyDraft: () {
                  Navigator.of(sheetCtx).pop();
                  _openVerifyDraft(latestSnap);
                },
                onAddOrder: (guestCount) {
                  Navigator.of(sheetCtx).pop();
                  _openAddOrder(latestSnap, initialGuestCount: guestCount);
                },
                onSeatOnly: (guestCount) {
                  Navigator.of(sheetCtx).pop();
                  unawaited(_seatGuestsOnly(latestSnap, guestCount));
                },
                onPrintKot: () {
                  unawaited(_printKot(latestSnap));
                },
                onPrintInterim: () {
                  Navigator.of(sheetCtx).pop();
                  unawaited(_printInterimBill(latestSnap));
                },
                onViewKots: () {
                  Navigator.of(sheetCtx).pop();
                  unawaited(_showKotsDialog(latestSnap, currencySymbol));
                },
                onTransferTable: () {
                  Navigator.of(sheetCtx).pop();
                  unawaited(_showTransferTableDialog(latestSnap));
                },
                onSettleBill: () {
                  Navigator.of(sheetCtx).pop();
                  _openSettlement(latestSnap);
                },
                onViewQr: () {
                  Navigator.of(sheetCtx).pop();
                  _openQrStudio(latestSnap.table);
                },
                onFreeTable: () {
                  Navigator.of(sheetCtx).pop();
                  unawaited(_confirmFreeTable(latestSnap));
                },
                onEditTable: () {
                  Navigator.of(sheetCtx).pop();
                  unawaited(
                    TableFormDialog.show(
                      context,
                      existing: latestSnap.table,
                      suggestedZones: zones,
                    ),
                  );
                },
                onDeleteTable: () {
                  Navigator.of(sheetCtx).pop();
                  unawaited(_confirmDeleteTable(latestSnap));
                },
                onRotateTablePin: latestSnap.session != null && latestSnap.session!.isOpen
                    ? () => unawaited(_showRotatePinDialog(latestSnap))
                    : null,
                onToggleItemServed: (kotId, itemIdx) =>
                    unawaited(_toggleKotItemServed(kotId, itemIdx)),
                onServeAllReady: () => unawaited(_serveReadyForTable(latestSnap)),
                onTogglePreBooked: () {
                  Navigator.of(sheetCtx).pop();
                  unawaited(
                    runToggleTablePreBookedFlow(
                      context,
                      ref,
                      table: latestSnap.table,
                    ),
                  );
                },
              );
            },
          ),
        );
      },
    );
  }

  void _openVerifyDraft(TableLiveSnapshot snapshot) {
    if (widget.onOpenWaiterVerify != null) {
      widget.onOpenWaiterVerify!(snapshot.table, snapshot.session);
    } else {
      PgToast.info(
        context,
        'Waiter Verification screen is not connected yet.',
      );
    }
  }

  void _openAddOrder(TableLiveSnapshot snapshot, {int? initialGuestCount}) {
    if (widget.onOpenWaiterOrder != null) {
      widget.onOpenWaiterOrder!(snapshot.table);
      return;
    }
    unawaited(
      WaiterAddOrderSheet.show(
        context,
        table: snapshot.table,
        existingSession: snapshot.session,
        initialGuestCount: initialGuestCount,
      ),
    );
  }

  Future<void> _seatGuestsOnly(
    TableLiveSnapshot snapshot,
    int guestCount,
  ) async {
    final user = ref.read(currentUserProvider);
    if (user == null || user.role == UserRole.kitchen) {
      PgToast.warning(
        context,
        'Your role cannot open table sessions.',
        dedupeKey: 'perm_seat_table',
      );
      return;
    }
    final repo = ref.read(appDataProvider.notifier);
    try {
      final session = await repo.openTableSession(
        snapshot.table.id,
        guestCount: guestCount,
      );
      if (!repo.isCloudPaired) {
        await repo.logEvent(
          category: AuditCategory.sessions,
          action: 'WAITER_SEATED_TABLE',
          message:
              'Seated $guestCount guests at Table ${snapshot.table.code}.',
          metadata: {
            'tableId': snapshot.table.id,
            'tableCode': snapshot.table.code,
            'sessionId': session.sessionId,
            'guestCount': guestCount,
          },
        );
      }
      if (mounted) {
        PgToast.success(
          context,
          'Opened Table ${snapshot.table.code} ($guestCount guests)',
          subtitle: session.tablePin != null
              ? 'Guest Table PIN: ${session.tablePin}'
              : null,
          dedupeKey: 'seated_${snapshot.table.id}',
        );
      }
    } on SyncMutationException catch (e) {
      if (mounted) PgToast.error(context, e.message);
    }
  }

  Future<void> _showRotatePinDialog(TableLiveSnapshot snapshot) async {
    var disconnectExisting = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Rotate PIN for ${snapshot.table.code}?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'A new 4-digit Table PIN will be generated for new phones scanning this table QR.',
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: disconnectExisting,
                onChanged: (v) =>
                    setDialogState(() => disconnectExisting = v ?? false),
                title: const Text('Disconnect phones already joined'),
                subtitle: const Text(
                  'Increments session token_version so existing guests must enter the new PIN.',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Rotate PIN'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final rotated = await ref.read(appDataProvider.notifier).rotateTablePin(
            snapshot.table.id,
            disconnectExistingGuests: disconnectExisting,
          );
      if (!mounted) return;
      PgToast.success(
        context,
        'New Table ${snapshot.table.code} PIN: ${rotated.tablePin ?? '----'}',
        subtitle: 'PIN version v${rotated.pinVersion}',
      );
    } on SyncMutationException catch (e) {
      if (mounted) PgToast.error(context, e.message);
    }
  }

  Future<void> _printKot(TableLiveSnapshot snapshot) async {
    final user = ref.read(currentUserProvider);
    final config = ref.read(restaurantConfigProvider);
    if (user == null || user.role == UserRole.kitchen) {
      PgToast.warning(
        context,
        'Your role does not have permission to print KOTs.',
        dedupeKey: 'perm_print_kot',
      );
      return;
    }

    if (snapshot.linkedKots.isEmpty) {
      if (snapshot.effectiveStatus == TableStatus.draftCart) {
        PgToast.info(
          context,
          'Verify the customer draft cart to fire KOT #1 for ${snapshot.table.code}.',
          dedupeKey: 'kot_verify_first_${snapshot.table.id}',
        );
      } else {
        PgToast.info(
          context,
          'No KOTs fired on ${snapshot.table.code} yet. Tap + Add Items first.',
          dedupeKey: 'kot_none_${snapshot.table.id}',
        );
      }
      return;
    }

    final repo = ref.read(appDataProvider.notifier);
    if (!repo.isCloudPaired) {
      unawaited(
        repo
            .logEvent(
              category: AuditCategory.ordersKot,
              action: 'KOT_PRINTED',
              message:
                  'Printed ${snapshot.linkedKots.length} KOT(s) for Table ${snapshot.table.code}.',
              metadata: {
                'tableId': snapshot.table.id,
                'tableCode': snapshot.table.code,
                'kotNumbers':
                    snapshot.linkedKots.map((k) => k.kotNumber).toList(),
              },
            )
            .catchError((_) {}),
      );
    }

    if (!PgMotion.isTestEnvironment) {
      try {
        await BillPrinterService.printKotTickets(
          kots: snapshot.linkedKots,
          table: snapshot.table,
          config: config,
        );
      } catch (_) {
        // Ignore unavailable OS print spooler and still confirm dispatch.
      }
    }

    if (!mounted) return;
    PgToast.success(
      context,
      'Printed KOT for Table ${snapshot.table.code}',
      subtitle:
          '${snapshot.linkedKots.last.kotNumber} • ${snapshot.itemCount} items',
      dedupeKey: 'kot_print_${snapshot.table.id}',
    );
  }

  void _openSettlement(TableLiveSnapshot snapshot) {
    if (widget.onOpenSettlement != null) {
      widget.onOpenSettlement!(snapshot.table, snapshot.session);
      return;
    }
    unawaited(showTableSettlementSheet(context, tableId: snapshot.table.id));
  }

  void _openQrStudio(TableModel table) {
    if (widget.onOpenQrStudio != null) {
      widget.onOpenQrStudio!(table);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text('QR Studio · ${table.code}')),
          body: QrStudioScreen(initialTableId: table.id),
        ),
      ),
    );
  }

  Future<void> _printInterimBill(TableLiveSnapshot snapshot) async {
    final user = ref.read(currentUserProvider);
    final config = ref.read(restaurantConfigProvider);
    final session = snapshot.session;
    if (user == null || user.role == UserRole.kitchen) {
      PgToast.warning(
        context,
        'Your role does not have permission to print bills.',
        dedupeKey: 'perm_print_bill',
      );
      return;
    }

    final mergedItems = snapshot.linkedKots.isNotEmpty
        ? BillCalculator.mergeKots(snapshot.linkedKots)
        : (session?.draftItems.where((i) => !i.isVoided).toList() ??
              const <OrderLineItem>[]);
    if (mergedItems.isEmpty) {
      PgToast.info(context, 'No billable items on ${snapshot.table.code} yet.');
      return;
    }

    final computation = BillCalculator.compute(
      items: mergedItems,
      gstEnabled: config.gstEnabledByDefault,
      discountType: DiscountType.none,
      paymentMode: PaymentMode.cash,
    );

    try {
      final repo = ref.read(appDataProvider.notifier);
      await repo.upsertTable(
        snapshot.table.copyWith(
          status: TableStatus.billPrinted,
          currentSessionId: session?.sessionId ?? snapshot.table.currentSessionId,
        ),
      );
      if (!repo.isCloudPaired) {
        await repo.logEvent(
          category: AuditCategory.billing,
          action: 'INTERIM_BILL_PRINTED',
          message:
              'Printed interim bill for ${snapshot.table.code} (${PgFormatters.inr(computation.grandTotal, symbol: config.currencySymbol)}).',
          metadata: {
            'tableId': snapshot.table.id,
            'tableCode': snapshot.table.code,
            if (session != null) 'sessionId': session.sessionId,
            'grandTotal': computation.grandTotal,
          },
        );
      }

      final interimBill = BillCalculator.buildBill(
        id: 'interim-${session?.sessionId ?? snapshot.table.id}',
        billNumber: 'INTERIM-${snapshot.table.code}',
        orderType: OrderType.table,
        computation: computation,
        createdByUserId: user.id,
        createdByName: user.displayName,
        sessionId: session?.sessionId,
        tableId: snapshot.table.id,
        tableCode: snapshot.table.code,
      );

      if (!mounted) return;
      await showReceiptPreviewDialog(
        context,
        bill: interimBill,
        config: config,
        isInterim: true,
      );
    } on SyncMutationException catch (e) {
      if (mounted) PgToast.error(context, e.message);
    }
  }

  Future<void> _showKotsDialog(
    TableLiveSnapshot snapshot,
    String currencySymbol,
  ) {
    final tokens = context.pgTokens;
    return showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: tokens.surfaceHigh,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardBorder,
          side: BorderSide(color: tokens.hairlineBorder),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460, maxHeight: 580),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.chefHat,
                      size: 18,
                      color: tokens.primary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'Kitchen Tickets · ${snapshot.table.code}',
                        style: AppTextStyles.h3.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    PgAsyncIconButton(
                      showSuccessFeedback: false,
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: Icon(
                        LucideIcons.x,
                        size: 18,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: tokens.hairlineBorder),
              Flexible(
                child: Consumer(
                  builder: (_, dialogRef, _) {
                    final allKots = dialogRef.watch(kotsProvider);
                    final targetIds =
                        snapshot.linkedKots.map((k) => k.id).toSet();
                    final liveKots = allKots
                        .where((k) => targetIds.contains(k.id))
                        .toList()
                      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
                    return ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      itemCount: liveKots.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.md),
                      itemBuilder: (_, idx) {
                        final kot = liveKots[idx];
                        return Container(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          decoration: BoxDecoration(
                            color: tokens.surfaceDefault,
                            borderRadius: AppRadius.controlBorder,
                            border: Border.all(color: tokens.hairlineBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    kot.kotNumber,
                                    style: AppTextStyles.monoSmall.copyWith(
                                      color: tokens.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  PgBadge(
                                    label: kot.areAllItemsServed
                                        ? 'Served'
                                        : '${kot.servedItemLineCount}/${kot.activeItems.length} Served',
                                    tone: kot.areAllItemsServed
                                        ? PgBadgeTone.success
                                        : PgBadgeTone.warning,
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                'By ${kot.createdByName} • ${PgFormatters.time(kot.createdAt)}',
                                style: AppTextStyles.caption.copyWith(
                                  color: tokens.textMuted,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              for (var i = 0; i < kot.items.length; i++)
                                Builder(
                                  builder: (_) {
                                    final line = kot.items[i];
                                    final served = kot
                                        .isItemEffectivelyServed(line);
                                    final badgeColor = line.isVoided
                                        ? tokens.danger
                                        : (served
                                              ? tokens.primary
                                              : tokens.secondary);
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 3,
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${line.qty}× ${line.name}',
                                              style: AppTextStyles.caption
                                                  .copyWith(
                                                    color: line.isVoided
                                                        ? tokens.danger
                                                        : tokens.textPrimary,
                                                    decoration: line.isVoided
                                                        ? TextDecoration
                                                              .lineThrough
                                                        : null,
                                                  ),
                                            ),
                                          ),
                                          if (!line.isVoided)
                                            ref
                                                .read(appDataProvider)
                                                .isKotLockedAfterSettlement(kot)
                                                ? Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 8,
                                                          vertical: 4,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: badgeColor
                                                          .withValues(
                                                            alpha: 0.14,
                                                          ),
                                                      borderRadius:
                                                          AppRadius.pillBorder,
                                                      border: Border.all(
                                                        color: badgeColor
                                                            .withValues(
                                                              alpha: 0.45,
                                                            ),
                                                      ),
                                                    ),
                                                    child: Text(
                                                      served
                                                          ? 'Served ✓ · Locked'
                                                          : 'Locked',
                                                      style: AppTextStyles.label
                                                          .copyWith(
                                                            color: badgeColor,
                                                            fontSize: 10,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                          ),
                                                    ),
                                                  )
                                                : InkWell(
                                                    borderRadius:
                                                        AppRadius.pillBorder,
                                                    onTap: () => unawaited(
                                                      _toggleKotItemServed(
                                                        kot.id,
                                                        i,
                                                      ),
                                                    ),
                                                    child: Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 8,
                                                            vertical: 4,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: badgeColor
                                                            .withValues(
                                                              alpha: 0.16,
                                                            ),
                                                        borderRadius:
                                                            AppRadius.pillBorder,
                                                        border: Border.all(
                                                          color: badgeColor
                                                              .withValues(
                                                                alpha: 0.55,
                                                              ),
                                                        ),
                                                      ),
                                                      child: Text(
                                                        served
                                                            ? 'Served ✓'
                                                            : '${kot.itemStageLabel(line)} · Serve',
                                                        style: AppTextStyles
                                                            .label
                                                            .copyWith(
                                                              color: badgeColor,
                                                              fontSize: 10,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                            ),
                                                      ),
                                                    ),
                                                  ),
                                          const SizedBox(width: 8),
                                          Text(
                                            PgFormatters.inr(
                                              line.lineSubtotal,
                                              symbol: currencySymbol,
                                            ),
                                            style: AppTextStyles.monoSmall
                                                .copyWith(
                                                  color: tokens.textSecondary,
                                                ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showTransferTableDialog(TableLiveSnapshot snapshot) async {
    final tokens = context.pgTokens;
    final allTables = ref.read(tablesProvider);
    final freeTargets =
        allTables
            .where(
              (t) =>
                  t.id != snapshot.table.id && t.status == TableStatus.free,
            )
            .toList()
          ..sort((a, b) => a.code.toLowerCase().compareTo(b.code.toLowerCase()));

    if (freeTargets.isEmpty) {
      PgToast.info(context, 'No free tables available for transfer.');
      return;
    }

    final dest = await showDialog<TableModel>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: tokens.surfaceHigh,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardBorder,
          side: BorderSide(color: tokens.hairlineBorder),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400, maxHeight: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 12, 14),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.arrowLeftRight,
                      size: 18,
                      color: tokens.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Transfer Table ${snapshot.table.code}',
                        style: AppTextStyles.h3.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    PgAsyncIconButton(
                      showSuccessFeedback: false,
                      onPressed: () => Navigator.of(ctx).pop(null),
                      icon: Icon(
                        LucideIcons.x,
                        size: 18,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: tokens.hairlineBorder),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(14),
                  itemCount: freeTargets.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final target = freeTargets[idx];
                    return Material(
                      color: tokens.surfaceDefault,
                      borderRadius: AppRadius.controlBorder,
                      child: PgAsyncInkWell(
                        borderRadius: AppRadius.controlBorder,
                        showProgressBar: false,
                        onTap: () => Navigator.of(ctx).pop(target),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: AppRadius.controlBorder,
                            border: Border.all(color: tokens.hairlineBorder),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Table ${target.code} · ${target.zone}',
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    color: tokens.textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                '${target.capacity} Seats',
                                style: AppTextStyles.caption.copyWith(
                                  color: tokens.textSecondary,
                                  fontFeatures: AppTextStyles.tabular,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (dest == null || !mounted) return;
    final repo = ref.read(appDataProvider.notifier);
    try {
      await repo.transferTableSession(snapshot.table.id, dest.id);
      if (!repo.isCloudPaired) {
        await repo.logEvent(
          category: AuditCategory.tables,
          action: 'TABLE_TRANSFERRED',
          message:
              'Transferred Table ${snapshot.table.code} to Table ${dest.code}.',
          metadata: {
            'fromTableId': snapshot.table.id,
            'toTableId': dest.id,
            if (snapshot.session != null)
              'sessionId': snapshot.session!.sessionId,
          },
        );
      }
      if (mounted) {
        setState(() => _selectedTableId = dest.id);
        PgToast.success(
          context,
          'Transferred ${snapshot.table.code} → ${dest.code}',
        );
      }
    } on SyncMutationException catch (e) {
      if (mounted) PgToast.error(context, e.message);
    }
  }

  Future<void> _confirmFreeTable(TableLiveSnapshot snapshot) async {
    final currencySymbol = ref.read(restaurantConfigProvider).currencySymbol;
    final activeKots = snapshot.linkedKots
        .where((k) => k.status != KotStatus.voided)
        .length;
    final warning = activeKots > 0
        ? ' This table currently has $activeKots KOT(s) (${PgFormatters.inr(snapshot.total, symbol: currencySymbol)}). Resetting will close the session, revoke the customer QR token, and mark it Free.'
        : ' Reset "${snapshot.table.name}" back to Free?';

    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Free / Reset ${snapshot.table.code}?',
      message: warning.trim(),
      confirmLabel: 'Free Table',
      isDestructive: activeKots > 0,
    );
    if (!confirmed || !mounted) return;

    final repo = ref.read(appDataProvider.notifier);
    final currentState = ref.read(appDataProvider);
    final actor = ref.read(currentUserProvider);
    try {
      if (snapshot.session != null && snapshot.session!.isOpen) {
        // Void abandoned active KDS tickets before closing so ghost tickets
        // never remain stranded in the kitchen display.
        final now = DateTime.now().toUtc();
        for (final kot in snapshot.linkedKots) {
          if (kot.isActiveOnKds &&
              !currentState.isKotLockedAfterSettlement(kot)) {
            final voidedItems = kot.items
                .map(
                  (i) => i.isVoided
                      ? i
                      : i.copyWith(
                          isVoided: true,
                          voidReason: 'Table reset to Free',
                        ),
                )
                .toList();
            await repo.upsertKot(
              kot.copyWith(
                status: KotStatus.voided,
                items: voidedItems,
                updatedAt: now,
              ),
            );
          }
        }
        await CustomerQrService.closeCustomerSession(
          repository: repo,
          currentState: currentState,
          sessionId: snapshot.session!.sessionId,
          reason: 'Table ${snapshot.table.code} reset to Free from Floor Plan',
          actor: actor,
        );
      } else {
        await repo.upsertTable(
          snapshot.table.copyWith(
            status: TableStatus.free,
            clearSessionId: true,
            updatedAt: DateTime.now().toUtc(),
          ),
        );
        await repo.logEvent(
          category: AuditCategory.tables,
          severity: activeKots > 0 ? AuditSeverity.warning : AuditSeverity.info,
          action: 'TABLE_RESET_FREE',
          message: 'Manually reset table ${snapshot.table.code} to Free.',
          metadata: {'tableId': snapshot.table.id, 'linkedKotCount': activeKots},
        );
      }
    } catch (e) {
      if (!mounted) return;
      PgToast.error(context, 'Could not free table: $e');
    }
  }

  Future<void> _confirmDeleteTable(TableLiveSnapshot snapshot) async {
    if (snapshot.effectiveStatus != TableStatus.free ||
        (snapshot.session != null && snapshot.session!.isOpen)) {
      PgToast.warning(
        context,
        'Free table ${snapshot.table.code} before deleting it.',
        dedupeKey: 'free_before_delete_${snapshot.table.id}',
      );
      return;
    }

    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Delete Table ${snapshot.table.code}?',
      message:
          'Remove "${snapshot.table.name}" (${snapshot.table.zone}) from the floor plan? Historical bills keep their table code.',
      confirmLabel: 'Delete Table',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    final repo = ref.read(appDataProvider.notifier);
    try {
      await repo.deleteTable(snapshot.table.id);
      if (_selectedTableId == snapshot.table.id) {
        setState(() => _selectedTableId = null);
      }
      if (!repo.isCloudPaired) {
        await repo.logEvent(
          category: AuditCategory.tables,
          severity: AuditSeverity.warning,
          action: 'TABLE_DELETED',
          message:
              'Deleted table ${snapshot.table.code} (${snapshot.table.name}).',
          metadata: {'tableId': snapshot.table.id, 'code': snapshot.table.code},
        );
      }
    } on SyncMutationException catch (e) {
      if (!mounted) return;
      PgToast.error(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tables = List<TableModel>.from(ref.watch(tablesProvider))
      ..sort((a, b) => a.code.toLowerCase().compareTo(b.code.toLowerCase()));
    final sessions = ref.watch(sessionsProvider);
    final kots = ref.watch(kotsProvider);
    final config = ref.watch(restaurantConfigProvider);
    final currentUser = ref.watch(currentUserProvider);

    final isAdmin = currentUser?.role == UserRole.admin;
    final canManageTables =
        currentUser != null &&
        currentUser.isActive &&
        (isAdmin || currentUser.permissions.canManageTables);
    final canCloseSession =
        currentUser != null &&
        currentUser.isActive &&
        (isAdmin || currentUser.permissions.canCloseSession);
    final canVerify = canVerifyCustomerSession(currentUser);

    final zones = _buildZones(tables);
    final tokens = context.pgTokens;
    final activeZone =
        (_selectedZone == 'All' || zones.contains(_selectedZone))
        ? _selectedZone
        : 'All';

    final snapshots = tables
        .map(
          (t) => TableLiveSnapshot.compute(
            table: t,
            sessions: sessions,
            kots: kots,
            now: _now,
          ),
        )
        .toList();

    var activeTablesCount = 0;
    var seatedGuestsCount = 0;
    for (final s in snapshots) {
      if (s.effectiveStatus != TableStatus.free) {
        activeTablesCount++;
        seatedGuestsCount += s.activeGuestCount;
      }
    }

    _syncRushTimer(hasActiveTable: activeTablesCount > 0);

    final visible = activeZone == 'All'
        ? snapshots
        : snapshots.where((s) => s.table.zone == activeZone).toList();

    if (_selectedTableId != null &&
        !snapshots.any((s) => s.table.id == _selectedTableId)) {
      _selectedTableId = null;
    }

    if (!_didAutoSelectInitial && _selectedTableId == null) {
      _didAutoSelectInitial = true;
      final firstActive = visible
          .where((s) => s.effectiveStatus != TableStatus.free)
          .firstOrNull;
      if (firstActive != null) {
        _selectedTableId = firstActive.table.id;
      }
    }

    final selectedSnap = _selectedTableId == null
        ? null
        : snapshots.where((s) => s.table.id == _selectedTableId).firstOrNull;

    final hasTransferTargets =
        selectedSnap != null &&
        tables.any(
          (t) =>
              t.id != selectedSnap.table.id && t.status == TableStatus.free,
        );

    final insideShell =
        context.findAncestorWidgetOfExactType<AdaptiveShell>() != null;
    final cloudStatus = ref.watch(cloudStatusProvider);
    final pendingQrSessions = sessions
        .where((s) => s.status == SessionStatus.draftQr)
        .toList();

    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.f2): _AddOrderF2Intent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _AddOrderF2Intent: CallbackAction<_AddOrderF2Intent>(
            onInvoke: (_) {
              if (selectedSnap != null) _openAddOrder(selectedSnap);
              return null;
            },
          ),
        },
        child: ColoredBox(
          color: tokens.canvas,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              if (width < 680) {
                return FloorMobileTablesView(
                  activeZone: activeZone,
                  zones: zones,
                  snapshots: visible,
                  pendingQrCount: pendingQrSessions.length,
                  cloudStatus: cloudStatus,
                  currencySymbol: config.currencySymbol,
                  showThemeToggle: !insideShell,
                  onSelectZone: (z) => setState(() => _selectedZone = z),
                  onTapQrBanner: () {
                    final router = GoRouter.maybeOf(context);
                    if (router != null) {
                      router.go(AppRoutes.waiterVerify);
                      return;
                    }
                    if (widget.onOpenWaiterVerify != null &&
                        pendingQrSessions.isNotEmpty) {
                      final firstDraft = pendingQrSessions.first;
                      final draftTable = tables
                          .where((t) => t.id == firstDraft.tableId)
                          .firstOrNull;
                      if (draftTable != null) {
                        widget.onOpenWaiterVerify!(draftTable, firstDraft);
                        return;
                      }
                    }
                    unawaited(
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const WaiterVerificationScreen(),
                        ),
                      ),
                    );
                  },
                  onTapTable: (snap) => _handleTableTap(
                    snap,
                    useBottomSheet: true,
                    canManageTables: canManageTables,
                    canCloseSession: canCloseSession,
                    canVerify: canVerify,
                    currencySymbol: config.currencySymbol,
                    zones: zones,
                    visible: visible,
                  ),
                  onAddTable: canManageTables
                      ? () => TableFormDialog.show(
                          context,
                          suggestedZones: zones,
                        )
                      : null,
                );
              }
              final isDesktop = width >= 1040;
              final showInlineHeader = !insideShell || width < 600;
              final pagePad = PgScreenMetrics.pagePaddingFor(width);
              final inspectorWidth = (width * 0.32).clamp(320.0, 370.0);

              return Padding(
                padding: EdgeInsets.fromLTRB(
                  pagePad.left,
                  pagePad.top * 0.65,
                  pagePad.right,
                  pagePad.bottom * 0.65,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (showInlineHeader) ...[
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Live Floor Plan',
                            style: AppTextStyles.h2.copyWith(
                              color: tokens.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$activeTablesCount of ${tables.length} Tables Active • $seatedGuestsCount Guests',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 12,
                              color: tokens.textSecondary,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                    FloorSlimToolbar(
                      activeZone: activeZone,
                      zones: zones,
                      spotlightFilter: _spotlightFilter,
                      searchController: _searchCtrl,
                      searchFocusNode: _searchFocusNode,
                      canManageTables: canManageTables,
                      onSelectZone: (z) => setState(() => _selectedZone = z),
                      onToggleSpotlight: (state) {
                        setState(() {
                          _spotlightFilter =
                              _spotlightFilter == state ? null : state;
                        });
                      },
                      onSearchChanged: (q) => setState(() => _searchQuery = q),
                      onAddTable: () =>
                          TableFormDialog.show(context, suggestedZones: zones),
                    ),
                    Builder(
                      builder: (context) {
                        final tableReadyAlerts = ref
                            .watch(readyPickupAlertsProvider)
                            .where(
                              (a) =>
                                  a.tableId != null ||
                                  (a.tableCode != null &&
                                      a.tableCode!.trim().isNotEmpty),
                            )
                            .toList();
                        if (tableReadyAlerts.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        final tokens = context.pgTokens;
                        return Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Container(
                            key: const ValueKey('floor_ready_pickup_strip'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.primary.withValues(alpha: 0.12),
                              borderRadius: AppRadius.controlBorder,
                              border: Border.all(
                                color: tokens.primary.withValues(alpha: 0.5),
                              ),
                            ),
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  Icon(
                                    LucideIcons.bellRing,
                                    size: 14,
                                    color: tokens.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'READY TO SERVE:',
                                    style: AppTextStyles.label.copyWith(
                                      color: tokens.primary,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  for (final alert in tableReadyAlerts) ...[
                                    Material(
                                      color: tokens.surfaceDefault,
                                      borderRadius: AppRadius.pillBorder,
                                      child: InkWell(
                                        borderRadius: AppRadius.pillBorder,
                                        onTap: () {
                                          if (alert.tableId != null) {
                                            setState(
                                              () => _selectedTableId =
                                                  alert.tableId,
                                            );
                                          }
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.only(
                                            left: 10,
                                            right: 4,
                                            top: 4,
                                            bottom: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            borderRadius: AppRadius.pillBorder,
                                            border: Border.all(
                                              color: tokens.primary.withValues(
                                                alpha: 0.5,
                                              ),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                '${alert.tableLabel}: ${alert.readyItemsSummary}',
                                                style: AppTextStyles.caption
                                                    .copyWith(
                                                      color: tokens.textPrimary,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                              ),
                                              const SizedBox(width: 6),
                                              InkWell(
                                                borderRadius:
                                                    AppRadius.pillBorder,
                                                onTap: () => unawaited(
                                                  _serveReadyForAlert(alert),
                                                ),
                                                child: Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 8,
                                                        vertical: 3,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: tokens.primary,
                                                    borderRadius:
                                                        AppRadius.pillBorder,
                                                  ),
                                                  child: Text(
                                                    'Serve',
                                                    style: AppTextStyles.label
                                                        .copyWith(
                                                          color: AppColors
                                                              .darkOnPrimary,
                                                          fontSize: 10,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                        ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 14),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: FloorDotCanvas(
                              snapshots: visible,
                              activeZone: activeZone,
                              currencySymbol: config.currencySymbol,
                              selectedTableId: _selectedTableId,
                              spotlightFilter: _spotlightFilter,
                              searchQuery: _searchQuery,
                              canManageTables: canManageTables,
                              onSelectTable: (snap) => _handleTableTap(
                                snap,
                                useBottomSheet: !isDesktop,
                                canManageTables: canManageTables,
                                canCloseSession: canCloseSession,
                                canVerify: canVerify,
                                currencySymbol: config.currencySymbol,
                                zones: zones,
                                visible: visible,
                              ),
                              onClearFilters: () {
                                _searchCtrl.clear();
                                setState(() {
                                  _searchQuery = '';
                                  _spotlightFilter = null;
                                });
                              },
                              onAddTable: () => TableFormDialog.show(
                                context,
                                suggestedZones: zones,
                              ),
                            ),
                          ),
                          if (isDesktop) ...[
                            const SizedBox(width: 14),
                            SizedBox(
                              width: inspectorWidth,
                              child: TableOrderInspector(
                                snapshot: selectedSnap,
                                visibleSnapshots: visible,
                                currencySymbol: config.currencySymbol,
                                canManageTables: canManageTables,
                                canCloseSession: canCloseSession,
                                canVerifyCustomerSession: canVerify,
                                hasTransferTargets: hasTransferTargets,
                                isModalSheet: false,
                                onSelectTable: (snap) {
                                  setState(
                                    () => _selectedTableId = snap.table.id,
                                  );
                                },
                                onVerifyDraft: () {
                                  if (selectedSnap != null) {
                                    _openVerifyDraft(selectedSnap);
                                  }
                                },
                                onAddOrder: (guestCount) {
                                  if (selectedSnap != null) {
                                    _openAddOrder(
                                      selectedSnap,
                                      initialGuestCount: guestCount,
                                    );
                                  }
                                },
                                onSeatOnly: (guestCount) {
                                  if (selectedSnap != null) {
                                    unawaited(
                                      _seatGuestsOnly(selectedSnap, guestCount),
                                    );
                                  }
                                },
                                onPrintKot: () {
                                  if (selectedSnap != null) {
                                    unawaited(_printKot(selectedSnap));
                                  }
                                },
                                onPrintInterim: () {
                                  if (selectedSnap != null) {
                                    unawaited(_printInterimBill(selectedSnap));
                                  }
                                },
                                onViewKots: () {
                                  if (selectedSnap != null) {
                                    unawaited(
                                      _showKotsDialog(
                                        selectedSnap,
                                        config.currencySymbol,
                                      ),
                                    );
                                  }
                                },
                                onTransferTable: () {
                                  if (selectedSnap != null) {
                                    unawaited(
                                      _showTransferTableDialog(selectedSnap),
                                    );
                                  }
                                },
                                onSettleBill: () {
                                  if (selectedSnap != null) {
                                    _openSettlement(selectedSnap);
                                  }
                                },
                                onViewQr: () {
                                  if (selectedSnap != null) {
                                    _openQrStudio(selectedSnap.table);
                                  }
                                },
                                onFreeTable: () {
                                  if (selectedSnap != null) {
                                    unawaited(_confirmFreeTable(selectedSnap));
                                  }
                                },
                                onEditTable: () {
                                  if (selectedSnap != null) {
                                    unawaited(
                                      TableFormDialog.show(
                                        context,
                                        existing: selectedSnap.table,
                                        suggestedZones: zones,
                                      ),
                                    );
                                  }
                                },
                                onDeleteTable: () {
                                  if (selectedSnap != null) {
                                    unawaited(
                                      _confirmDeleteTable(selectedSnap),
                                    );
                                  }
                                },
                                onRotateTablePin: selectedSnap?.session != null &&
                                        selectedSnap!.session!.isOpen
                                    ? () => unawaited(
                                        _showRotatePinDialog(selectedSnap),
                                      )
                                    : null,
                                onToggleItemServed: (kotId, itemIdx) =>
                                    unawaited(
                                      _toggleKotItemServed(kotId, itemIdx),
                                    ),
                                onServeAllReady: selectedSnap == null
                                    ? null
                                    : () => unawaited(
                                        _serveReadyForTable(selectedSnap),
                                      ),
                                onTogglePreBooked: selectedSnap == null
                                    ? null
                                    : () => unawaited(
                                        runToggleTablePreBookedFlow(
                                          context,
                                          ref,
                                          table: selectedSnap.table,
                                        ),
                                      ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
