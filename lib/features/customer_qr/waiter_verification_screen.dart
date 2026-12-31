import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import '../tables/widgets/pre_book_table_dialog.dart';
import '../waiter_orders/waiter_add_order_sheet.dart';
import 'customer_qr_service.dart';

/// Waiter QR Order Scanner & Read-Aloud KOT Confirmation Console.
///
/// Guests browse the live hosted web menu, build their cart, call the waiter,
/// and display their self-contained Order QR (`PGO`). The waiter scans it via
/// camera or USB 2D scanner (or pastes the order code), reads back every item
/// aloud with the guest, makes any edits if needed, confirms the table, and
/// places the order directly to Kitchen KOT.
class WaiterVerificationScreen extends ConsumerStatefulWidget {
  const WaiterVerificationScreen({
    super.key,
    this.initialSessionId,
    this.initialTableId,
    this.initialQrPayload,
    this.onOpenActiveOrders,
    this.onOpenKds,
    this.onSessionVerified,
  });

  final String? initialSessionId;
  final String? initialTableId;
  final String? initialQrPayload;
  final VoidCallback? onOpenActiveOrders;
  final VoidCallback? onOpenKds;
  final ValueChanged<VerificationResult>? onSessionVerified;

  @override
  ConsumerState<WaiterVerificationScreen> createState() =>
      _WaiterVerificationScreenState();
}

