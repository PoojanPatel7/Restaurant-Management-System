import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/models.dart';
import '../../core/navigation/app_router.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import 'widgets/waiter_kot_cart_panel.dart';
import 'widgets/waiter_mobile_order_view.dart';
import 'widgets/waiter_tablet_split_view.dart';

class _WaiterFocusSearchIntent extends Intent {
  const _WaiterFocusSearchIntent();
}

/// Opens the variant/add-on customization modal for a [MenuItem].
Future<OrderLineItem?> showWaiterItemCustomizeDialog(
  BuildContext context,
  MenuItem item,
) {
  return showDialog<OrderLineItem>(
    context: context,
    builder: (_) => _ItemCustomizeDialog(item: item),
  );
}

/// Multi-waiter bottom sheet / dialog for firing an Add-On KOT to an active
/// table session (without disturbing any customer `waiterVerified` self-order
/// session or token) OR starting a fresh `waiterVerified` session on a free table.
class WaiterAddOrderSheet extends ConsumerStatefulWidget {
  const WaiterAddOrderSheet({
    super.key,
    required this.table,
    this.existingSession,
    this.initialGuestCount,
    this.showThemeToggle = false,
  });

  final TableModel table;
  final TableSession? existingSession;
  final int? initialGuestCount;
  final bool showThemeToggle;

  /// Presents [WaiterAddOrderSheet] adaptively: centered dialog on wide screens
  /// and full-height modal bottom sheet on phone/tablet.
  static Future<KotOrder?> show(
    BuildContext context, {
    required TableModel table,
    TableSession? existingSession,
    int? initialGuestCount,
  }) {
    final width = MediaQuery.sizeOf(context).width;
    final colors = context.pgColors;
    if (width >= 900) {
      return showDialog<KotOrder>(
        context: context,
        barrierDismissible: true,
        builder: (_) => Dialog(
          backgroundColor: colors.surfaceContainer,
          insetPadding: const EdgeInsets.all(AppSpacing.xl),
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.cardBorder,
            side: BorderSide(color: colors.outlineVariant),
          ),
          child: ClipRRect(
            borderRadius: AppRadius.cardBorder,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120, maxHeight: 780),
              child: WaiterAddOrderSheet(
                table: table,
                existingSession: existingSession,
                initialGuestCount: initialGuestCount,
              ),
            ),
          ),
        ),
      );
    }

    return showModalBottomSheet<KotOrder>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.card),
        ),
        side: BorderSide(color: colors.outlineVariant),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: FractionallySizedBox(
          heightFactor: 0.94,
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppRadius.card),
            ),
            child: WaiterAddOrderSheet(
              table: table,
              existingSession: existingSession,
              initialGuestCount: initialGuestCount,
            ),
          ),
        ),
      ),
    );
  }

  @override
  ConsumerState<WaiterAddOrderSheet> createState() =>
      _WaiterAddOrderSheetState();
}

class _WaiterAddOrderSheetState extends ConsumerState<WaiterAddOrderSheet> {
  static const Uuid _uuid = Uuid();

  final PgActionGuard _actionGuard = PgActionGuard();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final TextEditingController _ticketNoteController = TextEditingController();

  String _searchQuery = '';
  String? _selectedCategoryId;
  bool _vegOnly = false;
  final List<OrderLineItem> _cart = <OrderLineItem>[];
  late int _guestCount;
  String? _errorMessage;
  VoidCallback? _unregisterSearchShortcut;
  void Function(VoidCallback)? _mobileSheetSetState;

  bool get _hasActiveSession =>
      widget.existingSession != null && widget.existingSession!.isOpen;

