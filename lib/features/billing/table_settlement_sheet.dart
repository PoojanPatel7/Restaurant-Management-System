import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/security_utils.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/widgets.dart';
import 'bill_calculator.dart';
import 'bill_printer_service.dart';
import 'direct_bill_screen.dart';
import 'table_settled_animation_dialog.dart';

class _SettlementPrintIntent extends Intent {
  const _SettlementPrintIntent();
}

/// Opens the responsive Table Session Settlement modal/sheet for [tableId].
///
/// Returns the finalized [BillModel] if settled, or `null` if dismissed.
Future<BillModel?> showTableSettlementSheet(
  BuildContext context, {
  required String tableId,
  VoidCallback? onSettled,
}) {
  final tokens = context.pgTokens;
  final width = MediaQuery.sizeOf(context).width;
  if (width >= 720) {
    return showDialog<BillModel>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Dialog(
        backgroundColor: tokens.surfaceLow,
        insetPadding: const EdgeInsets.all(AppSpacing.xl),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1020, maxHeight: 860),
          child: TableSettlementSheet(tableId: tableId, onSettled: onSettled),
        ),
      ),
    );
  }

  return showModalBottomSheet<BillModel>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: tokens.surfaceLow,
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      side: BorderSide(color: tokens.hairlineBorder),
    ),
    builder: (sheetCtx) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom,
      ),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.94,
        minChildSize: 0.6,
        maxChildSize: 0.98,
        builder: (_, scrollController) => TableSettlementSheet(
          tableId: tableId,
          onSettled: onSettled,
          scrollController: scrollController,
        ),
      ),
    ),
  );
}

/// Merges all active KOTs for a dining table session into a single GST bill
/// with interim printing, RBAC-capped discount, split payments, and session closure.
class TableSettlementSheet extends ConsumerStatefulWidget {
  const TableSettlementSheet({
    super.key,
    required this.tableId,
    this.onSettled,
    this.scrollController,
  });

  final String tableId;
  final VoidCallback? onSettled;
  final ScrollController? scrollController;

  @override
  ConsumerState<TableSettlementSheet> createState() =>
      _TableSettlementSheetState();
}

class _TableSettlementSheetState extends ConsumerState<TableSettlementSheet> {
  static const Uuid _uuid = Uuid();

  final TextEditingController _customerNameController = TextEditingController();
  final TextEditingController _customerPhoneController = TextEditingController();
  final TextEditingController _discountController = TextEditingController();
  final TextEditingController _cashTenderedController = TextEditingController();
  final TextEditingController _splitCashController = TextEditingController();
  final TextEditingController _splitUpiController = TextEditingController();
  final TextEditingController _splitCardController = TextEditingController();

  bool _gstEnabled = true;
  bool _gstInitialized = false;
  DiscountType _discountType = DiscountType.none;
  double _discountValue = 0;
  PaymentMode _paymentMode = PaymentMode.cash;
  double _cashTendered = 0;
  double _splitCash = 0;
  double _splitUpi = 0;
  double _splitCard = 0;
  bool _itemsVerified = false;
  String? _customerNameError;
  String? _customerPhoneError;
  bool _isBusy = false;
  VoidCallback? _unregisterPrintShortcut;

  @override
  void initState() {
    super.initState();
    _unregisterPrintShortcut = PlateGridShortcutBus.registerPrint(
      _triggerPrintShortcut,
    );
  }

  void _triggerPrintShortcut() {
    if (!mounted || _isBusy) return;
    final config = ref.read(restaurantConfigProvider);
    final user = ref.read(currentUserProvider);
    final table = _resolveTable(ref.read(tablesProvider));
    final session = _resolveActiveSession(table, ref.read(sessionsProvider));
    if (table == null || session == null) return;
    final sessionKots = _resolveSessionKots(
      table,
      session,
      ref.read(kotsProvider),
    );
    final usingDraftFallback =
        sessionKots.isEmpty && session.draftItems.isNotEmpty;
    final mergedItems = usingDraftFallback
        ? session.draftItems.where((i) => !i.isVoided).toList()
        : BillCalculator.mergeKots(sessionKots);
    final computation = _compute(mergedItems, user);
    final allKotsServed =
        !usingDraftFallback &&
        sessionKots.isNotEmpty &&
        sessionKots.every((k) => k.areAllItemsServed);
    final canPrintInterim = user != null && user.role != UserRole.kitchen;
    final canClose = user?.permissions.canCloseSession ?? false;

    if (canClose && allKotsServed && _itemsVerified && computation.canFinalize) {
      _settleBillAndFreeTable(
        table: table,
        session: session,
        computation: computation,
        user: user,
        config: config,
      );
    } else if (canPrintInterim && computation.activeItems.isNotEmpty) {
      _printInterimBill(
        table: table,
        session: session,
        computation: computation,
        user: user,
        config: config,
      );
    }
  }

