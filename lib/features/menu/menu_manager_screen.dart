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
import 'category_manager_dialog.dart';
import 'menu_item_dialog.dart';
import 'widgets/menu_bulk_action_bar.dart';
import 'widgets/menu_catalog_header.dart';
import 'widgets/menu_catalog_models.dart';
import 'widgets/menu_category_rail.dart';
import 'widgets/menu_item_bento_card.dart';
import 'widgets/menu_item_inspector.dart';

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

  void _toggleAvailabilityFilter(MenuAvailabilityFilter target) {
    setState(() {
      _availabilityFilter = _availabilityFilter == target
          ? MenuAvailabilityFilter.all
          : target;
    });
  }

  Future<void> _toggleStock(MenuItem item, bool nextValue) async {
    if (!_canEditMenu(ref.read(currentUserProvider))) return;
    final repo = ref.read(appDataProvider.notifier);
    try {
      await repo.upsertMenuItem(item.copyWith(isAvailable: nextValue));
      if (!repo.isClientMode) {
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
    } on LanMutationException catch (e) {
      if (!mounted) return;
      PgToast.error(context, e.message);
    }
  }

  Future<void> _toggleBestSeller(MenuItem item, bool nextValue) async {
    if (!_canEditMenu(ref.read(currentUserProvider))) return;
    final repo = ref.read(appDataProvider.notifier);
    try {
      await repo.upsertMenuItem(item.copyWith(isBestSeller: nextValue));
      if (!repo.isClientMode) {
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
    } on LanMutationException catch (e) {
      if (!mounted) return;
      PgToast.error(context, e.message);
    }
  }

  Future<void> _saveInlineInspectorEdits(MenuItem updated) async {
    if (!_canEditMenu(ref.read(currentUserProvider))) return;
    final repo = ref.read(appDataProvider.notifier);
    try {
      await repo.upsertMenuItem(updated);
      if (!repo.isClientMode) {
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
    } on LanMutationException catch (e) {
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
      id: 'itm-${_uuid.v4().substring(0, 8)}',
      name: '${item.name} (Copy)',
      sku: item.sku.isNotEmpty ? '${item.sku}-COPY' : '',
      sortOrder: maxSort + 1,
    );

    try {
      await repo.upsertMenuItem(cloned);
      if (!repo.isClientMode) {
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
    } on LanMutationException catch (e) {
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
        if (!repo.isClientMode) {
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
      if (!repo.isClientMode) {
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
    } on LanMutationException catch (e) {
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
      if (!repo.isClientMode) {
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
    } on LanMutationException catch (e) {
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
            modifierItemCount: modifierItemCount,
            categoryCount: categories.length,
            activeCategoryName: activeCategoryName,
            availabilityFilter: _availabilityFilter,
            onlyWithModifiers: _onlyWithModifiers,
            canEditMenu: canEditMenu,
            searchController: _searchCtrl,
            searchFocusNode: _searchFocus,
            onSearchChanged: (v) => setState(() => _searchQuery = v),
            onToggleAvailabilityFilter: _toggleAvailabilityFilter,
            onToggleModifiersFilter: () =>
                setState(() => _onlyWithModifiers = !_onlyWithModifiers),
            onAddItem: () => _openAddItemDialog(activeCategoryId),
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
            dietaryFilter: _dietaryFilter,
            sortOption: _sortOption,
            viewMode: _viewMode,
            isBulkMode: _isBulkMode,
            canEditMenu: canEditMenu,
            onSelectDietary: (d) => setState(() => _dietaryFilter = d),
            onChangeSort: (s) => setState(() => _sortOption = s),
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
          final railWidth = isWideDesktop ? 220.0 : 200.0;
          final inspectorWidth = 330.0;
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
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var c = 0; c < columns; c++) ...[
              Expanded(child: c < slice.length ? slice[c] : const SizedBox()),
              if (c < columns - 1) SizedBox(width: gap),
            ],
          ],
        ),
      );
      if (i + columns < cards.length) {
        rows.add(SizedBox(height: gap));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }
}

class _CenterSubHeaderToolbar extends StatelessWidget {
  const _CenterSubHeaderToolbar({
    required this.categoryName,
    required this.visibleCount,
    required this.dietaryFilter,
    required this.sortOption,
    required this.viewMode,
    required this.isBulkMode,
    required this.canEditMenu,
    required this.onSelectDietary,
    required this.onChangeSort,
    required this.onToggleBulkMode,
    required this.onToggleViewMode,
  });

  final String categoryName;
  final int visibleCount;
  final DietaryType? dietaryFilter;
  final MenuSortOption sortOption;
  final MenuViewMode viewMode;
  final bool isBulkMode;
  final bool canEditMenu;
  final ValueChanged<DietaryType?> onSelectDietary;
  final ValueChanged<MenuSortOption> onChangeSort;
  final VoidCallback onToggleBulkMode;
  final ValueChanged<MenuViewMode> onToggleViewMode;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.sm,
      children: [
        Text(
          '$categoryName ($visibleCount ${visibleCount == 1 ? 'Item' : 'Items'})',
          style: AppTextStyles.h3.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: colors.onSurface,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            // Dietary quick filter pills
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: AppRadius.pillBorder,
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _DietaryPill(
                    label: 'All',
                    selected: dietaryFilter == null,
                    accentColor: colors.primary,
                    onTap: () => onSelectDietary(null),
                  ),
                  for (final type in DietaryType.values)
                    _DietaryPill(
                      label: type.label,
                      selected: dietaryFilter == type,
                      leading: PgVegIndicator(dietaryType: type, size: 12),
                      accentColor: switch (type) {
                        DietaryType.veg => colors.primary,
                        DietaryType.nonVeg => colors.error,
                        DietaryType.egg => colors.secondary,
                      },
                      onTap: () => onSelectDietary(
                        dietaryFilter == type ? null : type,
                      ),
                    ),
                ],
              ),
            ),

            // Sort dropdown pill
            Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: AppRadius.pillBorder,
                border: Border.all(color: colors.outlineVariant),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<MenuSortOption>(
                  value: sortOption,
                  isDense: true,
                  icon: Icon(
                    LucideIcons.chevronDown,
                    size: 14,
                    color: colors.onSurfaceVariant,
                  ),
                  style: AppTextStyles.caption.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                  dropdownColor: colors.surfaceContainerHigh,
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

            // Bulk Edit toggle
            if (canEditMenu)
              _ToolbarPillButton(
                icon: LucideIcons.checkSquare,
                label: 'Bulk Edit',
                selected: isBulkMode,
                onTap: onToggleBulkMode,
              ),

            // Grid / List View toggle
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: AppRadius.pillBorder,
                border: Border.all(color: colors.outlineVariant),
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
    );
  }
}

class _DietaryPill extends StatelessWidget {
  const _DietaryPill({
    required this.label,
    required this.selected,
    required this.accentColor,
    required this.onTap,
    this.leading,
  });

  final String label;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PgAsyncInkWell(
      borderRadius: AppRadius.pillBorder,
      showProgressBar: false,
      onTap: onTap,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? accentColor.withValues(alpha: 0.14)
              : Colors.transparent,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected
                ? accentColor.withValues(alpha: 0.45)
                : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 5)],
            Text(
              label,
              style: AppTextStyles.caption.copyWith(
                fontSize: 12,
                color: selected ? accentColor : colors.onSurfaceVariant,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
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
    final colors = Theme.of(context).colorScheme;
    return PgAsyncInkWell(
      borderRadius: AppRadius.pillBorder,
      showProgressBar: false,
      onTap: onTap,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: selected
              ? colors.primary.withValues(alpha: 0.14)
              : colors.surfaceContainer,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected
                ? colors.primary.withValues(alpha: 0.50)
                : colors.outlineVariant,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? colors.primary : colors.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: AppTextStyles.caption.copyWith(
                color: selected ? colors.primary : colors.onSurface,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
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
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: PgAsyncInkWell(
        borderRadius: AppRadius.pillBorder,
        showProgressBar: false,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? colors.primary.withValues(alpha: 0.15)
                : Colors.transparent,
            borderRadius: AppRadius.pillBorder,
          ),
          child: Icon(
            icon,
            size: 15,
            color: selected ? colors.primary : colors.onSurfaceVariant,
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