class _WaiterVerificationScreenState
    extends ConsumerState<WaiterVerificationScreen> {
  final TextEditingController _lookupCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();
  final FocusNode _lookupFocus = FocusNode();

  MobileScannerController? _scannerController;
  bool _cameraOpen = false;
  bool _scanLocked = false;

  // Active scanned Live-Web Order QR state
  ParsedCustomerOrderQr? _scannedOrder;
  String? _selectedTableId;
  String _tableFilter = 'all'; // all | free | active | preBooked
  final Set<int> _unavailableIndices = <int>{};
  final Set<int> _unrecognizedIndices = <int>{};

  // Optional legacy local draft session state (if any legacy draftQr exists)
  String? _legacyDraftSessionId;
  String? _legacyScannedToken;

  List<OrderLineItem> _editableItems = <OrderLineItem>[];
  final Set<int> _checkedIndices = <int>{};

  bool _isBusy = false;
  String? _busyPendingQrId;
  String? _errorMessage;
  VerificationResult? _verifiedResult;
  VoidCallback? _unregisterSearchShortcut;

  bool get _hasLoadedOrder =>
      _scannedOrder != null || _legacyDraftSessionId != null;

  @override
  void initState() {
    super.initState();
    _applyInitialSelection();
    _unregisterSearchShortcut = PlateGridShortcutBus.registerSearch(() {
      if (mounted) _lookupFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _unregisterSearchShortcut?.call();
    _scannerController?.dispose();
    _lookupCtrl.dispose();
    _noteCtrl.dispose();
    _lookupFocus.dispose();
    super.dispose();
  }

  void _applyInitialSelection() {
    final sessions = ref.read(sessionsProvider);
    final tables = ref.read(tablesProvider);

    if (widget.initialTableId != null &&
        widget.initialTableId!.trim().isNotEmpty) {
      final target = widget.initialTableId!.trim().toLowerCase();
      final matchedTbl = tables
          .where(
            (t) =>
                t.id.toLowerCase() == target || t.code.toLowerCase() == target,
          )
          .firstOrNull;
      if (matchedTbl != null) {
        _selectedTableId = matchedTbl.id;
      }
    }

    if (widget.initialQrPayload != null &&
        widget.initialQrPayload!.trim().isNotEmpty) {
      _handleScanOrInput(widget.initialQrPayload!, fromInit: true);
      return;
    }

    if (widget.initialSessionId != null &&
        widget.initialSessionId!.trim().isNotEmpty) {
      final match = sessions
          .where((s) => s.sessionId == widget.initialSessionId!.trim())
          .firstOrNull;
      if (match != null && match.status == SessionStatus.draftQr) {
        _loadLegacyDraftSession(match, fromInit: true);
      } else if (match != null) {
        _errorMessage =
            'Session "${match.sessionId}" is already ${match.status.label.toLowerCase()}.';
      } else {
        _errorMessage = 'Session "${widget.initialSessionId}" was not found.';
      }
      return;
    }

    if (widget.initialTableId != null &&
        widget.initialTableId!.trim().isNotEmpty) {
      final target = widget.initialTableId!.trim().toLowerCase();
      final draft = sessions
          .where(
            (s) =>
                s.status == SessionStatus.draftQr &&
                (s.tableId.toLowerCase() == target ||
                    s.tableCode.toLowerCase() == target),
          )
          .firstOrNull;
      if (draft != null) {
        _loadLegacyDraftSession(draft, fromInit: true);
      }
    }
  }

  void _loadScannedOrder(ParsedCustomerOrderQr parsed, {bool fromInit = false}) {
    final tables = ref.read(tablesProvider);

    void apply() {
      _scannedOrder = parsed;
      _legacyDraftSessionId = null;
      _legacyScannedToken = null;
      _editableItems = parsed.items.map((e) => e.lineItem).toList();
      _unavailableIndices
        ..clear()
        ..addAll([
          for (var i = 0; i < parsed.items.length; i++)
            if (parsed.items[i].isUnavailableWarning) i,
        ]);
      _unrecognizedIndices
        ..clear()
        ..addAll([
          for (var i = 0; i < parsed.items.length; i++)
            if (parsed.items[i].isUnrecognizedItem) i,
        ]);
      _checkedIndices.clear();
      _noteCtrl.text = parsed.orderNote;
      _selectedTableId =
          parsed.matchedTable?.id ??
          _selectedTableId ??
          (tables.isNotEmpty ? tables.first.id : null);
      _errorMessage = null;
      _verifiedResult = null;
      _closeCamera();
    }

    if (fromInit) {
      apply();
    } else {
      setState(apply);
    }
  }

  void _loadLegacyDraftSession(
    TableSession session, {
    String? token,
    bool fromInit = false,
  }) {
    void apply() {
      _scannedOrder = null;
      _legacyDraftSessionId = session.sessionId;
      _legacyScannedToken = token;
      _selectedTableId = session.tableId;
      _editableItems = List<OrderLineItem>.from(session.draftItems);
      _unavailableIndices.clear();
      _unrecognizedIndices.clear();
      _checkedIndices.clear();
      _noteCtrl.text = session.customerNote;
      _lookupCtrl.text = session.sessionId;
      _errorMessage = null;
      _verifiedResult = null;
      _closeCamera();
    }

    if (fromInit) {
      apply();
    } else {
      setState(apply);
    }
  }

  void _handleScanOrInput(String raw, {bool fromInit = false}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      const msg = 'Scan a customer Order QR or paste the order code first.';
      if (fromInit) {
        _errorMessage = msg;
      } else {
        setState(() => _errorMessage = msg);
      }
      return;
    }

    final menuItems = ref.read(menuItemsProvider);
    final tables = ref.read(tablesProvider);
    final config = ref.read(restaurantConfigProvider);

    // 1. Primary path: Self-contained Live Web Order QR (`PGO` v2 / `PLATEGRID_ORDER`)
    final parsedOrder = parseCustomerOrderQrPayload(
      trimmed,
      menuItems: menuItems,
      tables: tables,
      defaultGstPercent: config.defaultGstPercent,
    );
    if (parsedOrder != null) {
      _loadScannedOrder(parsedOrder, fromInit: fromInit);
      if (!fromInit && mounted) {
        PgToast.success(
          context,
          'Loaded ${parsedOrder.orderRef} (${parsedOrder.items.length} dish${parsedOrder.items.length == 1 ? '' : 'es'})',
          subtitle: parsedOrder.matchedTable != null
              ? 'Table ${parsedOrder.matchedTable!.code} • Read aloud & confirm'
              : 'Select serving table, read aloud & confirm',
          dedupeKey: 'qr_order_loaded',
        );
      }
      return;
    }

    // 2. Unified Scanner Path B: Table QR URL (`https://.../?table=T01`) or Table Code (`T01`)
    final matchedTable = parseTableQrPayload(trimmed, tables: tables);
    if (matchedTable != null) {
      void applyTable() {
        _scannedOrder = null;
        _legacyDraftSessionId = null;
        _legacyScannedToken = null;
        _editableItems = <OrderLineItem>[];
        _checkedIndices.clear();
        _unavailableIndices.clear();
        _unrecognizedIndices.clear();
        _selectedTableId = matchedTable.id;
        _errorMessage = null;
        _verifiedResult = null;
        _closeCamera();
      }

      if (fromInit) {
        applyTable();
      } else {
        setState(applyTable);
        if (mounted) {
          PgToast.success(
            context,
            'Table ${matchedTable.code} (${matchedTable.zone}) selected',
            subtitle: matchedTable.isPreBooked
                ? 'Marked Pre-Booked · Tap Start Order to seat or Release Booking'
                : 'Tap "Start Order" below to take items right away',
            dedupeKey: 'qr_table_loaded_${matchedTable.id}',
          );
        }
      }
      return;
    }

    // 3. Fallback: Legacy local draft session QR / ID
    final parsedLegacy = parseCartQrPayload(trimmed);
    if (parsedLegacy != null) {
      final sessions = ref.read(sessionsProvider);
      final match = sessions
          .where(
            (s) =>
                s.sessionId.toLowerCase() ==
                parsedLegacy.sessionId.toLowerCase(),
          )
          .firstOrNull;
      if (match != null && match.status == SessionStatus.draftQr) {
        _loadLegacyDraftSession(
          match,
          token: parsedLegacy.token,
          fromInit: fromInit,
        );
        return;
      }
      final msg = match == null
          ? 'Session "${parsedLegacy.sessionId}" not found.'
          : 'Session "${match.sessionId}" is already ${match.status.label.toLowerCase()}.';
      if (fromInit) {
        _errorMessage = msg;
      } else {
        setState(() => _errorMessage = msg);
      }
      return;
    }

    const msg =
        'Unrecognized QR code. Scan any Table QR (e.g., T01) to start an order, or scan a Customer Order QR from the live web menu to confirm their cart.';
    if (fromInit) {
      _errorMessage = msg;
    } else {
      setState(() => _errorMessage = msg);
    }
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      PgToast.info(context, 'Clipboard is empty.');
      return;
    }
    _lookupCtrl.text = text;
    _handleScanOrInput(text);
  }

  void _toggleCamera() {
    if (_cameraOpen) {
      setState(_closeCamera);
    } else {
      setState(() {
        _errorMessage = null;
        _scanLocked = false;
        _scannerController ??= MobileScannerController();
        _cameraOpen = true;
      });
    }
  }

  void _closeCamera() {
    _cameraOpen = false;
    _scanLocked = false;
  }

  void _resetForNextScan() {
    setState(() {
      _scannedOrder = null;
      _legacyDraftSessionId = null;
      _legacyScannedToken = null;
      _editableItems = <OrderLineItem>[];
      _unavailableIndices.clear();
      _unrecognizedIndices.clear();
      _checkedIndices.clear();
      _noteCtrl.clear();
      _lookupCtrl.clear();
      _errorMessage = null;
      _verifiedResult = null;
    });
    _lookupFocus.requestFocus();
  }

  void _updateItemQty(int index, int delta) {
    setState(() {
      final item = _editableItems[index];
      final nextQty = item.qty + delta;
      if (nextQty <= 0) {
        _removeItemAtLocked(index);
      } else {
        _editableItems[index] = item.copyWith(qty: nextQty);
      }
    });
  }

  void _removeItemAt(int index) {
    setState(() => _removeItemAtLocked(index));
  }

  void _removeItemAtLocked(int removedIndex) {
    _editableItems.removeAt(removedIndex);
    _reindexSetAfterRemoval(_checkedIndices, removedIndex);
    _reindexSetAfterRemoval(_unavailableIndices, removedIndex);
    _reindexSetAfterRemoval(_unrecognizedIndices, removedIndex);
  }

  void _reindexSetAfterRemoval(Set<int> set, int removedIndex) {
    final next = <int>{};
    for (final i in set) {
      if (i < removedIndex) {
        next.add(i);
      } else if (i > removedIndex) {
        next.add(i - 1);
      }
    }
    set
      ..clear()
      ..addAll(next);
  }

  void _toggleCheckAll() {
    setState(() {
      if (_checkedIndices.length == _editableItems.length &&
          _editableItems.isNotEmpty) {
        _checkedIndices.clear();
      } else {
        _checkedIndices
          ..clear()
          ..addAll(List<int>.generate(_editableItems.length, (i) => i));
      }
    });
  }

  Future<void> _startManualOrderOnTable(TableModel table) async {
    final sessions = ref.read(sessionsProvider);
    final activeSession = sessions
        .where(
          (s) =>
              s.isOpen &&
              s.status != SessionStatus.draftQr &&
              (s.sessionId == table.currentSessionId || s.tableId == table.id),
        )
        .firstOrNull;

    final createdKot = await WaiterAddOrderSheet.show(
      context,
      table: table,
      existingSession: activeSession,
    );
    if (createdKot != null && mounted) {
      PgToast.success(
        context,
        'Order sent to Kitchen (${createdKot.kotNumber})',
        subtitle: 'Table ${table.code} • ${createdKot.items.length} item(s)',
        dedupeKey: 'waiter_direct_kot_${createdKot.id}',
      );
    }
  }

  Future<void> _togglePreBookSelectedTable(TableModel table) async {
    await runToggleTablePreBookedFlow(context, ref, table: table);
  }

  Future<void> _openAddMenuItemSheet() async {
    final menuItems = ref.read(menuItemsProvider);
    final categories = ref.read(menuCategoriesProvider);
    final added = await showModalBottomSheet<OrderLineItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _AddMenuItemSheet(
        menuItems: menuItems,
        categories: categories,
        currencySymbol: ref.read(restaurantConfigProvider).currencySymbol,
      ),
    );
    if (added == null || !mounted) return;
    setState(() {
      final existingIdx = _editableItems.indexWhere(
        (line) =>
            line.menuItemId == added.menuItemId &&
            (line.variantName ?? '') == (added.variantName ?? '') &&
            line.notes.trim() == added.notes.trim() &&
            _sameAddOns(line.addOns, added.addOns),
      );
      if (existingIdx >= 0) {
        final cur = _editableItems[existingIdx];
        _editableItems[existingIdx] = cur.copyWith(qty: cur.qty + added.qty);
        _checkedIndices.add(existingIdx);
      } else {
        _editableItems.add(added);
        _checkedIndices.add(_editableItems.length - 1);
      }
      _errorMessage = null;
    });
  }

  bool _sameAddOns(List<OrderAddOn> a, List<OrderAddOn> b) {
    if (a.length != b.length) return false;
    final aNames = a.map((x) => x.name).toList()..sort();
    final bNames = b.map((x) => x.name).toList()..sort();
    for (var i = 0; i < aNames.length; i++) {
      if (aNames[i] != bNames[i]) return false;
    }
    return true;
  }

  Future<void> _approveLegacyDraftQuick(TableSession draft) async {
    if (_isBusy) return;
    if (draft.status != SessionStatus.draftQr || draft.draftItems.isEmpty) {
      _loadLegacyDraftSession(draft);
      return;
    }
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });
    try {
      final result = await verifySessionAndCreateKot(
        repository: ref.read(appDataProvider.notifier),
        currentState: ref.read(appDataProvider),
        sessionId: draft.sessionId,
        items: draft.draftItems,
        customerNote: draft.customerNote,
        suppliedToken: draft.token,
        expectedTableId: draft.tableId,
        actor: ref.read(currentUserProvider),
        authToken: ref.read(authTokenProvider),
      );
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _verifiedResult = result;
      });
      PgToast.success(
        context,
        'Order placed to Kitchen (${result.kot.kotNumber})',
        subtitle:
            'Table ${result.table?.code ?? result.session.tableCode} • ${draft.draftItems.length} item(s)',
        dedupeKey: 'qr_approved_${draft.sessionId}',
      );
      widget.onSessionVerified?.call(result);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _errorMessage = e.toString();
      });
    }
  }

  Future<void> _confirmAndPlaceToKot({
    required List<TableModel> tables,
    required TableSession? legacyDraftSession,
  }) async {
    if (_isBusy) return;
    if (_editableItems.isEmpty) {
      setState(() {
        _errorMessage =
            'Add at least one dish before placing the order to KOT.';
      });
      return;
    }
    if (_checkedIndices.length < _editableItems.length) {
      final remaining = _editableItems.length - _checkedIndices.length;
      setState(() {
        _errorMessage =
            'Please read every dish aloud with the guest and tick all items ($remaining remaining), or tap "Check All".';
      });
      return;
    }

    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    try {
      final VerificationResult result;
      if (_scannedOrder != null) {
        final chosenTable = tables
            .where((t) => t.id == _selectedTableId)
            .firstOrNull;
        if (chosenTable == null) {
          setState(() {
            _isBusy = false;
            _errorMessage = 'Please select a dining table before placing KOT.';
          });
          return;
        }
        result = await confirmScannedOrderAndCreateKot(
          repository: ref.read(appDataProvider.notifier),
          currentState: ref.read(appDataProvider),
          table: chosenTable,
          items: _editableItems,
          orderRef: _scannedOrder!.orderRef,
          customerNote: _noteCtrl.text.trim(),
          actor: ref.read(currentUserProvider),
        );
      } else if (legacyDraftSession != null) {
        result = await verifySessionAndCreateKot(
          repository: ref.read(appDataProvider.notifier),
          currentState: ref.read(appDataProvider),
          sessionId: legacyDraftSession.sessionId,
          items: _editableItems,
          customerNote: _noteCtrl.text.trim(),
          suppliedToken: _legacyScannedToken,
          expectedTableId: legacyDraftSession.tableId,
          actor: ref.read(currentUserProvider),
          authToken: ref.read(authTokenProvider),
        );
      } else {
        setState(() => _isBusy = false);
        return;
      }

      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _verifiedResult = result;
      });
      PgToast.success(
        context,
        'Order placed to Kitchen (${result.kot.kotNumber})',
        subtitle:
            'Table ${result.table?.code ?? result.session.tableCode} • ${_editableItems.length} item(s)',
        dedupeKey: 'kot_placed_${result.kot.id}',
      );
      widget.onSessionVerified?.call(result);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _errorMessage = e.toString();
      });
    }
  }

  Future<void> _rejectLegacyDraft(TableSession session) async {
    final reason = await PgConfirmDialog.showWithReason(
      context,
      title: 'Cancel Draft Order?',
      message: 'Close draft ${session.sessionId} for Table ${session.tableCode}?',
      hintText: 'Reason (e.g., Guest left)',
      confirmLabel: 'Cancel Draft',
      isDestructive: true,
    );
    if (reason == null || !mounted) return;

    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });
    try {
      await closeCustomerSession(
        repository: ref.read(appDataProvider.notifier),
        currentState: ref.read(appDataProvider),
        sessionId: session.sessionId,
        reason: reason,
        actor: ref.read(currentUserProvider),
      );
      if (!mounted) return;
      PgToast.info(context, 'Cancelled draft ${session.sessionId}.');
      setState(() => _isBusy = false);
      _resetForNextScan();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _errorMessage = e.toString();
      });
    }
  }

  Future<void> _approvePendingQrOrder(PendingQrOrder order) async {
    if (_isBusy || _busyPendingQrId != null) return;
    setState(() {
      _busyPendingQrId = order.id;
      _errorMessage = null;
    });
    try {
      final created = await ref
          .read(appDataProvider.notifier)
          .approvePendingQrOrder(order.id);
      if (!mounted) return;
      PgToast.success(
        context,
        created != null && created.kotNumber.isNotEmpty
            ? 'Sent ${created.kotNumber} to Kitchen'
            : 'Guest QR order approved to Kitchen',
        subtitle: 'Table ${order.tableCode} • ${order.items.length} item(s)',
        dedupeKey: 'verify_pending_qr_approved_${order.id}',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.toString());
    } finally {
      if (mounted) setState(() => _busyPendingQrId = null);
    }
  }

  Future<void> _rejectPendingQrOrder(PendingQrOrder order) async {
    if (_isBusy || _busyPendingQrId != null) return;
    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Reject Guest QR Order?',
      message:
          'Discard this guest order for Table ${order.tableCode} (${PgFormatters.inr(order.estimatedTotal, trimZeroDecimals: true)})?',
      confirmLabel: 'Reject Order',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _busyPendingQrId = order.id;
      _errorMessage = null;
    });
    try {
      await ref.read(appDataProvider.notifier).rejectPendingQrOrder(order.id);
      if (!mounted) return;
      PgToast.info(
        context,
        'Rejected guest QR order for Table ${order.tableCode}.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.toString());
    } finally {
      if (mounted) setState(() => _busyPendingQrId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final user = ref.watch(currentUserProvider);
    final config = ref.watch(restaurantConfigProvider);
    final tables = List<TableModel>.from(ref.watch(tablesProvider))
      ..sort((a, b) => a.code.toLowerCase().compareTo(b.code.toLowerCase()));
    final sessions = ref.watch(sessionsProvider);
    final pendingQrOrders =
        ref.watch(pendingQrOrdersProvider).where((o) => o.isPending).toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final activeWaiterCalls = ref.watch(
      appDataProvider.select((s) => s.activeWaiterCalls),
    );

    final waitingLegacyDrafts = sessions
        .where((s) => s.status == SessionStatus.draftQr)
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    final legacyDraftSession = _legacyDraftSessionId == null
        ? null
        : sessions
              .where((s) => s.sessionId == _legacyDraftSessionId)
              .firstOrNull;

    if (!canVerifyCustomerSession(user)) {
      return Scaffold(
        backgroundColor: tokens.canvas,
        body: Center(
          child: PgContentContainer(
            maxWidth: 520,
            child: const PgCard(
              child: PgEmptyState(
                icon: LucideIcons.shieldAlert,
                title: 'Permission Required',
                message:
                    'Your role does not have permission to scan & confirm customer QR orders (requires Verify Customer Session permission).',
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: SafeArea(
        child: PgContentContainer(
          maxWidth: 1440,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final tier = PgBreakpoints.tierOfWidth(width);
              final isSplit = width >= PgBreakpoints.tabletMin;
              final isCompactPhone = PgBreakpoints.isCompactPhoneWidth(width);
              final showChecklistOnly =
                  !isSplit && (_verifiedResult != null || _hasLoadedOrder);
              final lookupWidth = (width * 0.34).clamp(320.0, 420.0);
              final paneGap = tier == PgScreenTier.tablet
                  ? AppSpacing.lg
                  : AppSpacing.xl;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(
                    showBackToLookup: showChecklistOnly,
                    isCompact: isCompactPhone,
                  ),
                  SizedBox(
                    height: isCompactPhone ? AppSpacing.md : AppSpacing.lg,
                  ),
                  if (_errorMessage != null) ...[
                    _buildErrorBanner(_errorMessage!),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  Expanded(
                    child: isSplit
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: lookupWidth,
                                child: SingleChildScrollView(
                                  child: _buildScannerPane(
                                    waitingLegacyDrafts: waitingLegacyDrafts,
                                    pendingQrOrders: pendingQrOrders,
                                    activeWaiterCalls: activeWaiterCalls,
                                    currencySymbol: config.currencySymbol,
                                  ),
                                ),
                              ),
                              SizedBox(width: paneGap),
                              Expanded(
                                child: _buildOrderConfirmationPane(
                                  tables: tables,
                                  sessions: sessions,
                                  legacyDraftSession: legacyDraftSession,
                                  config: config,
                                  isPhone: false,
                                ),
                              ),
                            ],
                          )
                        : showChecklistOnly
                            ? _buildOrderConfirmationPane(
                                tables: tables,
                                sessions: sessions,
                                legacyDraftSession: legacyDraftSession,
                                config: config,
                                isPhone: true,
                              )
                            : SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _buildScannerPane(
                                      waitingLegacyDrafts: waitingLegacyDrafts,
                                      pendingQrOrders: pendingQrOrders,
                                      activeWaiterCalls: activeWaiterCalls,
                                      currencySymbol: config.currencySymbol,
                                    ),
                                    const SizedBox(height: AppSpacing.md),
                                    _buildManualTableStartOrderCard(
                                      tables: tables,
                                      sessions: sessions,
                                      isPhone: true,
                                    ),
                                  ],
                                ),
                              ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildHeader({
    required bool showBackToLookup,
    required bool isCompact,
  }) {
    final tokens = context.pgTokens;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (showBackToLookup) ...[
          PgAsyncIconButton(
            tooltip: 'Back to Scanner',
            onPressed: _resetForNextScan,
            icon: const Icon(LucideIcons.arrowLeft, size: 18),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: tokens.primaryTint,
            borderRadius: AppRadius.controlBorder,
          ),
          alignment: Alignment.center,
          child: Icon(
            LucideIcons.scanLine,
            size: 20,
            color: tokens.primary,
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Scan & Start Order',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.display.copyWith(
                  fontSize: isCompact ? 18 : 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'All-in-one QR scanner: scan Table QR to start order, scan guest Cart QR to confirm KOT, or pick a table.',
                maxLines: isCompact ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(
                  fontSize: 12.5,
                  color: tokens.textSecondary,
                ),
              ),
            ],
          ),
        ),
        if (widget.onOpenKds != null) ...[
          const SizedBox(width: AppSpacing.sm),
          PgButton(
            label: isCompact ? 'KDS' : 'Open KDS',
            icon: LucideIcons.chefHat,
            variant: PgButtonVariant.outline,
            compact: true,
            onPressed: widget.onOpenKds,
          ),
        ],
      ],
    );
  }

  Widget _buildErrorBanner(String message) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm + 2,
      ),
      decoration: BoxDecoration(
        color: tokens.danger.withValues(alpha: 0.12),
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.danger.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.alertCircle, size: 17, color: tokens.danger),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: AppTextStyles.caption.copyWith(
                color: tokens.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Dismiss',
            onPressed: () => setState(() => _errorMessage = null),
            icon: Icon(LucideIcons.x, size: 16, color: tokens.danger),
          ),
        ],
      ),
    );
  }

  Widget _buildScannerPane({
    required List<TableSession> waitingLegacyDrafts,
    required List<PendingQrOrder> pendingQrOrders,
    required List<WaiterCallAlert> activeWaiterCalls,
    required String currencySymbol,
  }) {
    final tokens = context.pgTokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (activeWaiterCalls.isNotEmpty) ...[
          PgCard(
            padding: const EdgeInsets.all(AppSpacing.md),
            borderColor: tokens.secondary.withValues(alpha: 0.55),
            backgroundColor: tokens.secondary.withValues(alpha: 0.08),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      LucideIcons.bellRing,
                      size: 17,
                      color: tokens.secondary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'Waiter Called (${activeWaiterCalls.length})',
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                for (final call in activeWaiterCalls)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.all(AppSpacing.sm + 2),
                    decoration: BoxDecoration(
                      color: tokens.surfaceCard,
                      borderRadius: AppRadius.controlBorder,
                      border: Border.all(color: tokens.hairlineBorder),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Table ${call.tableCode}${call.orderRef.isNotEmpty ? ' · ${call.orderRef}' : ''}',
                                style: AppTextStyles.bodyMedium.copyWith(
                                  color: tokens.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                call.isPreBookedHelp
                                    ? 'Pre-booked table — needs seating assistance'
                                    : '${call.itemCount} item${call.itemCount == 1 ? '' : 's'}'
                                        '${call.estimatedTotal > 0 ? ' · ${PgFormatters.inr(call.estimatedTotal, symbol: currencySymbol, trimZeroDecimals: true)}' : ''}'
                                        '${call.zone.isNotEmpty ? ' · ${call.zone}' : ''}',
                                style: AppTextStyles.caption.copyWith(
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        PgButton(
                          label: 'Scan QR',
                          icon: LucideIcons.scanLine,
                          compact: true,
                          onPressed: () {
                            setState(() {
                              _selectedTableId = call.tableId;
                              if (!_cameraOpen) {
                                _scannerController ??=
                                    MobileScannerController();
                                _scanLocked = false;
                                _cameraOpen = true;
                              }
                            });
                            _lookupFocus.requestFocus();
                          },
                        ),
                        IconButton(
                          tooltip: 'Dismiss',
                          onPressed: () => ref
                              .read(appDataProvider.notifier)
                              .dismissWaiterCall(call.tableId),
                          icon: Icon(
                            LucideIcons.x,
                            size: 16,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        PgCard(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.qrCode, size: 18, color: tokens.primary),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'All-in-One QR Scanner',
                      style: AppTextStyles.h3.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Scan any Table QR (starts order on that table) OR a guest Cart Order QR (loads items to confirm & send to KOT).',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              // Camera scanner button + viewport
              PgButton(
                key: const Key('waiter_toggle_camera_btn'),
                label: _cameraOpen ? 'Close Camera Scanner' : 'Open Camera Scanner',
                icon: _cameraOpen ? LucideIcons.cameraOff : LucideIcons.camera,
                variant: _cameraOpen
                    ? PgButtonVariant.outline
                    : PgButtonVariant.primary,
                expand: true,
                onPressed: _toggleCamera,
              ),
              if (_cameraOpen) ...[
                const SizedBox(height: AppSpacing.md),
                ClipRRect(
                  borderRadius: AppRadius.controlBorder,
                  child: AspectRatio(
                    aspectRatio: 1.25,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        MobileScanner(
                          controller: _scannerController,
                          onDetect: (capture) {
                            if (_scanLocked) return;
                            final raw = capture.barcodes
                                .map((b) => b.rawValue)
                                .whereType<String>()
                                .where((v) => v.trim().isNotEmpty)
                                .firstOrNull;
                            if (raw == null) return;
                            _scanLocked = true;
                            _lookupCtrl.text = raw;
                            _handleScanOrInput(raw);
                          },
                          errorBuilder: (context, error) => Container(
                            color: tokens.surfaceLow,
                            padding: const EdgeInsets.all(AppSpacing.md),
                            alignment: Alignment.center,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.cameraOff,
                                  size: 28,
                                  color: tokens.textMuted,
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                Text(
                                  'Camera unavailable on this PC.\nUse a USB 2D QR scanner or paste the order code below.',
                                  textAlign: TextAlign.center,
                                  style: AppTextStyles.caption.copyWith(
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        IgnorePointer(
                          child: Center(
                            child: Container(
                              width: 170,
                              height: 170,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: tokens.primary,
                                  width: 2.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),

              // USB HID Scanner / Paste input
              TextField(
                key: const Key('waiter_qr_input_field'),
                controller: _lookupCtrl,
                focusNode: _lookupFocus,
                autofocus: true,
                maxLines: 3,
                minLines: 1,
                textInputAction: TextInputAction.done,
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.textPrimary,
                ),
                decoration: InputDecoration(
                  labelText: 'Scan Table QR / Guest Order QR / Table Code',
                  hintText: 'T01 or https://.../?table=T01 or {"t":"PGO",...}',
                  prefixIcon: const Icon(LucideIcons.scanLine, size: 17),
                  suffixIcon: _lookupCtrl.text.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear',
                          onPressed: () {
                            _lookupCtrl.clear();
                            setState(() {});
                          },
                          icon: const Icon(LucideIcons.x, size: 16),
                        )
                      : null,
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: _handleScanOrInput,
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: PgButton(
                      key: const Key('waiter_load_order_btn'),
                      label: 'Load Order',
                      icon: LucideIcons.arrowRight,
                      compact: true,
                      onPressed: () => _handleScanOrInput(_lookupCtrl.text),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  PgButton(
                    key: const Key('waiter_paste_code_btn'),
                    label: 'Paste',
                    icon: LucideIcons.clipboardPaste,
                    variant: PgButtonVariant.outline,
                    compact: true,
                    onPressed: _pasteFromClipboard,
                  ),
                ],
              ),
            ],
          ),
        ),

        if (pendingQrOrders.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          PgCard(
            key: const ValueKey('verify_pending_qr_card'),
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'PENDING GUEST QR APPROVALS (${pendingQrOrders.length})',
                  style: AppTextStyles.label.copyWith(
                    color: tokens.primary,
                    fontSize: 10.5,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                for (final order in pendingQrOrders) ...[
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: tokens.surfaceLow,
                      borderRadius: AppRadius.controlBorder,
                      border: Border.all(
                        color: tokens.primary.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            PgBadge(
                              label: order.tableCode,
                              tone: PgBadgeTone.brand,
                              monospace: true,
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Expanded(
                              child: Text(
                                '${order.items.fold<int>(0, (s, i) => s + i.qty)} item(s) • ${PgFormatters.inr(order.estimatedTotal, symbol: currencySymbol, trimZeroDecimals: true)}',
                                style: AppTextStyles.monoSmall.copyWith(
                                  color: tokens.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          order.items
                              .map((i) => '${i.qty}× ${i.name}')
                              .take(3)
                              .join(', '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                        if (order.customerNote.trim().isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            order.customerNote.trim(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.primary,
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.xs),
                        Row(
                          children: [
                            Expanded(
                              child: PgButton(
                                key: ValueKey('verify_pending_approve_${order.id}'),
                                label: 'Approve -> KOT',
                                icon: LucideIcons.check,
                                compact: true,
                                isLoading: _busyPendingQrId == order.id,
                                onPressed: _busyPendingQrId != null
                                    ? null
                                    : () => _approvePendingQrOrder(order),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            PgButton(
                              key: ValueKey('verify_pending_reject_${order.id}'),
                              label: 'Reject',
                              variant: PgButtonVariant.outline,
                              compact: true,
                              onPressed: _busyPendingQrId != null
                                  ? null
                                  : () => _rejectPendingQrOrder(order),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (order != pendingQrOrders.last)
                    const SizedBox(height: AppSpacing.xs),
                ],
              ],
            ),
          ),
        ],

        if (waitingLegacyDrafts.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          PgCard(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'LOCAL DRAFT CARTS (${waitingLegacyDrafts.length})',
                  style: AppTextStyles.label.copyWith(
                    color: tokens.textMuted,
                    fontSize: 10.5,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                for (final draft in waitingLegacyDrafts)
                  Material(
                    color: Colors.transparent,
                    child: ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                      leading: PgBadge(
                        label: draft.tableCode,
                        tone: PgBadgeTone.warning,
                      ),
                      title: Text(
                        draft.sessionId,
                        style: AppTextStyles.monoSmall.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        '${draft.draftItems.length} item(s)',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                      trailing: PgButton(
                        key: ValueKey('qr_approve_${draft.sessionId}'),
                        label: 'Approve',
                        compact: true,
                        onPressed: _isBusy
                            ? null
                            : () => _approveLegacyDraftQuick(draft),
                      ),
                      onTap: () => _loadLegacyDraftSession(draft),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.md),

        // Waiter Quick Guide Card
        PgCard(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'WAITER ORDER FLOW',
                style: AppTextStyles.label.copyWith(
                  color: tokens.textMuted,
                  fontSize: 10.5,
                  letterSpacing: 0.7,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              const _GuideStepRow(
                step: '1',
                text: 'Guest scans table QR, builds cart on Live Web Menu, and taps Generate Order QR.',
              ),
              const SizedBox(height: AppSpacing.xs + 2),
              const _GuideStepRow(
                step: '2',
                text: 'Scan guest Order QR above to load every dish, variant, add-on & note instantly.',
              ),
              const SizedBox(height: AppSpacing.xs + 2),
              const _GuideStepRow(
                step: '3',
                text: 'Read each item aloud with the guest, adjust qty if needed, and place straight to KOT.',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOrderConfirmationPane({
    required List<TableModel> tables,
    required List<TableSession> sessions,
    required TableSession? legacyDraftSession,
    required RestaurantConfig config,
    required bool isPhone,
  }) {
    final tokens = context.pgTokens;

    // 1. Success State after KOT is placed
    if (_verifiedResult != null) {
      final res = _verifiedResult!;
      final tableLabel = res.table?.code ?? res.session.tableCode;
      return SingleChildScrollView(
        child: PgCard(
          key: const Key('waiter_kot_success_card'),
          padding: const EdgeInsets.all(AppSpacing.xxl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: tokens.successTint,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  LucideIcons.checkCircle2,
                  size: 34,
                  color: tokens.success,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Order Sent to Kitchen!',
                style: AppTextStyles.h1.copyWith(color: tokens.textPrimary),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                res.isAddOnToExistingSession
                    ? '${res.kot.kotNumber} added to Table $tableLabel active dining session.'
                    : '${res.kot.kotNumber} placed and Table $tableLabel is now Active.',
                textAlign: TextAlign.center,
                style: AppTextStyles.body.copyWith(color: tokens.textSecondary),
              ),
              const SizedBox(height: AppSpacing.lg),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                alignment: WrapAlignment.center,
                children: [
                  PgBadge(
                    label: res.kot.kotNumber,
                    tone: PgBadgeTone.success,
                    monospace: true,
                  ),
                  PgBadge(
                    label: 'Table $tableLabel',
                    tone: PgBadgeTone.brand,
                    monospace: true,
                  ),
                  PgBadge(
                    label: '${res.kot.items.length} item(s)',
                    tone: PgBadgeTone.neutral,
                  ),
                  if (!sessions.any((s) => s.status == SessionStatus.draftQr))
                    const PgBadge(
                      label: 'All QR Orders Verified',
                      tone: PgBadgeTone.success,
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xl),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                alignment: WrapAlignment.center,
                children: [
                  PgButton(
                    key: const Key('waiter_scan_next_btn'),
                    label: 'Scan Next Order QR',
                    icon: LucideIcons.scanLine,
                    onPressed: _resetForNextScan,
                  ),
                  if (widget.onOpenKds != null)
                    PgButton(
                      label: 'Open Kitchen KDS',
                      icon: LucideIcons.chefHat,
                      variant: PgButtonVariant.outline,
                      onPressed: widget.onOpenKds,
                    ),
                  if (widget.onOpenActiveOrders != null)
                    PgButton(
                      label: 'Waiter Orders',
                      icon: LucideIcons.clipboardList,
                      variant: PgButtonVariant.outline,
                      onPressed: widget.onOpenActiveOrders,
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    // 2. Empty state when no Cart QR is loaded: show Quick Table Order & Manual Table Selector!
    if (!_hasLoadedOrder) {
      return SingleChildScrollView(
        child: _buildManualTableStartOrderCard(
          tables: tables,
          sessions: sessions,
          isPhone: isPhone,
        ),
      );
    }

    // 3. Active Order Read-Aloud Checklist & Confirmation
    final selectedTable = tables
        .where((t) => t.id == _selectedTableId)
        .firstOrNull;
    final hasActiveSessionOnTable =
        selectedTable != null &&
        sessions.any(
          (s) =>
              s.status == SessionStatus.waiterVerified &&
              (s.sessionId == selectedTable.currentSessionId ||
                  s.tableId == selectedTable.id),
        );

    final subtotal = _editableItems.fold<double>(
      0,
      (sum, item) => sum + item.lineSubtotal,
    );
    final taxTotal = config.gstEnabledByDefault
        ? _editableItems.fold<double>(0, (sum, item) => sum + item.lineTax)
        : 0.0;
    final grandTotal = subtotal + taxTotal;
    final allChecked =
        _editableItems.isNotEmpty &&
        _checkedIndices.length == _editableItems.length;

    return PgCard(
      padding: EdgeInsets.all(isPhone ? AppSpacing.md : AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top Order Meta & Table Selector
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _scannedOrder != null
                            ? 'Order ${_scannedOrder!.orderRef}'
                            : 'Draft ${legacyDraftSession?.sessionId ?? ''}',
                        style: AppTextStyles.h2.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      PgBadge(
                        label: '${_editableItems.length} dish${_editableItems.length == 1 ? '' : 'es'}',
                        tone: PgBadgeTone.brand,
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Read every item aloud with the guest before placing to KOT.',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
              if (_scannedOrder != null)
                SizedBox(
                  width: 240,
                  child: DropdownButtonFormField<String>(
                    key: const Key('waiter_table_dropdown'),
                    isExpanded: true,
                    initialValue: selectedTable?.id,
                    decoration: InputDecoration(
                      labelText: 'Serving Table',
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.sm,
                      ),
                      helperText: hasActiveSessionOnTable
                          ? 'Active session · adds new KOT'
                          : 'Free table · opens session',
                    ),
                    items: tables
                        .map(
                          (t) => DropdownMenuItem<String>(
                            value: t.id,
                            child: Text(
                              '${t.code} · ${t.name} (${t.zone})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => _selectedTableId = v),
                  ),
                )
              else if (legacyDraftSession != null)
                PgBadge(
                  label: 'Table ${legacyDraftSession.tableCode}',
                  tone: PgBadgeTone.brand,
                  monospace: true,
                ),
            ],
          ),

          if (_unavailableIndices.isNotEmpty || _unrecognizedIndices.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: tokens.secondaryTint,
                borderRadius: AppRadius.controlBorder,
                border: Border.all(
                  color: tokens.secondary.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    LucideIcons.alertTriangle,
                    size: 17,
                    color: tokens.secondary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      _unavailableIndices.isNotEmpty
                          ? '${_unavailableIndices.length} dish(es) in this QR are currently marked Out of Stock in POS. Confirm with the guest or remove them before placing KOT.'
                          : '${_unrecognizedIndices.length} dish(es) did not match your current menu catalog. Verify prices before placing KOT.',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: AppSpacing.md),

          // Read-aloud progress + Add Item + Check All controls
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              Text(
                'Confirmed ${_checkedIndices.length} of ${_editableItems.length} items',
                style: AppTextStyles.label.copyWith(
                  color: allChecked ? tokens.success : tokens.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  PgButton(
                    key: const Key('waiter_check_all_btn'),
                    label: allChecked ? 'Uncheck All' : 'Check All',
                    icon: allChecked
                        ? LucideIcons.square
                        : LucideIcons.checkCheck,
                    variant: PgButtonVariant.outline,
                    compact: true,
                    onPressed: _editableItems.isEmpty ? null : _toggleCheckAll,
                  ),
                  PgButton(
                    key: const Key('waiter_add_dish_btn'),
                    label: 'Add Item',
                    icon: LucideIcons.plus,
                    variant: PgButtonVariant.outline,
                    compact: true,
                    onPressed: _openAddMenuItemSheet,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Divider(color: tokens.hairlineBorder),

          // Scrollable Itemized Read-Aloud Checklist
          Expanded(
            child: _editableItems.isEmpty
                ? const PgEmptyState(
                    icon: LucideIcons.utensils,
                    title: 'No Items Left',
                    message: 'Tap "Add Item" to add a dish or scan another Order QR.',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                    itemCount: _editableItems.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.sm),
                    itemBuilder: (context, index) {
                      final item = _editableItems[index];
                      final checked = _checkedIndices.contains(index);
                      final isUnavailable = _unavailableIndices.contains(index);
                      final isUnrecognized = _unrecognizedIndices.contains(index);

                      return InkWell(
                        borderRadius: AppRadius.controlBorder,
                        onTap: () {
                          setState(() {
                            if (checked) {
                              _checkedIndices.remove(index);
                            } else {
                              _checkedIndices.add(index);
                            }
                          });
                        },
                        child: Container(
                          key: ValueKey('waiter_item_row_$index'),
                          padding: const EdgeInsets.all(AppSpacing.md),
                          decoration: BoxDecoration(
                            color: checked
                                ? tokens.successTint.withValues(alpha: 0.45)
                                : tokens.surfaceLow,
                            borderRadius: AppRadius.controlBorder,
                            border: Border.all(
                              color: isUnavailable
                                  ? tokens.secondary
                                  : (checked
                                      ? tokens.success.withValues(alpha: 0.5)
                                      : tokens.hairlineBorder),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Checkbox(
                                key: ValueKey('waiter_item_check_$index'),
                                value: checked,
                                activeColor: tokens.success,
                                onChanged: (v) {
                                  setState(() {
                                    if (v == true) {
                                      _checkedIndices.add(index);
                                    } else {
                                      _checkedIndices.remove(index);
                                    }
                                  });
                                },
                              ),
                              const SizedBox(width: AppSpacing.xs),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        PgVegIndicator(
                                          dietaryType: item.dietaryType,
                                          size: 14,
                                        ),
                                        Text(
                                          item.name,
                                          style: AppTextStyles.bodyMedium
                                              .copyWith(
                                                color: tokens.textPrimary,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                        if (isUnavailable)
                                          const PgBadge(
                                            label: 'Out of Stock',
                                            tone: PgBadgeTone.warning,
                                          ),
                                        if (isUnrecognized)
                                          const PgBadge(
                                            label: 'Custom / Unmatched',
                                            tone: PgBadgeTone.info,
                                          ),
                                      ],
                                    ),
                                    if (item.variantName != null &&
                                        item.variantName!.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(
                                          'Portion: ${item.variantName}',
                                          style: AppTextStyles.caption.copyWith(
                                            color: tokens.textSecondary,
                                          ),
                                        ),
                                      ),
                                    if (item.addOns.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(
                                          'Add-ons: ${item.addOns.map((a) => a.name).join(', ')}',
                                          style: AppTextStyles.caption.copyWith(
                                            color: tokens.textSecondary,
                                          ),
                                        ),
                                      ),
                                    if (item.notes.trim().isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 3),
                                        child: Text(
                                          'Note: ${item.notes}',
                                          style: AppTextStyles.caption.copyWith(
                                            color: tokens.secondary,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    PgFormatters.inr(
                                      item.lineSubtotal,
                                      symbol: config.currencySymbol,
                                    ),
                                    style: AppTextStyles.monoSmall.copyWith(
                                      color: tokens.textPrimary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _QtyMiniBtn(
                                        icon: LucideIcons.minus,
                                        onTap: () => _updateItemQty(index, -1),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                        ),
                                        child: Text(
                                          '${item.qty}',
                                          style: AppTextStyles.monoSmall
                                              .copyWith(
                                                color: tokens.textPrimary,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ),
                                      _QtyMiniBtn(
                                        icon: LucideIcons.plus,
                                        onTap: () => _updateItemQty(index, 1),
                                      ),
                                      const SizedBox(width: 6),
                                      IconButton(
                                        tooltip: 'Remove item',
                                        constraints: const BoxConstraints(
                                          minWidth: 32,
                                          minHeight: 32,
                                        ),
                                        padding: EdgeInsets.zero,
                                        onPressed: () => _removeItemAt(index),
                                        icon: Icon(
                                          LucideIcons.trash2,
                                          size: 16,
                                          color: tokens.danger,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),

          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _noteCtrl,
            decoration: const InputDecoration(
              labelText: 'Kitchen / KOT Note (Optional)',
              hintText: 'e.g., Less spicy, serve starters first...',
              prefixIcon: Icon(LucideIcons.messageSquare, size: 16),
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // Summary + Confirm to KOT Bar
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: tokens.surfaceLow,
              borderRadius: AppRadius.controlBorder,
              border: Border.all(color: tokens.hairlineBorder),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.sm,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Estimated Order Total',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                    Text(
                      PgFormatters.inr(
                        grandTotal,
                        symbol: config.currencySymbol,
                      ),
                      style: AppTextStyles.h2.copyWith(
                        color: tokens.textPrimary,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    if (legacyDraftSession != null)
                      PgButton(
                        label: 'Reject Draft',
                        variant: PgButtonVariant.outline,
                        onPressed: _isBusy
                            ? null
                            : () => _rejectLegacyDraft(legacyDraftSession),
                      )
                    else
                      PgButton(
                        label: 'Discard',
                        variant: PgButtonVariant.outline,
                        onPressed: _isBusy ? null : _resetForNextScan,
                      ),
                    PgButton(
                      key: const Key('waiter_confirm_kot_btn'),
                      label: 'Confirm & Place Order to KOT',
                      icon: LucideIcons.send,
                      isLoading: _isBusy,
                      onPressed: _isBusy
                          ? null
                          : () => _confirmAndPlaceToKot(
                              tables: tables,
                              legacyDraftSession: legacyDraftSession,
                            ),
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

  Widget _buildManualTableStartOrderCard({
    required List<TableModel> tables,
    required List<TableSession> sessions,
    required bool isPhone,
  }) {
    final tokens = context.pgTokens;
    final selectedTable = tables
        .where((t) => t.id == _selectedTableId)
        .firstOrNull;
    final selectedHasActive =
        selectedTable != null &&
        (selectedTable.status == TableStatus.activeSession ||
            selectedTable.status == TableStatus.billPrinted ||
            sessions.any(
              (s) =>
                  s.isOpen &&
                  s.status != SessionStatus.draftQr &&
                  (s.sessionId == selectedTable.currentSessionId ||
                      s.tableId == selectedTable.id),
            ));

    final filteredTables = tables.where((t) {
      final isActive =
          t.status == TableStatus.activeSession ||
          t.status == TableStatus.billPrinted;
      return switch (_tableFilter) {
        'free' => t.status == TableStatus.free,
        'active' => isActive,
        'preBooked' => t.isPreBooked,
        _ => true,
      };
    }).toList();

    final freeCount = tables.where((t) => t.status == TableStatus.free).length;
    final activeCount = tables
        .where(
          (t) =>
              t.status == TableStatus.activeSession ||
              t.status == TableStatus.billPrinted,
        )
        .length;
    final bookedCount = tables.where((t) => t.isPreBooked).length;

    return PgCard(
      key: const Key('waiter_manual_table_card'),
      padding: EdgeInsets.all(isPhone ? AppSpacing.lg : AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: tokens.primaryTint,
                  borderRadius: AppRadius.controlBorder,
                ),
                alignment: Alignment.center,
                child: Icon(
                  LucideIcons.utensilsCrossed,
                  size: 18,
                  color: tokens.primary,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Select Table & Start Order',
                      style: AppTextStyles.h3.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                    Text(
                      'Scan a Table QR above or tap any table below to start an order or manage Pre-Bookings.',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),

          // Selected table action bar (highlighted when scanned or tapped)
          if (selectedTable != null) ...[
            Container(
              key: const Key('waiter_selected_table_banner'),
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: selectedTable.isPreBooked
                    ? const Color(0xFFAF52DE).withValues(alpha: 0.10)
                    : tokens.primaryTint,
                borderRadius: AppRadius.cardBorder,
                border: Border.all(
                  color: selectedTable.isPreBooked
                      ? const Color(0xFFAF52DE).withValues(alpha: 0.45)
                      : tokens.primary.withValues(alpha: 0.35),
                ),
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
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'Table ${selectedTable.code} · ${selectedTable.name}',
                                  style: AppTextStyles.h3.copyWith(
                                    color: tokens.textPrimary,
                                  ),
                                ),
                                PgBadge(
                                  label: selectedHasActive
                                      ? 'Active Order'
                                      : (selectedTable.isPreBooked
                                            ? 'Pre-Booked'
                                            : 'Free'),
                                  tone: selectedHasActive
                                      ? PgBadgeTone.brand
                                      : (selectedTable.isPreBooked
                                            ? PgBadgeTone.warning
                                            : PgBadgeTone.success),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              selectedTable.isPreBooked
                                  ? [
                                      'Pre-Booked',
                                      if (selectedTable.preBookedGuestName.isNotEmpty)
                                        selectedTable.preBookedGuestName,
                                      if (selectedTable.preBookedTime.isNotEmpty)
                                        selectedTable.preBookedTime,
                                      if (selectedTable.preBookedNote.isNotEmpty)
                                        selectedTable.preBookedNote,
                                    ].join(' • ')
                                  : '${selectedTable.zone} • ${selectedTable.capacity} seats',
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      PgButton(
                        key: const Key('waiter_start_table_order_btn'),
                        label: selectedHasActive
                            ? 'Add Items to ${selectedTable.code}'
                            : (selectedTable.isPreBooked
                                  ? 'Seat & Start Order (${selectedTable.code})'
                                  : 'Start Order on ${selectedTable.code}'),
                        icon: LucideIcons.plusCircle,
                        compact: isPhone,
                        onPressed: () =>
                            _startManualOrderOnTable(selectedTable),
                      ),
                      if (!selectedHasActive)
                        PgButton(
                          key: const Key('waiter_toggle_prebook_btn'),
                          label: selectedTable.isPreBooked
                              ? 'Release Pre-Booking'
                              : 'Mark Pre-Booked',
                          icon: selectedTable.isPreBooked
                              ? LucideIcons.calendarX2
                              : LucideIcons.calendarClock,
                          variant: PgButtonVariant.outline,
                          compact: isPhone,
                          onPressed: () =>
                              _togglePreBookSelectedTable(selectedTable),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],

          // Quick status filter pills
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _TableFilterChip(
                  label: 'All (${tables.length})',
                  selected: _tableFilter == 'all',
                  onTap: () => setState(() => _tableFilter = 'all'),
                ),
                const SizedBox(width: AppSpacing.xs + 2),
                _TableFilterChip(
                  label: 'Free ($freeCount)',
                  selected: _tableFilter == 'free',
                  onTap: () => setState(() => _tableFilter = 'free'),
                ),
                const SizedBox(width: AppSpacing.xs + 2),
                _TableFilterChip(
                  label: 'Active ($activeCount)',
                  selected: _tableFilter == 'active',
                  onTap: () => setState(() => _tableFilter = 'active'),
                ),
                const SizedBox(width: AppSpacing.xs + 2),
                _TableFilterChip(
                  label: 'Pre-Booked ($bookedCount)',
                  selected: _tableFilter == 'preBooked',
                  onTap: () => setState(() => _tableFilter = 'preBooked'),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          if (filteredTables.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
              child: PgEmptyState(
                icon: LucideIcons.armchair,
                title: 'No Tables in Filter',
                message: 'Switch filter above to view all dining tables.',
              ),
            )
          else
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final t in filteredTables)
                  _QuickTableTile(
                    table: t,
                    isSelected: t.id == _selectedTableId,
                    isActive:
                        t.status == TableStatus.activeSession ||
                        t.status == TableStatus.billPrinted,
                    onTap: () => setState(() {
                      _selectedTableId = t.id;
                      _errorMessage = null;
                    }),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _TableFilterChip extends StatelessWidget {
  const _TableFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.pillBorder,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? tokens.primaryTint : tokens.surfaceLow,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected ? tokens.primary : tokens.hairlineBorder,
          ),
        ),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            color: selected ? tokens.primary : tokens.textSecondary,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _QuickTableTile extends StatelessWidget {
  const _QuickTableTile({
    required this.table,
    required this.isSelected,
    required this.isActive,
    required this.onTap,
  });

  final TableModel table;
  final bool isSelected;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final Color statusColor;
    final String statusText;
    if (isActive) {
      statusColor = tokens.tableDiningColor;
      statusText = 'Active';
    } else if (table.isPreBooked) {
      statusColor = const Color(0xFFAF52DE);
      statusText = 'Booked';
    } else {
      statusColor = tokens.success;
      statusText = 'Free';
    }

    return InkWell(
      key: ValueKey('waiter_table_tile_${table.code}'),
      onTap: onTap,
      borderRadius: AppRadius.controlBorder,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        width: 112,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected
              ? tokens.primaryTint
              : statusColor.withValues(alpha: tokens.isDark ? 0.12 : 0.06),
          borderRadius: AppRadius.controlBorder,
          border: Border.all(
            color: isSelected
                ? tokens.primary
                : statusColor.withValues(alpha: 0.40),
            width: isSelected ? 1.8 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    table.code,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.monoSmall.copyWith(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              statusText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: statusColor,
              ),
            ),
            Text(
              table.zone,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                fontSize: 10.5,
                color: tokens.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GuideStepRow extends StatelessWidget {
  const _GuideStepRow({required this.step, required this.text});

  final String step;
  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            color: tokens.primaryTint,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            step,
            style: AppTextStyles.caption.copyWith(
              color: tokens.primary,
              fontWeight: FontWeight.w700,
              fontSize: 11,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            text,
            style: AppTextStyles.caption.copyWith(color: tokens.textSecondary),
          ),
        ),
      ],
    );
  }
}

class _QtyMiniBtn extends StatelessWidget {
  const _QtyMiniBtn({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: tokens.surfaceCard,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: tokens.hairlineBorder),
        ),
        alignment: Alignment.center,
        child: Icon(icon, size: 14, color: tokens.textPrimary),
      ),
    );
  }
}

class _AddMenuItemSheet extends StatefulWidget {
  const _AddMenuItemSheet({
    required this.menuItems,
    required this.categories,
    required this.currencySymbol,
  });

  final List<MenuItem> menuItems;
  final List<MenuCategory> categories;
  final String currencySymbol;

  @override
  State<_AddMenuItemSheet> createState() => _AddMenuItemSheetState();
}

class _AddMenuItemSheetState extends State<_AddMenuItemSheet> {
  String _query = '';
  DietaryType? _dietFilter;
  String? _categoryFilter;

  Future<void> _selectItem(MenuItem item) async {
    if (item.variants.isEmpty && item.addOns.isEmpty) {
      Navigator.of(context).pop(
        OrderLineItem(
          menuItemId: item.id,
          name: item.name,
          qty: 1,
          unitPrice: item.price,
          gstPercent: item.gstPercent,
          dietaryType: item.dietaryType,
        ),
      );
      return;
    }

    MenuVariant? chosenVariant =
        item.variants.isNotEmpty ? item.variants.first : null;
    final chosenAddOns = <OrderAddOn>{};
    final noteCtrl = TextEditingController();

    final configured = await showDialog<OrderLineItem>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final tokens = ctx.pgTokens;
          return AlertDialog(
            title: Text(
              item.name,
              style: AppTextStyles.h2.copyWith(color: tokens.textPrimary),
            ),
            content: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (item.variants.isNotEmpty) ...[
                      Text(
                        'PORTION / VARIANT',
                        style: AppTextStyles.label.copyWith(
                          color: tokens.textMuted,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      RadioGroup<MenuVariant>(
                        groupValue: chosenVariant,
                        onChanged: (val) =>
                            setDialogState(() => chosenVariant = val),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final v in item.variants)
                              RadioListTile<MenuVariant>(
                                value: v,
                                activeColor: tokens.primary,
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  v.name,
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    color: tokens.textPrimary,
                                  ),
                                ),
                                secondary: Text(
                                  PgFormatters.inr(
                                    v.price,
                                    symbol: widget.currencySymbol,
                                  ),
                                  style: AppTextStyles.monoSmall.copyWith(
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    if (item.addOns.isNotEmpty) ...[
                      Text(
                        'ADD-ONS',
                        style: AppTextStyles.label.copyWith(
                          color: tokens.textMuted,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      for (final a in item.addOns)
                        CheckboxListTile(
                          value: chosenAddOns.any((x) => x.name == a.name),
                          activeColor: tokens.primary,
                          checkColor: tokens.onPrimary,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            a.name,
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: tokens.textPrimary,
                            ),
                          ),
                          secondary: Text(
                            '+${PgFormatters.inr(a.price, symbol: widget.currencySymbol)}',
                            style: AppTextStyles.monoSmall.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                          onChanged: (checked) {
                            setDialogState(() {
                              if (checked == true) {
                                chosenAddOns.add(
                                  OrderAddOn(name: a.name, price: a.price),
                                );
                              } else {
                                chosenAddOns.removeWhere(
                                  (x) => x.name == a.name,
                                );
                              }
                            });
                          },
                        ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    TextField(
                      controller: noteCtrl,
                      style: AppTextStyles.body.copyWith(
                        color: tokens.textPrimary,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Item Note (Optional)',
                        hintText: 'Less spicy, no onion...',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              PgButton(
                label: 'Cancel',
                variant: PgButtonVariant.outline,
                onPressed: () => Navigator.of(ctx).pop(),
              ),
              PgButton(
                label: 'Add Dish',
                onPressed: () => Navigator.of(ctx).pop(
                  OrderLineItem(
                    menuItemId: item.id,
                    name: item.name,
                    variantName: chosenVariant?.name,
                    addOns: chosenAddOns.toList(),
                    qty: 1,
                    unitPrice: chosenVariant?.price ?? item.price,
                    gstPercent: item.gstPercent,
                    notes: noteCtrl.text.trim(),
                    dietaryType: item.dietaryType,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
    noteCtrl.dispose();
    if (configured != null && mounted) {
      Navigator.of(context).pop(configured);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final q = _query.trim().toLowerCase();
    final available = widget.menuItems.where((m) {
      if (!m.isAvailable) return false;
      if (_dietFilter != null && m.dietaryType != _dietFilter) return false;
      if (_categoryFilter != null && m.categoryId != _categoryFilter) {
        return false;
      }
      if (q.isNotEmpty &&
          !m.name.toLowerCase().contains(q) &&
          !m.description.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        return Material(
          color: tokens.surfaceHigh,
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            side: BorderSide(color: tokens.hairlineBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: tokens.hairlineBorder,
                      borderRadius: AppRadius.pillBorder,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Add Menu Item',
                        style: AppTextStyles.h2.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    PgAsyncIconButton(
                      tooltip: 'Close',
                      showSuccessFeedback: false,
                      constraints: const BoxConstraints(
                        minWidth: AppSpacing.minTouchTarget,
                        minHeight: AppSpacing.minTouchTarget,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(LucideIcons.x, color: tokens.textSecondary),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                PgSearchField(
                  hintText: 'Search menu items...',
                  onChanged: (val) => setState(() => _query = val),
                ),
                const SizedBox(height: AppSpacing.sm),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _filterChip('All', _dietFilter == null, () {
                        setState(() => _dietFilter = null);
                      }),
                      const SizedBox(width: AppSpacing.xs),
                      _filterChip('Veg', _dietFilter == DietaryType.veg, () {
                        setState(() => _dietFilter = DietaryType.veg);
                      }),
                      const SizedBox(width: AppSpacing.xs),
                      _filterChip(
                        'Non-Veg',
                        _dietFilter == DietaryType.nonVeg,
                        () {
                          setState(() => _dietFilter = DietaryType.nonVeg);
                        },
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      _filterChip('Egg', _dietFilter == DietaryType.egg, () {
                        setState(() => _dietFilter = DietaryType.egg);
                      }),
                      if (widget.categories.isNotEmpty) ...[
                        const SizedBox(width: AppSpacing.sm),
                        for (final cat in widget.categories) ...[
                          _filterChip(
                            cat.name,
                            _categoryFilter == cat.id,
                            () => setState(
                              () => _categoryFilter =
                                  _categoryFilter == cat.id ? null : cat.id,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                        ],
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Expanded(
                  child: available.isEmpty
                      ? const PgEmptyState(
                          icon: LucideIcons.search,
                          title: 'No matching items',
                          message:
                              'Try clearing your search or dietary filter.',
                        )
                      : ListView.separated(
                          controller: scrollController,
                          itemCount: available.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, idx) {
                            final item = available[idx];
                            return Material(
                              color: Colors.transparent,
                              child: ListTile(
                                minVerticalPadding: AppSpacing.md,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.xs,
                                ),
                                leading: PgVegIndicator(
                                  dietaryType: item.dietaryType,
                                ),
                                title: Text(
                                  item.name,
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    color: tokens.textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  PgFormatters.inr(
                                    item.price,
                                    symbol: widget.currencySymbol,
                                  ),
                                  style: AppTextStyles.monoSmall.copyWith(
                                    color: tokens.textSecondary,
                                  ),
                                ),
                                trailing: Icon(
                                  LucideIcons.plusCircle,
                                  color: tokens.primary,
                                ),
                                onTap: () => _selectItem(item),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _filterChip(String label, bool selected, VoidCallback onTap) {
    final tokens = context.pgTokens;
    return PgAsyncInkWell(
      borderRadius: AppRadius.pillBorder,
      showProgressBar: false,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? tokens.primary : tokens.surfaceDefault,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected ? tokens.primary : tokens.hairlineBorder,
          ),
        ),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            color: selected ? tokens.onPrimary : tokens.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