  @override
  void dispose() {
    _unregisterPrintShortcut?.call();
    _customerNameController.dispose();
    _customerPhoneController.dispose();
    _discountController.dispose();
    _cashTenderedController.dispose();
    _splitCashController.dispose();
    _splitUpiController.dispose();
    _splitCardController.dispose();
    super.dispose();
  }

  TableModel? _resolveTable(List<TableModel> tables) {
    final target = widget.tableId.trim().toLowerCase();
    return tables
        .where(
          (t) =>
              t.id.toLowerCase() == target || t.code.toLowerCase() == target,
        )
        .firstOrNull;
  }

  TableSession? _resolveActiveSession(
    TableModel? table,
    List<TableSession> sessions,
  ) {
    if (table == null) return null;
    if (table.currentSessionId != null && table.currentSessionId!.isNotEmpty) {
      final linked = sessions
          .where((s) => s.sessionId == table.currentSessionId)
          .firstOrNull;
      if (linked != null && linked.isOpen) return linked;
    }
    final openMatches = sessions
        .where((s) => s.tableId == table.id && s.isOpen)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return openMatches.firstOrNull;
  }

  List<KotOrder> _resolveSessionKots(
    TableModel? table,
    TableSession? session,
    List<KotOrder> allKots,
  ) {
    if (session == null) return const [];
    final kotIds = session.kotIds.toSet();
    final matched = allKots.where((k) {
      if (k.status == KotStatus.voided) return false;
      if (kotIds.contains(k.id)) return true;
      if (k.sessionId != null && k.sessionId == session.sessionId) return true;
      if (k.sessionId == null &&
          table != null &&
          k.tableId == table.id &&
          !k.createdAt.isBefore(session.createdAt)) {
        return true;
      }
      return false;
    }).toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return matched;
  }

  BillComputation _compute(
    List<OrderLineItem> mergedItems,
    UserAccount? user,
  ) {
    final canDiscount = user?.permissions.canApplyDiscount ?? false;
    final maxPct = user?.permissions.maxDiscountPercent ?? 0.0;
    return BillCalculator.compute(
      items: mergedItems,
      gstEnabled: _gstEnabled,
      discountType: _discountType,
      discountValue: _discountValue,
      canApplyDiscount: canDiscount,
      maxDiscountPercent: maxPct,
      paymentMode: _paymentMode,
      cashReceived: _cashTendered,
      splitCash: _splitCash,
      splitUpi: _splitUpi,
      splitCard: _splitCard,
    );
  }

  Future<void> _printInterimBill({
    required TableModel table,
    required TableSession session,
    required BillComputation computation,
    required UserAccount? user,
    required RestaurantConfig config,
  }) async {
    if (_isBusy || computation.activeItems.isEmpty) return;
    if (user == null || user.role == UserRole.kitchen) {
      PgToast.warning(
        context,
        'Your role does not have permission to print bills.',
        dedupeKey: 'perm_print_bill',
      );
      return;
    }
    setState(() => _isBusy = true);
    try {
      final notifier = ref.read(appDataProvider.notifier);
      final updatedTable = table.copyWith(
        status: TableStatus.billPrinted,
        currentSessionId: session.sessionId,
      );
      await notifier.upsertTable(updatedTable);
      try {
        await notifier.logEvent(
          category: AuditCategory.billing,
          action: 'INTERIM_BILL_PRINTED',
          message:
              'Printed interim bill for ${table.code} (${PgFormatters.inr(computation.grandTotal)}).',
          metadata: {
            'tableId': table.id,
            'tableCode': table.code,
            'sessionId': session.sessionId,
            'grandTotal': computation.grandTotal,
          },
        );
      } on LanMutationException {
        // Best-effort audit log; table state already updated on Host.
      }

      final interimBill = BillCalculator.buildBill(
        id: 'interim-${session.sessionId}',
        billNumber: 'INTERIM-${table.code}',
        orderType: OrderType.table,
        computation: computation,
        createdByUserId: user.id,
        createdByName: user.displayName,
        sessionId: session.sessionId,
        tableId: table.id,
        tableCode: table.code,
        customerName: _customerNameController.text,
        customerPhone: _customerPhoneController.text,
      );

      if (!mounted) return;
      setState(() => _isBusy = false);
      await showReceiptPreviewDialog(
        context,
        bill: interimBill,
        config: config,
        isInterim: true,
      );
    } on LanMutationException catch (e) {
      if (mounted) {
        setState(() => _isBusy = false);
        PgToast.error(context, e.message);
      }
    } finally {
      if (mounted && _isBusy) setState(() => _isBusy = false);
    }
  }

