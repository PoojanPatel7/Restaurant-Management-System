import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import '../cloud_sync/cloud_sync.dart';
import 'customer_qr_service.dart';

/// Waiter & staff verification console for Customer Local Wi-Fi QR draft carts.
///
/// Supports camera QR scanning (`mobile_scanner` with graceful desktop
/// fallback), manual Session ID / USB HID barcode scanner input, live Waiting
/// Draft Sessions quick-pick list, read-aloud checklist with inline item
/// editing, KOT #1 dispatch, and draft cancellation.
class WaiterVerificationScreen extends ConsumerStatefulWidget {
  const WaiterVerificationScreen({
    super.key,
    this.initialSessionId,
    this.initialTableId,
    this.initialQrPayload,
    this.onOpenActiveOrders,
    this.onSessionVerified,
  });

  final String? initialSessionId;
  final String? initialTableId;
  final String? initialQrPayload;
  final VoidCallback? onOpenActiveOrders;
  final ValueChanged<VerificationResult>? onSessionVerified;

  @override
  ConsumerState<WaiterVerificationScreen> createState() =>
      _WaiterVerificationScreenState();
}

class _WaiterVerificationScreenState
    extends ConsumerState<WaiterVerificationScreen> {
  final PgActionGuard _actionGuard = PgActionGuard();
  final TextEditingController _lookupCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();
  final FocusNode _lookupFocus = FocusNode();

  MobileScannerController? _scannerController;
  bool _cameraOpen = false;
  bool _scanLocked = false;

  String? _selectedSessionId;
  String? _scannedToken;
  List<OrderLineItem> _editableItems = <OrderLineItem>[];
  final Set<int> _checkedIndices = <int>{};

  bool _isBusy = false;
  String? _errorMessage;
  VerificationResult? _verifiedResult;
  VoidCallback? _unregisterSearchShortcut;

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
    _actionGuard.dispose();
    _scannerController?.dispose();
    _lookupCtrl.dispose();
    _noteCtrl.dispose();
    _lookupFocus.dispose();
    super.dispose();
  }

  String? _resolveAuthToken() {
    final fromState = ref.read(authTokenProvider);
    if (fromState != null && fromState.trim().isNotEmpty) {
      return fromState.trim();
    }
    return ref.read(cloudSyncServiceProvider).authToken;
  }

  void _applyInitialSelection() {
    final sessions = ref.read(sessionsProvider);
    if (widget.initialQrPayload != null &&
        widget.initialQrPayload!.trim().isNotEmpty) {
      _handleLookupInput(widget.initialQrPayload!, fromInit: true);
      return;
    }
    if (widget.initialSessionId != null &&
        widget.initialSessionId!.trim().isNotEmpty) {
      final match = sessions
          .where((s) => s.sessionId == widget.initialSessionId!.trim())
          .firstOrNull;
      if (match == null) {
        _lookupCtrl.text = widget.initialSessionId!.trim();
        _errorMessage = 'Session "${widget.initialSessionId}" was not found.';
      } else if (match.status == SessionStatus.closed) {
        _lookupCtrl.text = match.sessionId;
        _errorMessage =
            'Session "${match.sessionId}" is already closed and cannot be verified.';
      } else if (match.status != SessionStatus.draftQr) {
        _lookupCtrl.text = match.sessionId;
        _errorMessage =
            'Session "${match.sessionId}" is already verified and active.';
      } else {
        _loadSession(match, fromInit: true);
      }
      return;
    }
    if (widget.initialTableId != null &&
        widget.initialTableId!.trim().isNotEmpty) {
      final target = widget.initialTableId!.trim().toLowerCase();
      final match = sessions
          .where(
            (s) =>
                s.status == SessionStatus.draftQr &&
                (s.tableId.toLowerCase() == target ||
                    s.tableCode.toLowerCase() == target),
          )
          .firstOrNull;
      if (match != null) {
        _loadSession(match, fromInit: true);
      }
    }
  }

  void _loadSession(
    TableSession session, {
    String? token,
    bool fromInit = false,
  }) {
    void apply() {
      _selectedSessionId = session.sessionId;
      _scannedToken = token;
      _editableItems = List<OrderLineItem>.from(session.draftItems);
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

  void _handleLookupInput(String raw, {bool fromInit = false}) {
    final parsed = parseCartQrPayload(raw);
    if (parsed == null) {
      final msg =
          'Invalid QR code or Session ID. Scan a PlateGrid customer cart QR or enter an ID like SES-XXXX.';
      if (fromInit) {
        _errorMessage = msg;
      } else {
        setState(() => _errorMessage = msg);
      }
      return;
    }

    final sessions = ref.read(sessionsProvider);
    final match = sessions
        .where(
          (s) => s.sessionId.toLowerCase() == parsed.sessionId.toLowerCase(),
        )
        .firstOrNull;

    if (match == null) {
      final msg = 'Session "${parsed.sessionId}" not found on this terminal.';
      if (fromInit) {
        _errorMessage = msg;
      } else {
        setState(() => _errorMessage = msg);
      }
      return;
    }

    if (match.status == SessionStatus.closed) {
      final msg =
          'Session "${match.sessionId}" is already closed and cannot be verified.';
      if (fromInit) {
        _errorMessage = msg;
      } else {
        setState(() => _errorMessage = msg);
      }
      return;
    }

    if (match.status != SessionStatus.draftQr) {
      final msg =
          'Session "${match.sessionId}" is already verified and active. Open Waiter POS to add items.';
      if (fromInit) {
        _errorMessage = msg;
      } else {
        setState(() => _errorMessage = msg);
      }
      return;
    }

    // Cross-table spoofing protection: verify QR metadata matches authoritative session table.
    if (parsed.tableId != null &&
        parsed.tableId!.toLowerCase() != match.tableId.toLowerCase()) {
      final msg =
          'Cross-table mismatch: QR table ID "${parsed.tableId}" does not match session table ${match.tableCode}.';
      if (fromInit) {
        _errorMessage = msg;
      } else {
        setState(() => _errorMessage = msg);
      }
      return;
    }
    if (parsed.tableCode != null &&
        parsed.tableCode!.toLowerCase() != match.tableCode.toLowerCase()) {
      final msg =
          'Cross-table mismatch: QR table "${parsed.tableCode}" does not match session table ${match.tableCode}.';
      if (fromInit) {
        _errorMessage = msg;
      } else {
        setState(() => _errorMessage = msg);
      }
      return;
    }
    final expectedInitTable = widget.initialTableId?.trim().toLowerCase();
    if (expectedInitTable != null &&
        expectedInitTable.isNotEmpty &&
        match.tableId.toLowerCase() != expectedInitTable &&
        match.tableCode.toLowerCase() != expectedInitTable) {
      final msg =
          'This QR belongs to Table ${match.tableCode}, not the selected table.';
      if (fromInit) {
        _errorMessage = msg;
      } else {
        setState(() => _errorMessage = msg);
      }
      return;
    }

    if (parsed.token != null &&
        parsed.token!.isNotEmpty &&
        match.token.isNotEmpty &&
        !SecurityUtils.constantTimeEquals(match.token, parsed.token!)) {
      final msg =
          'QR token mismatch for "${match.sessionId}". Ask customer to regenerate the cart QR.';
      if (fromInit) {
        _errorMessage = msg;
      } else {
        setState(() => _errorMessage = msg);
      }
      return;
    }

    _loadSession(match, token: parsed.token, fromInit: fromInit);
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
      _selectedSessionId = null;
      _scannedToken = null;
      _editableItems = <OrderLineItem>[];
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
        _editableItems.removeAt(index);
        _reindexChecksAfterRemoval(index);
      } else {
        _editableItems[index] = item.copyWith(qty: nextQty);
      }
    });
  }

  void _removeItemAt(int index) {
    setState(() {
      _editableItems.removeAt(index);
      _reindexChecksAfterRemoval(index);
    });
  }

  void _reindexChecksAfterRemoval(int removedIndex) {
    final next = <int>{};
    for (final i in _checkedIndices) {
      if (i < removedIndex) {
        next.add(i);
      } else if (i > removedIndex) {
        next.add(i - 1);
      }
    }
    _checkedIndices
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

  Future<void> _approvePendingQrOrder(PendingQrOrder order) async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });
    try {
      await ref.read(appDataProvider.notifier).approvePendingQrOrder(order.id);
      if (!mounted) return;
      setState(() => _isBusy = false);
      PgToast.success(
        context,
        'QR order approved & KOT sent for Table ${order.tableCode}',
        dedupeKey: 'pending_qr_approved_${order.id}',
      );
    } on SyncMutationException catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _errorMessage = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _errorMessage = e.toString();
      });
    }
  }

  Future<void> _rejectPendingQrOrder(PendingQrOrder order) async {
    if (_isBusy) return;
    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Reject Table ${order.tableCode} QR Order?',
      message:
          'Decline ${order.items.length} item(s) submitted by guests at Table ${order.tableCode} without sending to the kitchen.',
      confirmLabel: 'Reject Order',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });
    try {
      await ref.read(appDataProvider.notifier).rejectPendingQrOrder(order.id);
      if (!mounted) return;
      setState(() => _isBusy = false);
      PgToast.info(
        context,
        'Rejected QR order for Table ${order.tableCode}.',
      );
    } on SyncMutationException catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _errorMessage = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _errorMessage = e.toString();
      });
    }
  }

  Future<void> _approveQueueCart(TableSession session) async {
    if (_isBusy) return;
    if (session.status != SessionStatus.draftQr) {
      setState(() {
        _errorMessage = session.status == SessionStatus.closed
            ? 'This session was closed and can no longer be verified.'
            : 'This session has already been verified on another terminal.';
      });
      return;
    }
    if (session.draftItems.isEmpty) {
      setState(() {
        _errorMessage =
            'Tap Table ${session.tableCode} to add at least one dish before sending KOT.';
      });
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
        sessionId: session.sessionId,
        items: session.draftItems,
        customerNote: session.customerNote,
        suppliedToken: session.token,
        expectedTableId: session.tableId,
        actor: ref.read(currentUserProvider),
        authToken: _resolveAuthToken(),
      );
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        if (_selectedSessionId == session.sessionId) {
          _selectedSessionId = null;
          _editableItems = <OrderLineItem>[];
          _checkedIndices.clear();
          _noteCtrl.clear();
        }
      });
      PgToast.success(
        context,
        'QR order approved & KOT sent for Table ${session.tableCode}',
        dedupeKey: 'qr_approved_${session.sessionId}',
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

  Future<void> _confirmAndStartSession(TableSession session) async {
    if (_isBusy) return;
    if (session.status != SessionStatus.draftQr) {
      setState(() {
        _errorMessage = session.status == SessionStatus.closed
            ? 'This session was closed and can no longer be verified.'
            : 'This session has already been verified on another terminal.';
      });
      return;
    }
    if (_editableItems.isEmpty) {
      setState(() {
        _errorMessage =
            'Add at least one dish before confirming and starting the session.';
      });
      return;
    }
    if (_checkedIndices.length < _editableItems.length) {
      final remaining = _editableItems.length - _checkedIndices.length;
      setState(() {
        _errorMessage =
            'Please read aloud and check off all dishes ($remaining remaining) or tap "Check All" before confirming.';
      });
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
        sessionId: session.sessionId,
        items: _editableItems,
        customerNote: _noteCtrl.text.trim(),
        suppliedToken: _scannedToken,
        expectedTableId: session.tableId,
        actor: ref.read(currentUserProvider),
        authToken: _resolveAuthToken(),
      );
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _verifiedResult = result;
      });
      PgToast.success(
        context,
        'QR order approved & KOT sent for Table ${session.tableCode}',
        dedupeKey: 'qr_approved_${session.sessionId}',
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

  Future<void> _rejectDraft(TableSession session) async {
    final reason = await PgConfirmDialog.showWithReason(
      context,
      title: 'Reject / Cancel Draft Cart?',
      message:
          'This closes session ${session.sessionId} for Table ${session.tableCode}, revokes the customer QR token, and frees the table.',
      hintText: 'Reason (e.g., Guest left, wrong table scan)',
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
        authToken: _resolveAuthToken(),
      );
      if (!mounted) return;
      PgToast.info(
        context,
        'Draft ${session.sessionId} cancelled and Table ${session.tableCode} freed.',
      );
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

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final user = ref.watch(currentUserProvider);
    final config = ref.watch(restaurantConfigProvider);
    final sessions = ref.watch(sessionsProvider);
    final pendingQrOrders = ref.watch(pendingQrOrdersProvider);
    final waitingDrafts = sessions
        .where((s) => s.status == SessionStatus.draftQr)
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final totalWaitingCount = waitingDrafts.length + pendingQrOrders.length;

    final selectedSession = _selectedSessionId == null
        ? null
        : sessions
            .where((s) => s.sessionId == _selectedSessionId)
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
                title: 'Verification Permission Required',
                message:
                    'Your current role does not have permission to verify customer QR carts (requires canVerifyCustomerSession). Ask an Admin or Manager for access.',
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
              final isSplit = width >= 760;
              final isCompactPhone = PgBreakpoints.isCompactPhoneWidth(width);
              final hasChecklistFocus =
                  _verifiedResult != null || selectedSession != null;
              final showChecklistOnly = !isSplit && hasChecklistFocus;
              final lookupWidth = (width * 0.34).clamp(300.0, 410.0);
              final paneGap = tier == PgScreenTier.tablet
                  ? AppSpacing.lg
                  : AppSpacing.xl;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(
                    waitingCount: totalWaitingCount,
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
                    child: isSplit && hasChecklistFocus
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: lookupWidth,
                                child: SingleChildScrollView(
                                  child: _buildLookupPane(
                                    waitingDrafts,
                                    pendingQrOrders: pendingQrOrders,
                                    currencySymbol: config.currencySymbol,
                                    queueColumns: 1,
                                  ),
                                ),
                              ),
                              SizedBox(width: paneGap),
                              Expanded(
                                child: _buildWorkspacePane(
                                  selectedSession: selectedSession,
                                  config: config,
                                  isPhone: false,
                                ),
                              ),
                            ],
                          )
                        : isSplit
                            ? SingleChildScrollView(
                                child: _buildLookupPane(
                                  waitingDrafts,
                                  pendingQrOrders: pendingQrOrders,
                                  currencySymbol: config.currencySymbol,
                                  queueColumns: 2,
                                ),
                              )
                            : showChecklistOnly
                                ? _buildWorkspacePane(
                                    selectedSession: selectedSession,
                                    config: config,
                                    isPhone: true,
                                  )
                                : SingleChildScrollView(
                                    child: _buildLookupPane(
                                      waitingDrafts,
                                      pendingQrOrders: pendingQrOrders,
                                      currencySymbol: config.currencySymbol,
                                      queueColumns: 1,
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
    required int waitingCount,
    required bool showBackToLookup,
    required bool isCompact,
  }) {
    final tokens = context.pgTokens;
    return Row(
      children: [
        if (showBackToLookup) ...[
          PgAsyncIconButton(
            tooltip: 'Back to Waiting Carts',
            showSuccessFeedback: false,
            constraints: const BoxConstraints(
              minWidth: AppSpacing.minTouchTarget,
              minHeight: AppSpacing.minTouchTarget,
            ),
            onPressed: _resetForNextScan,
            icon: Icon(
              LucideIcons.arrowLeft,
              color: tokens.textPrimary,
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Verify Customer QR Cart',
                style: (isCompact ? AppTextStyles.h2 : AppTextStyles.h1)
                    .copyWith(color: tokens.textPrimary),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                'Scan table QR, read aloud each dish, edit if needed, and fire KOT #1.',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textSecondary,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        PgBadge(
          label: '$waitingCount Waiting',
          tone: waitingCount > 0 ? PgBadgeTone.warning : PgBadgeTone.neutral,
          showDot: waitingCount > 0,
          pulseDot: waitingCount > 0,
          monospace: true,
        ),
        const SizedBox(width: AppSpacing.xs + 2),
        const PgThemeToggleButton(),
      ],
    );
  }

  Widget _buildErrorBanner(String message) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: tokens.danger.withValues(alpha: 0.14),
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.danger.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(
            LucideIcons.circleAlert,
            size: 18,
            color: tokens.danger,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              message,
              style: AppTextStyles.bodyMedium.copyWith(
                color: tokens.danger,
              ),
            ),
          ),
          PgAsyncIconButton(
            tooltip: 'Dismiss',
            showSuccessFeedback: false,
            constraints: const BoxConstraints(
              minWidth: AppSpacing.minTouchTarget,
              minHeight: AppSpacing.minTouchTarget,
            ),
            onPressed: () => setState(() => _errorMessage = null),
            icon: Icon(
              LucideIcons.x,
              size: 18,
              color: tokens.danger,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLookupPane(
    List<TableSession> waitingDrafts, {
    List<PendingQrOrder> pendingQrOrders = const [],
    required String currencySymbol,
    required int queueColumns,
  }) {
    final tokens = context.pgTokens;
    final colors = context.pgColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Scanner + Manual Entry Card
        PgCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    LucideIcons.qrCode,
                    size: 18,
                    color: tokens.primary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'QR / Session Lookup',
                      style: AppTextStyles.h3.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              if (_cameraOpen) ...[
                ClipRRect(
                  borderRadius: AppRadius.controlBorder,
                  child: SizedBox(
                    height: 220,
                    child: MobileScanner(
                      controller: _scannerController,
                      onDetect: (BarcodeCapture capture) {
                        if (_scanLocked) return;
                        for (final code in capture.barcodes) {
                          final raw = code.rawValue;
                          if (raw != null && raw.trim().isNotEmpty) {
                            _scanLocked = true;
                            _handleLookupInput(raw.trim());
                            return;
                          }
                        }
                      },
                      errorBuilder: (context, error) {
                        return Container(
                          decoration: BoxDecoration(
                            color: tokens.surfaceLowest,
                            borderRadius: AppRadius.controlBorder,
                            border: Border.all(color: tokens.hairlineBorder),
                          ),
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          alignment: Alignment.center,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.cameraOff,
                                size: 30,
                                color: tokens.textSecondary,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                'Camera unavailable on this device.',
                                textAlign: TextAlign.center,
                                style: AppTextStyles.bodyMedium.copyWith(
                                  color: tokens.textPrimary,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                'Use the USB barcode scanner / Session ID field below or tap a waiting table.',
                                textAlign: TextAlign.center,
                                style: AppTextStyles.caption.copyWith(
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              PgButton(
                label: _cameraOpen
                    ? 'Close Camera Scanner'
                    : 'Scan QR with Camera',
                icon: _cameraOpen ? LucideIcons.cameraOff : LucideIcons.scanLine,
                variant: _cameraOpen
                    ? PgButtonVariant.outline
                    : PgButtonVariant.primary,
                expand: true,
                onPressed: _toggleCamera,
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _lookupCtrl,
                focusNode: _lookupFocus,
                autofocus: false,
                style: AppTextStyles.mono.copyWith(color: tokens.textPrimary),
                textInputAction: TextInputAction.search,
                onSubmitted: _handleLookupInput,
                decoration: InputDecoration(
                  labelText: 'Session ID or USB Scanner Input',
                  hintText: 'SES-XXXX or paste QR JSON',
                  prefixIcon: Icon(
                    LucideIcons.keyboard,
                    size: 18,
                    color: tokens.textSecondary,
                  ),
                  suffixIcon: PgAsyncIconButton(
                    tooltip: 'Load Session',
                    constraints: const BoxConstraints(
                      minWidth: AppSpacing.minTouchTarget,
                      minHeight: AppSpacing.minTouchTarget,
                    ),
                    icon: Icon(
                      LucideIcons.arrowRight,
                      color: tokens.primary,
                    ),
                    onPressed: () => _handleLookupInput(_lookupCtrl.text),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        // Waiting Draft Sessions Queue Cards (1 col phone, 2 cols tablet/desktop)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  LucideIcons.clock,
                  size: 18,
                  color: colors.secondary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'QR Verification Queue',
                    style: AppTextStyles.h3.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                PgBadge(
                  label: '${waitingDrafts.length + pendingQrOrders.length}',
                  tone: (waitingDrafts.isNotEmpty || pendingQrOrders.isNotEmpty)
                      ? PgBadgeTone.warning
                      : PgBadgeTone.neutral,
                  monospace: true,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            if (pendingQrOrders.isNotEmpty) ...[
              for (var i = 0; i < pendingQrOrders.length; i++) ...[
                _buildPendingQrOrderCard(
                  pendingQrOrders[i],
                  currencySymbol: currencySymbol,
                ),
                const SizedBox(height: AppSpacing.md),
              ],
            ],
            if (waitingDrafts.isEmpty && pendingQrOrders.isEmpty)
              Container(
                padding: const EdgeInsets.all(AppSpacing.xl),
                decoration: BoxDecoration(
                  color: colors.surfaceContainer,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: colors.outlineVariant),
                ),
                child: const PgEmptyState(
                  icon: LucideIcons.checkCircle2,
                  title: 'All QR Orders Verified',
                  message:
                      'Incoming high-ticket or verification-gated guest orders will appear here in real time.',
                ),
              )
            else if (waitingDrafts.isNotEmpty)
              LayoutBuilder(
                builder: (context, constraints) {
                  final cols = queueColumns >= 2 && constraints.maxWidth >= 660
                      ? 2
                      : 1;
                  if (cols == 1) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < waitingDrafts.length; i++) ...[
                          _buildQueueCard(
                            waitingDrafts[i],
                            currencySymbol: currencySymbol,
                          ),
                          if (i < waitingDrafts.length - 1)
                            const SizedBox(height: AppSpacing.md),
                        ],
                      ],
                    );
                  }
                  const spacing = AppSpacing.md;
                  final cardWidth = (constraints.maxWidth - spacing) / 2;
                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: [
                      for (final s in waitingDrafts)
                        SizedBox(
                          width: cardWidth,
                          child: _buildQueueCard(
                            s,
                            currencySymbol: currencySymbol,
                          ),
                        ),
                    ],
                  );
                },
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildPendingQrOrderCard(
    PendingQrOrder order, {
    required String currencySymbol,
  }) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;
    final itemCount = order.items.fold<int>(0, (s, i) => s + i.qty);
    return Container(
      key: ValueKey('pending_qr_order_card_${order.id}'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.secondary, width: 1.4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              PgBadge(
                label: 'Table ${order.tableCode}',
                tone: PgBadgeTone.brand,
                monospace: true,
              ),
              const SizedBox(width: AppSpacing.xs),
              PgBadge(
                label: order.status == 'pending'
                    ? 'QR Approval Gate'
                    : order.status.toUpperCase(),
                tone: PgBadgeTone.warning,
              ),
              const Spacer(),
              Text(
                PgFormatters.inr(
                  order.estimatedTotal,
                  symbol: currencySymbol,
                  trimZeroDecimals: true,
                ),
                style: AppTextStyles.monoMedium.copyWith(
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            '$itemCount item${itemCount == 1 ? '' : 's'}: ${order.items.map((i) => '${i.qty}× ${i.name}').join(', ')}',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.body.copyWith(color: tokens.textPrimary),
          ),
          if (order.customerNote.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Note: ${order.customerNote.trim()}',
              style: AppTextStyles.caption.copyWith(color: tokens.primary),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: PgButton(
                  key: ValueKey('pending_qr_approve_${order.id}'),
                  label: 'Approve & Send KOT',
                  icon: LucideIcons.checkCircle2,
                  compact: true,
                  isLoading: _isBusy,
                  onPressed: () => _approvePendingQrOrder(order),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              PgButton(
                key: ValueKey('pending_qr_reject_${order.id}'),
                label: 'Reject',
                icon: LucideIcons.xCircle,
                variant: PgButtonVariant.outline,
                compact: true,
                onPressed: _isBusy ? null : () => _rejectPendingQrOrder(order),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildQueueCard(
    TableSession session, {
    required String currencySymbol,
  }) {
    final colors = context.pgColors;
    final isSelected = session.sessionId == _selectedSessionId;
    final wait = DateTime.now().toUtc().difference(session.createdAt.toUtc());
    final waitLabel = wait.inMinutes < 1
        ? 'Just now'
        : '${PgFormatters.elapsed(wait)} ago';
    final cartTotal = PgFormatters.roundMoney(
      session.draftItems.fold<double>(0, (sum, i) => sum + i.lineTotal),
    );
    final actionKey = 'qr_cart_${session.sessionId}';

    return ListenableBuilder(
      listenable: _actionGuard,
      builder: (context, _) {
        final isLocked = _actionGuard.isLocked;
        final siblingLocked = isLocked && _actionGuard.activeKey != actionKey;

        return Container(
          key: ValueKey('qr_queue_card_${session.sessionId}'),
          decoration: BoxDecoration(
            color: colors.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected ? colors.primary : colors.outlineVariant,
              width: isSelected ? 1.6 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 3px Antique Brass top accent strip
              Container(height: 3, color: colors.secondary),
              InkWell(
                onTap: isLocked ? null : () => _loadSession(session),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.md,
                    AppSpacing.md,
                    AppSpacing.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm + 4,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: colors.secondaryContainer,
                              borderRadius: AppRadius.controlBorder,
                              border: Border.all(
                                color: colors.secondary.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Text(
                              'Table ${session.tableCode}',
                              style: AppTextStyles.bodyMedium.copyWith(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: colors.secondary,
                                fontFeatures: AppTextStyles.tabular,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              session.sessionId,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.monoSmall.copyWith(
                                color: colors.onSurface,
                                fontWeight: FontWeight.w700,
                                fontFeatures: AppTextStyles.tabular,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerLowest,
                              borderRadius: AppRadius.pillBorder,
                              border: Border.all(color: colors.outlineVariant),
                            ),
                            child: Text(
                              waitLabel,
                              style: AppTextStyles.monoSmall.copyWith(
                                fontSize: 11,
                                color: colors.secondary,
                                fontWeight: FontWeight.w700,
                                fontFeatures: AppTextStyles.tabular,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm + 2),
                      for (final item in session.draftItems.take(4))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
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
                              const SizedBox(width: AppSpacing.xs + 2),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${item.qty}× ${item.name}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.caption.copyWith(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: colors.onSurface,
                                        fontFeatures: AppTextStyles.tabular,
                                      ),
                                    ),
                                    if (item.notes.trim().isNotEmpty)
                                      Text(
                                        'Note: ${item.notes.trim()}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyles.caption.copyWith(
                                          fontSize: 11,
                                          color: colors.secondary,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Text(
                                PgFormatters.inr(
                                  item.lineTotal,
                                  symbol: currencySymbol,
                                  trimZeroDecimals: true,
                                ),
                                style: AppTextStyles.monoSmall.copyWith(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: colors.onSurface,
                                  fontFeatures: AppTextStyles.tabular,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (session.draftItems.length > 4)
                        Text(
                          '+ ${session.draftItems.length - 4} more dishes',
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 11.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      if (session.customerNote.trim().isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerLowest,
                            borderRadius: AppRadius.controlBorder,
                            border: Border.all(color: colors.outlineVariant),
                          ),
                          child: Text(
                            '"${session.customerNote.trim()}"',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11.5,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.xs + 2),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${session.guestCount} guests · Tap to edit',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11.5,
                              color: colors.onSurfaceVariant,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                          Text(
                            PgFormatters.inr(
                              cartTotal,
                              symbol: currencySymbol,
                              trimZeroDecimals: true,
                            ),
                            style: AppTextStyles.monoMedium.copyWith(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: colors.primary,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: colors.outlineVariant),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.sm + 2),
                child: Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: PgButton(
                        key: ValueKey('qr_reject_${session.sessionId}'),
                        label: 'Reject',
                        variant: PgButtonVariant.dangerOutline,
                        compact: true,
                        guard: _actionGuard,
                        actionKey: actionKey,
                        showSuccessFeedback: false,
                        onPressedAsync: siblingLocked
                            ? null
                            : () => _rejectDraft(session),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      flex: 3,
                      child: PgButton(
                        key: ValueKey('qr_approve_${session.sessionId}'),
                        label: '✓ Approve & Send KOT',
                        variant: PgButtonVariant.primary,
                        compact: true,
                        guard: _actionGuard,
                        actionKey: actionKey,
                        showSuccessFeedback: true,
                        onPressedAsync: siblingLocked
                            ? null
                            : () => _approveQueueCart(session),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildWorkspacePane({
    required TableSession? selectedSession,
    required RestaurantConfig config,
    required bool isPhone,
  }) {
    final tokens = context.pgTokens;
    if (_verifiedResult != null) {
      return _buildSuccessCard(_verifiedResult!);
    }

    if (selectedSession == null) {
      return const PgCard(
        child: PgEmptyState(
          icon: LucideIcons.clipboardCheck,
          title: 'Select or scan a customer draft cart',
          message:
              'Tap any waiting table on the left, enter a Session ID, or scan the QR shown on the guest phone to review items.',
        ),
      );
    }

    if (selectedSession.status != SessionStatus.draftQr) {
      final isClosed = selectedSession.status == SessionStatus.closed;
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: PgCard(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: PgEmptyState(
              icon: isClosed
                  ? LucideIcons.lock
                  : LucideIcons.checkCircle2,
              title: isClosed
                  ? 'Session ${selectedSession.sessionId} Closed'
                  : 'Session ${selectedSession.sessionId} Already Verified',
              message: isClosed
                  ? 'Table ${selectedSession.tableCode} was closed and freed while open on this screen.'
                  : 'Verified by ${selectedSession.verifiedByWaiterName ?? "staff"} for Table ${selectedSession.tableCode}. Open Waiter POS to add items.',
              actionLabel: 'Scan Next QR',
              onAction: _resetForNextScan,
            ),
          ),
        ),
      );
    }

    final subtotal = PgFormatters.roundMoney(
      _editableItems.fold<double>(0, (sum, i) => sum + i.lineSubtotal),
    );
    final gstTotal = config.gstEnabledByDefault
        ? PgFormatters.roundMoney(
            _editableItems.fold<double>(0, (sum, i) => sum + i.lineTax),
          )
        : 0.0;
    final grandTotal = PgFormatters.roundMoney(subtotal + gstTotal);
    final allChecked = _editableItems.isNotEmpty &&
        _checkedIndices.length == _editableItems.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Session Metadata Header Card
                PgCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.xs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              PgBadge(
                                label: 'TABLE ${selectedSession.tableCode}',
                                tone: PgBadgeTone.brand,
                                monospace: true,
                              ),
                              Text(
                                selectedSession.sessionId,
                                style: AppTextStyles.monoMedium.copyWith(
                                  color: tokens.textPrimary,
                                ),
                              ),
                              if (_scannedToken != null &&
                                  _scannedToken!.isNotEmpty)
                                const PgBadge(
                                  label: 'QR Token Verified',
                                  tone: PgBadgeTone.success,
                                  icon: LucideIcons.shieldCheck,
                                ),
                            ],
                          ),
                          PgButton(
                            label: 'Add Menu Item',
                            icon: LucideIcons.plus,
                            variant: PgButtonVariant.outline,
                            compact: true,
                            onPressed: _isBusy
                                ? null
                                : () {
                                    _openAddMenuItemSheet();
                                  },
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextField(
                        controller: _noteCtrl,
                        maxLines: 2,
                        style: AppTextStyles.body.copyWith(
                          color: tokens.textPrimary,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Customer / Kitchen Note',
                          hintText: 'Any dietary or serving instruction...',
                          prefixIcon: Icon(
                            LucideIcons.messageSquare,
                            size: 18,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                // Read-Aloud Checklist Card
                PgCard(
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
                                  'Read-Aloud Checklist',
                                  style: AppTextStyles.h3.copyWith(
                                    color: tokens.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${_checkedIndices.length} of ${_editableItems.length} dishes read aloud & confirmed',
                                  style: AppTextStyles.caption.copyWith(
                                    color: allChecked
                                        ? tokens.primary
                                        : tokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_editableItems.isNotEmpty)
                            PgButton(
                              label: allChecked ? 'Uncheck All' : 'Check All',
                              variant: PgButtonVariant.ghost,
                              compact: true,
                              onPressed: _toggleCheckAll,
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      ClipRRect(
                        borderRadius: AppRadius.pillBorder,
                        child: LinearProgressIndicator(
                          minHeight: 6,
                          value: _editableItems.isEmpty
                              ? 0
                              : _checkedIndices.length / _editableItems.length,
                          backgroundColor: tokens.surfaceHighest,
                          color: allChecked
                              ? tokens.primary
                              : tokens.secondary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      if (_editableItems.isEmpty)
                        PgEmptyState(
                          icon: LucideIcons.utensils,
                          title: 'No items left in cart',
                          message:
                              'Add a menu item or cancel this draft cart to free the table.',
                          actionLabel: 'Add Menu Item',
                          onAction: () {
                            _openAddMenuItemSheet();
                          },
                        )
                      else
                        ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _editableItems.length,
                          separatorBuilder: (_, _) =>
                              const Divider(height: AppSpacing.md),
                          itemBuilder: (context, idx) {
                            final item = _editableItems[idx];
                            final checked = _checkedIndices.contains(idx);
                            return _buildChecklistRow(
                              index: idx,
                              item: item,
                              checked: checked,
                              currencySymbol: config.currencySymbol,
                            );
                          },
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                // Estimate Summary Card
                PgCard(
                  child: Column(
                    children: [
                      _summaryRow(
                        'Estimated Subtotal',
                        PgFormatters.inr(
                          subtotal,
                          symbol: config.currencySymbol,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      _summaryRow(
                        config.gstEnabledByDefault
                            ? 'Estimated GST'
                            : 'GST (Disabled)',
                        PgFormatters.inr(
                          gstTotal,
                          symbol: config.currencySymbol,
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
                        child: Divider(),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'Estimated Total',
                              style: AppTextStyles.h3.copyWith(
                                color: tokens.textPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Text(
                            PgFormatters.inr(
                              grandTotal,
                              symbol: config.currencySymbol,
                            ),
                            style: AppTextStyles.monoMedium.copyWith(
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
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        // Bottom Sticky Action Footer (thumb-zone stacked CTA on phones)
        Container(
          padding: isPhone
              ? const EdgeInsets.only(top: AppSpacing.md)
              : EdgeInsets.zero,
          decoration: isPhone
              ? BoxDecoration(
                  color: tokens.canvas,
                  border: Border(top: BorderSide(color: tokens.hairlineBorder)),
                )
              : null,
          child: isPhone
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'Verify & Send to Kitchen',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          PgFormatters.inr(
                            grandTotal,
                            symbol: config.currencySymbol,
                          ),
                          style: AppTextStyles.monoSmall.copyWith(
                            color: tokens.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    PgButton(
                      label: 'Confirm & Start Table Session',
                      icon: LucideIcons.checkCircle2,
                      variant: PgButtonVariant.primary,
                      expand: true,
                      guard: _actionGuard,
                      actionKey: 'qr_cart_${selectedSession.sessionId}',
                      onPressedAsync: _editableItems.isEmpty
                          ? null
                          : () => _confirmAndStartSession(selectedSession),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    PgButton(
                      label: 'Reject / Cancel Draft',
                      icon: LucideIcons.trash2,
                      variant: PgButtonVariant.dangerOutline,
                      expand: true,
                      guard: _actionGuard,
                      actionKey: 'qr_cart_${selectedSession.sessionId}',
                      showSuccessFeedback: false,
                      onPressedAsync:
                          _isBusy ? null : () => _rejectDraft(selectedSession),
                    ),
                  ],
                )
              : Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.sm,
                  alignment: WrapAlignment.end,
                  children: [
                    PgButton(
                      label: 'Reject / Cancel Draft',
                      icon: LucideIcons.trash2,
                      variant: PgButtonVariant.dangerOutline,
                      guard: _actionGuard,
                      actionKey: 'qr_cart_${selectedSession.sessionId}',
                      showSuccessFeedback: false,
                      onPressedAsync:
                          _isBusy ? null : () => _rejectDraft(selectedSession),
                    ),
                    PgButton(
                      label: 'Confirm & Start Table Session',
                      icon: LucideIcons.checkCircle2,
                      variant: PgButtonVariant.primary,
                      guard: _actionGuard,
                      actionKey: 'qr_cart_${selectedSession.sessionId}',
                      onPressedAsync: _editableItems.isEmpty
                          ? null
                          : () => _confirmAndStartSession(selectedSession),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildChecklistRow({
    required int index,
    required OrderLineItem item,
    required bool checked,
    required String currencySymbol,
  }) {
    final tokens = context.pgTokens;
    final addOnText = item.addOns.map((a) => a.name).join(', ');
    final checkbox = SizedBox(
      width: AppSpacing.minTouchTarget,
      height: AppSpacing.minTouchTarget,
      child: Checkbox(
        value: checked,
        activeColor: tokens.primary,
        checkColor: tokens.onPrimary,
        side: BorderSide(
          color: tokens.textMuted,
          width: 1.5,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(5),
        ),
        onChanged: (val) {
          setState(() {
            if (val == true) {
              _checkedIndices.add(index);
            } else {
              _checkedIndices.remove(index);
            }
          });
        },
      ),
    );

    final details = PgAsyncInkWell(
      borderRadius: AppRadius.controlBorder,
      showProgressBar: false,
      onTap: () {
        setState(() {
          if (checked) {
            _checkedIndices.remove(index);
          } else {
            _checkedIndices.add(index);
          }
        });
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                PgVegIndicator(dietaryType: item.dietaryType, size: 14),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Text(
                    item.name,
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            if ((item.variantName ?? '').isNotEmpty || addOnText.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  [
                    if ((item.variantName ?? '').isNotEmpty) item.variantName!,
                    if (addOnText.isNotEmpty) '+$addOnText',
                  ].join(' · '),
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ),
            if (item.notes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  'Note: ${item.notes}',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.secondary,
                  ),
                ),
              ),
            const SizedBox(height: 2),
            Text(
              PgFormatters.inr(
                item.lineSubtotal,
                symbol: currencySymbol,
              ),
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );

    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _qtyButton(
          tooltip: 'Decrease quantity',
          icon: LucideIcons.minus,
          onTap: () => _updateItemQty(index, -1),
        ),
        SizedBox(
          width: 28,
          child: Text(
            '${item.qty}',
            textAlign: TextAlign.center,
            style: AppTextStyles.mono.copyWith(
              color: tokens.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        _qtyButton(
          tooltip: 'Increase quantity',
          icon: LucideIcons.plus,
          onTap: () => _updateItemQty(index, 1),
        ),
        PgAsyncIconButton(
          tooltip: 'Remove item',
          showSuccessFeedback: false,
          constraints: const BoxConstraints(
            minWidth: AppSpacing.minTouchTarget,
            minHeight: AppSpacing.minTouchTarget,
          ),
          icon: Icon(
            LucideIcons.trash2,
            size: 18,
            color: tokens.danger,
          ),
          onPressed: () => _removeItemAt(index),
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 460;
        return Container(
          decoration: BoxDecoration(
            color: checked
                ? tokens.primaryTint
                : Colors.transparent,
            borderRadius: AppRadius.controlBorder,
            border: checked
                ? Border.all(color: tokens.primary.withValues(alpha: 0.35))
                : null,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xs,
            vertical: AppSpacing.xs,
          ),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        checkbox,
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(child: details),
                      ],
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: controls,
                    ),
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    checkbox,
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(child: details),
                    controls,
                  ],
                ),
        );
      },
    );
  }

  Widget _qtyButton({
    required String tooltip,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    final tokens = context.pgTokens;
    return PgAsyncInkWell(
      onTap: onTap,
      borderRadius: AppRadius.controlBorder,
      showProgressBar: false,
      child: Tooltip(
        message: tooltip,
        child: Container(
          constraints: const BoxConstraints(
            minWidth: AppSpacing.minTouchTarget,
            minHeight: AppSpacing.minTouchTarget,
          ),
          decoration: BoxDecoration(
            color: tokens.surfaceHigh,
            borderRadius: AppRadius.controlBorder,
            border: Border.all(color: tokens.hairlineBorder),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 16, color: tokens.textPrimary),
        ),
      ),
    );
  }

  Widget _summaryRow(String label, String value) {
    final tokens = context.pgTokens;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: AppTextStyles.body.copyWith(
              color: tokens.textSecondary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Text(
          value,
          style: AppTextStyles.mono.copyWith(
            color: tokens.textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildSuccessCard(VerificationResult result) {
    final tokens = context.pgTokens;
    final totalQty = result.kot.items.fold<int>(0, (sum, i) => sum + i.qty);
    return Center(
      child: SingleChildScrollView(
        child: PgFadeSlideIn(
          beginOffset: const Offset(0, 12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: PgCard(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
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
                      size: 32,
                      color: tokens.success,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    'Table Session Verified & Active',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.h1.copyWith(
                      color: tokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Kitchen ticket dispatched and customer self-order mode is now unlocked.',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.body.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    decoration: BoxDecoration(
                      color: tokens.surfaceLowest,
                      borderRadius: AppRadius.controlBorder,
                      border: Border.all(color: tokens.hairlineBorder),
                    ),
                    child: Column(
                      children: [
                        Text(
                          'DISPATCHED TO KITCHEN',
                          style: AppTextStyles.label.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          result.kot.kotNumber,
                          style: AppTextStyles.monoLarge.copyWith(
                            color: tokens.primary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          alignment: WrapAlignment.center,
                          children: [
                            PgBadge(
                              label: 'Table ${result.session.tableCode}',
                              tone: PgBadgeTone.brand,
                              monospace: true,
                            ),
                            PgBadge(
                              label: '$totalQty items',
                              tone: PgBadgeTone.success,
                              monospace: true,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  Wrap(
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.sm,
                    alignment: WrapAlignment.center,
                    children: [
                      PgButton(
                        label: 'Scan Next QR',
                        icon: LucideIcons.scanLine,
                        onPressed: _resetForNextScan,
                      ),
                      if (widget.onOpenActiveOrders != null)
                        PgButton(
                          label: 'Open Active Orders',
                          icon: LucideIcons.clipboardList,
                          variant: PgButtonVariant.outline,
                          onPressed: widget.onOpenActiveOrders,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Modal bottom sheet allowing waiters to add a menu item before confirming.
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
                            return ListTile(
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
