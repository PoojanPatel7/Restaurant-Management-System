import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/widgets/widgets.dart';
import '../web_menu_backups/web_menu_backups_providers.dart';
import 'category_manager_dialog.dart';
import 'menu_item_dialog.dart';
import 'widgets/menu_bulk_action_bar.dart';
import 'widgets/menu_catalog_header.dart';
import 'widgets/menu_catalog_models.dart';
import 'widgets/menu_category_rail.dart';
import 'widgets/menu_item_bento_card.dart';
import 'widgets/menu_item_inspector.dart';
import 'widgets/menu_live_sync_banner.dart';

/// PlateGrid Local — Dual-Mode 3-Pane Photo-Free Menu Catalog Workbench.
///
/// Unites:
/// - [MenuCatalogHeader]: Live summary pill cluster, instant search (`F4`), `+ Add Item`
/// - [MenuCategoryRail]: Left category sidebar (`220px` desktop / horizontal strip mobile)
/// - [MenuItemBentoCard]: High-density photo-free Bento Grid & tabular List View
/// - [MenuBulkActionBar]: Contextual multi-select bar for batch stock & category moves
/// - [MenuItemInspector]: Live GST breakdown, 7-day bill sales stats, and quick QR/KDS controls
class MenuManagerScreen extends ConsumerStatefulWidget {
  const MenuManagerScreen({super.key});

  @override
  ConsumerState<MenuManagerScreen> createState() => _MenuManagerScreenState();
}

class _MenuManagerScreenState extends ConsumerState<MenuManagerScreen> {
  static const Uuid _uuid = Uuid();
  static const double _wideDesktopMin = 1220;
  static const double _tabletMin = 840;

  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  VoidCallback? _unregisterSearchShortcut;

  String _searchQuery = '';
  String _selectedCategoryId = 'all';
  DietaryType? _dietaryFilter;
  MenuAvailabilityFilter _availabilityFilter = MenuAvailabilityFilter.all;
  bool _onlyWithModifiers = false;
  MenuSortOption _sortOption = MenuSortOption.code;
  MenuViewMode _viewMode = MenuViewMode.grid;

  String? _selectedItemId;
  bool _isBulkMode = false;
  bool _isModalOpen = false;
  final Set<String> _bulkSelectedIds = <String>{};

  void _openGuardedDialog(Future<void> Function() showFn) {
    if (_isModalOpen || !mounted) return;
    _isModalOpen = true;
    unawaited(
      showFn().whenComplete(() {
        if (mounted) _isModalOpen = false;
      }),
    );
  }

  void _openAddItemDialog(String activeCategoryId) {
    _openGuardedDialog(
      () => MenuItemDialog.show(
        context,
        initialCategoryId: activeCategoryId == 'all' ? null : activeCategoryId,
      ),
    );
  }

  void _openEditItemDialog(MenuItem item) {
    _openGuardedDialog(() => MenuItemDialog.show(context, existing: item));
  }

  void _openCategoryManagerDialog() {
    _openGuardedDialog(() => CategoryManagerDialog.show(context));
  }