  Future<void> _settleBillAndFreeTable({
    required TableModel table,
    required TableSession session,
    required BillComputation computation,
    required UserAccount? user,
    required RestaurantConfig config,
  }) async {
    if (_isBusy) return;
    if (user == null || !user.permissions.canCloseSession) {
      PgToast.warning(
        context,
        'Your role cannot settle and close table sessions.',
        dedupeKey: 'perm_close_session',
      );
      return;
    }

    final latestKots = _resolveSessionKots(
      table,
      session,
      ref.read(kotsProvider),
    );
    final allServedNow =
        latestKots.isNotEmpty && latestKots.every((k) => k.areAllItemsServed);
    if (!allServedNow) {
      PgToast.warning(
        context,
        'All KOT ordered items must be marked Served before settling.',
        dedupeKey: 'settlement_unserved_guard',
      );
      return;
    }
    if (!_itemsVerified) {
      PgToast.warning(
        context,
        'Confirm the ordered items verification checkbox first.',
        dedupeKey: 'settlement_verify_guard',
      );
      return;
    }
    final nameErr = PgValidators.personNameOptional(
      _customerNameController.text,
    );
    final phoneErr = PgValidators.phoneOptional(_customerPhoneController.text);
    if (nameErr != null || phoneErr != null) {
      setState(() {
        _customerNameError = nameErr;
        _customerPhoneError = phoneErr;
      });
      return;
    }

    if (!computation.canFinalize) {
      PgToast.warning(
        context,
        computation.activeItems.isEmpty
            ? 'No billable items found for this table.'
            : (computation.paymentValidationMessage ??
                  'Verify payment breakdown.'),
        dedupeKey: 'settlement_validation',
      );
      return;
    }

    // Concurrency guard: verify session is still open and not already billed.
    final latestSession = ref
        .read(sessionsProvider)
        .where((s) => s.sessionId == session.sessionId)
        .firstOrNull;
    if (latestSession == null || !latestSession.isOpen) {
      PgToast.warning(
        context,
        'This table session was already settled or closed.',
        dedupeKey: 'session_already_closed',
      );
      return;
    }
    final alreadyBilled = ref.read(billsProvider).any(
      (b) => !b.isVoided && b.sessionId == latestSession.sessionId,
    );
    if (alreadyBilled) {
      PgToast.warning(
        context,
        'An active bill already exists for this table session.',
        dedupeKey: 'session_already_billed',
      );
      return;
    }

    setState(() => _isBusy = true);
    try {
      final notifier = ref.read(appDataProvider.notifier);
      final isClientMode = notifier.isClientMode;
      final billNumber =
          isClientMode ? '' : await notifier.allocateNextBillNumber();
      final now = DateTime.now().toUtc();

      final bill = BillCalculator.buildBill(
        id: _uuid.v4(),
        billNumber: billNumber,
        orderType: OrderType.table,
        computation: computation,
        createdByUserId: user.id,
        createdByName: user.displayName,
        createdAt: now,
        sessionId: latestSession.sessionId,
        tableId: table.id,
        tableCode: table.code,
        customerName: _customerNameController.text,
        customerPhone: _customerPhoneController.text,
      );

      final savedBill = await notifier.createBill(bill);

      if (!isClientMode) {
        await notifier.logEvent(
          category: AuditCategory.billing,
          action: 'BILL_CREATED',
          message:
              'Settled Table ${table.code} bill ${savedBill.billNumber} '
              '(${PgFormatters.inr(savedBill.grandTotal)} via ${savedBill.paymentMode.label}).',
          metadata: {
            'billId': savedBill.id,
            'billNumber': savedBill.billNumber,
            'tableId': table.id,
            'tableCode': table.code,
            'sessionId': latestSession.sessionId,
            'grandTotal': savedBill.grandTotal,
          },
        );
      }

      // Invalidate session token before closing in host/offline mode (Host
      // /close revokes automatically in client mode). Use sessionClosed event
      // type so TableSession JSON is never emitted on tableUpdated channel.
      if (!isClientMode) {
        final revokedSession = latestSession.copyWith(
          token: 'REVOKED_${SecurityUtils.generateToken(byteLength: 8)}',
          status: SessionStatus.closed,
          closedAt: now,
        );
        await notifier.upsertSession(
          revokedSession,
          wsEventType: WsEventType.sessionClosed,
        );
      }

      await notifier.closeSession(latestSession.sessionId);

      if (!isClientMode) {
        await notifier.logEvent(
          category: AuditCategory.sessions,
          action: 'SESSION_CLOSED',
          message:
              'Closed session ${latestSession.sessionId} and freed ${table.code} after ${savedBill.billNumber}.',
          metadata: {
            'sessionId': latestSession.sessionId,
            'tableId': table.id,
            'tableCode': table.code,
            'billNumber': savedBill.billNumber,
          },
        );
      }

      widget.onSettled?.call();

      if (!mounted) return;
      setState(() => _isBusy = false);
      final rootNavigator = Navigator.of(context, rootNavigator: true);
      await showTableSettledAnimationDialog(
        context,
        tableCode: table.code,
        bill: savedBill,
        config: config,
      );
      if (!mounted) return;
      await showReceiptPreviewDialog(context, bill: savedBill, config: config);

      if (mounted) {
        PgToast.success(
          context,
          'Table ${table.code} settled (${savedBill.billNumber})',
          subtitle: PgFormatters.inr(
            savedBill.grandTotal,
            symbol: config.currencySymbol,
          ),
          actionLabel: 'Reprint Receipt',
          onAction: () {
            if (rootNavigator.mounted) {
              unawaited(
                showReceiptPreviewDialog(
                  rootNavigator.context,
                  bill: savedBill,
                  config: config,
                ),
              );
            }
          },
        );
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop(savedBill);
        }
      }
    } on LanMutationException catch (e) {
      if (mounted) {
        setState(() => _isBusy = false);
        PgToast.error(context, e.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isBusy = false);
        PgToast.error(
          context,
          'Could not settle table bill. Please try again.',
        );
      }
    } finally {
      if (mounted && _isBusy) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(restaurantConfigProvider);
    final user = ref.watch(currentUserProvider);
    final tables = ref.watch(tablesProvider);
    final sessions = ref.watch(sessionsProvider);
    final allKots = ref.watch(kotsProvider);

    if (!_gstInitialized) {
      _gstEnabled = config.gstEnabledByDefault;
      _gstInitialized = true;
    }

    final table = _resolveTable(tables);
    final session = _resolveActiveSession(table, sessions);
    final sessionKots = _resolveSessionKots(table, session, allKots);
    final kotEntries = BillCalculator.buildKotEntries(sessionKots);

    // Avoid double-counting: only fall back to session.draftItems when NO KOTs
    // have been fired yet (waiter-verify retains draftItems alongside KOT #1).
    final usingDraftFallback =
        sessionKots.isEmpty && (session?.draftItems.isNotEmpty ?? false);
    final mergedItems = usingDraftFallback
        ? session!.draftItems.where((i) => !i.isVoided).toList()
        : BillCalculator.mergeKots(sessionKots);

    final computation = _compute(mergedItems, user);
    final allKotsServed =
        !usingDraftFallback &&
        sessionKots.isNotEmpty &&
        sessionKots.every((k) => k.areAllItemsServed);
    final unservedItemCount = sessionKots.fold<int>(
      0,
      (s, k) => s + k.unservedItemLineCount,
    );
    final canPrintInterim = user != null && user.role != UserRole.kitchen;
    final canClose = user?.permissions.canCloseSession ?? false;

    final tokens = context.pgTokens;

    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.keyP, control: true):
            _SettlementPrintIntent(),
        SingleActivator(LogicalKeyboardKey.keyP, meta: true):
            _SettlementPrintIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _SettlementPrintIntent: CallbackAction<_SettlementPrintIntent>(
            onInvoke: (_) {
              _triggerPrintShortcut();
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          child: PopScope(
            canPop: !_isBusy,
            child: ColoredBox(
              color: tokens.surfaceLow,
              child: Column(
                children: [
                  PgLinearProcessingBar(
                    isProcessing: _isBusy,
                    color: tokens.primary,
                  ),
                  _buildHeader(table, session, kotEntries.length),
                const Divider(),
                if (table == null || session == null)
                  Expanded(
                    child: PgEmptyState(
                      icon: LucideIcons.receipt,
                      title: table == null
                          ? 'Table Not Found'
                          : 'No Active Session on ${table.code}',
                      message: table == null
                          ? 'This table may have been deleted.'
                          : 'Open a waiter session or verify a customer QR cart before settling.',
                      actionLabel: 'Close',
                      onAction: () => Navigator.of(context).maybePop(),
                    ),
                  )
                else ...[
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final isSplit = constraints.maxWidth >= 680;
                        final kotListPane = _buildKotBreakdown(
                          kotEntries: kotEntries,
                          usingDraftFallback: usingDraftFallback,
                          draftItems: session.draftItems,
                          session: session,
                          voidedCount: computation.voidedItemCount,
                        );
                        final controlsPane = _buildControlsPane(
                          user: user,
                          computation: computation,
                          canClose: canClose,
                          allKotsServed: allKotsServed,
                          unservedItemCount: unservedItemCount,
                        );

                        if (isSplit) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(flex: 6, child: kotListPane),
                              Container(
                                width: 1,
                                color: tokens.hairlineBorder,
                              ),
                              Expanded(flex: 5, child: controlsPane),
                            ],
                          );
                        }

                        return ListView(
                          controller: widget.scrollController,
                          padding: EdgeInsets.zero,
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(AppSpacing.lg),
                              child: _buildKotBreakdownContent(
                                kotEntries: kotEntries,
                                usingDraftFallback: usingDraftFallback,
                                draftItems: session.draftItems,
                                session: session,
                                voidedCount: computation.voidedItemCount,
                              ),
                            ),
                            const Divider(),
                            Padding(
                              padding: const EdgeInsets.all(AppSpacing.lg),
                              child: _buildControlsContent(
                                user: user,
                                computation: computation,
                                canClose: canClose,
                                allKotsServed: allKotsServed,
                                unservedItemCount: unservedItemCount,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  const Divider(),
                  _buildFooter(
                    table: table,
                    session: session,
                    computation: computation,
                    user: user,
                    config: config,
                    canPrintInterim: canPrintInterim,
                    canClose: canClose,
                    allKotsServed: allKotsServed,
                    unservedItemCount: unservedItemCount,
                  ),
                ],
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    TableModel? table,
    TableSession? session,
    int kotCount,
  ) {
    final tokens = context.pgTokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: tokens.secondaryTint,
              borderRadius: AppRadius.controlBorder,
              border: Border.all(
                color: tokens.secondary.withValues(alpha: 0.45),
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              table?.code ?? '—',
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.secondary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  table != null
                      ? 'Settle Table ${table.code}'
                      : 'Table Settlement',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.h2.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
                Wrap(
                  spacing: AppSpacing.xs + 2,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (table != null)
                      Text(
                        table.zone,
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textMuted,
                        ),
                      ),
                    if (session != null)
                      PgBadge(
                        label: '$kotCount KOT${kotCount == 1 ? '' : 's'}',
                        tone: PgBadgeTone.brand,
                        monospace: true,
                      ),
                    if (table?.status == TableStatus.billPrinted)
                      const PgBadge(
                        label: 'Interim Printed',
                        tone: PgBadgeTone.warning,
                      ),
                  ],
                ),
              ],
            ),
          ),
          PgAsyncIconButton(
            tooltip: 'Close',
            showSuccessFeedback: false,
            constraints: const BoxConstraints(
              minWidth: AppSpacing.minTouchTarget,
              minHeight: AppSpacing.minTouchTarget,
            ),
            onPressed: _isBusy ? null : () => Navigator.of(context).maybePop(),
            icon: Icon(LucideIcons.x, size: 20, color: tokens.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildKotBreakdown({
    required List<KotBillLineEntry> kotEntries,
    required bool usingDraftFallback,
    required List<OrderLineItem> draftItems,
    required TableSession session,
    required int voidedCount,
  }) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: _buildKotBreakdownContent(
        kotEntries: kotEntries,
        usingDraftFallback: usingDraftFallback,
        draftItems: draftItems,
        session: session,
        voidedCount: voidedCount,
      ),
    );
  }

  Widget _buildKotBreakdownContent({
    required List<KotBillLineEntry> kotEntries,
    required bool usingDraftFallback,
    required List<OrderLineItem> draftItems,
    required TableSession session,
    required int voidedCount,
  }) {
    final tokens = context.pgTokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Merged KOT Breakdown',
              style: AppTextStyles.h3.copyWith(
                color: tokens.textPrimary,
              ),
            ),
            Text(
              'Session ${session.sessionId.length > 8 ? session.sessionId.substring(0, 8) : session.sessionId}',
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.textMuted,
                fontSize: 11,
              ),
            ),
          ],
        ),
        if (voidedCount > 0) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            '$voidedCount voided line item${voidedCount == 1 ? '' : 's'} automatically excluded from total.',
            style: AppTextStyles.caption.copyWith(color: tokens.danger),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        if (kotEntries.isEmpty && !usingDraftFallback)
          const PgEmptyState(
            icon: LucideIcons.clipboardList,
            title: 'No KOTs in this session',
            message: 'Add items from Waiter Orders before settling.',
          )
        else if (usingDraftFallback) ...[
          Container(
            margin: const EdgeInsets.only(bottom: AppSpacing.md),
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: tokens.secondaryTint,
              borderRadius: AppRadius.controlBorder,
              border: Border.all(
                color: tokens.secondary.withValues(alpha: 0.42),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  LucideIcons.alertTriangle,
                  size: 16,
                  color: tokens.secondary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Showing unverified draft cart items (no KOT fired yet).',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.secondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          _KotGroupCard(
            title: 'Draft Cart',
            sourceBadgeLabel: 'Customer Self-Order',
            sourceTone: PgBadgeTone.warning,
            timestamp: session.createdAt,
            items: draftItems,
          ),
        ] else
          for (final entry in kotEntries) ...[
            _KotGroupCard(
              title: entry.kotNumber,
              kotStatus: entry.status,
              sourceBadgeLabel: switch (entry.source) {
                KotSource.customerSelfOrder => 'Customer Self-Order',
                KotSource.takeawayDirectBill => 'Takeaway',
                KotSource.table => 'Table',
              },
              sourceTone: switch (entry.source) {
                KotSource.customerSelfOrder => PgBadgeTone.brand,
                KotSource.takeawayDirectBill => PgBadgeTone.warning,
                KotSource.table => PgBadgeTone.neutral,
              },
              timestamp: entry.createdAt,
              items: entry.items,
            ),
            const SizedBox(height: AppSpacing.md),
          ],
      ],
    );
  }

  Widget _buildControlsPane({
    required UserAccount? user,
    required BillComputation computation,
    required bool canClose,
    required bool allKotsServed,
    required int unservedItemCount,
  }) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: _buildControlsContent(
        user: user,
        computation: computation,
        canClose: canClose,
        allKotsServed: allKotsServed,
        unservedItemCount: unservedItemCount,
      ),
    );
  }

  Widget _buildControlsContent({
    required UserAccount? user,
    required BillComputation computation,
    required bool canClose,
    required bool allKotsServed,
    required int unservedItemCount,
  }) {
    final tokens = context.pgTokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!allKotsServed)
          Container(
            key: const ValueKey('settlement_unserved_banner'),
            margin: const EdgeInsets.only(bottom: AppSpacing.md),
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: tokens.secondary.withValues(
                alpha: tokens.isDark ? 0.16 : 0.10,
              ),
              borderRadius: AppRadius.controlBorder,
              border: Border.all(
                color: tokens.secondary.withValues(alpha: 0.48),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  LucideIcons.clock,
                  size: 16,
                  color: tokens.secondary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    unservedItemCount > 0
                        ? 'Settlement locked: $unservedItemCount ordered item${unservedItemCount == 1 ? '' : 's'} not marked Served in KOT yet. Complete kitchen serving first.'
                        : 'Settlement locked: verify and serve all KOT items before settling this table.',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.secondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Material(
              color: (_itemsVerified ? tokens.primary : tokens.primary)
                  .withValues(alpha: tokens.isDark ? 0.14 : 0.10),
              shape: RoundedRectangleBorder(
                borderRadius: AppRadius.controlBorder,
                side: BorderSide(
                  color:
                      (_itemsVerified ? tokens.primary : tokens.primary)
                          .withValues(alpha: 0.45),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs,
                ),
                child: CheckboxListTile(
                  key: const ValueKey('settlement_verify_items_checkbox'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: tokens.primary,
                  checkColor: AppColors.darkOnPrimary,
                  value: _itemsVerified,
                  onChanged: (v) => setState(() => _itemsVerified = v ?? false),
                  title: Text(
                    'Verify all ${computation.itemCount} ordered & served item${computation.itemCount == 1 ? '' : 's'} with guest',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    'All KOT items are Served. Confirm items before settling.',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (!canClose) ...[
          Container(
            margin: const EdgeInsets.only(bottom: AppSpacing.md),
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: tokens.danger.withValues(
                alpha: tokens.isDark ? 0.16 : 0.10,
              ),
              borderRadius: AppRadius.controlBorder,
              border: Border.all(
                color: tokens.danger.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  LucideIcons.shieldAlert,
                  size: 16,
                  color: tokens.danger,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Your role can print an interim bill, but settling requires "Close Session" permission.',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.danger,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _customerNameController,
                maxLength: 80,
                onChanged: (v) => setState(
                  () => _customerNameError = PgValidators.personNameOptional(v),
                ),
                buildCounter: (
                  _, {
                  required currentLength,
                  required isFocused,
                  maxLength,
                }) => null,
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textPrimary,
                ),
                decoration: InputDecoration(
                  labelText: 'Customer Name (opt)',
                  isDense: true,
                  errorText: _customerNameError,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: TextField(
                controller: _customerPhoneController,
                keyboardType: TextInputType.phone,
                maxLength: 20,
                onChanged: (v) => setState(
                  () => _customerPhoneError = PgValidators.phoneOptional(v),
                ),
                buildCounter: (
                  _, {
                  required currentLength,
                  required isFocused,
                  maxLength,
                }) => null,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9+\-\s()]')),
                ],
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.textPrimary,
                ),
                decoration: InputDecoration(
                  labelText: 'Phone (opt)',
                  isDense: true,
                  errorText: _customerPhoneError,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        BillingOrderControls(
          computation: computation,
          canApplyDiscount: user?.permissions.canApplyDiscount ?? false,
          maxDiscountPercent: user?.permissions.maxDiscountPercent ?? 0,
          gstEnabled: _gstEnabled,
          onGstChanged: (v) => setState(() => _gstEnabled = v),
          discountType: _discountType,
          discountController: _discountController,
          onDiscountTypeChanged: (t) => setState(() {
            if (t != _discountType) {
              _discountType = t;
              _discountValue = 0;
              _discountController.clear();
            }
          }),
          onDiscountValueChanged: (v) => setState(() => _discountValue = v),
          paymentMode: _paymentMode,
          onPaymentModeChanged: (mode) => setState(() {
            _paymentMode = mode;
            if (mode != PaymentMode.cash) {
              _cashTendered = 0;
              _cashTenderedController.clear();
            }
          }),
          cashTenderedController: _cashTenderedController,
          onCashTenderedChanged: (v) => setState(() => _cashTendered = v),
          splitCashController: _splitCashController,
          splitUpiController: _splitUpiController,
          splitCardController: _splitCardController,
          onSplitChanged: ({cash, upi, card}) => setState(() {
            if (cash != null) _splitCash = cash;
            if (upi != null) _splitUpi = upi;
            if (card != null) _splitCard = card;
          }),
        ),
      ],
    );
  }

  Widget _buildFooter({
    required TableModel table,
    required TableSession session,
    required BillComputation computation,
    required UserAccount? user,
    required RestaurantConfig config,
    required bool canPrintInterim,
    required bool canClose,
    required bool allKotsServed,
    required int unservedItemCount,
  }) {
    final tokens = context.pgTokens;
    final reducedMotion = PgMotion.reduced(context);
    final hasContactErrors =
        _customerNameError != null || _customerPhoneError != null;
    final canSettle =
        canClose &&
        allKotsServed &&
        _itemsVerified &&
        computation.canFinalize &&
        !hasContactErrors;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      color: tokens.surfaceLow,
      child: SafeArea(
        top: false,
        child: Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${computation.itemCount} items • ${computation.gstEnabled ? 'With GST' : 'Without GST'}',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
                PgAnimatedNumber(
                  value: computation.grandTotal,
                  formatter: (v) => PgFormatters.inr(v),
                  style: AppTextStyles.monoLarge.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                PgButton(
                  label: 'Print Interim Bill',
                  icon: LucideIcons.fileText,
                  variant: PgButtonVariant.outline,
                  isLoading: _isBusy,
                  onPressed:
                      (!canPrintInterim || computation.activeItems.isEmpty)
                      ? null
                      : () => _printInterimBill(
                          table: table,
                          session: session,
                          computation: computation,
                          user: user,
                          config: config,
                        ),
                ),
                if (allKotsServed)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: AppRadius.controlBorder,
                      boxShadow: canSettle && !_isBusy
                          ? tokens.subtleGlow(
                              tokens.primary,
                              intensity: 0.45,
                              reducedMotion: reducedMotion,
                            )
                          : const [],
                    ),
                    child: PgButton(
                      label: 'Settle Bill & Free Table',
                      icon: LucideIcons.checkCircle2,
                      isLoading: _isBusy,
                      onPressed: canSettle
                          ? () => _settleBillAndFreeTable(
                              table: table,
                              session: session,
                              computation: computation,
                              user: user,
                              config: config,
                            )
                          : null,
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.secondary.withValues(alpha: 0.14),
                      borderRadius: AppRadius.controlBorder,
                      border: Border.all(
                        color: tokens.secondary.withValues(alpha: 0.42),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.lock,
                          size: 14,
                          color: tokens.secondary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          unservedItemCount > 0
                              ? '$unservedItemCount Item${unservedItemCount == 1 ? '' : 's'} Pending Serve'
                              : 'Awaiting Served KOT',
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.secondary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _KotGroupCard extends StatelessWidget {
  const _KotGroupCard({
    required this.title,
    required this.sourceBadgeLabel,
    required this.sourceTone,
    required this.timestamp,
    required this.items,
    this.kotStatus,
  });

  final String title;
  final String sourceBadgeLabel;
  final PgBadgeTone sourceTone;
  final DateTime timestamp;
  final List<OrderLineItem> items;
  final KotStatus? kotStatus;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final subtotal = PgFormatters.roundMoney(
      items
          .where((i) => !i.isVoided)
          .fold<double>(0, (s, i) => s + i.lineSubtotal),
    );

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tokens.surfaceDefault,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    title,
                    style: AppTextStyles.monoSmall.copyWith(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  PgBadge(label: sourceBadgeLabel, tone: sourceTone),
                ],
              ),
              Text(
                PgFormatters.time(timestamp),
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.textMuted,
                  fontSize: 11,
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Divider(),
          ),
          for (final item in items) ...[
            Opacity(
              opacity: item.isVoided ? 0.5 : 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: PgVegIndicator(
                        dietaryType: item.dietaryType,
                        size: 12,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${item.qty}× ${item.name}',
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: tokens.textPrimary,
                              decoration: item.isVoided
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                          if (item.variantName != null &&
                              item.variantName!.isNotEmpty)
                            Text(
                              item.variantName!,
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.textMuted,
                                fontSize: 11,
                              ),
                            ),
                          if (item.addOns.isNotEmpty)
                            Text(
                              item.addOns.map((a) => '+${a.name}').join(', '),
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.textMuted,
                                fontSize: 11,
                              ),
                            ),
                          if (item.isVoided && item.voidReason.isNotEmpty)
                            Text(
                              'Voided: ${item.voidReason}',
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.danger,
                                fontSize: 11,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    if (!item.isVoided && kotStatus != null) ...[
                      Builder(
                        builder: (_) {
                          final isItemServed =
                              item.isServed || kotStatus == KotStatus.served;
                          return PgBadge(
                            label: isItemServed
                                ? 'Served'
                                : (kotStatus == KotStatus.ready || item.isDone
                                      ? 'Ready'
                                      : 'Processing'),
                            tone: isItemServed
                                ? PgBadgeTone.success
                                : PgBadgeTone.warning,
                          );
                        },
                      ),
                      const SizedBox(width: AppSpacing.sm),
                    ],
                    Text(
                      item.isVoided
                          ? 'VOID'
                          : PgFormatters.inr(item.lineSubtotal),
                      textAlign: TextAlign.right,
                      style: AppTextStyles.monoSmall.copyWith(
                        color: item.isVoided
                            ? tokens.danger
                            : tokens.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              'KOT Subtotal: ${PgFormatters.inr(subtotal)}',
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
