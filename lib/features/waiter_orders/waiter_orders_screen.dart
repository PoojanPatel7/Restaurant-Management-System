import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import '../kds/kds_audio_chime.dart';
import '../tables/widgets/pre_book_table_dialog.dart';
import 'waiter_add_order_sheet.dart';
import 'widgets/waiter_kot_cart_panel.dart';
import 'widgets/waiter_mobile_order_view.dart';
import 'widgets/waiter_tablet_split_view.dart';

/// Multi-waiter live floor orders workspace (Warm Ivory Light Theme).
///
/// Surfaces:
/// - **Deep Teal `READY TO SERVE` live alert strip** for ready KOTs with one-tap Mark Served.
/// - **Waiting Customer Draft Carts strip** (pulsing Warm Amber) linking to QR verification.
/// - **Active Tables Grid** (or All Tables toggle to start fresh waiter-initiated sessions).
class WaiterOrdersScreen extends ConsumerStatefulWidget {
  const WaiterOrdersScreen({
    super.key,
    this.onOpenVerifyQr,
    this.onOpenSettlement,
    this.onOpenFloorPlan,
    this.initialOrderTableId,
    this.chime,
    this.clock,
  });

  /// Optional callback invoked when a waiter taps Verify Cart QR.
  final void Function(String? sessionId)? onOpenVerifyQr;

  /// Optional callback invoked when a waiter taps Settle / Bill on a table card.
  final void Function(String tableId)? onOpenSettlement;

  /// Optional callback invoked to navigate to the full Floor Plan view.
  final VoidCallback? onOpenFloorPlan;

  /// Optional table ID to open directly in Waiter POS order-taking mode.
  final String? initialOrderTableId;

  /// Optional injected chime controller for READY alerts (helpful in tests).
  final KdsAudioChime? chime;

  /// Optional clock override returning current [DateTime] for tests.
  final DateTime Function()? clock;

  @override
  ConsumerState<WaiterOrdersScreen> createState() => _WaiterOrdersScreenState();
}

class _WaiterOrdersScreenState extends ConsumerState<WaiterOrdersScreen> {
  static const Uuid _uuid = Uuid();

  Timer? _tickTimer;
  late DateTime _now;
  bool _pulseOn = true;
  bool _showAllTables = false;
  Set<String> _knownReadySignatures = <String>{};
  final Set<String> _dismissedReadySignatures = <String>{};

  // Inline Waiter POS order-taking state (`WaiterTabletSplitView` / `WaiterMobileOrderView`).
  final PgActionGuard _actionGuard = PgActionGuard();
  final TextEditingController _posSearchController = TextEditingController();
  final FocusNode _posSearchFocusNode = FocusNode();
  final TextEditingController _posNoteController = TextEditingController();
  String? _posTableId;
  String _posSearchQuery = '';
  String? _posSelectedCategoryId;
  bool _posVegOnly = false;
  final List<OrderLineItem> _posCart = <OrderLineItem>[];
  int _posGuestCount = 2;
  String? _posErrorMessage;
  void Function(VoidCallback)? _posMobileSheetSetState;
  String? _busyPendingQrId;

