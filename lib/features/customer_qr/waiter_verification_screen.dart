import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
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

enum _QrWorkspaceStage { choose, directOrder }

/// Waiter Order Intake & QR Verification Console (`Scan & Order`).
///
/// Opens in a calm, Apple-inspired full-page two-option hub:
/// 1. **Scan QR** — launches the immersive full-screen QR camera viewfinder
///    (and supports USB 2D scanners / pasted payloads) for Guest Order QRs and
///    Table QRs.
/// 2. **Take Direct Order** — guided two-step flow: first select a dining
///    table (Free, Active, or Pre-Booked), then start taking dishes straight
///    to Kitchen KOT.
class WaiterVerificationScreen extends ConsumerStatefulWidget {
  const WaiterVerificationScreen({
    super.key,
    this.initialSessionId,
    this.initialTableId,
    this.initialQrPayload,
    this.autoOpenCamera,
    this.onOpenActiveOrders,
    this.onOpenKds,
    this.onSessionVerified,
  });

  final String? initialSessionId;
  final String? initialTableId;
  final String? initialQrPayload;

  /// When explicitly `true`, launches directly into the full-screen camera
  /// scanner view. Defaults to `false` so the screen opens on the full-page
  /// two-option hub (`Scan QR` or `Take Direct Order`).
  final bool? autoOpenCamera;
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
  _QrWorkspaceStage _stage = _QrWorkspaceStage.choose;
  bool _cameraOpen = false;
  bool _torchOn = false;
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

