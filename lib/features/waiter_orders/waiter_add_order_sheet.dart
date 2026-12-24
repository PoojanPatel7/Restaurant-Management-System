import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';

class _WaiterFocusSearchIntent extends Intent {
  const _WaiterFocusSearchIntent();
}

enum _DietaryFilter {
  all('All'),
  veg('Veg'),
  nonVeg('Non-Veg'),
  egg('Egg');

  const _DietaryFilter(this.label);
  final String label;

  bool matches(MenuItem item) {
    return switch (this) {
      _DietaryFilter.all => true,
      _DietaryFilter.veg => item.dietaryType == DietaryType.veg,
      _DietaryFilter.nonVeg => item.dietaryType == DietaryType.nonVeg,
      _DietaryFilter.egg => item.dietaryType == DietaryType.egg,
    };
  }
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
  });

  final TableModel table;
  final TableSession? existingSession;
  final int? initialGuestCount;

  /// Presents [WaiterAddOrderSheet] adaptively: centered dialog on wide screens
  /// and full-height modal bottom sheet on phone/tablet.
  static Future<KotOrder?> show(
    BuildContext context, {
    required TableModel table,
    TableSession? existingSession,
    int? initialGuestCount,
  }) {
    final width = MediaQuery.sizeOf(context).width;
    final tokens = context.pgTokens;
    if (width >= 900) {
      return showDialog<KotOrder>(
        context: context,
        barrierDismissible: true,
        builder: (_) => Dialog(
          backgroundColor: tokens.surfaceHigh,
          insetPadding: const EdgeInsets.all(AppSpacing.xl),
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.cardBorder,
            side: BorderSide(color: tokens.hairlineBorder),
          ),
          child: ClipRRect(
            borderRadius: AppRadius.cardBorder,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1080, maxHeight: 760),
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
      backgroundColor: tokens.surfaceHigh,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.card),
        ),
        side: BorderSide(color: tokens.hairlineBorder),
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

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final TextEditingController _ticketNoteController = TextEditingController();

  String _searchQuery = '';
  String? _selectedCategoryId;
  _DietaryFilter _dietaryFilter = _DietaryFilter.all;
  final List<OrderLineItem> _cart = <OrderLineItem>[];
  late int _guestCount;
  bool _isSubmitting = false;
  bool _showMobileCart = false;
  String? _errorMessage;
  VoidCallback? _unregisterSearchShortcut;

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
      if (_showMobileCart) {
        setState(() => _showMobileCart = false);
      }
      _searchFocusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _unregisterSearchShortcut?.call();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _ticketNoteController.dispose();
    super.dispose();
  }

  String _lineKey(OrderLineItem item) {
    final addOnNames = item.addOns.map((a) => a.name).toList()..sort();
    return '${item.menuItemId}::${item.variantName ?? ""}::${addOnNames.join(",")}::${item.notes.trim()}';
  }

  void _addLineItem(OrderLineItem line) {
    final key = _lineKey(line);
    setState(() {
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
    if (!item.isAvailable) return;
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
    setState(() {
      final idx = _cart.lastIndexWhere(
        (e) =>
            e.menuItemId == item.id &&
            e.variantName == null &&
            e.addOns.isEmpty &&
            e.notes.isEmpty,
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

  int _simpleQtyInCart(String menuItemId) {
    return _cart
        .where((e) => e.menuItemId == menuItemId)
        .fold<int>(0, (sum, e) => sum + e.qty);
  }

  void _updateCartQty(int index, int delta) {
    setState(() {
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

  Future<void> _openCustomizeDialog(MenuItem item) async {
    final result = await showDialog<OrderLineItem>(
      context: context,
      builder: (_) => _ItemCustomizeDialog(item: item),
    );
    if (result != null && mounted) {
      _addLineItem(result);
    }
  }

  Future<void> _editCartItemNote(int index) async {
    final tokens = context.pgTokens;
    final existing = _cart[index];
    final controller = TextEditingController(text: existing.notes);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Item Note',
          style: AppTextStyles.h2.copyWith(color: tokens.textPrimary),
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: TextField(
            controller: controller,
            autofocus: true,
            maxLines: 2,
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
      setState(() {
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

  Future<void> _submitKot() async {
    if (_cart.isEmpty || _isSubmitting) return;
    final currentUser = ref.read(currentUserProvider);
    if (!_canPlaceOrders(currentUser)) {
      setState(() {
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

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final repo = ref.read(appDataProvider.notifier);
      final isClientMode = repo.isClientMode;
      final waiterId = currentUser!.id;
      final waiterName = currentUser.displayName;
      final now = DateTime.now().toUtc();
      final ticketNote = _ticketNoteController.text.trim();
      final lineItems = List<OrderLineItem>.from(_cart);

      if (_hasActiveSession) {
        // Re-read the latest session so concurrent waiter/customer KOTs are never lost.
        final latestSession = ref
            .read(sessionsProvider)
            .where((s) => s.sessionId == widget.existingSession!.sessionId)
            .firstOrNull ??
            widget.existingSession!;

        if (!latestSession.isOpen) {
          setState(() {
            _isSubmitting = false;
            _errorMessage =
                'This table session was closed. Please reopen the table to start a new order.';
          });
          return;
        }

        final kotNumber = isClientMode ? '' : await repo.allocateNextKotNumber();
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

        // In Client Mode, Host atomically appends `newKot.id` to open
        // `TableSession.kotIds` inside POST /api/v1/kots (avoid overwriting
        // concurrent waiter/customer KOT IDs from local client cache).
        if (!isClientMode) {
          // Preserve token, status, verifiedBy*, verifiedAt, and ALL prior kotIds!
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

        if (mounted) {
          Navigator.of(context).pop(newKot);
        }
      } else {
        // Fresh waiter-initiated verified session on a free table.
        final sessionId = _uuid.v4();
        final token = SecurityUtils.generateToken();
        final kotNumber = isClientMode ? '' : await repo.allocateNextKotNumber();

        final firstKot = await repo.createKot(
          KotOrder(
            id: _uuid.v4(),
            kotNumber: kotNumber,
            sessionId: sessionId,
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

        final newSession = TableSession(
          sessionId: sessionId,
          tableId: widget.table.id,
          tableCode: widget.table.code,
          status: SessionStatus.waiterVerified,
          token: token,
          kotIds: <String>[firstKot.id],
          verifiedByWaiterId: waiterId,
          verifiedByWaiterName: waiterName,
          createdAt: now,
          verifiedAt: now,
          guestCount: _guestCount,
        );

        await repo.upsertSession(newSession);
        await repo.upsertTable(
          widget.table.copyWith(
            status: TableStatus.activeSession,
            currentSessionId: sessionId,
            updatedAt: now,
          ),
        );
        if (!isClientMode) {
          await repo.logEvent(
            category: AuditCategory.sessions,
            action: 'WAITER_SESSION_STARTED',
            message:
                'Started verified session on Table ${widget.table.code} with ${firstKot.kotNumber}.',
            metadata: {
              'tableId': widget.table.id,
              'tableCode': widget.table.code,
              'sessionId': sessionId,
              'kotId': firstKot.id,
              'kotNumber': firstKot.kotNumber,
              'guestCount': _guestCount,
            },
          );
        }

        if (mounted) {
          Navigator.of(context).pop(firstKot);
        }
      }
    } on LanMutationException catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = 'Could not send KOT to kitchen. Please retry.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final currentUser = ref.watch(currentUserProvider);
    if (!_canPlaceOrders(currentUser)) {
      return Material(
        color: tokens.canvas,
        child: Column(
          children: [
            _buildHeader(),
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
    final query = _searchQuery.trim().toLowerCase();
    final filteredMenu = allMenu.where((item) {
      if (_selectedCategoryId != null &&
          item.categoryId != _selectedCategoryId) {
        return false;
      }
      if (!_dietaryFilter.matches(item)) return false;
      if (query.isNotEmpty) {
        final haystack =
            '${item.name} ${item.description} ${item.sku}'.toLowerCase();
        if (!haystack.contains(query)) return false;
      }
      return true;
    }).toList()..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.f4): _WaiterFocusSearchIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _WaiterFocusSearchIntent: CallbackAction<_WaiterFocusSearchIntent>(
            onInvoke: (_) {
              if (_showMobileCart) {
                setState(() => _showMobileCart = false);
              }
              _searchFocusNode.requestFocus();
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          child: Material(
            color: tokens.canvas,
            child: Column(
              children: [
                _buildHeader(),
                if (_errorMessage != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                      vertical: AppSpacing.sm,
                    ),
                    color: tokens.danger.withValues(alpha: 0.14),
                    child: Text(
                      _errorMessage!,
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 720;
                      if (wide) {
                        final cartWidth = (constraints.maxWidth * 0.36)
                            .clamp(300.0, 380.0);
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _buildMenuPane(categories, filteredMenu),
                            ),
                            VerticalDivider(
                              width: 1,
                              color: tokens.hairlineBorder,
                            ),
                            SizedBox(width: cartWidth, child: _buildCartPane()),
                          ],
                        );
                      }

                      // Narrow phone layout toggles smoothly between Menu and Cart.
                      return Column(
                        children: [
                          Expanded(
                            child: _showMobileCart
                                ? _buildCartPane(isFullMobileView: true)
                                : _buildMenuPane(categories, filteredMenu),
                          ),
                          AnimatedSwitcher(
                            duration: PgMotion.duration(context, PgMotion.fast),
                            switchInCurve: PgMotion.emphasizedDecelerate,
                            switchOutCurve: PgMotion.emphasizedAccelerate,
                            transitionBuilder: (child, anim) => SizeTransition(
                              sizeFactor: anim,
                              alignment: Alignment.topCenter,
                              child: FadeTransition(opacity: anim, child: child),
                            ),
                            child: (!_showMobileCart)
                                ? _buildMobileCartFooterBar()
                                : const SizedBox.shrink(),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: tokens.surfaceLow,
        border: Border(bottom: BorderSide(color: tokens.hairlineBorder)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: tokens.primaryTint,
              borderRadius: AppRadius.controlBorder,
            ),
            alignment: Alignment.center,
            child: Text(
              widget.table.code,
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.primary,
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
                  _hasActiveSession
                      ? 'Add Items — Table ${widget.table.code}'
                      : 'Start Table Order — ${widget.table.code}',
                  style: AppTextStyles.h2.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs + 2,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (_hasActiveSession)
                      const PgBadge(
                        label: 'Add-On KOT • Keeps QR Session Active',
                        tone: PgBadgeTone.success,
                        icon: LucideIcons.shieldCheck,
                      )
                    else ...[
                      Text(
                        '${widget.table.zone} • Guests:',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                      _InlineStepper(
                        value: _guestCount,
                        onDecrement: _guestCount > 1
                            ? () => setState(() => _guestCount -= 1)
                            : null,
                        onIncrement: _guestCount < 20
                            ? () => setState(() => _guestCount += 1)
                            : null,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          PgAsyncIconButton(
            tooltip: 'Close',
            showSuccessFeedback: false,
            onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
            icon: Icon(
              LucideIcons.x,
              color: tokens.textSecondary,
            ),
            constraints: const BoxConstraints(
              minWidth: AppSpacing.minTouchTarget,
              minHeight: AppSpacing.minTouchTarget,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMenuPane(
    List<MenuCategory> categories,
    List<MenuItem> filteredMenu,
  ) {
    final tokens = context.pgTokens;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.sm,
          ),
          child: PgSearchField(
            controller: _searchController,
            focusNode: _searchFocusNode,
            hintText: 'Search dishes, drinks, or SKU... (F4)',
            onChanged: (v) => setState(() => _searchQuery = v),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Row(
            children: [
              _FilterPill(
                label: 'All',
                selected: _selectedCategoryId == null,
                onTap: () => setState(() => _selectedCategoryId = null),
              ),
              const SizedBox(width: AppSpacing.xs + 2),
              for (final cat in categories) ...[
                _FilterPill(
                  label: cat.name,
                  selected: _selectedCategoryId == cat.id,
                  onTap: () => setState(() => _selectedCategoryId = cat.id),
                ),
                const SizedBox(width: AppSpacing.xs + 2),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Row(
            children: [
              for (final d in _DietaryFilter.values) ...[
                _FilterPill(
                  label: d.label,
                  selected: _dietaryFilter == d,
                  toneColor: switch (d) {
                    _DietaryFilter.veg => tokens.primary,
                    _DietaryFilter.nonVeg => tokens.danger,
                    _DietaryFilter.egg => tokens.secondary,
                    _DietaryFilter.all => tokens.primary,
                  },
                  onTap: () => setState(() => _dietaryFilter = d),
                ),
                const SizedBox(width: AppSpacing.xs + 2),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Divider(height: 1, color: tokens.hairlineBorder),
        Expanded(
          child: filteredMenu.isEmpty
              ? const PgEmptyState(
                  icon: LucideIcons.utensils,
                  title: 'No Matching Items',
                  message: 'Try clearing the search or switching dietary filter.',
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  itemCount: filteredMenu.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.sm),
                  itemBuilder: (context, index) {
                    final item = filteredMenu[index];
                    final qtyInCart = _simpleQtyInCart(item.id);
                    final hasExtras =
                        item.variants.isNotEmpty || item.addOns.isNotEmpty;
                    return _MenuItemTile(
                      item: item,
                      qtyInCart: qtyInCart,
                      hasExtras: hasExtras,
                      onAdd: () => _quickAddMenuItem(item),
                      onDecrement: hasExtras
                          ? null
                          : () => _decrementSimpleItem(item),
                      onCustomize: () => _openCustomizeDialog(item),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildCartPane({bool isFullMobileView = false}) {
    final tokens = context.pgTokens;
    final ctaLabel = _hasActiveSession
        ? 'Fire Add-On KOT to Kitchen'
        : 'Start Session & Fire KOT';

    return Container(
      color: tokens.surfaceLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm + 2,
            ),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: tokens.hairlineBorder)),
            ),
            child: Row(
              children: [
                if (isFullMobileView) ...[
                  PgAsyncIconButton(
                    tooltip: 'Back to menu',
                    showSuccessFeedback: false,
                    constraints: const BoxConstraints(
                      minWidth: AppSpacing.minTouchTarget,
                      minHeight: AppSpacing.minTouchTarget,
                    ),
                    onPressed: () => setState(() => _showMobileCart = false),
                    icon: const Icon(LucideIcons.arrowLeft, size: 18),
                  ),
                ],
                Icon(
                  LucideIcons.clipboardList,
                  size: 18,
                  color: tokens.primary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Order Cart ($_cartItemCount)',
                    style: AppTextStyles.h3.copyWith(
                      color: tokens.textPrimary,
                    ),
                  ),
                ),
                if (_cart.isNotEmpty)
                  PgAsyncInkWell(
                    borderRadius: AppRadius.controlBorder,
                    showProgressBar: false,
                    onTap: () => setState(() => _cart.clear()),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: AppSpacing.minTouchTarget,
                        minHeight: AppSpacing.minTouchTarget,
                      ),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Text(
                            'Clear',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.danger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _cart.isEmpty
                ? const PgEmptyState(
                    icon: LucideIcons.shoppingBag,
                    title: 'Cart is Empty',
                    message: 'Tap menu items to add them to this KOT.',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    itemCount: _cart.length,
                    separatorBuilder: (_, _) =>
                        const Divider(height: AppSpacing.md),
                    itemBuilder: (context, index) {
                      final line = _cart[index];
                      return _CartLineTile(
                        item: line,
                        onDecrement: () => _updateCartQty(index, -1),
                        onIncrement: () => _updateCartQty(index, 1),
                        onEditNote: () => _editCartItemNote(index),
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: tokens.surfaceDefault,
              border: Border(top: BorderSide(color: tokens.hairlineBorder)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _ticketNoteController,
                  maxLines: 1,
                  maxLength: 200,
                  buildCounter: (
                    _, {
                    required currentLength,
                    required isFocused,
                    maxLength,
                  }) => null,
                  decoration: const InputDecoration(
                    hintText: 'Kitchen note for whole KOT (optional)',
                    prefixIcon: Icon(LucideIcons.messageSquare, size: 16),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                _SummaryRow(
                  label: 'Subtotal',
                  value: PgFormatters.inr(_cartSubtotal),
                ),
                const SizedBox(height: AppSpacing.xs),
                _SummaryRow(
                  label: 'Est. GST',
                  value: PgFormatters.inr(_cartTax),
                ),
                const SizedBox(height: AppSpacing.xs + 2),
                _SummaryRow(
                  label: 'Add-On Total',
                  value: PgFormatters.inr(_cartTotal),
                  emphasized: true,
                ),
                const SizedBox(height: AppSpacing.md),
                PgButton(
                  key: const ValueKey('waiter_fire_kot_button'),
                  label: ctaLabel,
                  icon: LucideIcons.flame,
                  expand: true,
                  isLoading: _isSubmitting,
                  onPressed: _cart.isEmpty ? null : _submitKot,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileCartFooterBar() {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm + 2,
        AppSpacing.md,
        AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: tokens.surfaceLow,
        border: Border(top: BorderSide(color: tokens.hairlineBorder)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$_cartItemCount item${_cartItemCount == 1 ? '' : 's'}',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
                PgAnimatedNumber(
                  value: _cartTotal,
                  formatter: (v) => PgFormatters.inr(v),
                  style: AppTextStyles.monoMedium.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          PgButton(
            label: 'View Cart',
            icon: LucideIcons.shoppingBag,
            onPressed: () => setState(() => _showMobileCart = true),
          ),
        ],
      ),
    );
  }
}

class _MenuItemTile extends StatelessWidget {
  const _MenuItemTile({
    required this.item,
    required this.qtyInCart,
    required this.hasExtras,
    required this.onAdd,
    required this.onDecrement,
    required this.onCustomize,
  });

  final MenuItem item;
  final int qtyInCart;
  final bool hasExtras;
  final VoidCallback onAdd;
  final VoidCallback? onDecrement;
  final VoidCallback onCustomize;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final available = item.isAvailable;
    return PgCard(
      key: ValueKey('waiter_menu_item_${item.id}'),
      padding: const EdgeInsets.all(AppSpacing.md),
      backgroundColor: available ? tokens.surfaceDefault : tokens.surfaceLow,
      onTap: available ? onAdd : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.xs + 2,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    PgVegIndicator(dietaryType: item.dietaryType, size: 15),
                    Text(
                      item.name,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: available
                            ? tokens.textPrimary
                            : tokens.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (item.isBestSeller)
                      const PgBadge(
                        label: 'Best Seller',
                        tone: PgBadgeTone.rush,
                      ),
                    if (hasExtras)
                      const PgBadge(
                        label: 'Customizable',
                        tone: PgBadgeTone.neutral,
                      ),
                    if (!available)
                      const PgBadge(
                        label: 'Sold Out',
                        tone: PgBadgeTone.danger,
                      ),
                  ],
                ),
                if (item.description.trim().isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    item.description.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textMuted,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.xs + 2),
                Text(
                  PgFormatters.inr(item.price, trimZeroDecimals: true),
                  style: AppTextStyles.mono.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          if (available)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PgAsyncIconButton(
                  tooltip: 'Customize / Note',
                  showSuccessFeedback: false,
                  onPressed: onCustomize,
                  icon: Icon(
                    LucideIcons.slidersHorizontal,
                    size: 16,
                    color: tokens.textSecondary,
                  ),
                  constraints: const BoxConstraints(
                    minWidth: AppSpacing.minTouchTarget,
                    minHeight: AppSpacing.minTouchTarget,
                  ),
                ),
                if (qtyInCart > 0 && !hasExtras && onDecrement != null)
                  _InlineStepper(
                    value: qtyInCart,
                    onDecrement: onDecrement,
                    onIncrement: onAdd,
                  )
                else
                  Material(
                    color: qtyInCart > 0
                        ? tokens.primary
                        : tokens.primaryTint,
                    borderRadius: AppRadius.controlBorder,
                    child: PgAsyncInkWell(
                      onTap: onAdd,
                      borderRadius: AppRadius.controlBorder,
                      showProgressBar: false,
                      child: Container(
                        constraints: const BoxConstraints(
                          minWidth: AppSpacing.minTouchTarget,
                          minHeight: AppSpacing.minTouchTarget,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          qtyInCart > 0 ? '+ Add ($qtyInCart)' : '+ Add',
                          style: AppTextStyles.caption.copyWith(
                            color: qtyInCart > 0
                                ? tokens.onPrimary
                                : tokens.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _CartLineTile extends StatelessWidget {
  const _CartLineTile({
    required this.item,
    required this.onDecrement,
    required this.onIncrement,
    required this.onEditNote,
  });

  final OrderLineItem item;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final VoidCallback onEditNote;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: PgVegIndicator(dietaryType: item.dietaryType, size: 13),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.name,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (item.variantName != null && item.variantName!.isNotEmpty)
                Text(
                  item.variantName!,
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              if (item.addOns.isNotEmpty)
                Text(
                  '+ ${item.addOns.map((a) => a.name).join(', ')}',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              if (item.notes.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    'Note: ${item.notes.trim()}',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.secondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _InlineStepper(
                    value: item.qty,
                    onDecrement: onDecrement,
                    onIncrement: onIncrement,
                  ),
                  PgAsyncInkWell(
                    onTap: onEditNote,
                    borderRadius: AppRadius.controlBorder,
                    showProgressBar: false,
                    child: Container(
                      constraints: const BoxConstraints(
                        minWidth: AppSpacing.minTouchTarget,
                        minHeight: AppSpacing.minTouchTarget,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                      ),
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.messageSquare,
                            size: 13,
                            color: tokens.primary,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Text(
                            item.notes.isEmpty ? 'Note' : 'Edit',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Text(
          PgFormatters.inr(item.lineSubtotal, trimZeroDecimals: true),
          style: AppTextStyles.monoSmall.copyWith(
            color: tokens.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _InlineStepper extends StatelessWidget {
  const _InlineStepper({
    required this.value,
    required this.onDecrement,
    required this.onIncrement,
  });

  final int value;
  final VoidCallback? onDecrement;
  final VoidCallback? onIncrement;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      decoration: BoxDecoration(
        color: tokens.surfaceHigh,
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PgAsyncInkWell(
            onTap: onDecrement,
            borderRadius: AppRadius.controlBorder,
            showProgressBar: false,
            child: SizedBox(
              width: AppSpacing.minTouchTarget,
              height: AppSpacing.minTouchTarget,
              child: Icon(
                LucideIcons.minus,
                size: 15,
                color: tokens.textPrimary,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: AnimatedSwitcher(
              duration: PgMotion.duration(context, PgMotion.fast),
              transitionBuilder: (child, anim) => ScaleTransition(
                scale: CurvedAnimation(
                  parent: anim,
                  curve: PgMotion.springFastCurve,
                ),
                child: FadeTransition(opacity: anim, child: child),
              ),
              child: Text(
                '$value',
                key: ValueKey(value),
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          PgAsyncInkWell(
            onTap: onIncrement,
            borderRadius: AppRadius.controlBorder,
            showProgressBar: false,
            child: SizedBox(
              width: AppSpacing.minTouchTarget,
              height: AppSpacing.minTouchTarget,
              child: Icon(
                LucideIcons.plus,
                size: 15,
                color: tokens.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.toneColor,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? toneColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final activeColor = toneColor ?? tokens.primary;
    return Material(
      color: selected
          ? activeColor.withValues(alpha: 0.16)
          : tokens.surfaceDefault,
      borderRadius: AppRadius.pillBorder,
      child: PgAsyncInkWell(
        onTap: onTap,
        borderRadius: AppRadius.pillBorder,
        showProgressBar: false,
        child: Container(
          constraints: const BoxConstraints(
            minHeight: AppSpacing.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: selected ? activeColor : tokens.hairlineBorder,
              width: selected ? 1.5 : 1,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: selected ? activeColor : tokens.textSecondary,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: (emphasized ? AppTextStyles.h3 : AppTextStyles.caption)
              .copyWith(
                color: emphasized ? tokens.textPrimary : tokens.textSecondary,
              ),
        ),
        Text(
          value,
          style: (emphasized ? AppTextStyles.monoMedium : AppTextStyles.mono)
              .copyWith(
                color: emphasized ? tokens.primary : tokens.textPrimary,
                fontWeight: emphasized ? FontWeight.w700 : FontWeight.w600,
              ),
        ),
      ],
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

  double get _previewTotal {
    final addOnSum = _selectedAddOns.fold<double>(0, (s, a) => s + a.price);
    return (_unitPrice + addOnSum) * _qty;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return AlertDialog(
      title: Row(
        children: [
          PgVegIndicator(dietaryType: widget.item.dietaryType, size: 16),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              widget.item.name,
              style: AppTextStyles.h2.copyWith(color: tokens.textPrimary),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.item.variants.isNotEmpty) ...[
                Text(
                  'Select Variant',
                  style: AppTextStyles.h3.copyWith(color: tokens.textPrimary),
                ),
                const SizedBox(height: AppSpacing.xs),
                for (final v in widget.item.variants)
                  PgAsyncInkWell(
                    onTap: () => setState(() => _selectedVariant = v),
                    borderRadius: AppRadius.controlBorder,
                    showProgressBar: false,
                    child: Container(
                      constraints: const BoxConstraints(
                        minHeight: AppSpacing.minTouchTarget,
                      ),
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.xs + 2,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _selectedVariant?.name == v.name
                                ? LucideIcons.circleDot
                                : LucideIcons.circle,
                            size: 18,
                            color: _selectedVariant?.name == v.name
                                ? tokens.primary
                                : tokens.textMuted,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(child: Text(v.name)),
                          Text(
                            PgFormatters.inr(v.price, trimZeroDecimals: true),
                            style: AppTextStyles.monoSmall.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),
              ],
              if (widget.item.addOns.isNotEmpty) ...[
                Text(
                  'Add-Ons',
                  style: AppTextStyles.h3.copyWith(color: tokens.textPrimary),
                ),
                const SizedBox(height: AppSpacing.xs),
                for (final addOn in widget.item.addOns)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeColor: tokens.primary,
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
                      style: AppTextStyles.monoSmall,
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),
              ],
              Text(
                'Special Note',
                style: AppTextStyles.h3.copyWith(color: tokens.textPrimary),
              ),
              const SizedBox(height: AppSpacing.xs),
              TextField(
                controller: _noteController,
                maxLines: 2,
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
                  _InlineStepper(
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
          label: 'Add • ${PgFormatters.inr(_previewTotal, trimZeroDecimals: true)}',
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