  @override
  void initState() {
    super.initState();
    _unregisterSearchShortcut = PlateGridShortcutBus.registerSearch(() {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _unregisterSearchShortcut?.call();
    _searchFocus.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _canEditMenu(UserAccount? user) {
    return user != null &&
        user.isActive &&
        (user.role == UserRole.admin || user.permissions.canEditMenu);
  }

  bool get _hasActiveFilters =>
      _searchQuery.trim().isNotEmpty ||
      _dietaryFilter != null ||
      _availabilityFilter != MenuAvailabilityFilter.all ||
      _onlyWithModifiers;

  void _clearFilters() {
    _searchCtrl.clear();
    setState(() {
      _searchQuery = '';
      _selectedCategoryId = 'all';
      _dietaryFilter = null;
      _availabilityFilter = MenuAvailabilityFilter.all;
      _onlyWithModifiers = false;
    });
  }

  Future<void> _pushAllChangesToLiveWeb() async {
    final controller = ref.read(webMenuBackupsControllerProvider.notifier);
    final result = await controller.pushMenuToLiveWeb();
    if (!mounted) return;
    if (result != null) {
      PgToast.success(
        context,
        'Live Web Menu updated (v${result.menuVersion})',
        subtitle:
            '${result.availableItemCount}/${result.totalItemCount} dishes live on web hosting',
        dedupeKey: 'menu_web_push_ok',
      );
    } else {
      final err =
          ref.read(webMenuBackupsControllerProvider).errorMessage ??
          'Could not push menu to Live Web. Check internet connection.';
      PgToast.error(context, err, dedupeKey: 'menu_web_push_err');
    }
  }

  Future<void> _toggleHideUnavailableOnWeb(bool hideUnavailable) async {
    await ref
        .read(webMenuBackupsControllerProvider.notifier)
        .updateWebMenuSettings(hideUnavailableOnWebMenu: hideUnavailable);
  }

  Future<void> _toggleStock(MenuItem item, bool nextValue) async {
    if (!_canEditMenu(ref.read(currentUserProvider))) return;
    final repo = ref.read(appDataProvider.notifier);
    try {
      await repo.upsertMenuItem(item.copyWith(isAvailable: nextValue));
      if (!repo.isCloudPaired) {
        await repo.logEvent(
          category: AuditCategory.menu,
          action: 'MENU_ITEM_AVAILABILITY',
          message:
              'Marked "${item.name}" as ${nextValue ? "Available" : "Out of Stock"}.',
          metadata: {'itemId': item.id, 'isAvailable': nextValue},
        );
      }
      if (!mounted) return;
      PgToast.info(
        context,
        '"${item.name}" is now ${nextValue ? "Available" : "Out of Stock"}.',
        dedupeKey: 'menu_avail_${item.id}',
        duration: const Duration(seconds: 2),
      );
    } on SyncMutationException catch (e) {
      if (!mounted) return;
      PgToast.error(context, e.message);
    }
  }

  Future<void> _toggleBestSeller(MenuItem item, bool nextValue) async {
    if (!_canEditMenu(ref.read(currentUserProvider))) return;
    final repo = ref.read(appDataProvider.notifier);
    try {
      await repo.upsertMenuItem(item.copyWith(isBestSeller: nextValue));
      if (!repo.isCloudPaired) {
        await repo.logEvent(
          category: AuditCategory.menu,
          action: 'MENU_ITEM_BESTSELLER',
          message:
              '${nextValue ? "Marked" : "Unmarked"} "${item.name}" as Best Seller.',
          metadata: {'itemId': item.id, 'isBestSeller': nextValue},
        );
      }
      if (!mounted) return;
      PgToast.info(
        context,
        nextValue
            ? '"${item.name}" highlighted as Best Seller.'
            : 'Removed Best Seller badge from "${item.name}".',
        dedupeKey: 'menu_bestseller_${item.id}',
        duration: const Duration(seconds: 2),
      );
    } on SyncMutationException catch (e) {
      if (!mounted) return;
      PgToast.error(context, e.message);
    }
  }

  Future<void> _saveInlineInspectorEdits(MenuItem updated) async {
    if (!_canEditMenu(ref.read(currentUserProvider))) return;
    final repo = ref.read(appDataProvider.notifier);
    try {
      await repo.upsertMenuItem(updated);
      if (!repo.isCloudPaired) {
        await repo.logEvent(
          category: AuditCategory.menu,
          action: 'MENU_ITEM_QUICK_UPDATED',
          message:
              'Quick-updated "${updated.name}" (${updated.price}, GST ${updated.gstPercent}%, ${updated.prepTimeMinutes}m).',
          metadata: {'itemId': updated.id},
        );
      }
      if (!mounted) return;
      PgToast.success(
        context,
        'Saved changes to "${updated.name}".',
        dedupeKey: 'menu_save_${updated.id}',
      );
    } on SyncMutationException catch (e) {
      if (!mounted) return;
      PgToast.error(context, e.message);
    }
  }

  Future<void> _duplicateItem(MenuItem item) async {
    if (!_canEditMenu(ref.read(currentUserProvider))) return;
    final repo = ref.read(appDataProvider.notifier);
    final allItems = ref.read(menuItemsProvider);
    final maxSort = allItems
        .where((i) => i.categoryId == item.categoryId)
        .fold<int>(0, (m, i) => i.sortOrder > m ? i.sortOrder : m);

    final cloned = item.copyWith(
      id: _uuid.v4(),
      name: '${item.name} (Copy)',
      sku: item.sku.isNotEmpty ? '${item.sku}-COPY' : '',
      sortOrder: maxSort + 1,
    );

    try {
      await repo.upsertMenuItem(cloned);
      if (!repo.isCloudPaired) {
        await repo.logEvent(
          category: AuditCategory.menu,
          action: 'MENU_ITEM_DUPLICATED',
          message: 'Duplicated "${item.name}" as "${cloned.name}".',
          metadata: {'sourceItemId': item.id, 'newItemId': cloned.id},
        );
      }
      if (!mounted) return;
      setState(() => _selectedItemId = cloned.id);
      PgToast.success(
        context,
        'Duplicated "${item.name}".',
        dedupeKey: 'menu_dup_${item.id}',
      );
    } on SyncMutationException catch (e) {
      if (!mounted) return;
      PgToast.error(context, e.message);
    }
  }

  Future<bool> _confirmDeleteItem(MenuItem item) async {
    if (!_canEditMenu(ref.read(currentUserProvider))) return false;
    final repo = ref.read(appDataProvider.notifier);
    var deleted = false;

    await PgConfirmDialog.show(
      context,
      title: 'Delete Menu Item?',
      message:
          'Delete "${item.name}" from the catalog? Existing bills and KOTs will keep their item history.',
      confirmLabel: 'Delete',
      isDestructive: true,
      onConfirmAsync: () async {
        await repo.deleteMenuItem(item.id);
        if (!repo.isCloudPaired) {
          await repo.logEvent(
            category: AuditCategory.menu,
            severity: AuditSeverity.warning,
            action: 'MENU_ITEM_DELETED',
            message: 'Deleted menu item "${item.name}".',
            metadata: {'itemId': item.id},
          );
        }
        deleted = true;
      },
    );

    if (!deleted || !mounted) return false;
    if (_selectedItemId == item.id) {
      setState(() => _selectedItemId = null);
    }
    _bulkSelectedIds.remove(item.id);

    PgToast.warning(
      context,
      'Deleted "${item.name}".',
      actionLabel: 'Undo',
      dedupeKey: 'menu_del_${item.id}',
      onAction: () {
        unawaited(
          repo.upsertMenuItem(item).catchError((Object _) {}),
        );
      },
    );
    return true;
  }

  Future<void> _bulkSetAvailability(bool nextAvailable) async {
    if (!_canEditMenu(ref.read(currentUserProvider))) return;
    if (_bulkSelectedIds.isEmpty) return;
    final repo = ref.read(appDataProvider.notifier);
    final allItems = ref.read(menuItemsProvider);
    final targets = allItems
        .where((i) => _bulkSelectedIds.contains(i.id))
        .toList();

    try {
      for (final item in targets) {
        if (item.isAvailable != nextAvailable) {
          await repo.upsertMenuItem(item.copyWith(isAvailable: nextAvailable));
        }
      }
      if (!repo.isCloudPaired) {
        await repo.logEvent(
          category: AuditCategory.menu,
          action: 'MENU_BULK_AVAILABILITY',
          message:
              'Bulk-marked ${targets.length} item(s) as ${nextAvailable ? "Available" : "Out of Stock"}.',
          metadata: {'count': targets.length, 'isAvailable': nextAvailable},
        );
      }
      if (!mounted) return;
      PgToast.success(
        context,
        'Updated ${targets.length} item${targets.length == 1 ? '' : 's'} to ${nextAvailable ? "Available" : "Out of Stock"}.',
      );
      setState(() {
        _isBulkMode = false;
        _bulkSelectedIds.clear();
      });
    } on SyncMutationException catch (e) {
      if (!mounted) return;
      PgToast.error(context, e.message);
    }
  }

  Future<void> _bulkMoveCategory(List<MenuCategory> categories) async {
    if (!_canEditMenu(ref.read(currentUserProvider))) return;
    if (_bulkSelectedIds.isEmpty || categories.isEmpty) return;

    final targetCatId = await showPgModalDialog<String>(
      context: context,
      builder: (_) => _BulkMoveCategoryDialog(
        selectedCount: _bulkSelectedIds.length,
        categories: categories,
      ),
    );
    if (targetCatId == null || !mounted) return;

    final repo = ref.read(appDataProvider.notifier);
    final allItems = ref.read(menuItemsProvider);
    final targets = allItems
        .where((i) => _bulkSelectedIds.contains(i.id))
        .toList();
    final targetName =
        categories.where((c) => c.id == targetCatId).firstOrNull?.name ??
        'category';

    try {
      for (final item in targets) {
        if (item.categoryId != targetCatId) {
          await repo.upsertMenuItem(item.copyWith(categoryId: targetCatId));
        }
      }
      if (!repo.isCloudPaired) {
        await repo.logEvent(
          category: AuditCategory.menu,
          action: 'MENU_BULK_MOVE_CATEGORY',
          message: 'Moved ${targets.length} item(s) to "$targetName".',
          metadata: {'count': targets.length, 'categoryId': targetCatId},
        );
      }
      if (!mounted) return;
      PgToast.success(
        context,
        'Moved ${targets.length} item${targets.length == 1 ? '' : 's'} to "$targetName".',
      );
      setState(() {
        _isBulkMode = false;
        _bulkSelectedIds.clear();
      });
    } on SyncMutationException catch (e) {
      if (!mounted) return;
      PgToast.error(context, e.message);
    }
  }

  void _openItemInspectorSheet(String itemId) {
    showPgBottomSheet<void>(
      context: context,
      builder: (sheetCtx) {
        final height = (MediaQuery.sizeOf(sheetCtx).height * 0.88).clamp(
          420.0,
          760.0,
        );
        return SizedBox(
          height: height,
          child: Consumer(
            builder: (_, modalRef, _) {
              final items = modalRef.watch(menuItemsProvider);
              final categories = modalRef.watch(menuCategoriesProvider);
              final bills = modalRef.watch(billsProvider);
              final config = modalRef.watch(restaurantConfigProvider);
              final user = modalRef.watch(currentUserProvider);
              final canEdit = _canEditMenu(user);
              final item = items.where((i) => i.id == itemId).firstOrNull;
              final category = item == null
                  ? null
                  : categories
                        .where((c) => c.id == item.categoryId)
                        .firstOrNull;
              final weeklyStats =
                  computeWeeklyMenuStats(bills)[item?.id] ??
                  const MenuWeeklyStats();

              return MenuItemInspector(
                item: item,
                category: category,
                weeklyStats: weeklyStats,
                currencySymbol: config.currencySymbol,
                canEditMenu: canEdit,
                isModalSheet: true,
                onCloseSheet: () => Navigator.of(sheetCtx).pop(),
                onToggleStock: (val) =>
                    item != null ? _toggleStock(item, val) : Future.value(),
                onToggleBestSeller: (val) => item != null
                    ? _toggleBestSeller(item, val)
                    : Future.value(),
                onSaveInlineEdits: _saveInlineInspectorEdits,
                onDuplicate: () =>
                    item != null ? _duplicateItem(item) : Future.value(),
                onDelete: () async {
                  if (item == null) return;
                  final deleted = await _confirmDeleteItem(item);
                  if (deleted && sheetCtx.mounted) {
                    Navigator.of(sheetCtx).pop();
                  }
                },
                onEditFullDetails: () {
                  if (item == null) return;
                  Navigator.of(sheetCtx).pop();
                  _openEditItemDialog(item);
                },
              );
            },
          ),
        );
      },
    );
  }

  List<MenuItem> _filterAndSortItems({
    required List<MenuItem> allItems,
    required Map<String, MenuCategory> catById,
    required String activeCategoryId,
    required Map<String, MenuWeeklyStats> weeklyStatsMap,
  }) {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = allItems.where((item) {
      if (activeCategoryId != 'all' && item.categoryId != activeCategoryId) {
        return false;
      }
      if (_dietaryFilter != null && item.dietaryType != _dietaryFilter) {
        return false;
      }
      if (_availabilityFilter == MenuAvailabilityFilter.active &&
          !item.isAvailable) {
        return false;
      }
      if (_availabilityFilter == MenuAvailabilityFilter.outOfStock &&
          item.isAvailable) {
        return false;
      }
      if (_onlyWithModifiers &&
          item.variants.isEmpty &&
          item.addOns.isEmpty) {
        return false;
      }
      if (q.isNotEmpty) {
        final catName = catById[item.categoryId]?.name.toLowerCase() ?? '';
        final variantMatch = item.variants.any(
          (v) => v.name.toLowerCase().contains(q),
        );
        final addOnMatch = item.addOns.any(
          (a) => a.name.toLowerCase().contains(q),
        );
        return item.name.toLowerCase().contains(q) ||
            item.description.toLowerCase().contains(q) ||
            item.sku.toLowerCase().contains(q) ||
            catName.contains(q) ||
            variantMatch ||
            addOnMatch;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      switch (_sortOption) {
        case MenuSortOption.code:
          final orderA = catById[a.categoryId]?.sortOrder ?? 999;
          final orderB = catById[b.categoryId]?.sortOrder ?? 999;
          if (orderA != orderB) return orderA.compareTo(orderB);
          final itemOrder = a.sortOrder.compareTo(b.sortOrder);
          if (itemOrder != 0) return itemOrder;
          final skuCmp = a.sku.toLowerCase().compareTo(b.sku.toLowerCase());
          if (skuCmp != 0) return skuCmp;
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case MenuSortOption.nameAsc:
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case MenuSortOption.priceAsc:
          final cmp = a.price.compareTo(b.price);
          return cmp != 0
              ? cmp
              : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case MenuSortOption.priceDesc:
          final cmp = b.price.compareTo(a.price);
          return cmp != 0
              ? cmp
              : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case MenuSortOption.popular:
          final qtyA = weeklyStatsMap[a.id]?.orderCount ?? 0;
          final qtyB = weeklyStatsMap[b.id]?.orderCount ?? 0;
          if (qtyA != qtyB) return qtyB.compareTo(qtyA);
          if (a.isBestSeller != b.isBestSeller) {
            return a.isBestSeller ? -1 : 1;
          }
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }
    });

    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    final categories = List<MenuCategory>.from(ref.watch(menuCategoriesProvider))
      ..sort((a, b) {
        final order = a.sortOrder.compareTo(b.sortOrder);
        return order != 0
            ? order
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final allItems = ref.watch(menuItemsProvider);
    final bills = ref.watch(billsProvider);
    final config = ref.watch(restaurantConfigProvider);
    final currentUser = ref.watch(currentUserProvider);
    final cloudStatus = ref.watch(cloudStatusProvider);
    final isCloudHybrid =
        cloudStatus.isPaired || config.cloudApiBaseUrl.trim().isNotEmpty;
    final webMenuState = ref.watch(webMenuBackupsControllerProvider);
    final canEditMenu = _canEditMenu(currentUser);

    final catById = <String, MenuCategory>{for (final c in categories) c.id: c};
    final catItemCounts = <String, int>{};
    var activeCount = 0;
    var modifierItemCount = 0;
    for (final item in allItems) {
      catItemCounts[item.categoryId] = (catItemCounts[item.categoryId] ?? 0) + 1;
      if (item.isAvailable) activeCount++;
      if (item.variants.isNotEmpty || item.addOns.isNotEmpty) {
        modifierItemCount++;
      }
    }
    final outOfStockCount = allItems.length - activeCount;

    final activeCategoryId =
        (_selectedCategoryId == 'all' || catById.containsKey(_selectedCategoryId))
        ? _selectedCategoryId
        : 'all';
    final activeCategoryName = activeCategoryId == 'all'
        ? 'All Items'
        : (catById[activeCategoryId]?.name ?? 'All Items');

    final weeklyStatsMap = computeWeeklyMenuStats(bills);
    final filtered = _filterAndSortItems(
      allItems: allItems,
      catById: catById,
      activeCategoryId: activeCategoryId,
      weeklyStatsMap: weeklyStatsMap,
    );

    final inspectorItem = filtered.isEmpty
        ? null
        : (filtered.where((i) => i.id == _selectedItemId).firstOrNull ??
              filtered.first);

    return ColoredBox(
      color: tokens.canvas,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final isWideDesktop = width >= _wideDesktopMin;
          final isTablet = width >= _tabletMin && width < _wideDesktopMin;
          final pad = PgScreenMetrics.pagePaddingFor(width);
          final gap = PgScreenMetrics.gridGapFor(width);

          final header = MenuCatalogHeader(
            totalItems: allItems.length,
            activeCount: activeCount,
            outOfStockCount: outOfStockCount,
            canEditMenu: canEditMenu,
            searchController: _searchCtrl,
            searchFocusNode: _searchFocus,
            onSearchChanged: (v) => setState(() => _searchQuery = v),
            onAddItem: () => _openAddItemDialog(activeCategoryId),
            liveMenuVersion: config.liveMenuVersion,
            pendingChangesCount: config.pendingMenuChanges.length,
            isPushingMenu: webMenuState.isPushingMenu,
            onPushMenu: _pushAllChangesToLiveWeb,
            isCloudHybrid: isCloudHybrid,
          );

          final liveSyncBanner = MenuLiveSyncBanner(
            pendingChanges: config.pendingMenuChanges,
            liveMenuVersion: config.liveMenuVersion,
            totalItems: allItems.length,
            availableItems: activeCount,
            hostedUrl: config.normalizedHostedMenuUrl,
            hideUnavailableOnWebMenu: config.hideUnavailableOnWebMenu,
            isPushing: webMenuState.isPushingMenu,
            canEditMenu: canEditMenu,
            onPushAllChanges: _pushAllChangesToLiveWeb,
            onToggleHideUnavailable: _toggleHideUnavailableOnWeb,
            isCloudHybrid: isCloudHybrid,
          );

          final bulkBar = MenuBulkActionBar(
            visible: _isBulkMode && canEditMenu,
            selectedCount: _bulkSelectedIds.length,
            totalVisibleCount: filtered.length,
            onSelectAllVisible: () => setState(() {
              _bulkSelectedIds.addAll(filtered.map((e) => e.id));
            }),
            onClearSelection: () => setState(_bulkSelectedIds.clear),
            onMarkAvailable: () => _bulkSetAvailability(true),
            onMarkOutOfStock: () => _bulkSetAvailability(false),
            onMoveCategory: () => _bulkMoveCategory(categories),
            onDone: () => setState(() {
              _isBulkMode = false;
              _bulkSelectedIds.clear();
            }),
          );

          final toolbar = _CenterSubHeaderToolbar(
            categoryName: activeCategoryName,
            visibleCount: filtered.length,
            activeCount: activeCount,
            outOfStockCount: outOfStockCount,
            modifierItemCount: modifierItemCount,
            dietaryFilter: _dietaryFilter,
            availabilityFilter: _availabilityFilter,
            onlyWithModifiers: _onlyWithModifiers,
            sortOption: _sortOption,
            viewMode: _viewMode,
            isBulkMode: _isBulkMode,
            hasActiveFilters: _hasActiveFilters,
            canEditMenu: canEditMenu,
            onSelectDietary: (d) => setState(() => _dietaryFilter = d),
            onSelectStatus: (status) => setState(() {
              switch (status) {
                case _MenuStatusFilter.all:
                  _availabilityFilter = MenuAvailabilityFilter.all;
                  _onlyWithModifiers = false;
                case _MenuStatusFilter.available:
                  _availabilityFilter = MenuAvailabilityFilter.active;
                  _onlyWithModifiers = false;
                case _MenuStatusFilter.outOfStock:
                  _availabilityFilter = MenuAvailabilityFilter.outOfStock;
                  _onlyWithModifiers = false;
                case _MenuStatusFilter.withModifiers:
                  _availabilityFilter = MenuAvailabilityFilter.all;
                  _onlyWithModifiers = true;
              }
            }),
            onChangeSort: (s) => setState(() => _sortOption = s),
            onResetFilters: _clearFilters,
            onToggleBulkMode: () => setState(() {
              _isBulkMode = !_isBulkMode;
              if (!_isBulkMode) _bulkSelectedIds.clear();
            }),
            onToggleViewMode: (m) => setState(() => _viewMode = m),
          );

          if (!isWideDesktop && !isTablet) {
            // Mobile (< 840px): single CustomScrollView with horizontal category pills
            final mobileCols = width >= 560 ? 2 : 1;
            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    pad.left,
                    pad.top,
                    pad.right,
                    AppSpacing.md,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        header,
                        liveSyncBanner,
                        const SizedBox(height: AppSpacing.sm),
                        MenuCategoryRail(
                          categories: categories,
                          categoryItemCounts: catItemCounts,
                          totalItemCount: allItems.length,
                          activeCategoryId: activeCategoryId,
                          canEditMenu: canEditMenu,
                          isHorizontal: true,
                          onSelectCategory: (id) =>
                              setState(() => _selectedCategoryId = id),
                          onOpenCategoryManager: _openCategoryManagerDialog,
                        ),
                        bulkBar,
                        const SizedBox(height: AppSpacing.md),
                        toolbar,
                      ],
                    ),
                  ),
                ),
                if (filtered.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: pad,
                      child: _buildEmptyState(
                        allItems.isEmpty,
                        canEditMenu,
                        activeCategoryId,
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      pad.left,
                      0,
                      pad.right,
                      AppSpacing.xxl,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: _buildItemsLayout(
                        items: filtered,
                        catById: catById,
                        activeCategoryId: activeCategoryId,
                        selectedItemId: null,
                        columns: mobileCols,
                        gap: gap,
                        canEditMenu: canEditMenu,
                        currencySymbol: config.currencySymbol,
                        openInspectorInSheet: true,
                      ),
                    ),
                  ),
              ],
            );
          }

          // Wide Desktop (>= 1220px) & Tablet (840-1219px)
          final railWidth = isWideDesktop ? 196.0 : 184.0;
          final inspectorWidth = 310.0;
          final centerAvailable =
              width -
              pad.horizontal -
              railWidth -
              16 -
              (isWideDesktop ? inspectorWidth + 16 : 0);
          final gridCols = isWideDesktop
              ? (centerAvailable >= 720 ? 3 : 2)
              : (centerAvailable >= 520 ? 2 : 1);

          return Padding(
            padding: EdgeInsets.fromLTRB(
              pad.left,
              pad.top,
              pad.right,
              pad.bottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                liveSyncBanner,
                bulkBar,
                const SizedBox(height: AppSpacing.md),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: railWidth,
                        child: MenuCategoryRail(
                          categories: categories,
                          categoryItemCounts: catItemCounts,
                          totalItemCount: allItems.length,
                          activeCategoryId: activeCategoryId,
                          canEditMenu: canEditMenu,
                          onSelectCategory: (id) =>
                              setState(() => _selectedCategoryId = id),
                          onOpenCategoryManager: _openCategoryManagerDialog,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            toolbar,
                            const SizedBox(height: AppSpacing.md),
                            Expanded(
                              child: filtered.isEmpty
                                  ? _buildEmptyState(
                                      allItems.isEmpty,
                                      canEditMenu,
                                      activeCategoryId,
                                    )
                                  : SingleChildScrollView(
                                      padding: const EdgeInsets.only(
                                        bottom: AppSpacing.xl,
                                      ),
                                      child: _buildItemsLayout(
                                        items: filtered,
                                        catById: catById,
                                        activeCategoryId: activeCategoryId,
                                        selectedItemId: isWideDesktop
                                            ? inspectorItem?.id
                                            : _selectedItemId,
                                        columns: gridCols,
                                        gap: gap,
                                        canEditMenu: canEditMenu,
                                        currencySymbol: config.currencySymbol,
                                        openInspectorInSheet: !isWideDesktop,
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ),
                      if (isWideDesktop) ...[
                        const SizedBox(width: 16),
                        SizedBox(
                          width: inspectorWidth,
                          child: MenuItemInspector(
                            item: inspectorItem,
                            category: inspectorItem == null
                                ? null
                                : catById[inspectorItem.categoryId],
                            weeklyStats: inspectorItem == null
                                ? const MenuWeeklyStats()
                                : (weeklyStatsMap[inspectorItem.id] ??
                                      const MenuWeeklyStats()),
                            currencySymbol: config.currencySymbol,
                            canEditMenu: canEditMenu,
                            isModalSheet: false,
                            onToggleStock: (val) => inspectorItem != null
                                ? _toggleStock(inspectorItem, val)
                                : Future.value(),
                            onToggleBestSeller: (val) => inspectorItem != null
                                ? _toggleBestSeller(inspectorItem, val)
                                : Future.value(),
                            onSaveInlineEdits: _saveInlineInspectorEdits,
                            onDuplicate: () => inspectorItem != null
                                ? _duplicateItem(inspectorItem)
                                : Future.value(),
                            onDelete: () => inspectorItem != null
                                ? _confirmDeleteItem(inspectorItem)
                                : Future.value(),
                            onEditFullDetails: () {
                              if (inspectorItem != null) {
                                _openEditItemDialog(inspectorItem);
                              }
                            },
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
    );
  }

  Widget _buildEmptyState(
    bool catalogIsEmpty,
    bool canEditMenu,
    String activeCategoryId,
  ) {
    return Center(
      child: PgEmptyState(
        title: catalogIsEmpty ? 'No menu items yet' : 'No matching dishes',
        message: catalogIsEmpty
            ? 'Add your first dish to populate the POS and Customer QR menu.'
            : 'Try adjusting your search, category, dietary, or availability filters.',
        icon: LucideIcons.utensilsCrossed,
        actionLabel: catalogIsEmpty
            ? (canEditMenu ? 'Add First Item' : null)
            : 'Clear Filters',
        onAction: catalogIsEmpty
            ? (canEditMenu
                  ? () => _openAddItemDialog(activeCategoryId)
                  : null)
            : _clearFilters,
      ),
    );
  }

  Widget _buildItemsLayout({
    required List<MenuItem> items,
    required Map<String, MenuCategory> catById,
    required String activeCategoryId,
    required String? selectedItemId,
    required int columns,
    required double gap,
    required bool canEditMenu,
    required String currencySymbol,
    required bool openInspectorInSheet,
  }) {
    final cards = items.map((item) {
      final categoryName = catById[item.categoryId]?.name ?? 'Uncategorized';
      final isBulkChecked = _bulkSelectedIds.contains(item.id);
      return MenuItemBentoCard(
        key: ValueKey('menu_card_${item.id}'),
        item: item,
        categoryName: categoryName,
        currencySymbol: currencySymbol,
        isSelected: selectedItemId == item.id,
        isBulkMode: _isBulkMode && canEditMenu,
        isBulkChecked: isBulkChecked,
        canEditMenu: canEditMenu,
        showCategoryBadge: activeCategoryId == 'all',
        viewMode: _viewMode,
        onTap: () {
          if (_isBulkMode && canEditMenu) {
            setState(() {
              if (isBulkChecked) {
                _bulkSelectedIds.remove(item.id);
              } else {
                _bulkSelectedIds.add(item.id);
              }
            });
            return;
          }
          setState(() => _selectedItemId = item.id);
          if (openInspectorInSheet) {
            _openItemInspectorSheet(item.id);
          }
        },
        onToggleStock: (val) => _toggleStock(item, val),
        onEdit: () => _openEditItemDialog(item),
        onDuplicate: () => _duplicateItem(item),
      );
    }).toList();

    if (_viewMode == MenuViewMode.list || columns <= 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            cards[i],
            if (i < cards.length - 1) SizedBox(height: gap),
          ],
        ],
      );
    }

    final rows = <Widget>[];
    for (var i = 0; i < cards.length; i += columns) {
      final end = math.min(i + columns, cards.length);
      final slice = cards.sublist(i, end);
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var c = 0; c < columns; c++) ...[
                Expanded(child: c < slice.length ? slice[c] : const SizedBox()),
                if (c < columns - 1) SizedBox(width: gap),
              ],
            ],
          ),
        ),
      );
      if (i + columns < cards.length) {
        rows.add(SizedBox(height: gap));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }
}

enum _MenuStatusFilter { all, available, outOfStock, withModifiers }

class _CenterSubHeaderToolbar extends StatelessWidget {
  const _CenterSubHeaderToolbar({
    required this.categoryName,
    required this.visibleCount,
    required this.activeCount,
    required this.outOfStockCount,
    required this.modifierItemCount,
    required this.dietaryFilter,
    required this.availabilityFilter,
    required this.onlyWithModifiers,
    required this.sortOption,
    required this.viewMode,
    required this.isBulkMode,
    required this.hasActiveFilters,
    required this.canEditMenu,
    required this.onSelectDietary,
    required this.onSelectStatus,
    required this.onChangeSort,
    required this.onResetFilters,
    required this.onToggleBulkMode,
    required this.onToggleViewMode,
  });

  final String categoryName;
  final int visibleCount;
  final int activeCount;
  final int outOfStockCount;
  final int modifierItemCount;
  final DietaryType? dietaryFilter;
  final MenuAvailabilityFilter availabilityFilter;
  final bool onlyWithModifiers;
  final MenuSortOption sortOption;
  final MenuViewMode viewMode;
  final bool isBulkMode;
  final bool hasActiveFilters;
  final bool canEditMenu;
  final ValueChanged<DietaryType?> onSelectDietary;
  final ValueChanged<_MenuStatusFilter> onSelectStatus;
  final ValueChanged<MenuSortOption> onChangeSort;
  final VoidCallback onResetFilters;
  final VoidCallback onToggleBulkMode;
  final ValueChanged<MenuViewMode> onToggleViewMode;

  _MenuStatusFilter get _currentStatus {
    if (onlyWithModifiers) return _MenuStatusFilter.withModifiers;
    return switch (availabilityFilter) {
      MenuAvailabilityFilter.active => _MenuStatusFilter.available,
      MenuAvailabilityFilter.outOfStock => _MenuStatusFilter.outOfStock,
      MenuAvailabilityFilter.all => _MenuStatusFilter.all,
    };
  }

  String _statusLabel(_MenuStatusFilter s) {
    return switch (s) {
      _MenuStatusFilter.all => 'All Status',
      _MenuStatusFilter.available => 'Available ($activeCount)',
      _MenuStatusFilter.outOfStock => 'Out of Stock ($outOfStockCount)',
      _MenuStatusFilter.withModifiers => 'With Modifiers ($modifierItemCount)',
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    final currentStatus = _currentStatus;
    final statusActive = currentStatus != _MenuStatusFilter.all;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Line 1: Category title + view/bulk actions
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.xs,
          children: [
            Text(
              '$categoryName ($visibleCount ${visibleCount == 1 ? 'Item' : 'Items'})',
              style: AppTextStyles.h3.copyWith(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: tokens.textPrimary,
                fontFeatures: AppTextStyles.tabular,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (canEditMenu) ...[
                  _ToolbarPillButton(
                    icon: LucideIcons.checkSquare,
                    label: 'Bulk Edit',
                    selected: isBulkMode,
                    onTap: onToggleBulkMode,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                ],
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: tokens.surfaceLowest,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _ViewIconPill(
                        icon: LucideIcons.layoutGrid,
                        tooltip: 'Grid view',
                        selected: viewMode == MenuViewMode.grid,
                        onTap: () => onToggleViewMode(MenuViewMode.grid),
                      ),
                      _ViewIconPill(
                        icon: LucideIcons.list,
                        tooltip: 'List view',
                        selected: viewMode == MenuViewMode.list,
                        onTap: () => onToggleViewMode(MenuViewMode.list),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        // Line 2: Calm filter strip (Dietary segmented + Status + Sort + Reset)
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: tokens.surfaceLowest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _DietaryPill(
                    label: 'All',
                    selected: dietaryFilter == null,
                    accentColor: tokens.primary,
                    onTap: () => onSelectDietary(null),
                  ),
                  for (final type in DietaryType.values)
                    _DietaryPill(
                      label: type.label,
                      selected: dietaryFilter == type,
                      dotColor: switch (type) {
                        DietaryType.veg => tokens.success,
                        DietaryType.nonVeg => tokens.danger,
                        DietaryType.egg => tokens.secondary,
                      },
                      accentColor: switch (type) {
                        DietaryType.veg => tokens.success,
                        DietaryType.nonVeg => tokens.danger,
                        DietaryType.egg => tokens.secondary,
                      },
                      onTap: () => onSelectDietary(
                        dietaryFilter == type ? null : type,
                      ),
                    ),
                ],
              ),
            ),

            // Status filter dropdown
            PopupMenuButton<_MenuStatusFilter>(
              tooltip: 'Filter by status',
              initialValue: currentStatus,
              position: PopupMenuPosition.under,
              color: tokens.surfaceCard,
              onSelected: onSelectStatus,
              itemBuilder: (context) => [
                for (final opt in _MenuStatusFilter.values)
                  PopupMenuItem<_MenuStatusFilter>(
                    value: opt,
                    child: Row(
                      children: [
                        SizedBox(
                          width: 18,
                          child: opt == currentStatus
                              ? Icon(
                                  LucideIcons.check,
                                  size: 14,
                                  color: tokens.primary,
                                )
                              : null,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _statusLabel(opt),
                          style: AppTextStyles.caption.copyWith(
                            color: opt == currentStatus
                                ? tokens.primary
                                : tokens.textPrimary,
                            fontWeight: opt == currentStatus
                                ? FontWeight.w600
                                : FontWeight.w400,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              child: Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 11),
                decoration: BoxDecoration(
                  color: statusActive ? tokens.primaryTint : tokens.surfaceCard,
                  borderRadius: AppRadius.pillBorder,
                  border: Border.all(
                    color: statusActive
                        ? tokens.primary.withValues(alpha: 0.32)
                        : tokens.border,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _statusLabel(currentStatus),
                      style: AppTextStyles.caption.copyWith(
                        color: statusActive
                            ? tokens.primary
                            : tokens.textPrimary,
                        fontWeight: FontWeight.w500,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      LucideIcons.chevronDown,
                      size: 13.5,
                      color: statusActive
                          ? tokens.primary
                          : tokens.textSecondary,
                    ),
                  ],
                ),
              ),
            ),

            // Sort dropdown pill
            Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 11),
              decoration: BoxDecoration(
                color: tokens.surfaceCard,
                borderRadius: AppRadius.pillBorder,
                border: Border.all(color: tokens.border),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<MenuSortOption>(
                  value: sortOption,
                  isDense: true,
                  icon: Icon(
                    LucideIcons.chevronDown,
                    size: 13.5,
                    color: tokens.textSecondary,
                  ),
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w500,
                  ),
                  dropdownColor: tokens.surfaceCard,
                  items: MenuSortOption.values
                      .map(
                        (opt) => DropdownMenuItem<MenuSortOption>(
                          value: opt,
                          child: Text('Sort: ${opt.label}'),
                        ),
                      )
                      .toList(),
                  onChanged: (next) {
                    if (next != null) onChangeSort(next);
                  },
                ),
              ),
            ),

            if (hasActiveFilters)
              InkWell(
                borderRadius: AppRadius.pillBorder,
                onTap: onResetFilters,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Text(
                    'Reset',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _DietaryPill extends StatelessWidget {
  const _DietaryPill({
    required this.label,
    required this.selected,
    required this.accentColor,
    required this.onTap,
    this.dotColor,
  });

  final String label;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    return PgAsyncInkWell(
      borderRadius: BorderRadius.circular(7),
      showProgressBar: false,
      onTap: onTap,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? (tokens.isDark ? tokens.surfaceElevated : tokens.surfaceCard)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: tokens.isDark ? 0.32 : 0.08,
                    ),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dotColor != null) ...[
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: AppTextStyles.caption.copyWith(
                fontSize: 12,
                color: selected ? tokens.textPrimary : tokens.textSecondary,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolbarPillButton extends StatelessWidget {
  const _ToolbarPillButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    return PgAsyncInkWell(
      borderRadius: AppRadius.pillBorder,
      showProgressBar: false,
      onTap: onTap,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? tokens.primaryTint : tokens.surfaceCard,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected
                ? tokens.primary.withValues(alpha: 0.35)
                : tokens.border,
          ),
          boxShadow: selected
              ? null
              : tokens.cardShadow(reducedMotion: PgMotion.reduced(context)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? tokens.primary : tokens.textSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: AppTextStyles.caption.copyWith(
                color: selected ? tokens.primary : tokens.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ViewIconPill extends StatelessWidget {
  const _ViewIconPill({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    return Tooltip(
      message: tooltip,
      child: PgAsyncInkWell(
        borderRadius: BorderRadius.circular(8),
        showProgressBar: false,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? (tokens.isDark ? tokens.surfaceElevated : tokens.surfaceCard)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            boxShadow: selected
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
          child: Icon(
            icon,
            size: 15,
            color: selected ? tokens.textPrimary : tokens.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _BulkMoveCategoryDialog extends StatefulWidget {
  const _BulkMoveCategoryDialog({
    required this.selectedCount,
    required this.categories,
  });

  final int selectedCount;
  final List<MenuCategory> categories;

  @override
  State<_BulkMoveCategoryDialog> createState() =>
      _BulkMoveCategoryDialogState();
}

class _BulkMoveCategoryDialogState extends State<_BulkMoveCategoryDialog> {
  late String _targetCategoryId;

  @override
  void initState() {
    super.initState();
    _targetCategoryId = widget.categories.first.id;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.14),
              borderRadius: AppRadius.controlBorder,
            ),
            alignment: Alignment.center,
            child: Icon(
              LucideIcons.folderInput,
              size: 18,
              color: colors.primary,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              'Move ${widget.selectedCount} Item${widget.selectedCount == 1 ? '' : 's'}',
              style: AppTextStyles.h2.copyWith(color: colors.onSurface),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: DropdownButtonFormField<String>(
          initialValue: _targetCategoryId,
          decoration: const InputDecoration(labelText: 'Destination Category'),
          items: widget.categories
              .map(
                (c) => DropdownMenuItem<String>(
                  value: c.id,
                  child: Text(c.name, overflow: TextOverflow.ellipsis),
                ),
              )
              .toList(),
          onChanged: (val) {
            if (val != null) setState(() => _targetCategoryId = val);
          },
        ),
      ),
      actions: [
        PgButton(
          label: 'Cancel',
          variant: PgButtonVariant.outline,
          onPressed: () => Navigator.of(context).pop(null),
        ),
        PgButton(
          label: 'Move Items',
          icon: LucideIcons.check,
          onPressed: () => Navigator.of(context).pop(_targetCategoryId),
        ),
      ],
    );
  }
}