  @override
  void initState() {
    super.initState();
    _guestCount = (widget.existingSession?.guestCount ??
            widget.initialGuestCount ??
            widget.table.capacity)
        .clamp(1, 20);
    _unregisterSearchShortcut = PlateGridShortcutBus.registerSearch(() {
      if (!mounted) return;
      _searchFocusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _unregisterSearchShortcut?.call();
    _actionGuard.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _ticketNoteController.dispose();
    super.dispose();
  }

  void _mutateBoth(VoidCallback fn) {
    setState(fn);
    _mobileSheetSetState?.call(() {});
  }

  String _lineKey(OrderLineItem item) {
    final addOnNames = item.addOns.map((a) => a.name).toList()..sort();
    final prepTags = List<String>.from(item.prepTags)..sort();
    return '${item.menuItemId}::${item.variantName ?? ""}::${addOnNames.join(",")}::${item.notes.trim()}::${prepTags.join(",")}';
  }

  void _addLineItem(OrderLineItem line) {
    final key = _lineKey(line);
    _mutateBoth(() {
      _errorMessage = null;
      final idx = _cart.indexWhere((e) => _lineKey(e) == key);
      if (idx >= 0) {
        final existing = _cart[idx];
        _cart[idx] = existing.copyWith(qty: existing.qty + line.qty);
      } else {
        _cart.add(line);
      }
    });
  }

  void _quickAddMenuItem(MenuItem item) {
    if (!item.isAvailable || _actionGuard.isLocked) return;
    if (item.variants.isNotEmpty || item.addOns.isNotEmpty) {
      unawaited(_openCustomizeDialog(item));
      return;
    }
    _addLineItem(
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

  void _decrementSimpleItem(MenuItem item) {
    if (_actionGuard.isLocked) return;
    _mutateBoth(() {
      final idx = _cart.lastIndexWhere(
        (e) =>
            e.menuItemId == item.id &&
            e.variantName == null &&
            e.addOns.isEmpty &&
            e.notes.isEmpty &&
            e.prepTags.isEmpty,
      );
      if (idx < 0) return;
      final current = _cart[idx];
      if (current.qty <= 1) {
        _cart.removeAt(idx);
      } else {
        _cart[idx] = current.copyWith(qty: current.qty - 1);
      }
    });
  }

  void _togglePrepTag(int index, String tag) {
    if (_actionGuard.isLocked || index < 0 || index >= _cart.length) return;
    _mutateBoth(() {
      final item = _cart[index];
      final next = List<String>.from(item.prepTags);
      if (next.contains(tag)) {
        next.remove(tag);
      } else if (next.length < 6) {
        next.add(tag);
      }
      _cart[index] = item.copyWith(prepTags: next);
    });
  }

  int _simpleQtyInCart(String menuItemId) {
    return _cart
        .where((e) => e.menuItemId == menuItemId)
        .fold<int>(0, (sum, e) => sum + e.qty);
  }

  void _updateCartQty(int index, int delta) {
    if (_actionGuard.isLocked || index < 0 || index >= _cart.length) return;
    _mutateBoth(() {
      final item = _cart[index];
      final nextQty = item.qty + delta;
      if (nextQty <= 0) {
        _cart.removeAt(index);
      } else if (nextQty > 99) {
        _errorMessage = 'Maximum 99 units per line item.';
      } else {
        _cart[index] = item.copyWith(qty: nextQty);
        _errorMessage = null;
      }
    });
  }

  Future<void> _clearCart() async {
    if (_cart.isEmpty) return;
    if (_cart.length >= 2) {
      final confirmed = await PgConfirmDialog.show(
        context,
        title: 'Clear KOT Cart?',
        message: 'Remove all $_cartItemCount queued items for ${widget.table.code}?',
        confirmLabel: 'Clear Cart',
        isDestructive: true,
      );
      if (!confirmed || !mounted) return;
    }
    _mutateBoth(() {
      _cart.clear();
      _errorMessage = null;
    });
  }

  Future<void> _openCustomizeDialog(MenuItem item) async {
    final result = await showWaiterItemCustomizeDialog(context, item);
    if (result != null && mounted) {
      _addLineItem(result);
    }
  }

  Future<void> _editCartItemNote(int index) async {
    final colors = context.pgColors;
    final existing = _cart[index];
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
      _mutateBoth(() {
        _cart[index] = _cart[index].copyWith(notes: updated);
      });
    }
  }

  double get _cartSubtotal => PgFormatters.roundMoney(
    _cart.fold<double>(0, (sum, item) => sum + item.lineSubtotal),
  );

  double get _cartTax => PgFormatters.roundMoney(
    _cart.fold<double>(0, (sum, item) => sum + item.lineTax),
  );

  double get _cartTotal => PgFormatters.roundMoney(_cartSubtotal + _cartTax);

  int get _cartItemCount => _cart.fold<int>(0, (sum, i) => sum + i.qty);

  bool _canPlaceOrders(UserAccount? user) =>
      user != null && user.role != UserRole.kitchen;

  Future<void> _submitKot({bool popCartSheetFirst = false}) async {
    if (_cart.isEmpty) return;
    final currentUser = ref.read(currentUserProvider);
    if (!_canPlaceOrders(currentUser)) {
      _mutateBoth(() {
        _errorMessage =
            'Only authenticated floor staff can place table orders.';
      });
      return;
    }
    if (_cart.isEmpty) {
      setState(() => _errorMessage = 'Add at least one dish before firing KOT.');
      return;
    }
    final noteErr = PgValidators.notesOptional(
      _ticketNoteController.text,
      max: 200,
    );
    if (noteErr != null) {
      setState(() => _errorMessage = noteErr);
      return;
    }

    _mutateBoth(() {
      _errorMessage = null;
    });

    try {
      final repo = ref.read(appDataProvider.notifier);
      final isCloudPaired = repo.isCloudPaired;
      final waiterId = currentUser!.id;
      final waiterName = currentUser.displayName;
      final now = DateTime.now().toUtc();
      final ticketNote = _ticketNoteController.text.trim();
      final lineItems = List<OrderLineItem>.from(_cart);

      if (_hasActiveSession) {
        // Re-read latest session so concurrent waiter/customer KOTs are never lost.
        final latestSession = ref
            .read(sessionsProvider)
            .where((s) => s.sessionId == widget.existingSession!.sessionId)
            .firstOrNull ??
            widget.existingSession!;

        if (!latestSession.isOpen) {
          _mutateBoth(() {
            _errorMessage =
                'This table session was closed. Please reopen the table to start a new order.';
          });
          return;
        }

        final kotNumber = isCloudPaired ? '' : await repo.allocateNextKotNumber();
        final newKot = await repo.createKot(
          KotOrder(
            id: _uuid.v4(),
            kotNumber: kotNumber,
            sessionId: latestSession.sessionId,
            tableId: widget.table.id,
            tableCode: widget.table.code,
            source: KotSource.table,
            status: KotStatus.newOrder,
            items: lineItems,
            createdByUserId: waiterId,
            createdByName: waiterName,
            createdAt: now,
            updatedAt: now,
            notes: ticketNote,
          ),
        );

        // In Cloud Mode, backend atomically appends `newKot.id` to open
        // `TableSession.kotIds` inside POST /api/v1/kots.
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
                'Added ${newKot.kotNumber} (${lineItems.length} lines) to Table ${widget.table.code} session.',
            metadata: {
              'tableId': widget.table.id,
              'tableCode': widget.table.code,
              'sessionId': refreshedSession.sessionId,
              'kotId': newKot.id,
              'kotNumber': newKot.kotNumber,
            },
          );
        }

        if (!mounted) return;
        if (popCartSheetFirst && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
        PgToast.success(
          context,
          'KOT sent to kitchen for ${widget.table.code}',
          dedupeKey: 'waiter_kot_${newKot.id}',
        );
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop(newKot);
        }
      } else {
        // Fresh waiter-initiated session with 4-digit Guest PIN opened first.
        final openedSession = await repo.openTableSession(
          widget.table.id,
          guestCount: _guestCount,
          customerNote: ticketNote,
        );
        final kotNumber = isCloudPaired ? '' : await repo.allocateNextKotNumber();

        final firstKot = await repo.createKot(
          KotOrder(
            id: _uuid.v4(),
            kotNumber: kotNumber,
            sessionId: openedSession.sessionId,
            tableId: widget.table.id,
            tableCode: widget.table.code,
            source: KotSource.table,
            status: KotStatus.newOrder,
            items: lineItems,
            createdByUserId: waiterId,
            createdByName: waiterName,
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
                'Started verified session on Table ${widget.table.code} with ${firstKot.kotNumber}.',
            metadata: {
              'tableId': widget.table.id,
              'tableCode': widget.table.code,
              'sessionId': openedSession.sessionId,
              'kotId': firstKot.id,
              'kotNumber': firstKot.kotNumber,
              'guestCount': _guestCount,
            },
          );
        }

        if (!mounted) return;
        if (popCartSheetFirst && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
        PgToast.success(
          context,
          'KOT sent to kitchen for ${widget.table.code}',
          subtitle: openedSession.tablePin != null
              ? 'Guest Table PIN: ${openedSession.tablePin}'
              : null,
          dedupeKey: 'waiter_kot_${firstKot.id}',
        );
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop(firstKot);
        }
      }
    } on SyncMutationException catch (e) {
      if (mounted) {
        _mutateBoth(() => _errorMessage = e.message);
      }
    } catch (_) {
      if (mounted) {
        _mutateBoth(
          () => _errorMessage = 'Could not send KOT to kitchen. Please retry.',
        );
      }
    }
  }

  Future<void> _openMobileCartSheet(String currencySymbol) async {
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
                  _mobileSheetSetState = setSheetState;
                  return ListenableBuilder(
                    listenable: _actionGuard,
                    builder: (context, _) => PgAsyncModalGuard(
                      isBusy: _actionGuard.isLocked,
                      child: WaiterKotCartPanel(
                        table: widget.table,
                        hasActiveSession: _hasActiveSession,
                        guestCount: _guestCount,
                        cart: _cart,
                        cartTotal: _cartTotal,
                        itemCount: _cartItemCount,
                        currencySymbol: currencySymbol,
                        ticketNoteController: _ticketNoteController,
                        actionGuard: _actionGuard,
                        onUpdateQty: _updateCartQty,
                        onEditItemNote: _editCartItemNote,
                        onTogglePrepTag: _togglePrepTag,
                        onChangeGuestCount: (v) =>
                            _mutateBoth(() => _guestCount = v),
                        onClearCart: _clearCart,
                        onSendKot: () => _submitKot(popCartSheetFirst: true),
                        errorMessage: _errorMessage,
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
    _mobileSheetSetState = null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final currentUser = ref.watch(currentUserProvider);
    final config = ref.watch(restaurantConfigProvider);

    if (!_canPlaceOrders(currentUser)) {
      return Material(
        color: colors.surface,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
              ),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                border: Border(
                  bottom: BorderSide(color: colors.outlineVariant),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Table ${widget.table.code}',
                      style: AppTextStyles.h2.copyWith(color: colors.onSurface),
                    ),
                  ),
                  PgAsyncIconButton(
                    tooltip: 'Close',
                    showSuccessFeedback: false,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(LucideIcons.x, color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const Expanded(
              child: PgEmptyState(
                icon: LucideIcons.shieldAlert,
                title: 'Order Entry Restricted',
                message:
                    'Only authenticated Waiters, Cashiers, Managers, or Admins can place table orders.',
              ),
            ),
          ],
        ),
      );
    }

    final categories = List<MenuCategory>.from(
      ref.watch(menuCategoriesProvider).where((c) => c.isActive),
    )..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final allMenu = ref.watch(menuItemsProvider);
    final pendingQrCount = ref
        .watch(sessionsProvider)
        .where((s) => s.status == SessionStatus.draftQr)
        .length;
    final query = _searchQuery.trim().toLowerCase();
    final filteredMenu = allMenu.where((item) {
      if (_selectedCategoryId != null &&
          item.categoryId != _selectedCategoryId) {
        return false;
      }
      if (_vegOnly && item.dietaryType != DietaryType.veg) return false;
      if (query.isNotEmpty) {
        final haystack =
            '${item.name} ${item.description} ${item.sku}'.toLowerCase();
        if (!haystack.contains(query)) return false;
      }
      return true;
    }).toList()..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final elapsedLabel = widget.existingSession != null
        ? PgFormatters.elapsed(
            DateTime.now().toUtc().difference(widget.existingSession!.createdAt),
          )
        : null;

    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.f4): _WaiterFocusSearchIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _WaiterFocusSearchIntent: CallbackAction<_WaiterFocusSearchIntent>(
            onInvoke: (_) {
              _searchFocusNode.requestFocus();
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          child: ListenableBuilder(
            listenable: _actionGuard,
            builder: (context, child) => PgAsyncModalGuard(
              isBusy: _actionGuard.isLocked,
              child: child!,
            ),
            child: Material(
              color: colors.surface,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  if (width >= 760) {
                    return WaiterTabletSplitView(
                      table: widget.table,
                      hasActiveSession: _hasActiveSession,
                      guestCount: _guestCount,
                      elapsedLabel: elapsedLabel,
                      pendingQrCount: pendingQrCount,
                      searchController: _searchController,
                      searchFocusNode: _searchFocusNode,
                      vegOnly: _vegOnly,
                      categories: categories,
                      selectedCategoryId: _selectedCategoryId,
                      items: filteredMenu,
                      cart: _cart,
                      cartTotal: _cartTotal,
                      itemCount: _cartItemCount,
                      currencySymbol: config.currencySymbol,
                      ticketNoteController: _ticketNoteController,
                      actionGuard: _actionGuard,
                      qtyForItem: _simpleQtyInCart,
                      onSearchChanged: (v) => setState(() => _searchQuery = v),
                      onVegOnlyChanged: (v) => setState(() => _vegOnly = v),
                      onSelectCategory: (id) =>
                          setState(() => _selectedCategoryId = id),
                      onTapItem: _quickAddMenuItem,
                      onLongPressItem: _decrementSimpleItem,
                      onResetFilters: () => setState(() {
                        _searchController.clear();
                        _searchQuery = '';
                        _selectedCategoryId = null;
                        _vegOnly = false;
                      }),
                      onUpdateQty: _updateCartQty,
                      onEditItemNote: _editCartItemNote,
                      onTogglePrepTag: _togglePrepTag,
                      onChangeGuestCount: (v) =>
                          _mutateBoth(() => _guestCount = v),
                      onClearCart: _clearCart,
                      onSendKot: () => _submitKot(),
                      errorMessage: _errorMessage,
                      onTapPendingQr: () {
                        final router = GoRouter.maybeOf(context);
                        if (router != null) {
                          Navigator.of(context).pop();
                          router.go(AppRoutes.waiterVerify);
                        }
                      },
                      onClose: () {
                        if (!_actionGuard.isLocked) {
                          Navigator.of(context).pop();
                        }
                      },
                      showThemeToggle: widget.showThemeToggle,
                    );
                  }

                  return WaiterMobileOrderView(
                    table: widget.table,
                    pendingQrCount: pendingQrCount,
                    searchController: _searchController,
                    searchFocusNode: _searchFocusNode,
                    vegOnly: _vegOnly,
                    categories: categories,
                    selectedCategoryId: _selectedCategoryId,
                    items: filteredMenu,
                    cartTotal: _cartTotal,
                    itemCount: _cartItemCount,
                    currencySymbol: config.currencySymbol,
                    actionGuard: _actionGuard,
                    qtyForItem: _simpleQtyInCart,
                    onSearchChanged: (v) => setState(() => _searchQuery = v),
                    onVegOnlyChanged: (v) => setState(() => _vegOnly = v),
                    onSelectCategory: (id) =>
                        setState(() => _selectedCategoryId = id),
                    onTapItem: _quickAddMenuItem,
                    onLongPressItem: _decrementSimpleItem,
                    onResetFilters: () => setState(() {
                      _searchController.clear();
                      _searchQuery = '';
                      _selectedCategoryId = null;
                      _vegOnly = false;
                    }),
                    onOpenCartSheet: () =>
                        unawaited(_openMobileCartSheet(config.currencySymbol)),
                    onSendKot: () => _submitKot(),
                    errorMessage: _errorMessage,
                    onBackOrSwitchTable: () {
                      if (!_actionGuard.isLocked) {
                        Navigator.of(context).pop();
                      }
                    },
                    onTapPendingQr: () {
                      final router = GoRouter.maybeOf(context);
                      if (router != null) {
                        Navigator.of(context).pop();
                        router.go(AppRoutes.waiterVerify);
                      }
                    },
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

class _ItemCustomizeDialog extends StatefulWidget {
  const _ItemCustomizeDialog({required this.item});

  final MenuItem item;

  @override
  State<_ItemCustomizeDialog> createState() => _ItemCustomizeDialogState();
}

class _ItemCustomizeDialogState extends State<_ItemCustomizeDialog> {
  MenuVariant? _selectedVariant;
  final Set<String> _selectedAddOnNames = <String>{};
  int _qty = 1;
  final TextEditingController _noteController = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.item.variants.isNotEmpty) {
      _selectedVariant = widget.item.variants.first;
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  double get _unitPrice => _selectedVariant?.price ?? widget.item.price;

  List<OrderAddOn> get _selectedAddOns => widget.item.addOns
      .where((a) => _selectedAddOnNames.contains(a.name))
      .map((a) => OrderAddOn(name: a.name, price: a.price))
      .toList();

  double get _previewTotal =>
      (_unitPrice +
          _selectedAddOns.fold<double>(0, (s, a) => s + a.price)) *
      _qty;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    return AlertDialog(
      title: Text(
        widget.item.name,
        style: AppTextStyles.h2.copyWith(color: colors.onSurface),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.item.variants.isNotEmpty) ...[
                Text(
                  'Choose Portion / Size',
                  style: AppTextStyles.h3.copyWith(color: colors.onSurface),
                ),
                const SizedBox(height: AppSpacing.xs),
                for (final v in widget.item.variants)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    onTap: () => setState(() => _selectedVariant = v),
                    leading: Icon(
                      _selectedVariant?.name == v.name
                          ? LucideIcons.circleCheck
                          : LucideIcons.circle,
                      size: 18,
                      color: _selectedVariant?.name == v.name
                          ? colors.primary
                          : colors.onSurfaceVariant,
                    ),
                    title: Text(v.name),
                    trailing: Text(
                      PgFormatters.inr(v.price, trimZeroDecimals: true),
                      style: AppTextStyles.monoSmall.copyWith(
                        fontWeight: FontWeight.w700,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),
              ],
              if (widget.item.addOns.isNotEmpty) ...[
                Text(
                  'Add-Ons',
                  style: AppTextStyles.h3.copyWith(color: colors.onSurface),
                ),
                const SizedBox(height: AppSpacing.xs),
                for (final addOn in widget.item.addOns)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeColor: colors.primary,
                    value: _selectedAddOnNames.contains(addOn.name),
                    onChanged: (checked) {
                      setState(() {
                        if (checked == true) {
                          _selectedAddOnNames.add(addOn.name);
                        } else {
                          _selectedAddOnNames.remove(addOn.name);
                        }
                      });
                    },
                    title: Text(addOn.name),
                    secondary: Text(
                      '+${PgFormatters.inr(addOn.price, trimZeroDecimals: true)}',
                      style: AppTextStyles.monoSmall.copyWith(
                        fontFeatures: AppTextStyles.tabular,
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),
              ],
              Text(
                'Special Note',
                style: AppTextStyles.h3.copyWith(color: colors.onSurface),
              ),
              const SizedBox(height: AppSpacing.xs),
              TextField(
                controller: _noteController,
                maxLines: 2,
                maxLength: 200,
                decoration: const InputDecoration(
                  hintText: 'e.g., Less oil, extra spicy, serve first',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Quantity',
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  PgQtyStepper(
                    value: _qty,
                    onDecrement: _qty > 1
                        ? () => setState(() => _qty -= 1)
                        : null,
                    onIncrement: () => setState(() => _qty += 1),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        PgButton(
          label: 'Cancel',
          variant: PgButtonVariant.outline,
          onPressed: () => Navigator.of(context).pop(null),
        ),
        PgButton(
          label:
              'Add • ${PgFormatters.inr(_previewTotal, trimZeroDecimals: true)}',
          onPressed: () {
            Navigator.of(context).pop(
              OrderLineItem(
                menuItemId: widget.item.id,
                name: widget.item.name,
                variantName: _selectedVariant?.name,
                addOns: _selectedAddOns,
                qty: _qty,
                unitPrice: _unitPrice,
                gstPercent: widget.item.gstPercent,
                notes: _noteController.text.trim(),
                dietaryType: widget.item.dietaryType,
              ),
            );
          },
        ),
      ],
    );
  }
}