  bool get _supportsNativeCamera =>
      !PgMotion.isTestEnvironment &&
      (kIsWeb ||
          defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  void initState() {
    super.initState();
    _applyInitialSelection();
    final hasInitialPayload =
        (widget.initialQrPayload != null &&
            widget.initialQrPayload!.trim().isNotEmpty) ||
        (widget.initialSessionId != null &&
            widget.initialSessionId!.trim().isNotEmpty);
    if (!hasInitialPayload &&
        !_hasLoadedOrder &&
        widget.initialTableId != null &&
        widget.initialTableId!.trim().isNotEmpty) {
      _stage = _QrWorkspaceStage.directOrder;
    }
    final shouldAutoOpen =
        widget.autoOpenCamera == true &&
        !hasInitialPayload &&
        !_hasLoadedOrder &&
        _errorMessage == null;
    if (shouldAutoOpen) {
      _cameraOpen = true;
      if (_supportsNativeCamera) {
        _scannerController ??= MobileScannerController();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _cameraOpen) {
          ref.read(qrScannerFullscreenProvider.notifier).state = true;
        }
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(qrScannerFullscreenProvider.notifier).state = false;
        }
      });
    }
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
      _closeCamera(syncShell: !fromInit);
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
      _closeCamera(syncShell: !fromInit);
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
        _stage = _QrWorkspaceStage.directOrder;
        _errorMessage = null;
        _verifiedResult = null;
        _closeCamera(syncShell: !fromInit);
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

  void _openCamera() {
    setState(() {
      _errorMessage = null;
      _scanLocked = false;
      _torchOn = false;
      if (_supportsNativeCamera) {
        _scannerController ??= MobileScannerController();
      }
      _cameraOpen = true;
    });
    ref.read(qrScannerFullscreenProvider.notifier).state = true;
  }

  void _closeCamera({bool syncShell = true}) {
    _cameraOpen = false;
    _scanLocked = false;
    _torchOn = false;
    if (syncShell && mounted) {
      ref.read(qrScannerFullscreenProvider.notifier).state = false;
    }
  }

  Future<void> _toggleTorch() async {
    final ctrl = _scannerController;
    if (ctrl == null) return;
    try {
      await ctrl.toggleTorch();
      if (mounted) setState(() => _torchOn = !_torchOn);
    } catch (_) {}
  }

  Future<void> _switchCameraFacing() async {
    final ctrl = _scannerController;
    if (ctrl == null) return;
    try {
      await ctrl.switchCamera();
    } catch (_) {}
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
      _stage = _QrWorkspaceStage.choose;
    });
    _lookupFocus.requestFocus();
  }

  void _openDirectOrderStage() {
    setState(() {
      _errorMessage = null;
      _stage = _QrWorkspaceStage.directOrder;
      if (_cameraOpen) {
        _closeCamera();
      }
    });
  }

  void _returnToChooseStage() {
    setState(() {
      _scannedOrder = null;
      _legacyDraftSessionId = null;
      _legacyScannedToken = null;
      _editableItems = <OrderLineItem>[];
      _unavailableIndices.clear();
      _unrecognizedIndices.clear();
      _checkedIndices.clear();
      _errorMessage = null;
      _verifiedResult = null;
      _stage = _QrWorkspaceStage.choose;
    });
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

    final pendingCount = pendingQrOrders.length + waitingLegacyDrafts.length;
    final freeTablesCount = tables
        .where((t) => t.status == TableStatus.free)
        .length;
    final activeTablesCount = tables
        .where(
          (t) =>
              t.status == TableStatus.activeSession ||
              t.status == TableStatus.billPrinted,
        )
        .length;
    final isOrderReviewing = _verifiedResult != null || _hasLoadedOrder;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        if (_cameraOpen)
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              setState(() => _closeCamera()),
        if (!_cameraOpen &&
            (_stage == _QrWorkspaceStage.directOrder || isOrderReviewing))
          const SingleActivator(LogicalKeyboardKey.escape):
              _returnToChooseStage,
      },
      child: Scaffold(
        backgroundColor: _cameraOpen ? const Color(0xFF05080C) : tokens.canvas,
        body: AnimatedSwitcher(
          duration: PgMotion.duration(
            context,
            const Duration(milliseconds: 260),
          ),
          switchInCurve: PgMotion.emphasizedDecelerate,
          switchOutCurve: PgMotion.emphasizedAccelerate,
          child: _cameraOpen
              ? _buildFullScreenCameraView(
                  key: const ValueKey('qr_fullscreen_camera_view'),
                  pendingCount: pendingCount,
                  waiterCallCount: activeWaiterCalls.length,
                )
              : SafeArea(
                  key: const ValueKey('qr_main_apple_page'),
                  child: PgContentContainer(
                    maxWidth: 1320,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final width = constraints.maxWidth;
                        final isCompactPhone =
                            PgBreakpoints.isCompactPhoneWidth(width);

                        return AnimatedSwitcher(
                          duration: PgMotion.duration(
                            context,
                            const Duration(milliseconds: 240),
                          ),
                          switchInCurve: PgMotion.emphasizedDecelerate,
                          switchOutCurve: PgMotion.emphasizedAccelerate,
                          child: isOrderReviewing
                              ? _buildOrderReviewStage(
                                  key: const ValueKey('qr_order_review_stage'),
                                  tables: tables,
                                  sessions: sessions,
                                  legacyDraftSession: legacyDraftSession,
                                  config: config,
                                  isCompact: isCompactPhone,
                                )
                              : _stage == _QrWorkspaceStage.directOrder
                              ? _buildDirectOrderStage(
                                  key: const ValueKey('qr_direct_order_stage'),
                                  tables: tables,
                                  sessions: sessions,
                                  freeTablesCount: freeTablesCount,
                                  isCompact: isCompactPhone,
                                )
                              : _buildTwoOptionHubStage(
                                  key: const ValueKey('qr_choose_stage'),
                                  width: width,
                                  isCompact: isCompactPhone,
                                  freeTablesCount: freeTablesCount,
                                  activeTablesCount: activeTablesCount,
                                  totalTablesCount: tables.length,
                                  pendingQrOrders: pendingQrOrders,
                                  waitingLegacyDrafts: waitingLegacyDrafts,
                                  activeWaiterCalls: activeWaiterCalls,
                                  currencySymbol: config.currencySymbol,
                                ),
                        );
                      },
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  /// First full-page Apple-style two-option launch hub:
  /// 1. **Scan QR** (Camera / USB scanner)
  /// 2. **Take Direct Order** (Step 1: Select Table -> Step 2: Start Order)
  Widget _buildTwoOptionHubStage({
    required Key key,
    required double width,
    required bool isCompact,
    required int freeTablesCount,
    required int activeTablesCount,
    required int totalTablesCount,
    required List<PendingQrOrder> pendingQrOrders,
    required List<TableSession> waitingLegacyDrafts,
    required List<WaiterCallAlert> activeWaiterCalls,
    required String currencySymbol,
  }) {
    final tokens = context.pgTokens;
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
    final brass = PgThemeRevealPalette.brassFor(isDark: tokens.isDark);
    final isWide = width >= 720;
    final hasLiveQueue =
        activeWaiterCalls.isNotEmpty ||
        pendingQrOrders.isNotEmpty ||
        waitingLegacyDrafts.isNotEmpty;

    final scanCard = _QrPrimaryOptionCard(
      key: const Key('qr_option_scan_qr'),
      ctaButtonKey: const Key('waiter_toggle_camera_btn'),
      icon: LucideIcons.scanLine,
      ctaIcon: LucideIcons.camera,
      accent: agave,
      eyebrow: 'QR CAMERA & USB SCANNER',
      title: 'Scan QR',
      description:
          'Launch full-screen camera to scan a Guest Order QR or Table QR code instantly.',
      highlights: const ['Guest Order QR', 'Table QR', 'Read-Aloud KOT'],
      ctaLabel: 'Open Camera',
      compact: isCompact,
      onTap: _openCamera,
    );

    final directOrderCard = _QrPrimaryOptionCard(
      key: const Key('qr_option_direct_order'),
      icon: LucideIcons.utensilsCrossed,
      ctaIcon: LucideIcons.arrowRight,
      accent: brass,
      eyebrow: 'STEP 1: TABLE  ·  STEP 2: ORDER',
      title: 'Take Direct Order',
      description:
          'First select any Free, Active, or Pre-Booked table, then take dishes straight to Kitchen KOT.',
      highlights: [
        '$freeTablesCount Free Table${freeTablesCount == 1 ? '' : 's'}',
        '$activeTablesCount Active',
        'Instant KOT',
      ],
      ctaLabel: 'Select Table',
      compact: isCompact,
      onTap: _openDirectOrderStage,
    );

    return LayoutBuilder(
      key: key,
      builder: (context, viewport) {
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            vertical: isCompact ? AppSpacing.sm : AppSpacing.lg,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (viewport.maxHeight - (isCompact ? 16 : 32)).clamp(
                0.0,
                double.infinity,
              ),
            ),
            child: Column(
              mainAxisAlignment: hasLiveQueue
                  ? MainAxisAlignment.start
                  : MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Calm Apple hero heading + live floor status
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: AppSpacing.md,
                          runSpacing: AppSpacing.sm,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Scan & Start Order',
                                  style: AppTextStyles.display.copyWith(
                                    fontSize: isCompact ? 22 : 28,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.6,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Choose to scan a QR code or select a table to take a direct order.',
                                  style: AppTextStyles.body.copyWith(
                                    fontSize: isCompact ? 13 : 14.5,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.xs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (totalTablesCount > 0)
                                  PgBadge(
                                    label: '$freeTablesCount/$totalTablesCount Free',
                                    tone: PgBadgeTone.success,
                                  ),
                                if (widget.onOpenActiveOrders != null)
                                  PgButton(
                                    key: const Key('qr_open_waiter_pos_btn'),
                                    label: 'Active Floor Orders',
                                    icon: LucideIcons.clipboardList,
                                    variant: PgButtonVariant.outline,
                                    compact: true,
                                    onPressed: widget.onOpenActiveOrders,
                                  ),
                              ],
                            ),
                          ],
                        ),
                        if (_errorMessage != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          _buildErrorBanner(_errorMessage!),
                        ],
                        // Live Incoming Guest QR Queue surfaced immediately above
                        // the fold whenever guests are waiting for approval.
                        if (hasLiveQueue) ...[
                          const SizedBox(height: AppSpacing.md),
                          _buildIncomingQrQueueSection(
                            waitingLegacyDrafts: waitingLegacyDrafts,
                            pendingQrOrders: pendingQrOrders,
                            activeWaiterCalls: activeWaiterCalls,
                            currencySymbol: currencySymbol,
                          ),
                        ],
                        SizedBox(height: isCompact ? AppSpacing.lg : AppSpacing.xl),

                        // Two Main Full-Page Hero Options
                        if (isWide)
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: scanCard),
                                const SizedBox(width: AppSpacing.xl),
                                Expanded(child: directOrderCard),
                              ],
                            ),
                          )
                        else
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              scanCard,
                              const SizedBox(height: AppSpacing.md),
                              directOrderCard,
                            ],
                          ),

                        SizedBox(height: isCompact ? AppSpacing.lg : AppSpacing.xl),

                        // Unobtrusive USB 2D Scanner / Manual Paste quick bar
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: isCompact ? 12 : 16,
                            vertical: isCompact ? 8 : 10,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.surfaceCard,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: tokens.hairlineBorder),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                LucideIcons.qrCode,
                                size: 18,
                                color: agave,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  key: const Key('waiter_qr_input_field'),
                                  controller: _lookupCtrl,
                                  focusNode: _lookupFocus,
                                  maxLines: 1,
                                  textInputAction: TextInputAction.done,
                                  style: AppTextStyles.monoSmall.copyWith(
                                    color: tokens.textPrimary,
                                  ),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    filled: false,
                                    hintText: isCompact
                                        ? 'USB scan or paste QR / table code...'
                                        : 'USB scanner ready — or paste Guest Order QR / Table code (e.g., T01)',
                                    hintStyle: AppTextStyles.caption.copyWith(
                                      color: tokens.textMuted,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  onChanged: (_) => setState(() {}),
                                  onSubmitted: _handleScanOrInput,
                                ),
                              ),
                              if (_lookupCtrl.text.isNotEmpty)
                                IconButton(
                                  tooltip: 'Clear',
                                  onPressed: () {
                                    _lookupCtrl.clear();
                                    setState(() {});
                                  },
                                  icon: Icon(
                                    LucideIcons.x,
                                    size: 16,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              PgButton(
                                key: const Key('waiter_paste_code_btn'),
                                label: 'Paste',
                                icon: LucideIcons.clipboardPaste,
                                variant: PgButtonVariant.outline,
                                compact: true,
                                onPressed: _pasteFromClipboard,
                              ),
                              const SizedBox(width: AppSpacing.xs),
                              PgButton(
                                key: const Key('waiter_load_order_btn'),
                                label: isCompact ? 'Go' : 'Load',
                                icon: LucideIcons.arrowRight,
                                compact: true,
                                onPressed: () =>
                                    _handleScanOrInput(_lookupCtrl.text),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Dedicated 2-step Direct Order screen:
  /// Step 1: Select Table -> Step 2: Start Order.
  Widget _buildDirectOrderStage({
    required Key key,
    required List<TableModel> tables,
    required List<TableSession> sessions,
    required int freeTablesCount,
    required bool isCompact,
  }) {
    final tokens = context.pgTokens;
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
    final brass = PgThemeRevealPalette.brassFor(isDark: tokens.isDark);
    final hasSelectedTable =
        _selectedTableId != null &&
        tables.any((t) => t.id == _selectedTableId);

    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? 12 : 18,
            vertical: isCompact ? 10 : 14,
          ),
          decoration: BoxDecoration(
            color: tokens.surfaceCard,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: tokens.hairlineBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  PgButton(
                    key: const Key('qr_back_to_options_btn'),
                    label: 'Back',
                    icon: LucideIcons.arrowLeft,
                    variant: PgButtonVariant.outline,
                    compact: true,
                    onPressed: _returnToChooseStage,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Take Direct Order',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.h2.copyWith(
                        fontSize: isCompact ? 16.5 : 19,
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (!isCompact && tables.isNotEmpty) ...[
                    const SizedBox(width: AppSpacing.sm),
                    PgBadge(
                      label: '$freeTablesCount/${tables.length} Free',
                      tone: PgBadgeTone.success,
                    ),
                  ],
                  const SizedBox(width: AppSpacing.sm),
                  PgButton(
                    key: const Key('waiter_toggle_camera_btn'),
                    label: isCompact ? 'Scan' : 'Scan QR Instead',
                    icon: LucideIcons.camera,
                    variant: PgButtonVariant.outline,
                    compact: true,
                    onPressed: _openCamera,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _DirectOrderStepPill(
                    step: '1',
                    label: 'Select Table',
                    active: !hasSelectedTable,
                    completed: hasSelectedTable,
                    accent: agave,
                  ),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 13,
                    color: tokens.textMuted,
                  ),
                  _DirectOrderStepPill(
                    step: '2',
                    label: 'Start Order',
                    active: hasSelectedTable,
                    completed: false,
                    accent: brass,
                  ),
                ],
              ),
            ],
          ),
        ),
        if (_errorMessage != null) ...[
          const SizedBox(height: AppSpacing.md),
          _buildErrorBanner(_errorMessage!),
        ],
        const SizedBox(height: AppSpacing.md),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: AppSpacing.xl),
            child: _buildManualTableStartOrderCard(
              tables: tables,
              sessions: sessions,
              isPhone: isCompact,
            ),
          ),
        ),
      ],
    );
  }

  /// Focused Read-Aloud Order Verification / KOT Confirmation workspace.
  Widget _buildOrderReviewStage({
    required Key key,
    required List<TableModel> tables,
    required List<TableSession> sessions,
    required TableSession? legacyDraftSession,
    required RestaurantConfig config,
    required bool isCompact,
  }) {
    final tokens = context.pgTokens;
    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? 12 : 18,
            vertical: isCompact ? 10 : 14,
          ),
          decoration: BoxDecoration(
            color: tokens.surfaceCard,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: tokens.hairlineBorder),
          ),
          child: Row(
            children: [
              PgButton(
                key: const Key('qr_back_to_options_btn'),
                label: 'Back',
                icon: LucideIcons.arrowLeft,
                variant: PgButtonVariant.outline,
                compact: true,
                onPressed: _returnToChooseStage,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  _verifiedResult != null
                      ? 'Order Confirmed'
                      : 'Verify Guest QR Order',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.h2.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              PgButton(
                key: const Key('waiter_toggle_camera_btn'),
                label: isCompact ? 'Scan' : 'Scan QR',
                icon: LucideIcons.camera,
                variant: PgButtonVariant.outline,
                compact: true,
                onPressed: _openCamera,
              ),
            ],
          ),
        ),
        if (_errorMessage != null) ...[
          const SizedBox(height: AppSpacing.md),
          _buildErrorBanner(_errorMessage!),
        ],
        const SizedBox(height: AppSpacing.md),
        Expanded(
          child: _buildOrderConfirmationPane(
            tables: tables,
            sessions: sessions,
            legacyDraftSession: legacyDraftSession,
            config: config,
            isPhone: isCompact,
          ),
        ),
      ],
    );
  }

  /// Compact live queue of incoming Waiter Calls, Pending Guest QR Orders, and
  /// Local Draft Carts surfaced directly on the two-option intake hub.
  Widget _buildIncomingQrQueueSection({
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
                            _selectedTableId = call.tableId;
                            _openCamera();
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
        if (pendingQrOrders.isNotEmpty) ...[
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
          const SizedBox(height: AppSpacing.md),
        ],
        if (waitingLegacyDrafts.isNotEmpty)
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
    );
  }

  /// Immersive edge-to-edge Apple Camera / VisionOS QR scanner stage.
  Widget _buildFullScreenCameraView({
    required Key key,
    required int pendingCount,
    required int waiterCallCount,
  }) {
    final tokens = context.pgTokens;
    const agaveDark = PgThemeRevealPalette.agaveDark;
    const brassDark = PgThemeRevealPalette.brassDark;
    final hasNative = _supportsNativeCamera;
    final totalAlerts = pendingCount + waiterCallCount;

    return Container(
      key: key,
      color: const Color(0xFF05080C),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Live camera stream (Android/iOS/macOS/Web) or Apple Optical
          // Studio backdrop (Windows desktop / camera unavailable).
          if (hasNative)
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
              errorBuilder: (context, error) => const _OpticalStudioBackdrop(),
            )
          else
            const _OpticalStudioBackdrop(),

          // 2. Sculpted Apple Vision dark vignette & centered precision reticle.
          IgnorePointer(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final reticleSize = (constraints.biggest.shortestSide * 0.48)
                    .clamp(210.0, 290.0);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(
                      painter: _QrScrimCutoutPainter(
                        reticleSize: reticleSize,
                        scrimColor: Colors.black.withValues(alpha: 0.48),
                      ),
                    ),
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _AppleQrReticle(
                            size: reticleSize,
                            agave: agaveDark,
                            brass: brassDark,
                          ),
                          const SizedBox(height: 20),
                          ClipRRect(
                            borderRadius: AppRadius.pillBorder,
                            child: BackdropFilter(
                              filter: ui.ImageFilter.blur(
                                sigmaX: 16,
                                sigmaY: 16,
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.42),
                                  borderRadius: AppRadius.pillBorder,
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.14),
                                  ),
                                ),
                                child: Text(
                                  hasNative
                                      ? 'Align Table QR or Guest Order QR inside the frame'
                                      : 'Ready for USB 2D QR Scanner · Or enter code below',
                                  textAlign: TextAlign.center,
                                  style: AppTextStyles.caption.copyWith(
                                    color: Colors.white.withValues(alpha: 0.92),
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),

          // 3. Top floating frosted control bar (Close Camera, Live pill, Torch/Flip, Main Page).
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: LayoutBuilder(
                builder: (context, topConstraints) {
                  final compactTop = topConstraints.maxWidth < 580;
                  return Padding(
                    padding: EdgeInsets.fromLTRB(
                      compactTop ? 12 : 20,
                      14,
                      compactTop ? 12 : 20,
                      0,
                    ),
                    child: Row(
                      children: [
                        _CameraGlassPillButton(
                          key: const Key('qr_close_camera_btn'),
                          icon: LucideIcons.x,
                          label: compactTop ? 'Close' : 'Close Camera',
                          accent: Colors.white,
                          onTap: () => setState(() => _closeCamera()),
                        ),
                        const Spacer(),
                        if (!compactTop) ...[
                          ClipRRect(
                            borderRadius: AppRadius.pillBorder,
                            child: BackdropFilter(
                              filter: ui.ImageFilter.blur(
                                sigmaX: 20,
                                sigmaY: 20,
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.46),
                                  borderRadius: AppRadius.pillBorder,
                                  border: Border.all(
                                    color: agaveDark.withValues(alpha: 0.42),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: const BoxDecoration(
                                        color: agaveDark,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      hasNative
                                          ? 'Live QR Camera'
                                          : 'QR Studio Scanner',
                                      style: AppTextStyles.caption.copyWith(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const Spacer(),
                        ],
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (hasNative) ...[
                              _CameraGlassIconButton(
                                key: const Key('qr_torch_toggle_btn'),
                                tooltip: _torchOn
                                    ? 'Turn Flash Off'
                                    : 'Turn Flash On',
                                icon: _torchOn
                                    ? LucideIcons.zap
                                    : LucideIcons.zapOff,
                                active: _torchOn,
                                accent: brassDark,
                                onTap: _toggleTorch,
                              ),
                              const SizedBox(width: 8),
                              _CameraGlassIconButton(
                                key: const Key('qr_flip_camera_btn'),
                                tooltip: 'Switch Camera',
                                icon: LucideIcons.switchCamera,
                                accent: agaveDark,
                                onTap: _switchCameraFacing,
                              ),
                              const SizedBox(width: 8),
                            ],
                            _CameraGlassPillButton(
                              key: const Key('qr_camera_to_main_btn'),
                              icon: LucideIcons.utensilsCrossed,
                              label: compactTop ? 'Direct' : 'Direct Order',
                              accent: brassDark,
                              onTap: _openDirectOrderStage,
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),

          // 4. Bottom floating frosted dock (Pending alerts + Instant USB/Manual QR bar).
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_errorMessage != null) ...[
                          ClipRRect(
                            borderRadius: AppRadius.pillBorder,
                            child: BackdropFilter(
                              filter: ui.ImageFilter.blur(
                                sigmaX: 18,
                                sigmaY: 18,
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.danger.withValues(alpha: 0.28),
                                  borderRadius: AppRadius.pillBorder,
                                  border: Border.all(
                                    color: tokens.danger.withValues(alpha: 0.60),
                                  ),
                                ),
                                child: Text(
                                  _errorMessage!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: AppTextStyles.caption.copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        if (totalAlerts > 0) ...[
                          GestureDetector(
                            onTap: () => setState(() => _closeCamera()),
                            child: ClipRRect(
                              borderRadius: AppRadius.pillBorder,
                              child: BackdropFilter(
                                filter: ui.ImageFilter.blur(
                                  sigmaX: 18,
                                  sigmaY: 18,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: brassDark.withValues(alpha: 0.22),
                                    borderRadius: AppRadius.pillBorder,
                                    border: Border.all(
                                      color: brassDark.withValues(alpha: 0.55),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        LucideIcons.bellRing,
                                        size: 14,
                                        color: brassDark,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '$totalAlerts live guest alert${totalAlerts == 1 ? '' : 's'} waiting · Open Main Page',
                                        style: AppTextStyles.caption.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      const Icon(
                                        LucideIcons.chevronRight,
                                        size: 14,
                                        color: brassDark,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        ClipRRect(
                          borderRadius: BorderRadius.circular(24),
                          child: BackdropFilter(
                            filter: ui.ImageFilter.blur(sigmaX: 26, sigmaY: 26),
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.11),
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.20),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    LucideIcons.scanLine,
                                    size: 17,
                                    color: agaveDark,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextField(
                                      key: const Key(
                                        'qr_fullscreen_input_field',
                                      ),
                                      controller: _lookupCtrl,
                                      focusNode: _lookupFocus,
                                      autofocus: !hasNative,
                                      style: AppTextStyles.monoSmall.copyWith(
                                        color: Colors.white,
                                        fontSize: 13,
                                      ),
                                      cursorColor: agaveDark,
                                      textInputAction: TextInputAction.go,
                                      decoration: InputDecoration(
                                        isDense: true,
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        filled: false,
                                        hintText:
                                            'Scan USB QR, type Table (T01) or paste code...',
                                        hintStyle: AppTextStyles.caption
                                            .copyWith(
                                              color: Colors.white.withValues(
                                                alpha: 0.56,
                                              ),
                                              fontSize: 12.5,
                                            ),
                                      ),
                                      onSubmitted: _handleScanOrInput,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Paste QR code',
                                    onPressed: _pasteFromClipboard,
                                    icon: Icon(
                                      LucideIcons.clipboardPaste,
                                      size: 16,
                                      color: Colors.white.withValues(
                                        alpha: 0.85,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  PgAsyncInkWell(
                                    onTap: () =>
                                        _handleScanOrInput(_lookupCtrl.text),
                                    borderRadius: AppRadius.pillBorder,
                                    showProgressBar: false,
                                    child: Container(
                                      width: 36,
                                      height: 36,
                                      decoration: const BoxDecoration(
                                        color: agaveDark,
                                        shape: BoxShape.circle,
                                      ),
                                      alignment: Alignment.center,
                                      child: const Icon(
                                        LucideIcons.arrowRight,
                                        size: 17,
                                        color: Color(0xFF041410),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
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
            Builder(
              builder: (context) {
                final brass = PgThemeRevealPalette.brassFor(
                  isDark: tokens.isDark,
                );
                return Container(
                  key: const Key('waiter_selected_table_banner'),
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  decoration: BoxDecoration(
                    color: selectedTable.isPreBooked
                        ? brass.withValues(alpha: tokens.isDark ? 0.16 : 0.10)
                        : tokens.primaryTint,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: selectedTable.isPreBooked
                          ? brass.withValues(alpha: 0.45)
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
                                          if (selectedTable
                                              .preBookedGuestName
                                              .isNotEmpty)
                                            selectedTable.preBookedGuestName,
                                          if (selectedTable
                                              .preBookedTime
                                              .isNotEmpty)
                                            selectedTable.preBookedTime,
                                          if (selectedTable
                                              .preBookedNote
                                              .isNotEmpty)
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
                );
              },
            ),
            const SizedBox(height: AppSpacing.md),
          ],

          // Apple segmented status filter pill
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: tokens.surfaceLowest,
              borderRadius: AppRadius.pillBorder,
              border: Border.all(color: tokens.hairlineBorder),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _TableFilterChip(
                    label: 'All (${tables.length})',
                    selected: _tableFilter == 'all',
                    onTap: () => setState(() => _tableFilter = 'all'),
                  ),
                  const SizedBox(width: 4),
                  _TableFilterChip(
                    label: 'Free ($freeCount)',
                    selected: _tableFilter == 'free',
                    onTap: () => setState(() => _tableFilter = 'free'),
                  ),
                  const SizedBox(width: 4),
                  _TableFilterChip(
                    label: 'Active ($activeCount)',
                    selected: _tableFilter == 'active',
                    onTap: () => setState(() => _tableFilter = 'active'),
                  ),
                  const SizedBox(width: 4),
                  _TableFilterChip(
                    label: 'Pre-Booked ($bookedCount)',
                    selected: _tableFilter == 'preBooked',
                    onTap: () => setState(() => _tableFilter = 'preBooked'),
                  ),
                ],
              ),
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
                    onTap: () {
                      if (_selectedTableId == t.id) {
                        unawaited(_startManualOrderOnTable(t));
                      } else {
                        setState(() {
                          _selectedTableId = t.id;
                          _errorMessage = null;
                        });
                      }
                    },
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
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        curve: PgMotion.standardEasing,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? (tokens.isDark ? tokens.surfaceElevated : tokens.surfaceCard)
              : Colors.transparent,
          borderRadius: AppRadius.pillBorder,
          border: selected
              ? Border.all(
                  color: tokens.primary.withValues(
                    alpha: tokens.isDark ? 0.42 : 0.28,
                  ),
                )
              : null,
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: tokens.isDark ? 0.30 : 0.07,
                    ),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : const [],
        ),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            color: selected ? tokens.textPrimary : tokens.textSecondary,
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
    final brass = PgThemeRevealPalette.brassFor(isDark: tokens.isDark);
    final Color statusColor;
    final String statusText;
    if (isActive) {
      statusColor = tokens.tableDiningColor;
      statusText = 'Active';
    } else if (table.isPreBooked) {
      statusColor = brass;
      statusText = 'Booked';
    } else {
      statusColor = tokens.success;
      statusText = 'Free';
    }

    return InkWell(
      key: ValueKey('waiter_table_tile_${table.code}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        width: 118,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: isSelected
              ? tokens.primaryTint
              : statusColor.withValues(alpha: tokens.isDark ? 0.12 : 0.06),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected
                ? tokens.primary
                : statusColor.withValues(alpha: 0.36),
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

/// Tactile Apple-style primary option hero card for the QR / Direct Order hub.
class _QrPrimaryOptionCard extends StatefulWidget {
  const _QrPrimaryOptionCard({
    super.key,
    required this.icon,
    required this.ctaIcon,
    required this.accent,
    required this.eyebrow,
    required this.title,
    required this.description,
    required this.highlights,
    required this.ctaLabel,
    required this.onTap,
    this.ctaButtonKey,
    this.compact = false,
  });

  final IconData icon;
  final IconData ctaIcon;
  final Color accent;
  final String eyebrow;
  final String title;
  final String description;
  final List<String> highlights;
  final String ctaLabel;
  final VoidCallback onTap;
  final Key? ctaButtonKey;
  final bool compact;

  @override
  State<_QrPrimaryOptionCard> createState() => _QrPrimaryOptionCardState();
}

class _QrPrimaryOptionCardState extends State<_QrPrimaryOptionCard> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reduced = PgMotion.reduced(context);
    final dur = PgMotion.duration(context, const Duration(milliseconds: 180));
    final accent = widget.accent;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: (_pressed && !reduced) ? 0.985 : 1.0,
          duration: dur,
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: dur,
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.all(widget.compact ? 20 : 28),
            decoration: BoxDecoration(
              color: tokens.surfaceCard,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: _hovered
                    ? accent.withValues(alpha: tokens.isDark ? 0.65 : 0.48)
                    : tokens.hairlineBorder,
                width: _hovered ? 1.5 : 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: (_hovered ? accent : Colors.black).withValues(
                    alpha: _hovered
                        ? (tokens.isDark ? 0.16 : 0.10)
                        : (tokens.isDark ? 0.22 : 0.04),
                  ),
                  blurRadius: _hovered ? 26 : 16,
                  offset: Offset(0, _hovered ? 10 : 5),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: widget.compact ? 52 : 60,
                          height: widget.compact ? 52 : 60,
                          decoration: BoxDecoration(
                            color: accent.withValues(
                              alpha: tokens.isDark ? 0.18 : 0.12,
                            ),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: accent.withValues(
                                alpha: tokens.isDark ? 0.44 : 0.28,
                              ),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            widget.icon,
                            size: widget.compact ? 24 : 28,
                            color: accent,
                          ),
                        ),
                        const Spacer(),
                        AnimatedContainer(
                          duration: dur,
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: _hovered
                                ? accent.withValues(alpha: 0.16)
                                : tokens.surfaceLowest,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            LucideIcons.arrowUpRight,
                            size: 16,
                            color: _hovered ? accent : tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: widget.compact ? 16 : 22),
                    Text(
                      widget.eyebrow,
                      style: AppTextStyles.label.copyWith(
                        color: accent,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      widget.title,
                      style: AppTextStyles.display.copyWith(
                        fontSize: widget.compact ? 20 : 24,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      widget.description,
                      style: AppTextStyles.body.copyWith(
                        fontSize: widget.compact ? 13 : 14,
                        height: 1.45,
                        color: tokens.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final chip in widget.highlights)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.surfaceLowest,
                              borderRadius: AppRadius.pillBorder,
                              border: Border.all(color: tokens.hairlineBorder),
                            ),
                            child: Text(
                              chip,
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.textSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                SizedBox(height: widget.compact ? 18 : 24),
                Builder(
                  builder: (context) {
                    final ctaBg =
                        !tokens.isDark &&
                            accent == PgThemeRevealPalette.brassLight
                        ? const Color(0xFF946916)
                        : accent;
                    final ctaFg = tokens.isDark
                        ? const Color(0xFF061310)
                        : Colors.white;
                    return Container(
                      key: widget.ctaButtonKey,
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      decoration: BoxDecoration(
                        color: ctaBg,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(widget.ctaIcon, size: 16, color: ctaFg),
                          const SizedBox(width: 8),
                          Text(
                            widget.ctaLabel,
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: ctaFg,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DirectOrderStepPill extends StatelessWidget {
  const _DirectOrderStepPill({
    required this.step,
    required this.label,
    required this.active,
    required this.completed,
    required this.accent,
  });

  final String step;
  final String label;
  final bool active;
  final bool completed;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final fg = (active || completed) ? accent : tokens.textMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: (active || completed)
            ? accent.withValues(alpha: tokens.isDark ? 0.18 : 0.11)
            : tokens.surfaceLowest,
        borderRadius: AppRadius.pillBorder,
        border: Border.all(
          color: (active || completed)
              ? accent.withValues(alpha: 0.42)
              : tokens.hairlineBorder,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            completed ? LucideIcons.checkCircle2 : LucideIcons.circleDot,
            size: 12,
            color: fg,
          ),
          const SizedBox(width: 5),
          Flexible(
            fit: FlexFit.loose,
            child: Text(
              '$step. $label',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                fontSize: 11.5,
                fontWeight: (active || completed)
                    ? FontWeight.w700
                    : FontWeight.w500,
                color: fg,
              ),
            ),
          ),
        ],
      ),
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

/// Sleek Apple Optical Studio backdrop displayed when running full-screen QR
/// scanner on Windows desktop or if a device camera is unavailable.
class _OpticalStudioBackdrop extends StatelessWidget {
  const _OpticalStudioBackdrop();

  @override
  Widget build(BuildContext context) {
    const agave = PgThemeRevealPalette.agaveDark;
    const brass = PgThemeRevealPalette.brassDark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0.0, -0.15),
          radius: 1.05,
          colors: [
            agave.withValues(alpha: 0.16),
            brass.withValues(alpha: 0.06),
            const Color(0xFF05080C),
          ],
          stops: const [0.0, 0.45, 1.0],
        ),
      ),
      child: const SizedBox.expand(),
    );
  }
}

class _QrScrimCutoutPainter extends CustomPainter {
  const _QrScrimCutoutPainter({
    required this.reticleSize,
    required this.scrimColor,
  });

  final double reticleSize;
  final Color scrimColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2 - 20);
    final holeRect = Rect.fromCenter(
      center: center,
      width: reticleSize,
      height: reticleSize,
    );
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(RRect.fromRectAndRadius(holeRect, const Radius.circular(28)));
    canvas.drawPath(path, Paint()..color = scrimColor);
  }

  @override
  bool shouldRepaint(_QrScrimCutoutPainter oldDelegate) =>
      oldDelegate.reticleSize != reticleSize ||
      oldDelegate.scrimColor != scrimColor;
}

class _AppleQrReticle extends StatefulWidget {
  const _AppleQrReticle({
    required this.size,
    required this.agave,
    required this.brass,
  });

  final double size;
  final Color agave;
  final Color brass;

  @override
  State<_AppleQrReticle> createState() => _AppleQrReticleState();
}

class _AppleQrReticleState extends State<_AppleQrReticle>
    with SingleTickerProviderStateMixin {
  AnimationController? _beamCtrl;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animate = PgMotion.shouldAnimateAmbient(context);
    if (animate && _beamCtrl == null) {
      _beamCtrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 2200),
      )..repeat(reverse: true);
    } else if (!animate && _beamCtrl != null) {
      _beamCtrl!.dispose();
      _beamCtrl = null;
    }
  }

  @override
  void dispose() {
    _beamCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(
            painter: _QrCornerBracketsPainter(
              agave: widget.agave,
              brass: widget.brass,
            ),
          ),
          if (_beamCtrl != null)
            AnimatedBuilder(
              animation: _beamCtrl!,
              builder: (context, _) {
                final y = 18.0 + (widget.size - 36.0) * _beamCtrl!.value;
                return Positioned(
                  left: 16,
                  right: 16,
                  top: y,
                  child: Container(
                    height: 2.5,
                    decoration: BoxDecoration(
                      borderRadius: AppRadius.pillBorder,
                      gradient: LinearGradient(
                        colors: [
                          widget.agave.withValues(alpha: 0.0),
                          widget.agave,
                          widget.brass,
                          widget.agave.withValues(alpha: 0.0),
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: widget.agave.withValues(alpha: 0.55),
                          blurRadius: 12,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _QrCornerBracketsPainter extends CustomPainter {
  const _QrCornerBracketsPainter({
    required this.agave,
    required this.brass,
  });

  final Color agave;
  final Color brass;

  @override
  void paint(Canvas canvas, Size size) {
    const cornerLen = 30.0;
    const radius = 24.0;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.6
      ..strokeCap = StrokeCap.round
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(size.width, size.height),
        [agave, brass],
      );

    final w = size.width;
    final h = size.height;

    // Top-left
    canvas.drawPath(
      Path()
        ..moveTo(0, cornerLen)
        ..lineTo(0, radius)
        ..quadraticBezierTo(0, 0, radius, 0)
        ..lineTo(cornerLen, 0),
      paint,
    );
    // Top-right
    canvas.drawPath(
      Path()
        ..moveTo(w - cornerLen, 0)
        ..lineTo(w - radius, 0)
        ..quadraticBezierTo(w, 0, w, radius)
        ..lineTo(w, cornerLen),
      paint,
    );
    // Bottom-right
    canvas.drawPath(
      Path()
        ..moveTo(w, h - cornerLen)
        ..lineTo(w, h - radius)
        ..quadraticBezierTo(w, h, w - radius, h)
        ..lineTo(w - cornerLen, h),
      paint,
    );
    // Bottom-left
    canvas.drawPath(
      Path()
        ..moveTo(cornerLen, h)
        ..lineTo(radius, h)
        ..quadraticBezierTo(0, h, 0, h - radius)
        ..lineTo(0, h - cornerLen),
      paint,
    );
  }

  @override
  bool shouldRepaint(_QrCornerBracketsPainter oldDelegate) =>
      oldDelegate.agave != agave || oldDelegate.brass != brass;
}

class _CameraGlassPillButton extends StatelessWidget {
  const _CameraGlassPillButton({
    super.key,
    required this.icon,
    required this.label,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PgAsyncInkWell(
      onTap: onTap,
      borderRadius: AppRadius.pillBorder,
      showProgressBar: false,
      child: ClipRRect(
        borderRadius: AppRadius.pillBorder,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.48),
              borderRadius: AppRadius.pillBorder,
              border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: accent),
                const SizedBox(width: 7),
                Text(
                  label,
                  style: AppTextStyles.caption.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CameraGlassIconButton extends StatelessWidget {
  const _CameraGlassIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.accent,
    required this.onTap,
    this.active = false,
  });

  final String tooltip;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: PgAsyncInkWell(
        onTap: onTap,
        borderRadius: AppRadius.pillBorder,
        showProgressBar: false,
        child: ClipRRect(
          borderRadius: AppRadius.pillBorder,
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: active
                    ? accent.withValues(alpha: 0.28)
                    : Colors.black.withValues(alpha: 0.48),
                shape: BoxShape.circle,
                border: Border.all(
                  color: active
                      ? accent.withValues(alpha: 0.72)
                      : Colors.white.withValues(alpha: 0.18),
                ),
              ),
              alignment: Alignment.center,
              child: Icon(
                icon,
                size: 16,
                color: active ? accent : Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