  KdsAudioChime get _chime => widget.chime ?? ref.read(kdsAudioChimeProvider);
  DateTime _readClock() => widget.clock?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _now = _readClock();
    _posTableId = widget.initialOrderTableId;
    _knownReadySignatures = ref
        .read(appDataProvider)
        .readyPickupAlerts
        .map((a) => a.signature)
        .toSet();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _now = _readClock();
        _pulseOn = !_pulseOn;
      });
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _actionGuard.dispose();
    _posSearchController.dispose();
    _posSearchFocusNode.dispose();
    _posNoteController.dispose();
    super.dispose();
  }

  void _handleReadyAlertsChanged(
    List<ReadyPickupAlert>? previous,
    List<ReadyPickupAlert> next,
  ) {
    final nextSigs = next.map((a) => a.signature).toSet();
    final newlyReady = nextSigs.difference(_knownReadySignatures);
    _knownReadySignatures = nextSigs;
    // Prune dismissed signatures that are no longer ready.
    _dismissedReadySignatures.removeWhere((s) => !nextSigs.contains(s));
    if (newlyReady.isNotEmpty) {
      // Ensure newly ready items surface prominently in the banner.
      _dismissedReadySignatures.removeAll(newlyReady);
      unawaited(_chime.playReadyAlert());
    }
  }

  bool _canAccessWaiterPos(UserAccount? user) {
    if (user == null) return false;
    return user.role == UserRole.admin ||
        user.role == UserRole.manager ||
        user.role == UserRole.waiter ||
        user.permissions.canVerifyCustomerSession;
  }

  void _mutatePosBoth(VoidCallback fn) {
    setState(fn);
    _posMobileSheetSetState?.call(() {});
  }

  void _enterPosMode(TableModel table, TableSession? session) {
    setState(() {
      if (_posTableId != table.id) {
        _posCart.clear();
        _posNoteController.clear();
      }
      _posTableId = table.id;
      _posGuestCount = (session?.guestCount ?? table.capacity).clamp(1, 20);
      _posErrorMessage = null;
    });
  }

  void _exitPosMode() {
    setState(() {
      _posTableId = null;
      _posErrorMessage = null;
    });
  }

  String _posLineKey(OrderLineItem item) {
    final addOnNames = item.addOns.map((a) => a.name).toList()..sort();
    final prepTags = List<String>.from(item.prepTags)..sort();
    return '${item.menuItemId}::${item.variantName ?? ""}::${addOnNames.join(",")}::${item.notes.trim()}::${prepTags.join(",")}';
  }

  void _addPosLine(OrderLineItem line) {
    final key = _posLineKey(line);
    _mutatePosBoth(() {
      _posErrorMessage = null;
      final idx = _posCart.indexWhere((e) => _posLineKey(e) == key);
      if (idx >= 0) {
        final existing = _posCart[idx];
        _posCart[idx] = existing.copyWith(qty: existing.qty + line.qty);
      } else {
        _posCart.add(line);
      }
    });
  }

  void _quickAddPosMenuItem(MenuItem item) {
    if (!item.isAvailable || _actionGuard.isLocked) return;
    if (item.variants.isNotEmpty || item.addOns.isNotEmpty) {
      unawaited(
        showWaiterItemCustomizeDialog(context, item).then((res) {
          if (res != null && mounted) _addPosLine(res);
        }),
      );
      return;
    }
    _addPosLine(
      OrderLineItem(
        menuItemId: item.id,
        name: item.name,
        qty: 1,
        unitPrice: item.price,
        gstPercent: item.gstPercent,
        dietaryType: item.dietaryType,
      ),
    );
  }

  void _decrementSimplePosMenuItem(MenuItem item) {
    if (_actionGuard.isLocked) return;
    _mutatePosBoth(() {
      final idx = _posCart.lastIndexWhere(
        (e) =>
            e.menuItemId == item.id &&
            e.variantName == null &&
            e.addOns.isEmpty &&
            e.notes.isEmpty &&
            e.prepTags.isEmpty,
      );
      if (idx < 0) return;
      final current = _posCart[idx];
      if (current.qty <= 1) {
        _posCart.removeAt(idx);
      } else {
        _posCart[idx] = current.copyWith(qty: current.qty - 1);
      }
    });
  }

  void _togglePosPrepTag(int index, String tag) {
    if (_actionGuard.isLocked || index < 0 || index >= _posCart.length) return;
    _mutatePosBoth(() {
      final item = _posCart[index];
      final next = List<String>.from(item.prepTags);
      if (next.contains(tag)) {
        next.remove(tag);
      } else if (next.length < 6) {
        next.add(tag);
      }
      _posCart[index] = item.copyWith(prepTags: next);
    });
  }

  int _posQtyForItem(String menuItemId) {
    return _posCart
        .where((e) => e.menuItemId == menuItemId)
        .fold<int>(0, (sum, e) => sum + e.qty);
  }

  void _updatePosCartQty(int index, int delta) {
    if (_actionGuard.isLocked || index < 0 || index >= _posCart.length) return;
    _mutatePosBoth(() {
      final item = _posCart[index];
      final nextQty = item.qty + delta;
      if (nextQty <= 0) {
        _posCart.removeAt(index);
      } else {
        _posCart[index] = item.copyWith(qty: nextQty);
      }
    });
  }

  Future<void> _editPosItemNote(int index) async {
    final colors = context.pgColors;
    final existing = _posCart[index];
    final controller = TextEditingController(text: existing.notes);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Item Note',
          style: AppTextStyles.h2.copyWith(color: colors.onSurface),
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: TextField(
            controller: controller,
            autofocus: true,
            maxLines: 2,
            maxLength: 200,
            decoration: InputDecoration(
              hintText: 'e.g., Less spicy, no onion, extra hot',
              labelText: existing.name,
            ),
          ),
        ),
        actions: [
          PgButton(
            label: 'Cancel',
            variant: PgButtonVariant.outline,
            onPressed: () => Navigator.of(ctx).pop(null),
          ),
          PgButton(
            label: 'Save Note',
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
          ),
        ],
      ),
    );
    controller.dispose();
    if (updated != null && mounted) {
      _mutatePosBoth(() {
        _posCart[index] = _posCart[index].copyWith(notes: updated);
      });
    }
  }

  Future<void> _clearPosCart(TableModel table) async {
    if (_posCart.isEmpty) return;
    if (_posCart.length >= 2) {
      final confirmed = await PgConfirmDialog.show(
        context,
        title: 'Clear KOT Cart?',
        message: 'Remove all $_posItemCount queued items for ${table.code}?',
        confirmLabel: 'Clear Cart',
        isDestructive: true,
      );
      if (!confirmed || !mounted) return;
    }
    _mutatePosBoth(() {
      _posCart.clear();
      _posErrorMessage = null;
    });
  }

  int get _posItemCount => _posCart.fold<int>(0, (sum, i) => sum + i.qty);

  double get _posCartTotal => PgFormatters.roundMoney(
    _posCart.fold<double>(0, (sum, item) => sum + item.lineTotal),
  );

  Future<void> _sendInlinePosKot(
    TableModel table,
    TableSession? existingSession, {
    bool popCartSheetFirst = false,
  }) async {
    if (_posCart.isEmpty) return;
    final currentUser = ref.read(currentUserProvider);
    if (currentUser == null || currentUser.role == UserRole.kitchen) return;

    _mutatePosBoth(() => _posErrorMessage = null);

    try {
      final repo = ref.read(appDataProvider.notifier);
      final isCloudPaired = repo.isCloudPaired;
      final now = DateTime.now().toUtc();
      final ticketNote = _posNoteController.text.trim();
      final lineItems = List<OrderLineItem>.from(_posCart);
      final hasOpenSession = existingSession != null && existingSession.isOpen;
      String? openedPin;

      if (hasOpenSession) {
        final latestSession = ref
                .read(sessionsProvider)
                .where((s) => s.sessionId == existingSession.sessionId)
                .firstOrNull ??
            existingSession;

        if (!latestSession.isOpen) {
          _mutatePosBoth(() {
            _posErrorMessage =
                'This table session was closed. Please reopen the table.';
          });
          return;
        }

        final kotNumber = isCloudPaired ? '' : await repo.allocateNextKotNumber();
        final newKot = await repo.createKot(
          KotOrder(
            id: _uuid.v4(),
            kotNumber: kotNumber,
            sessionId: latestSession.sessionId,
            tableId: table.id,
            tableCode: table.code,
            source: KotSource.table,
            status: KotStatus.newOrder,
            items: lineItems,
            createdByUserId: currentUser.id,
            createdByName: currentUser.displayName,
            createdAt: now,
            updatedAt: now,
            notes: ticketNote,
          ),
        );

        if (!isCloudPaired) {
          final refreshedSession = ref
                  .read(sessionsProvider)
                  .where((s) => s.sessionId == latestSession.sessionId)
                  .firstOrNull ??
              latestSession;
          final updatedKotIds = refreshedSession.kotIds.contains(newKot.id)
              ? refreshedSession.kotIds
              : <String>[...refreshedSession.kotIds, newKot.id];
          await repo.upsertSession(
            refreshedSession.copyWith(kotIds: updatedKotIds),
          );
          await repo.logEvent(
            category: AuditCategory.ordersKot,
            action: 'WAITER_ADD_ON_KOT',
            message:
                'Added ${newKot.kotNumber} (${lineItems.length} lines) to Table ${table.code} session.',
            metadata: {
              'tableId': table.id,
              'tableCode': table.code,
              'sessionId': refreshedSession.sessionId,
              'kotId': newKot.id,
              'kotNumber': newKot.kotNumber,
            },
          );
        }
      } else {
        final openedSession = await repo.openTableSession(
          table.id,
          guestCount: _posGuestCount,
          customerNote: ticketNote,
        );
        openedPin = openedSession.tablePin;
        final kotNumber = isCloudPaired ? '' : await repo.allocateNextKotNumber();

        final firstKot = await repo.createKot(
          KotOrder(
            id: _uuid.v4(),
            kotNumber: kotNumber,
            sessionId: openedSession.sessionId,
            tableId: table.id,
            tableCode: table.code,
            source: KotSource.table,
            status: KotStatus.newOrder,
            items: lineItems,
            createdByUserId: currentUser.id,
            createdByName: currentUser.displayName,
            createdAt: now,
            updatedAt: now,
            notes: ticketNote,
          ),
        );

        if (!isCloudPaired) {
          final latestSess = ref
                  .read(sessionsProvider)
                  .where((s) => s.sessionId == openedSession.sessionId)
                  .firstOrNull ??
              openedSession;
          if (!latestSess.kotIds.contains(firstKot.id)) {
            await repo.upsertSession(
              latestSess.copyWith(
                kotIds: <String>[...latestSess.kotIds, firstKot.id],
              ),
            );
          }
          await repo.logEvent(
            category: AuditCategory.sessions,
            action: 'WAITER_SESSION_STARTED',
            message:
                'Started verified session on Table ${table.code} with ${firstKot.kotNumber}.',
            metadata: {
              'tableId': table.id,
              'tableCode': table.code,
              'sessionId': openedSession.sessionId,
              'kotId': firstKot.id,
              'kotNumber': firstKot.kotNumber,
              'guestCount': _posGuestCount,
            },
          );
        }
      }

      if (!mounted) return;
      _mutatePosBoth(() {
        _posCart.clear();
        _posNoteController.clear();
      });
      if (popCartSheetFirst && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      PgToast.success(
        context,
        'KOT sent to kitchen for ${table.code}',
        subtitle: openedPin != null ? 'Guest Table PIN: $openedPin' : null,
        dedupeKey: 'waiter_inline_kot_${table.id}',
      );
    } on SyncMutationException catch (e) {
      if (mounted) _mutatePosBoth(() => _posErrorMessage = e.message);
    } catch (_) {
      if (mounted) {
        _mutatePosBoth(
          () => _posErrorMessage = 'Could not send KOT to kitchen. Please retry.',
        );
      }
    }
  }

  Future<void> _serveReadyForAlert(ReadyPickupAlert alert) async {
    if (!_canAccessWaiterPos(ref.read(currentUserProvider))) return;
    try {
      await ref
          .read(appDataProvider.notifier)
          .serveReadyItemsForKot(alert.kot.id);
      if (!mounted) return;
      PgToast.success(
        context,
        alert.cookingItems.isNotEmpty
            ? 'Served ready items for ${alert.tableLabel} (${alert.cookingItems.length} still cooking in kitchen).'
            : '${alert.kot.kotNumber}${alert.tableCode != null ? ' (Table ${alert.tableCode})' : ''} marked Served.',
        dedupeKey: 'kot_served_${alert.kot.id}',
        duration: const Duration(seconds: 2),
      );
    } on SyncMutationException catch (e) {
      if (!mounted) return;
      PgToast.error(context, e.message);
    }
  }

  Future<void> _openTableWithPin(TableModel table) async {
    try {
      final session = await ref.read(appDataProvider.notifier).openTableSession(
            table.id,
            guestCount: table.capacity.clamp(1, 4),
          );
      if (!mounted) return;
      PgToast.success(
        context,
        'Opened Table ${table.code}',
        subtitle: session.tablePin != null
            ? 'Guest Table PIN: ${session.tablePin}'
            : null,
        dedupeKey: 'waiter_open_table_${table.id}',
      );
    } on SyncMutationException catch (e) {
      if (mounted) PgToast.error(context, e.message);
    }
  }

  Future<void> _showRotatePinDialog(TableModel table) async {
    var disconnectExisting = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Rotate PIN for ${table.code}?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Generates a fresh 4-digit Table PIN for new guests scanning this table QR.',
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: disconnectExisting,
                onChanged: (v) =>
                    setDialogState(() => disconnectExisting = v ?? false),
                title: const Text('Disconnect phones already joined'),
                subtitle: const Text(
                  'Increments token_version so existing guests must re-enter the new PIN.',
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
            table.id,
            disconnectExistingGuests: disconnectExisting,
          );
      if (!mounted) return;
      PgToast.success(
        context,
        'New Table ${table.code} PIN: ${rotated.tablePin ?? '----'}',
        subtitle: 'PIN version v${rotated.pinVersion}',
      );
    } on SyncMutationException catch (e) {
      if (mounted) PgToast.error(context, e.message);
    }
  }

  Future<void> _showPosTablePicker(
    List<TableModel> tables,
    List<TableSession> sessions,
  ) async {
    final colors = context.pgColors;
    final selected = await showModalBottomSheet<TableModel>(
      context: context,
      useSafeArea: true,
      backgroundColor: colors.surfaceContainer,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Select Table',
                    style: AppTextStyles.h2.copyWith(color: colors.onSurface),
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _exitPosMode();
                  },
                  icon: const Icon(LucideIcons.layoutGrid, size: 16),
                  label: const Text('Floor Overview'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Flexible(
              child: LayoutBuilder(
                builder: (context, gridConstraints) {
                  final w = gridConstraints.maxWidth;
                  final cols = w < 300 ? 2 : (w >= 460 ? 4 : 3);
                  return GridView.builder(
                    shrinkWrap: true,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      crossAxisSpacing: AppSpacing.sm,
                      mainAxisSpacing: AppSpacing.sm,
                      childAspectRatio: cols == 2 ? 1.65 : 1.45,
                    ),
                    itemCount: tables.length,
                itemBuilder: (_, idx) {
                  final t = tables[idx];
                  final isCurrent = t.id == _posTableId;
                  final active = _activeSessionFor(t, sessions) != null;
                  return PgPressable(
                    pressedScale: 0.96,
                    borderRadius: AppRadius.controlBorder,
                    onTap: () => Navigator.of(ctx).pop(t),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isCurrent
                            ? colors.primaryContainer
                            : colors.surfaceContainerLowest,
                        borderRadius: AppRadius.controlBorder,
                        border: Border.all(
                          color: isCurrent
                              ? colors.primary
                              : (active
                                    ? colors.secondary
                                    : colors.outlineVariant),
                          width: isCurrent ? 1.6 : 1,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            t.code,
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontWeight: FontWeight.w700,
                              color: isCurrent
                                  ? colors.primary
                                  : colors.onSurface,
                            ),
                          ),
                          Text(
                            active ? 'Active' : '${t.capacity}p Free',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 10.5,
                              color: active
                                  ? colors.secondary
                                  : colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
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
    );
    if (selected != null && mounted) {
      _enterPosMode(selected, _activeSessionFor(selected, sessions));
    }
  }

  Future<void> _openInlineMobileCartSheet(
    TableModel table,
    bool hasActiveSession,
    TableSession? session,
    String currencySymbol,
  ) async {
    final colors = context.pgColors;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: colors.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: colors.outlineVariant),
      ),
      builder: (sheetCtx) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom,
          ),
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.85,
            minChildSize: 0.55,
            maxChildSize: 0.96,
            builder: (ctx, scrollCtrl) {
              return StatefulBuilder(
                builder: (ctx, setSheetState) {
                  _posMobileSheetSetState = setSheetState;
                  return ListenableBuilder(
                    listenable: _actionGuard,
                    builder: (context, _) => PgAsyncModalGuard(
                      isBusy: _actionGuard.isLocked,
                      child: WaiterKotCartPanel(
                        table: table,
                        hasActiveSession: hasActiveSession,
                        guestCount: _posGuestCount,
                        cart: _posCart,
                        cartTotal: _posCartTotal,
                        itemCount: _posItemCount,
                        currencySymbol: currencySymbol,
                        ticketNoteController: _posNoteController,
                        actionGuard: _actionGuard,
                        onUpdateQty: _updatePosCartQty,
                        onEditItemNote: _editPosItemNote,
                        onTogglePrepTag: _togglePosPrepTag,
                        onChangeGuestCount: (v) =>
                            _mutatePosBoth(() => _posGuestCount = v),
                        onClearCart: () => _clearPosCart(table),
                        onSendKot: () => _sendInlinePosKot(
                          table,
                          session,
                          popCartSheetFirst: true,
                        ),
                        errorMessage: _posErrorMessage,
                        scrollController: scrollCtrl,
                        onCloseSheet: () => Navigator.of(sheetCtx).pop(),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        );
      },
    );
    _posMobileSheetSetState = null;
  }

  Future<void> _openTableKotsSheet(
    TableModel table,
    TableSession session,
  ) async {
    final width = MediaQuery.sizeOf(context).width;
    final tokens = context.pgTokens;
    if (width >= 720) {
      await showDialog<void>(
        context: context,
        builder: (_) => Dialog(
          backgroundColor: tokens.surfaceHigh,
          insetPadding: const EdgeInsets.all(AppSpacing.xl),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.cardBorder,
            side: BorderSide(color: tokens.hairlineBorder),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640, maxHeight: 740),
            child: _TableKotsSheet(table: table, sessionId: session.sessionId),
          ),
        ),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: tokens.surfaceHigh,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.card),
        ),
        side: BorderSide(color: tokens.hairlineBorder),
      ),
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.88,
        child: _TableKotsSheet(table: table, sessionId: session.sessionId),
      ),
    );
  }

  Future<void> _openAddOrderSheet(
    TableModel table,
    TableSession? session,
  ) async {
    final created = await WaiterAddOrderSheet.show(
      context,
      table: table,
      existingSession: session,
    );
    if (created != null && mounted) {
      PgToast.success(
        context,
        'Fired ${created.kotNumber} for Table ${table.code} to Kitchen.',
        dedupeKey: 'kot_fired_${created.id}',
        duration: const Duration(seconds: 2),
      );
    }
  }

  TableSession? _activeSessionFor(
    TableModel table,
    List<TableSession> sessions,
  ) {
    if (table.currentSessionId != null) {
      final direct = sessions
          .where((s) => s.sessionId == table.currentSessionId && s.isOpen)
          .firstOrNull;
      if (direct != null) return direct;
    }
    return sessions
        .where(
          (s) =>
              s.tableId == table.id &&
              s.status != SessionStatus.closed &&
              s.status != SessionStatus.draftQr,
        )
        .firstOrNull;
  }

  List<KotOrder> _kotsForSession(
    TableModel table,
    TableSession? session,
    List<KotOrder> allKots,
  ) {
    if (session == null) return const [];
    final idSet = session.kotIds.toSet();
    return allKots
        .where((k) {
          if (k.status == KotStatus.voided) return false;
          if (idSet.contains(k.id)) return true;
          if (k.sessionId != null && k.sessionId == session.sessionId) {
            return true;
          }
          if (k.sessionId == null &&
              k.tableId == table.id &&
              !k.createdAt.isBefore(session.createdAt)) {
            return true;
          }
          return false;
        })
        .toList();
  }

  Future<void> _approvePendingQrOrder(PendingQrOrder order) async {
    if (_busyPendingQrId != null) return;
    setState(() => _busyPendingQrId = order.id);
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
        dedupeKey: 'pending_qr_approved_${order.id}',
      );
    } on SyncMutationException catch (e) {
      if (mounted) PgToast.error(context, e.message);
    } catch (e) {
      if (mounted) PgToast.error(context, e.toString());
    } finally {
      if (mounted) setState(() => _busyPendingQrId = null);
    }
  }

  Future<void> _rejectPendingQrOrder(PendingQrOrder order) async {
    if (_busyPendingQrId != null) return;
    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Reject Guest QR Order?',
      message:
          'Discard this guest self-order for Table ${order.tableCode} (${PgFormatters.inr(order.estimatedTotal, trimZeroDecimals: true)})?',
      confirmLabel: 'Reject Order',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busyPendingQrId = order.id);
    try {
      await ref.read(appDataProvider.notifier).rejectPendingQrOrder(order.id);
      if (mounted) {
        PgToast.info(
          context,
          'Rejected guest QR order for Table ${order.tableCode}.',
        );
      }
    } on SyncMutationException catch (e) {
      if (mounted) PgToast.error(context, e.message);
    } catch (e) {
      if (mounted) PgToast.error(context, e.toString());
    } finally {
      if (mounted) setState(() => _busyPendingQrId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<List<ReadyPickupAlert>>(
      readyPickupAlertsProvider,
      _handleReadyAlertsChanged,
    );
    final tokens = context.pgTokens;

    final currentUser = ref.watch(currentUserProvider);
    if (!_canAccessWaiterPos(currentUser)) {
      return Scaffold(
        backgroundColor: tokens.canvas,
        body: const PgEmptyState(
          icon: LucideIcons.shieldAlert,
          title: 'Waiter POS Restricted',
          message:
              'Your role does not have permission to operate Waiter Floor Orders.',
        ),
      );
    }

    final canVerifyQr =
        currentUser!.role == UserRole.admin ||
        currentUser.permissions.canVerifyCustomerSession;
    final canCloseSession = currentUser.permissions.canCloseSession;
    final canVoidItem = currentUser.permissions.canVoidItem;

    final tables = List<TableModel>.from(ref.watch(tablesProvider))
      ..sort((a, b) => a.code.compareTo(b.code));
    final sessions = ref.watch(sessionsProvider);
    final pendingQrOrders =
        ref.watch(pendingQrOrdersProvider).where((o) => o.isPending).toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final kots = ref.watch(kotsProvider);
    final chime = _chime;

    final readyAlerts = ref.watch(readyPickupAlertsProvider);
    final visibleReadyAlerts = readyAlerts
        .where((a) => !_dismissedReadySignatures.contains(a.signature))
        .toList();
    final hiddenReadyCount = readyAlerts.length - visibleReadyAlerts.length;

    final draftSessions =
        sessions.where((s) => s.status == SessionStatus.draftQr).toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final totalPendingQrCount = draftSessions.length + pendingQrOrders.length;

    final activeTables = tables.where((t) {
      if (t.status == TableStatus.activeSession ||
          t.status == TableStatus.billPrinted) {
        return true;
      }
      final s = _activeSessionFor(t, sessions);
      return s != null && s.status != SessionStatus.draftQr;
    }).toList();

    final displayedTables = _showAllTables ? tables : activeTables;

    final posTable = _posTableId == null
        ? null
        : tables.where((t) => t.id == _posTableId).firstOrNull;
    if (posTable != null) {
      final posSession = _activeSessionFor(posTable, sessions);
      final hasOpenSession = posSession != null && posSession.isOpen;
      final config = ref.watch(restaurantConfigProvider);
      final categories = List<MenuCategory>.from(
        ref.watch(menuCategoriesProvider).where((c) => c.isActive),
      )..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      final allMenu = ref.watch(menuItemsProvider);
      final query = _posSearchQuery.trim().toLowerCase();
      final filteredMenu = allMenu.where((item) {
        if (_posSelectedCategoryId != null &&
            item.categoryId != _posSelectedCategoryId) {
          return false;
        }
        if (_posVegOnly && item.dietaryType != DietaryType.veg) return false;
        if (query.isNotEmpty) {
          final haystack =
              '${item.name} ${item.description} ${item.sku}'.toLowerCase();
          if (!haystack.contains(query)) return false;
        }
        return true;
      }).toList()..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      final elapsedLabel = posSession != null
          ? PgFormatters.elapsed(_now.difference(posSession.createdAt))
          : null;

      return Scaffold(
        backgroundColor: context.pgColors.surface,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 760) {
                return WaiterTabletSplitView(
                  table: posTable,
                  hasActiveSession: hasOpenSession,
                  guestCount: hasOpenSession
                      ? posSession.guestCount
                      : _posGuestCount,
                  elapsedLabel: elapsedLabel,
                  pendingQrCount: totalPendingQrCount,
                  searchController: _posSearchController,
                  searchFocusNode: _posSearchFocusNode,
                  vegOnly: _posVegOnly,
                  categories: categories,
                  selectedCategoryId: _posSelectedCategoryId,
                  items: filteredMenu,
                  cart: _posCart,
                  cartTotal: _posCartTotal,
                  itemCount: _posItemCount,
                  currencySymbol: config.currencySymbol,
                  ticketNoteController: _posNoteController,
                  actionGuard: _actionGuard,
                  qtyForItem: _posQtyForItem,
                  onSearchChanged: (v) => setState(() => _posSearchQuery = v),
                  onVegOnlyChanged: (v) => setState(() => _posVegOnly = v),
                  onSelectCategory: (id) =>
                      setState(() => _posSelectedCategoryId = id),
                  onTapItem: _quickAddPosMenuItem,
                  onLongPressItem: _decrementSimplePosMenuItem,
                  onResetFilters: () => setState(() {
                    _posSearchController.clear();
                    _posSearchQuery = '';
                    _posSelectedCategoryId = null;
                    _posVegOnly = false;
                  }),
                  onUpdateQty: _updatePosCartQty,
                  onEditItemNote: _editPosItemNote,
                  onTogglePrepTag: _togglePosPrepTag,
                  onChangeGuestCount: (v) =>
                      _mutatePosBoth(() => _posGuestCount = v),
                  onClearCart: () => _clearPosCart(posTable),
                  onSendKot: () => _sendInlinePosKot(posTable, posSession),
                  errorMessage: _posErrorMessage,
                  onSwitchTable: () =>
                      unawaited(_showPosTablePicker(tables, sessions)),
                  onTapPendingQr: (canVerifyQr && widget.onOpenVerifyQr != null)
                      ? () => widget.onOpenVerifyQr?.call(null)
                      : null,
                  onClose: _exitPosMode,
                );
              }
              return WaiterMobileOrderView(
                table: posTable,
                pendingQrCount: totalPendingQrCount,
                searchController: _posSearchController,
                searchFocusNode: _posSearchFocusNode,
                vegOnly: _posVegOnly,
                categories: categories,
                selectedCategoryId: _posSelectedCategoryId,
                items: filteredMenu,
                cartTotal: _posCartTotal,
                itemCount: _posItemCount,
                currencySymbol: config.currencySymbol,
                actionGuard: _actionGuard,
                qtyForItem: _posQtyForItem,
                onSearchChanged: (v) => setState(() => _posSearchQuery = v),
                onVegOnlyChanged: (v) => setState(() => _posVegOnly = v),
                onSelectCategory: (id) =>
                    setState(() => _posSelectedCategoryId = id),
                onTapItem: _quickAddPosMenuItem,
                onLongPressItem: _decrementSimplePosMenuItem,
                onResetFilters: () => setState(() {
                  _posSearchController.clear();
                  _posSearchQuery = '';
                  _posSelectedCategoryId = null;
                  _posVegOnly = false;
                }),
                onOpenCartSheet: () => unawaited(
                  _openInlineMobileCartSheet(
                    posTable,
                    hasOpenSession,
                    posSession,
                    config.currencySymbol,
                  ),
                ),
                onSendKot: () =>
                    _sendInlinePosKot(posTable, posSession),
                errorMessage: _posErrorMessage,
                onBackOrSwitchTable: () =>
                    unawaited(_showPosTablePicker(tables, sessions)),
                onTapPendingQr: (canVerifyQr && widget.onOpenVerifyQr != null)
                    ? () => widget.onOpenVerifyQr?.call(null)
                    : null,
              );
            },
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, outerConstraints) {
            final pad = PgScreenMetrics.pagePaddingFor(
              outerConstraints.maxWidth,
            );
            final isPhone = outerConstraints.maxWidth < 680;
            return ListView(
              padding: pad.copyWith(top: isPhone ? 12 : 16, bottom: 36),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1400),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 1. Calm Apple Command Bar (Live Status Pills + Primary Actions)
                        _buildAppleTopBar(
                          isPhone: isPhone,
                          activeCount: activeTables.length,
                          totalCount: tables.length,
                          draftCount: totalPendingQrCount,
                          readyCount: readyAlerts.length,
                          chime: chime,
                          canVerifyQr: canVerifyQr,
                          firstTable: activeTables.isNotEmpty
                              ? activeTables.first
                              : (tables.isNotEmpty ? tables.first : null),
                          sessions: sessions,
                        ),
                        const SizedBox(height: 18),

                        // 2. Priority Alerts (Ready for Pickup -> Guest QR Waiting)
                        if (visibleReadyAlerts.isNotEmpty) ...[
                          _ReadyAlertsBanner(
                            alerts: visibleReadyAlerts,
                            now: _now,
                            onServeReady: _serveReadyForAlert,
                            onDismissAll: () => setState(() {
                              _dismissedReadySignatures.addAll(
                                visibleReadyAlerts.map((a) => a.signature),
                              );
                            }),
                          ),
                          const SizedBox(height: 18),
                        ] else if (hiddenReadyCount > 0) ...[
                          Align(
                            alignment: Alignment.centerLeft,
                            child: PgPressable(
                              borderRadius: AppRadius.pillBorder,
                              onTap: () => setState(
                                () => _dismissedReadySignatures.clear(),
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.success.withValues(alpha: 0.12),
                                  borderRadius: AppRadius.pillBorder,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      LucideIcons.bell,
                                      size: 14,
                                      color: tokens.success,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      'Show $hiddenReadyCount Ready Alert${hiddenReadyCount == 1 ? '' : 's'}',
                                      style: AppTextStyles.caption.copyWith(
                                        color: tokens.success,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                        ],
                        if (pendingQrOrders.isNotEmpty) ...[
                          _PendingQrOrdersStrip(
                            orders: pendingQrOrders,
                            now: _now,
                            pulseOn: _pulseOn,
                            canVerifyQr: canVerifyQr,
                            busyOrderId: _busyPendingQrId,
                            onApprove: _approvePendingQrOrder,
                            onReject: _rejectPendingQrOrder,
                          ),
                          const SizedBox(height: 18),
                        ],
                        if (draftSessions.isNotEmpty) ...[
                          _DraftCartsStrip(
                            draftSessions: draftSessions,
                            now: _now,
                            pulseOn: _pulseOn,
                            canVerifyQr:
                                canVerifyQr && widget.onOpenVerifyQr != null,
                            onVerifySession: (sessionId) =>
                                widget.onOpenVerifyQr?.call(sessionId),
                          ),
                          const SizedBox(height: 18),
                        ],

                        // 3. Clean Section Title + Apple Segmented Switch (Active vs All Tables)
                        _buildGridSectionHeader(
                          displayedCount: displayedTables.length,
                          activeCount: activeTables.length,
                          totalCount: tables.length,
                        ),
                        const SizedBox(height: 14),

                        // 4. Spacious Apple Table Grid or Serene Empty State
                        if (displayedTables.isEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 28,
                              vertical: 44,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.surfaceCard,
                              borderRadius: BorderRadius.circular(26),
                              border: Border.all(color: tokens.hairlineBorder),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 56,
                                  height: 56,
                                  decoration: BoxDecoration(
                                    color: tokens.primaryTint,
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(
                                    LucideIcons.utensils,
                                    size: 24,
                                    color: tokens.primary,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  'No Active Tables Right Now',
                                  textAlign: TextAlign.center,
                                  style: AppTextStyles.h2.copyWith(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 420,
                                  ),
                                  child: Text(
                                    'Pick any free table to start a fresh order or scan a guest QR code.',
                                    textAlign: TextAlign.center,
                                    style: AppTextStyles.body.copyWith(
                                      fontSize: 14,
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 20),
                                Wrap(
                                  alignment: WrapAlignment.center,
                                  spacing: 10,
                                  runSpacing: 10,
                                  children: [
                                    PgButton(
                                      label: 'Show All Tables',
                                      icon: LucideIcons.layoutGrid,
                                      onPressed: () =>
                                          setState(() => _showAllTables = true),
                                    ),
                                    if (canVerifyQr &&
                                        widget.onOpenVerifyQr != null)
                                      PgButton(
                                        label: 'Scan QR',
                                        icon: LucideIcons.scanLine,
                                        variant: PgButtonVariant.outline,
                                        onPressed: () =>
                                            widget.onOpenVerifyQr?.call(null),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          )
                        else
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final w = constraints.maxWidth;
                              final spacing = PgScreenMetrics.gridGapFor(w);
                              final cols = PgScreenMetrics.columnsFor(
                                w,
                                minTileWidth: 300,
                                minCols: 1,
                                maxCols: 4,
                                spacing: spacing,
                              );
                              final cardWidth =
                                  (w - (spacing * (cols - 1))) / cols;
                              return Wrap(
                                spacing: spacing,
                                runSpacing: spacing,
                                children: [
                                  for (final table in displayedTables)
                                    Builder(
                                      builder: (_) {
                                        final activeSession = _activeSessionFor(
                                          table,
                                          sessions,
                                        );
                                        final tableKots = _kotsForSession(
                                          table,
                                          activeSession,
                                          kots,
                                        );
                                        return SizedBox(
                                          width: cardWidth,
                                          child: _WaiterTableCard(
                                            table: table,
                                            session: activeSession,
                                            draftSession: draftSessions
                                                .where(
                                                  (s) => s.tableId == table.id,
                                                )
                                                .firstOrNull,
                                            sessionKots: tableKots,
                                            now: _now,
                                            canVerifyQr:
                                                canVerifyQr &&
                                                widget.onOpenVerifyQr != null,
                                            canCloseSession:
                                                canCloseSession &&
                                                widget.onOpenSettlement != null,
                                            canVoidItem: canVoidItem,
                                            onAddItems: (session) {
                                              _openAddOrderSheet(
                                                table,
                                                session,
                                              );
                                            },
                                            onOpenTable: () =>
                                                _openTableWithPin(table),
                                            onRotateTablePin:
                                                activeSession != null &&
                                                    activeSession.isOpen
                                                ? () => _showRotatePinDialog(
                                                    table,
                                                  )
                                                : null,
                                            onVerifyQr: (sessionId) => widget
                                                .onOpenVerifyQr
                                                ?.call(sessionId),
                                            onOpenSettlement: () => widget
                                                .onOpenSettlement
                                                ?.call(table.id),
                                            onInspectKots: activeSession != null
                                                ? () {
                                                    _openTableKotsSheet(
                                                      table,
                                                      activeSession,
                                                    );
                                                  }
                                                : null,
                                            onTogglePreBooked:
                                                activeSession == null
                                                ? () => unawaited(
                                                    runToggleTablePreBookedFlow(
                                                      context,
                                                      ref,
                                                      table: table,
                                                    ),
                                                  )
                                                : null,
                                          ),
                                        );
                                      },
                                    ),
                                ],
                              );
                            },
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
    );
  }

  Widget _buildAppleTopBar({
    required bool isPhone,
    required int activeCount,
    required int totalCount,
    required int draftCount,
    required int readyCount,
    required KdsAudioChime chime,
    required bool canVerifyQr,
    TableModel? firstTable,
    List<TableSession> sessions = const [],
  }) {
    final tokens = context.pgTokens;

    Widget statPill({
      required IconData icon,
      required String label,
      required Color color,
      bool emphasized = false,
    }) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: emphasized
              ? color.withValues(alpha: tokens.isDark ? 0.22 : 0.12)
              : tokens.surfaceCard,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: emphasized
                ? color.withValues(alpha: 0.35)
                : tokens.hairlineBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: AppTextStyles.caption.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: emphasized ? color : tokens.textPrimary,
                fontFeatures: AppTextStyles.tabular,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isPhone ? 14 : 18,
        vertical: isPhone ? 12 : 14,
      ),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 10,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              statPill(
                icon: LucideIcons.utensils,
                label: '$activeCount/$totalCount Active',
                color: activeCount > 0 ? tokens.primary : tokens.textSecondary,
                emphasized: activeCount > 0,
              ),
              statPill(
                icon: LucideIcons.bellRing,
                label: '$readyCount Ready',
                color: readyCount > 0 ? tokens.success : tokens.textSecondary,
                emphasized: readyCount > 0,
              ),
              if (draftCount > 0)
                statPill(
                  icon: LucideIcons.qrCode,
                  label: '$draftCount QR Waiting',
                  color: tokens.secondary,
                  emphasized: true,
                ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ListenableBuilder(
                listenable: chime,
                builder: (context, _) => Tooltip(
                  message: chime.isMuted
                      ? 'Unmute Ready Alerts'
                      : 'Mute Ready Alerts',
                  child: PgPressable(
                    onTap: chime.toggleMute,
                    borderRadius: AppRadius.pillBorder,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: tokens.surfaceLowest,
                        shape: BoxShape.circle,
                        border: Border.all(color: tokens.hairlineBorder),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        chime.isMuted
                            ? LucideIcons.volumeX
                            : LucideIcons.volume2,
                        size: 16,
                        color: chime.isMuted
                            ? tokens.secondary
                            : tokens.primary,
                      ),
                    ),
                  ),
                ),
              ),
              if (canVerifyQr && widget.onOpenVerifyQr != null)
                PgButton(
                  key: const ValueKey('waiter_open_scan_order_btn'),
                  label: isPhone ? 'Scan QR' : 'Scan QR / New Order',
                  icon: LucideIcons.scanLine,
                  variant: PgButtonVariant.primary,
                  compact: true,
                  onPressed: () => widget.onOpenVerifyQr?.call(null),
                ),
              if (firstTable != null)
                PgButton(
                  key: const ValueKey('waiter_quick_pos_btn'),
                  label: 'Quick POS',
                  icon: LucideIcons.plus,
                  variant: PgButtonVariant.outline,
                  compact: true,
                  onPressed: () => _enterPosMode(
                    firstTable,
                    _activeSessionFor(firstTable, sessions),
                  ),
                ),
              if (widget.onOpenFloorPlan != null)
                PgButton(
                  label: 'Floor Plan',
                  icon: LucideIcons.layoutGrid,
                  variant: PgButtonVariant.outline,
                  compact: true,
                  onPressed: widget.onOpenFloorPlan,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGridSectionHeader({
    required int displayedCount,
    required int activeCount,
    required int totalCount,
  }) {
    final tokens = context.pgTokens;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      children: [
        Text(
          _showAllTables
              ? 'All Tables ($displayedCount / $totalCount)'
              : 'Active Tables ($displayedCount)',
          style: AppTextStyles.h2.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: tokens.textPrimary,
          ),
        ),
        // Apple 2-segment Active / All Tables switch (scales cleanly on narrow phones)
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: tokens.surfaceCard,
              borderRadius: AppRadius.pillBorder,
              border: Border.all(color: tokens.hairlineBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _WaiterModeSegment(
                  label: 'Active ($activeCount)',
                  selected: !_showAllTables,
                  onTap: () {
                    if (_showAllTables) setState(() => _showAllTables = false);
                  },
                ),
                _WaiterModeSegment(
                  key: const ValueKey('waiter_toggle_all_tables'),
                  label: 'Show All Tables',
                  selected: _showAllTables,
                  onTap: () => setState(() => _showAllTables = !_showAllTables),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _WaiterModeSegment extends StatelessWidget {
  const _WaiterModeSegment({
    super.key,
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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, const Duration(milliseconds: 180)),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? tokens.primary : Colors.transparent,
          borderRadius: AppRadius.pillBorder,
        ),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: selected ? tokens.onPrimary : tokens.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _ReadyAlertsBanner extends StatelessWidget {
  const _ReadyAlertsBanner({
    required this.alerts,
    required this.now,
    required this.onServeReady,
    required this.onDismissAll,
  });

  final List<ReadyPickupAlert> alerts;
  final DateTime now;
  final ValueChanged<ReadyPickupAlert> onServeReady;
  final VoidCallback onDismissAll;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      key: const ValueKey('waiter_ready_banner'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tokens.success.withValues(alpha: tokens.isDark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: tokens.success.withValues(alpha: 0.32)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: tokens.success,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(
                  LucideIcons.bellRing,
                  size: 15,
                  color: tokens.onPrimary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ready to Serve (${alerts.length})',
                      style: AppTextStyles.h3.copyWith(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.textPrimary,
                      ),
                    ),
                    Text(
                      'Pick up from kitchen pass and tap Mark Served.',
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 12,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              PgAsyncIconButton(
                key: const ValueKey('waiter_dismiss_ready_banner'),
                tooltip: 'Dismiss banner',
                showSuccessFeedback: false,
                onPressed: onDismissAll,
                icon: Icon(
                  LucideIcons.x,
                  size: 16,
                  color: tokens.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final alert in alerts)
                _ReadyKotChip(
                  alert: alert,
                  now: now,
                  onServeReady: () => onServeReady(alert),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ReadyKotChip extends StatelessWidget {
  const _ReadyKotChip({
    required this.alert,
    required this.now,
    required this.onServeReady,
  });

  final ReadyPickupAlert alert;
  final DateTime now;
  final VoidCallback onServeReady;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final kot = alert.kot;
    final hasCooking = alert.cookingItems.isNotEmpty;
    final sinceReady = now.difference(alert.readySince);
    final actionLabel = hasCooking
        ? 'Serve Ready (${alert.readyItems.length})'
        : 'Mark Served';

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 380;
        final maxCardWidth = constraints.maxWidth < 420
            ? constraints.maxWidth
            : 380.0;
        final infoRow = Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs + 2,
              ),
              decoration: BoxDecoration(
                color: tokens.primaryTint,
                borderRadius: AppRadius.controlBorder,
              ),
              child: Text(
                kot.tableCode ?? 'Direct',
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        kot.kotNumber,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.monoSmall.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '• ${PgFormatters.elapsed(sinceReady.isNegative ? Duration.zero : sinceReady)}',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Ready: ${alert.readyItemsSummary}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (hasCooking) ...[
                    const SizedBox(height: 2),
                    Text(
                      '⏳ ${alert.cookingItems.length} item${alert.cookingItems.length == 1 ? '' : 's'} still cooking',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.secondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (!compact) ...[
              const SizedBox(width: AppSpacing.sm),
              PgButton(
                key: ValueKey('waiter_mark_served_${kot.id}'),
                label: actionLabel,
                variant: PgButtonVariant.secondary,
                compact: true,
                onPressed: onServeReady,
              ),
            ],
          ],
        );

        return Container(
          key: ValueKey('waiter_ready_kot_${kot.id}'),
          constraints: BoxConstraints(
            minWidth: compact ? 0 : 240,
            maxWidth: maxCardWidth,
          ),
          padding: const EdgeInsets.all(AppSpacing.sm + 2),
          decoration: BoxDecoration(
            color: tokens.surfaceHigh,
            borderRadius: AppRadius.controlBorder,
            border: Border.all(
              color: tokens.primary.withValues(alpha: 0.45),
            ),
          ),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    infoRow,
                    const SizedBox(height: AppSpacing.sm),
                    PgButton(
                      key: ValueKey('waiter_mark_served_${kot.id}'),
                      label: actionLabel,
                      variant: PgButtonVariant.secondary,
                      compact: true,
                      expand: true,
                      onPressed: onServeReady,
                    ),
                  ],
                )
              : infoRow,
        );
      },
    );
  }
}

class _PendingQrOrdersStrip extends StatelessWidget {
  const _PendingQrOrdersStrip({
    required this.orders,
    required this.now,
    required this.pulseOn,
    required this.canVerifyQr,
    required this.busyOrderId,
    required this.onApprove,
    required this.onReject,
  });

  final List<PendingQrOrder> orders;
  final DateTime now;
  final bool pulseOn;
  final bool canVerifyQr;
  final String? busyOrderId;
  final ValueChanged<PendingQrOrder> onApprove;
  final ValueChanged<PendingQrOrder> onReject;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      key: const ValueKey('waiter_pending_qr_strip'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tokens.surfaceDefault,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(color: tokens.primary, width: 1.25),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AnimatedOpacity(
                opacity: pulseOn ? 1.0 : 0.35,
                duration: const Duration(milliseconds: 450),
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: tokens.primary,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Pending Guest QR Orders (${orders.length})',
                  style: AppTextStyles.h3.copyWith(color: tokens.textPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm + 2),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final order in orders)
                _PendingQrOrderCard(
                  order: order,
                  now: now,
                  canVerifyQr: canVerifyQr,
                  isBusy: busyOrderId == order.id,
                  onApprove: () => onApprove(order),
                  onReject: () => onReject(order),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PendingQrOrderCard extends StatelessWidget {
  const _PendingQrOrderCard({
    required this.order,
    required this.now,
    required this.canVerifyQr,
    required this.isBusy,
    required this.onApprove,
    required this.onReject,
  });

  final PendingQrOrder order;
  final DateTime now;
  final bool canVerifyQr;
  final bool isBusy;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final itemCount = order.items.fold<int>(0, (s, i) => s + i.qty);
    final summary = order.items
        .map((i) => '${i.qty}× ${i.name}')
        .take(3)
        .join(', ');
    final waiting = now.difference(order.createdAt);

    return Container(
      constraints: const BoxConstraints(minWidth: 250, maxWidth: 360),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tokens.surfaceHigh,
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.primary.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                'Table ${order.tableCode}',
                style: AppTextStyles.monoMedium.copyWith(
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                PgFormatters.elapsed(waiting),
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '$itemCount item${itemCount == 1 ? '' : 's'} • ${PgFormatters.inr(order.estimatedTotal, trimZeroDecimals: true)}',
            style: AppTextStyles.monoSmall.copyWith(
              color: tokens.textSecondary,
            ),
          ),
          if (summary.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              summary,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                color: tokens.textPrimary,
              ),
            ),
          ],
          if (order.customerNote.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              order.customerNote.trim(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(color: tokens.primary),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          if (canVerifyQr)
            Row(
              children: [
                Expanded(
                  child: PgButton(
                    key: ValueKey('pending_qr_approve_${order.id}'),
                    label: 'Approve -> KOT',
                    icon: LucideIcons.check,
                    variant: PgButtonVariant.primary,
                    compact: true,
                    isLoading: isBusy,
                    onPressed: isBusy ? null : onApprove,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                PgButton(
                  key: ValueKey('pending_qr_reject_${order.id}'),
                  label: 'Reject',
                  variant: PgButtonVariant.outline,
                  compact: true,
                  onPressed: isBusy ? null : onReject,
                ),
              ],
            )
          else
            Text(
              'Awaiting authorized staff approval',
              style: AppTextStyles.caption.copyWith(color: tokens.textMuted),
            ),
        ],
      ),
    );
  }
}

class _DraftCartsStrip extends StatelessWidget {
  const _DraftCartsStrip({
    required this.draftSessions,
    required this.now,
    required this.pulseOn,
    required this.canVerifyQr,
    required this.onVerifySession,
  });

  final List<TableSession> draftSessions;
  final DateTime now;
  final bool pulseOn;
  final bool canVerifyQr;
  final ValueChanged<String> onVerifySession;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      key: const ValueKey('waiter_draft_strip'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tokens.surfaceDefault,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(color: tokens.secondary, width: 1.25),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AnimatedOpacity(
                opacity: pulseOn ? 1.0 : 0.35,
                duration: const Duration(milliseconds: 450),
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: tokens.secondary,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Waiting Customer Draft Carts (${draftSessions.length})',
                  style: AppTextStyles.h3.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm + 2),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final session in draftSessions)
                _DraftCartCard(
                  session: session,
                  now: now,
                  canVerifyQr: canVerifyQr,
                  onVerify: () => onVerifySession(session.sessionId),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DraftCartCard extends StatelessWidget {
  const _DraftCartCard({
    required this.session,
    required this.now,
    required this.canVerifyQr,
    required this.onVerify,
  });

  final TableSession session;
  final DateTime now;
  final bool canVerifyQr;
  final VoidCallback onVerify;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final itemCount = session.draftItems.fold<int>(0, (s, i) => s + i.qty);
    final total = PgFormatters.roundMoney(
      session.draftItems.fold<double>(0, (s, i) => s + i.lineSubtotal),
    );
    final waiting = now.difference(session.createdAt);

    return Container(
      constraints: const BoxConstraints(minWidth: 230, maxWidth: 340),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tokens.surfaceHigh,
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.secondary.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                'Table ${session.tableCode}',
                style: AppTextStyles.monoMedium.copyWith(
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                PgFormatters.elapsed(waiting),
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.secondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '$itemCount item${itemCount == 1 ? '' : 's'} • ${PgFormatters.inr(total, trimZeroDecimals: true)}',
            style: AppTextStyles.monoSmall.copyWith(
              color: tokens.textSecondary,
            ),
          ),
          if (session.customerNote.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              session.customerNote.trim(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                color: tokens.primary,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          if (canVerifyQr)
            PgButton(
              label: 'Verify Cart QR',
              icon: LucideIcons.qrCode,
              variant: PgButtonVariant.primary,
              compact: true,
              expand: true,
              onPressed: onVerify,
            )
          else
            Text(
              'Awaiting authorized staff verification',
              style: AppTextStyles.caption.copyWith(
                color: tokens.textMuted,
              ),
            ),
        ],
      ),
    );
  }
}

class _WaiterTableCard extends StatelessWidget {
  const _WaiterTableCard({
    required this.table,
    required this.session,
    required this.draftSession,
    required this.sessionKots,
    required this.now,
    required this.canVerifyQr,
    required this.canCloseSession,
    required this.canVoidItem,
    required this.onAddItems,
    required this.onVerifyQr,
    required this.onOpenSettlement,
    this.onOpenTable,
    this.onRotateTablePin,
    this.onInspectKots,
    this.onTogglePreBooked,
  });

  final TableModel table;
  final TableSession? session;
  final TableSession? draftSession;
  final List<KotOrder> sessionKots;
  final DateTime now;
  final bool canVerifyQr;
  final bool canCloseSession;
  final bool canVoidItem;
  final ValueChanged<TableSession?> onAddItems;
  final ValueChanged<String?> onVerifyQr;
  final VoidCallback onOpenSettlement;
  final VoidCallback? onOpenTable;
  final VoidCallback? onRotateTablePin;
  final VoidCallback? onInspectKots;
  final VoidCallback? onTogglePreBooked;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final hasActiveSession =
        session != null && session!.status != SessionStatus.draftQr;
    final hasDraftOnly = !hasActiveSession && draftSession != null;

    final Widget statusBadge = hasActiveSession
        ? (table.status == TableStatus.billPrinted
              ? const PgBadge(
                  label: 'Bill Printed',
                  tone: PgBadgeTone.info,
                  showDot: true,
                )
              : const PgBadge(
                  label: 'Active Session',
                  tone: PgBadgeTone.brand,
                  showDot: true,
                ))
        : (table.status == TableStatus.preBooked
              ? const PgBadge(
                  label: 'Pre-Booked',
                  tone: PgBadgeTone.warning,
                  icon: LucideIcons.calendarClock,
                )
              : (hasDraftOnly
                    ? const PgBadge(
                        label: 'Draft Cart Waiting',
                        tone: PgBadgeTone.warning,
                        showDot: true,
                      )
                    : const PgBadge(
                        label: 'Free',
                        tone: PgBadgeTone.success,
                        showDot: true,
                      )));

    final readyCount =
        sessionKots.where((k) => k.status == KotStatus.ready).length;
    final hasSelfOrder = sessionKots.any(
      (k) => k.source == KotSource.customerSelfOrder,
    );

    final subtotal = PgFormatters.roundMoney(
      sessionKots.fold<double>(
        0,
        (sum, k) =>
            sum +
            k.items.fold<double>(0, (itemSum, i) => itemSum + i.lineSubtotal),
      ),
    );

    final totalTrackedLines = sessionKots.fold<int>(
      0,
      (s, k) => s + k.activeItems.length,
    );
    final servedLines = sessionKots.fold<int>(
      0,
      (s, k) => s + k.servedItemLineCount,
    );
    final readyLines = sessionKots.fold<int>(
      0,
      (s, k) => s + k.readyItemLineCount,
    );
    final unservedLines = totalTrackedLines - servedLines;
    final allItemsServed =
        sessionKots.isNotEmpty && totalTrackedLines > 0 && unservedLines == 0;

    final elapsed = hasActiveSession
        ? now.difference(session!.verifiedAt ?? session!.createdAt)
        : Duration.zero;

    final hasReady = readyCount > 0 || readyLines > 0;
    final stateAccent = hasReady
        ? tokens.success
        : (table.status == TableStatus.billPrinted
              ? tokens.tableBillingColor
              : (hasActiveSession
                    ? tokens.primary
                    : (table.isPreBooked
                          ? tokens.secondary
                          : tokens.textSecondary)));

    return Container(
      key: ValueKey('waiter_table_card_${table.id}'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: hasReady
              ? tokens.success.withValues(alpha: 0.65)
              : (hasDraftOnly
                    ? tokens.secondary.withValues(alpha: 0.55)
                    : (table.status == TableStatus.billPrinted
                          ? tokens.tableBillingColor.withValues(alpha: 0.55)
                          : tokens.hairlineBorder)),
          width: hasReady || hasDraftOnly ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Top Identity Row: Table Squircle + Zone/Seats + Status Pill
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: stateAccent.withValues(
                    alpha: tokens.isDark ? 0.22 : 0.12,
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: Text(
                  table.code,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.monoMedium.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: stateAccent,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      table.zone,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasActiveSession
                          ? '${table.capacity} seats · ${PgFormatters.elapsed(elapsed)}'
                          : '${table.capacity} seats',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 12,
                        color: tokens.textSecondary,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              statusBadge,
            ],
          ),

          if (hasActiveSession) ...[
            const SizedBox(height: 14),
            // Clean 2-column Apple inset summary pill (Running Total + Kitchen Progress)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: tokens.surfaceLowest,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Live Total',
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 11,
                            color: tokens.textMuted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          PgFormatters.inr(subtotal),
                          style: AppTextStyles.monoMedium.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: tokens.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 30,
                    color: tokens.hairlineBorder,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${sessionKots.length} KOT${sessionKots.length == 1 ? '' : 's'}${hasSelfOrder ? ' · QR' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 11,
                            color: tokens.textMuted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          hasReady
                              ? '${readyLines > 0 ? readyLines : readyCount} Ready to Serve'
                              : (allItemsServed
                                    ? 'All Served ✓'
                                    : (totalTrackedLines > 0
                                          ? '$servedLines/$totalTrackedLines Served'
                                          : 'No KOTs yet')),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: hasReady || allItemsServed
                                ? tokens.success
                                : tokens.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Compact single-line Guest PIN bar
            const SizedBox(height: 10),
            Container(
              key: ValueKey('waiter_table_pin_${table.id}'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: tokens.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(LucideIcons.keyRound, size: 13, color: tokens.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Guest PIN: ${(session!.tablePin ?? '').isNotEmpty ? session!.tablePin : '----'}',
                      style: AppTextStyles.monoSmall.copyWith(
                        fontSize: 12,
                        color: tokens.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (onRotateTablePin != null)
                    GestureDetector(
                      key: ValueKey('waiter_rotate_pin_${table.id}'),
                      onTap: onRotateTablePin,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Text(
                          'Rotate',
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 11.5,
                            color: tokens.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // Calm billing hint when unserved dishes remain
            if (canCloseSession && !allItemsServed) ...[
              const SizedBox(height: 8),
              Text(
                sessionKots.isEmpty
                    ? 'Add and serve dishes to settle bill'
                    : '$unservedLines item${unservedLines == 1 ? '' : 's'} still preparing · Serve to settle',
                style: AppTextStyles.caption.copyWith(
                  fontSize: 11.5,
                  color: tokens.textSecondary,
                ),
              ),
            ],

            const SizedBox(height: 14),
            // Primary Actions Row
            if (canCloseSession && allItemsServed)
              Row(
                children: [
                  Expanded(
                    child: PgButton(
                      key: ValueKey('waiter_add_items_${table.id}'),
                      label: 'Add Items',
                      icon: LucideIcons.plus,
                      compact: true,
                      onPressed: () => onAddItems(session),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: PgButton(
                      key: ValueKey('waiter_settle_${table.id}'),
                      label: 'Settle',
                      icon: LucideIcons.receipt,
                      variant: PgButtonVariant.outline,
                      compact: true,
                      onPressed: onOpenSettlement,
                    ),
                  ),
                ],
              )
            else
              PgButton(
                key: ValueKey('waiter_add_items_${table.id}'),
                label: 'Add Items',
                icon: LucideIcons.plus,
                compact: true,
                expand: true,
                onPressed: () => onAddItems(session),
              ),

            if (sessionKots.isNotEmpty && onInspectKots != null) ...[
              const SizedBox(height: 8),
              PgPressable(
                key: ValueKey('waiter_view_kots_${table.id}'),
                onTap: onInspectKots,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surfaceLowest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        canVoidItem
                            ? LucideIcons.slidersHorizontal
                            : LucideIcons.clipboardList,
                        size: 14,
                        color: tokens.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          canVoidItem
                              ? 'Manage / Void KOTs (${sessionKots.length})'
                              : 'View Orders (${sessionKots.length})',
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.textPrimary,
                          ),
                        ),
                      ),
                      Icon(
                        LucideIcons.chevronRight,
                        size: 15,
                        color: tokens.textMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ] else if (hasDraftOnly) ...[
            const SizedBox(height: 14),
            Text(
              'Guest sent a QR cart — tap below to verify dishes and send to kitchen.',
              style: AppTextStyles.caption.copyWith(
                fontSize: 12.5,
                color: tokens.textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            if (canVerifyQr)
              PgButton(
                label: 'Verify Cart QR',
                icon: LucideIcons.qrCode,
                expand: true,
                onPressed: () => onVerifyQr(draftSession!.sessionId),
              )
            else
              Text(
                'Requires QR verification permission.',
                style: AppTextStyles.caption.copyWith(color: tokens.textMuted),
              ),
          ] else ...[
            const SizedBox(height: 12),
            Text(
              table.isPreBooked
                  ? [
                      'Pre-Booked',
                      if (table.preBookedGuestName.isNotEmpty)
                        table.preBookedGuestName,
                      if (table.preBookedTime.isNotEmpty) table.preBookedTime,
                    ].join(' · ')
                  : 'Vacant · Ready for walk-in or QR scan.',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                fontSize: 12.5,
                color: table.isPreBooked
                    ? tokens.secondary
                    : tokens.textSecondary,
                fontWeight: table.isPreBooked
                    ? FontWeight.w600
                    : FontWeight.w400,
              ),
            ),
            const SizedBox(height: 14),
            PgButton(
              key: ValueKey('waiter_start_order_${table.id}'),
              label: table.isPreBooked ? 'Seat & Start Order' : 'Start Order',
              icon: LucideIcons.plus,
              variant: PgButtonVariant.primary,
              compact: true,
              expand: true,
              onPressed: () => onAddItems(null),
            ),
            if (onOpenTable != null || onTogglePreBooked != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  if (onOpenTable != null)
                    Expanded(
                      child: PgButton(
                        key: ValueKey('waiter_open_table_${table.id}'),
                        label: 'Open PIN',
                        icon: LucideIcons.keyRound,
                        variant: PgButtonVariant.outline,
                        compact: true,
                        onPressed: onOpenTable,
                      ),
                    ),
                  if (onOpenTable != null && onTogglePreBooked != null)
                    const SizedBox(width: 8),
                  if (onTogglePreBooked != null)
                    Expanded(
                      child: PgButton(
                        key: ValueKey('waiter_prebook_${table.id}'),
                        label: table.isPreBooked ? 'Release' : 'Pre-Book',
                        icon: table.isPreBooked
                            ? LucideIcons.calendarX2
                            : LucideIcons.calendarClock,
                        variant: PgButtonVariant.outline,
                        compact: true,
                        onPressed: onTogglePreBooked,
                      ),
                    ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Active table KOT inspector with `canVoidItem`-guarded item & KOT voiding.
class _TableKotsSheet extends ConsumerStatefulWidget {
  const _TableKotsSheet({
    required this.table,
    required this.sessionId,
  });

  final TableModel table;
  final String sessionId;

  @override
  ConsumerState<_TableKotsSheet> createState() => _TableKotsSheetState();
}

class _TableKotsSheetState extends ConsumerState<_TableKotsSheet> {
  Future<void> _voidLineItem(KotOrder kot, int itemIndex) async {
    final user = ref.read(currentUserProvider);
    if (user == null || !user.permissions.canVoidItem) {
      if (mounted) {
        PgToast.warning(
          context,
          'Voiding items requires "Void Item" permission.',
          dedupeKey: 'perm_void_item',
        );
      }
      return;
    }
    if (itemIndex < 0 || itemIndex >= kot.items.length) return;
    final target = kot.items[itemIndex];
    if (target.isVoided) return;

    final reason = await PgConfirmDialog.showWithReason(
      context,
      title: 'Void ${target.name}?',
      message:
          'This removes ${target.qty}× ${target.name} from ${kot.kotNumber} and records a critical audit log.',
      confirmLabel: 'Void Item',
      hintText: 'Mandatory void reason',
      isDestructive: true,
    );
    if (reason == null || reason.trim().isEmpty || !mounted) return;

    final latest = ref
        .read(kotsProvider)
        .where((k) => k.id == kot.id)
        .firstOrNull;
    if (latest == null || itemIndex >= latest.items.length) return;

    final trimmed = reason.trim();
    final repo = ref.read(appDataProvider.notifier);
    try {
      await repo.voidKotItem(
        kotId: latest.id,
        itemIndex: itemIndex,
        reason: trimmed,
      );
      if (!repo.isCloudPaired) {
        await repo.logEvent(
          category: AuditCategory.ordersKot,
          severity: AuditSeverity.critical,
          action: 'ITEM_VOIDED',
          message:
              'Voided ${target.qty}× ${target.name} on ${latest.kotNumber} (Table ${widget.table.code}): $trimmed',
          metadata: {
            'kotId': latest.id,
            'kotNumber': latest.kotNumber,
            'tableId': widget.table.id,
            'tableCode': widget.table.code,
            'menuItemId': target.menuItemId,
            'itemName': target.name,
            'reason': trimmed,
          },
        );
      }
    } on SyncMutationException catch (e) {
      if (mounted) {
        PgToast.error(context, e.message);
      }
    }
  }

  Future<void> _voidWholeKot(KotOrder kot) async {
    final user = ref.read(currentUserProvider);
    if (user == null || !user.permissions.canVoidItem) {
      if (mounted) {
        PgToast.warning(
          context,
          'Voiding KOTs requires "Void Item" permission.',
          dedupeKey: 'perm_void_kot',
        );
      }
      return;
    }
    if (kot.status == KotStatus.voided) return;

    final reason = await PgConfirmDialog.showWithReason(
      context,
      title: 'Void ${kot.kotNumber}?',
      message:
          'All line items on ${kot.kotNumber} (Table ${widget.table.code}) will be voided and excluded from the final bill.',
      confirmLabel: 'Void KOT',
      hintText: 'Mandatory void reason',
      isDestructive: true,
    );
    if (reason == null || reason.trim().isEmpty || !mounted) return;

    final trimmed = reason.trim();
    final latest = ref
        .read(kotsProvider)
        .where((k) => k.id == kot.id)
        .firstOrNull;
    if (latest == null) return;

    final voidedItems = latest.items
        .map(
          (i) => i.isVoided
              ? i
              : i.copyWith(isVoided: true, voidReason: trimmed),
        )
        .toList();
    final repo = ref.read(appDataProvider.notifier);
    try {
      await repo.upsertKot(
        latest.copyWith(status: KotStatus.voided, items: voidedItems),
      );
      try {
        await repo.logEvent(
          category: AuditCategory.ordersKot,
          severity: AuditSeverity.critical,
          action: 'KOT_VOIDED',
          message:
              'Voided ${latest.kotNumber} on Table ${widget.table.code}: $trimmed',
          metadata: {
            'kotId': latest.id,
            'kotNumber': latest.kotNumber,
            'tableId': widget.table.id,
            'tableCode': widget.table.code,
            'reason': trimmed,
          },
        );
      } on SyncMutationException {
        // KOT already voided.
      }
    } on SyncMutationException catch (e) {
      if (mounted) {
        PgToast.error(context, e.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final currentUser = ref.watch(currentUserProvider);
    final canVoid = currentUser?.permissions.canVoidItem ?? false;
    final session = ref
        .watch(sessionsProvider)
        .where((s) => s.sessionId == widget.sessionId)
        .firstOrNull;
    final allKots = ref.watch(kotsProvider);
    final idSet = session?.kotIds.toSet() ?? const <String>{};
    final tableKots = allKots
        .where(
          (k) =>
              idSet.contains(k.id) ||
              k.sessionId == widget.sessionId ||
              (session != null &&
                  k.sessionId == null &&
                  k.tableId == widget.table.id &&
                  !k.createdAt.isBefore(session.createdAt)),
        )
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    return Material(
      color: tokens.surfaceHigh,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Table ${widget.table.code} Orders',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.h2.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                      Text(
                        canVoid
                            ? 'Tap Void to cancel a mistaken item or KOT (logged)'
                            : 'Live KOT breakdown • Void requires Manager/Admin permission',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                        ),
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
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(LucideIcons.x, size: 20),
                ),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: tableKots.isEmpty
                ? const PgEmptyState(
                    icon: LucideIcons.clipboardList,
                    title: 'No KOTs Found',
                    message: 'Add items to this table to generate a KOT.',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    itemCount: tableKots.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.md),
                    itemBuilder: (context, idx) {
                      final kot = tableKots[idx];
                      final isVoided = kot.status == KotStatus.voided;
                      final isLocked = ref
                          .watch(appDataProvider)
                          .isKotLockedAfterSettlement(kot);
                      return Container(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        decoration: BoxDecoration(
                          color: tokens.surfaceDefault,
                          borderRadius: AppRadius.cardBorder,
                          border: Border.all(
                            color: isVoided
                                ? tokens.danger.withValues(alpha: 0.45)
                                : tokens.hairlineBorder,
                          ),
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
                                  spacing: AppSpacing.xs + 2,
                                  runSpacing: AppSpacing.xs,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      kot.kotNumber,
                                      style: AppTextStyles.monoSmall.copyWith(
                                        color: isVoided
                                            ? tokens.danger
                                            : tokens.textPrimary,
                                        fontWeight: FontWeight.w700,
                                        decoration: isVoided
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                    PgBadge(
                                      label: kot.status.label,
                                      tone: switch (kot.status) {
                                        KotStatus.newOrder => PgBadgeTone.brand,
                                        KotStatus.preparing =>
                                          PgBadgeTone.warning,
                                        KotStatus.ready => PgBadgeTone.success,
                                        KotStatus.served => PgBadgeTone.neutral,
                                        KotStatus.voided => PgBadgeTone.danger,
                                      },
                                    ),
                                  ],
                                ),
                                if (canVoid && !isVoided && !isLocked)
                                  PgButton(
                                    key: ValueKey('waiter_void_kot_${kot.id}'),
                                    label: 'Void KOT',
                                    icon: LucideIcons.ban,
                                    variant: PgButtonVariant.danger,
                                    compact: true,
                                    onPressed: () {
                                      _voidWholeKot(kot);
                                    },
                                  ),
                              ],
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(
                                vertical: AppSpacing.sm,
                              ),
                              child: Divider(),
                            ),
                            for (var i = 0; i < kot.items.length; i++)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 2,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    PgVegIndicator(
                                      dietaryType: kot.items[i].dietaryType,
                                      size: 12,
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${kot.items[i].qty}× ${kot.items[i].name}',
                                            style: AppTextStyles.bodyMedium
                                                .copyWith(
                                                  color: kot.items[i].isVoided
                                                      ? tokens.textMuted
                                                      : tokens.textPrimary,
                                                  decoration:
                                                      kot.items[i].isVoided
                                                      ? TextDecoration
                                                            .lineThrough
                                                      : null,
                                                ),
                                          ),
                                          if (kot.items[i].isVoided &&
                                              kot.items[i].voidReason.isNotEmpty)
                                            Text(
                                              'Voided: ${kot.items[i].voidReason}',
                                              style: AppTextStyles.caption
                                                  .copyWith(
                                                    color: tokens.danger,
                                                  ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    Text(
                                      kot.items[i].isVoided
                                          ? 'VOID'
                                          : PgFormatters.inr(
                                              kot.items[i].lineSubtotal,
                                            ),
                                      style: AppTextStyles.monoSmall.copyWith(
                                        color: kot.items[i].isVoided
                                            ? tokens.danger
                                            : tokens.textPrimary,
                                      ),
                                    ),
                                    if (!isVoided && !kot.items[i].isVoided) ...[
                                      const SizedBox(width: AppSpacing.xs),
                                      isLocked
                                          ? Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 5,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: tokens.primary
                                                    .withValues(alpha: 0.14),
                                                borderRadius:
                                                    AppRadius.pillBorder,
                                                border: Border.all(
                                                  color: tokens.primary
                                                      .withValues(alpha: 0.45),
                                                ),
                                              ),
                                              child: Text(
                                                kot.isItemEffectivelyServed(
                                                  kot.items[i],
                                                )
                                                    ? 'Served ✓ · Locked'
                                                    : 'Locked',
                                                style: AppTextStyles.label
                                                    .copyWith(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: tokens.primary,
                                                    ),
                                              ),
                                            )
                                          : InkWell(
                                              key: ValueKey(
                                                'waiter_serve_item_${kot.id}_$i',
                                              ),
                                              borderRadius:
                                                  AppRadius.pillBorder,
                                              onTap: () => unawaited(() async {
                                                try {
                                                  await ref
                                                      .read(
                                                        appDataProvider
                                                            .notifier,
                                                      )
                                                      .toggleKotItemServed(
                                                        kot.id,
                                                        i,
                                                      );
                                                } on SyncMutationException catch (
                                                  e
                                                ) {
                                                  if (context.mounted) {
                                                    PgToast.error(
                                                      context,
                                                      e.message,
                                                    );
                                                  }
                                                }
                                              }()),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 5,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: (kot
                                                          .isItemEffectivelyServed(
                                                            kot.items[i],
                                                          )
                                                      ? tokens.primary
                                                      : tokens.primary)
                                                      .withValues(alpha: 0.16),
                                                  borderRadius:
                                                      AppRadius.pillBorder,
                                                  border: Border.all(
                                                    color: (kot
                                                            .isItemEffectivelyServed(
                                                              kot.items[i],
                                                            )
                                                        ? tokens.primary
                                                        : tokens.secondary)
                                                        .withValues(
                                                          alpha: 0.55,
                                                        ),
                                                  ),
                                                ),
                                                child: Text(
                                                  kot.isItemEffectivelyServed(
                                                    kot.items[i],
                                                  )
                                                      ? 'Served ✓'
                                                      : 'Serve',
                                                  style: AppTextStyles.label
                                                      .copyWith(
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: kot
                                                                .isItemEffectivelyServed(
                                                                  kot.items[i],
                                                                )
                                                            ? tokens.primary
                                                            : tokens.secondary,
                                                      ),
                                                ),
                                              ),
                                            ),
                                    ],
                                    if (canVoid &&
                                        !isVoided &&
                                        !isLocked &&
                                        !kot.items[i].isVoided) ...[
                                      const SizedBox(width: AppSpacing.xs),
                                      PgAsyncIconButton(
                                        key: ValueKey(
                                          'waiter_void_item_${kot.id}_$i',
                                        ),
                                        tooltip: 'Void line item',
                                        constraints: const BoxConstraints(
                                          minWidth: AppSpacing.minTouchTarget,
                                          minHeight: AppSpacing.minTouchTarget,
                                        ),
                                        onPressed: () {
                                          _voidLineItem(kot, i);
                                        },
                                        icon: Icon(
                                          LucideIcons.ban,
                                          size: 16,
                                          color: tokens.danger,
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
        ],
      ),
    );
  }
}
