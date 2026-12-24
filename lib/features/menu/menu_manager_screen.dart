import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import 'category_manager_dialog.dart';
import 'menu_item_dialog.dart';

enum _AvailabilityFilter {
  all('All'),
  inStock('In Stock'),
  outOfStock('Out of Stock');

  const _AvailabilityFilter(this.label);
  final String label;
}

/// PlateGrid Menu & Category Manager with instant stock toggle syncing over LAN.
class MenuManagerScreen extends ConsumerStatefulWidget {
  const MenuManagerScreen({super.key});

  @override
  ConsumerState<MenuManagerScreen> createState() => _MenuManagerScreenState();
}

class _MenuManagerScreenState extends ConsumerState<MenuManagerScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  VoidCallback? _unregisterSearchShortcut;
  String _searchQuery = '';
  String _selectedCategoryId = 'all';
  DietaryType? _dietaryFilter;
  _AvailabilityFilter _availabilityFilter = _AvailabilityFilter.all;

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

  void _clearFilters() {
    _searchCtrl.clear();
    setState(() {
      _searchQuery = '';
      _selectedCategoryId = 'all';
      _dietaryFilter = null;
      _availabilityFilter = _AvailabilityFilter.all;
    });
  }

  bool _canEditMenu(UserAccount? user) {
    return user != null &&
        user.isActive &&
        (user.role == UserRole.admin || user.permissions.canEditMenu);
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
              'Marked "${item.name}" as ${nextValue ? "In Stock" : "Out of Stock"}.',
          metadata: {'itemId': item.id, 'isAvailable': nextValue},
        );
      }
      if (!mounted) return;
      PgToast.info(
        context,
        '"${item.name}" is now ${nextValue ? "In Stock" : "Out of Stock"}.',
        dedupeKey: 'menu_avail_${item.id}',
        duration: const Duration(seconds: 2),
      );
    } on LanMutationException catch (e) {
      if (!mounted) return;
      PgToast.error(context, e.message);
    }
  }

  Future<void> _confirmDeleteItem(MenuItem item) async {
    if (!_canEditMenu(ref.read(currentUserProvider))) return;
    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Delete Menu Item?',
      message:
          'Delete "${item.name}" from the catalog? Existing bills and KOTs will keep their item history.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    final repo = ref.read(appDataProvider.notifier);
    try {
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
    } on LanMutationException catch (e) {
      if (!mounted) return;
      PgToast.error(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = List<MenuCategory>.from(ref.watch(menuCategoriesProvider))
      ..sort((a, b) {
        final order = a.sortOrder.compareTo(b.sortOrder);
        return order != 0
            ? order
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final allItems = ref.watch(menuItemsProvider);
    final config = ref.watch(restaurantConfigProvider);
    final currentUser = ref.watch(currentUserProvider);
    final canEditMenu = _canEditMenu(currentUser);

    final catById = <String, MenuCategory>{for (final c in categories) c.id: c};
    final catItemCounts = <String, int>{};
    var availableCount = 0;
    for (final item in allItems) {
      catItemCounts[item.categoryId] = (catItemCounts[item.categoryId] ?? 0) + 1;
      if (item.isAvailable) availableCount++;
    }
    final outOfStockCount = allItems.length - availableCount;

    // Guard selected category if deleted externally.
    final activeCategoryId =
        (_selectedCategoryId == 'all' || catById.containsKey(_selectedCategoryId))
        ? _selectedCategoryId
        : 'all';

    final q = _searchQuery.trim().toLowerCase();
    final filtered = allItems.where((item) {
      if (activeCategoryId != 'all' && item.categoryId != activeCategoryId) {
        return false;
      }
      if (_dietaryFilter != null && item.dietaryType != _dietaryFilter) {
        return false;
      }
      if (_availabilityFilter == _AvailabilityFilter.inStock &&
          !item.isAvailable) {
        return false;
      }
      if (_availabilityFilter == _AvailabilityFilter.outOfStock &&
          item.isAvailable) {
        return false;
      }
      if (q.isNotEmpty) {
        final catName = catById[item.categoryId]?.name.toLowerCase() ?? '';
        return item.name.toLowerCase().contains(q) ||
            item.description.toLowerCase().contains(q) ||
            item.sku.toLowerCase().contains(q) ||
            catName.contains(q);
      }
      return true;
    }).toList()
      ..sort((a, b) {
        final orderA = catById[a.categoryId]?.sortOrder ?? 999;
        final orderB = catById[b.categoryId]?.sortOrder ?? 999;
        if (orderA != orderB) return orderA.compareTo(orderB);
        final itemOrder = a.sortOrder.compareTo(b.sortOrder);
        if (itemOrder != 0) return itemOrder;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    final tokens = context.pgTokens;

    return ColoredBox(
      color: tokens.canvas,
      child: PgContentContainer(
        maxWidth: 1440,
        padding: EdgeInsets.zero,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final pad = PgScreenMetrics.pagePaddingFor(constraints.maxWidth);
            final gap = PgScreenMetrics.gridGapFor(constraints.maxWidth);
            final innerWidth = (constraints.maxWidth - (pad.horizontal))
                .clamp(200.0, double.infinity);
            final kpiCols = PgScreenMetrics.kpiColumnsFor(innerWidth);
            final cardCols = PgScreenMetrics.columnsFor(
              innerWidth,
              minTileWidth: 260,
              minCols: 1,
              maxCols: 5,
              spacing: gap,
            );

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
                        _buildHeader(context, canEditMenu, activeCategoryId),
                        const SizedBox(height: AppSpacing.lg),
                        _buildKpiStrip(
                          context: context,
                          total: allItems.length,
                          available: availableCount,
                          outOfStock: outOfStockCount,
                          categoriesCount: categories.length,
                          columns: kpiCols,
                          gap: gap,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        _buildFilterCard(
                          context: context,
                          categories: categories,
                          catItemCounts: catItemCounts,
                          totalItemsCount: allItems.length,
                          activeCategoryId: activeCategoryId,
                          isPhone:
                              constraints.maxWidth < PgBreakpoints.tabletMin,
                        ),
                      ],
                    ),
                  ),
                ),
                if (filtered.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: pad,
                      child: PgEmptyState(
                        title: allItems.isEmpty
                            ? 'No menu items yet'
                            : 'No matching dishes',
                        message: allItems.isEmpty
                            ? 'Add your first dish to populate the POS and Customer QR menu.'
                            : 'Try adjusting your search, category, dietary, or availability filters.',
                        icon: LucideIcons.utensilsCrossed,
                        actionLabel: allItems.isEmpty
                            ? (canEditMenu ? 'Add First Item' : null)
                            : 'Clear Filters',
                        onAction: allItems.isEmpty
                            ? (canEditMenu
                                  ? () => MenuItemDialog.show(context)
                                  : null)
                            : _clearFilters,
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
                      child: _buildItemsGrid(
                        items: filtered,
                        catById: catById,
                        columns: cardCols,
                        gap: gap,
                        canEditMenu: canEditMenu,
                        currencySymbol: config.currencySymbol,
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

  Widget _buildHeader(
    BuildContext context,
    bool canEditMenu,
    String activeCategoryId,
  ) {
    final tokens = context.pgTokens;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.md,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Menu Manager',
                  style: AppTextStyles.h1.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
                if (!canEditMenu)
                  const PgBadge(
                    label: 'Read Only',
                    tone: PgBadgeTone.warning,
                    icon: LucideIcons.lock,
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Instant stock toggles sync live to Waiter POS and Customer QR tables.',
              style: AppTextStyles.body.copyWith(
                color: tokens.textSecondary,
              ),
            ),
          ],
        ),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            PgButton(
              label: 'Manage Categories',
              icon: LucideIcons.layers,
              variant: PgButtonVariant.outline,
              onPressed: () {
                CategoryManagerDialog.show(context);
              },
            ),
            if (canEditMenu)
              PgButton(
                label: 'Add Item',
                icon: LucideIcons.plus,
                onPressed: () {
                  MenuItemDialog.show(
                    context,
                    initialCategoryId: activeCategoryId == 'all'
                        ? null
                        : activeCategoryId,
                  );
                },
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildKpiStrip({
    required BuildContext context,
    required int total,
    required int available,
    required int outOfStock,
    required int categoriesCount,
    required int columns,
    required double gap,
  }) {
    final tokens = context.pgTokens;
    final tiles = <Widget>[
      PgStatTile(
        label: 'Total Items',
        value: total.toString(),
        subtitle: 'Catalog dishes',
        icon: LucideIcons.utensilsCrossed,
        accentColor: tokens.info,
      ),
      PgStatTile(
        label: 'Available',
        value: available.toString(),
        subtitle: 'Live on POS & QR',
        icon: LucideIcons.checkCircle2,
        accentColor: tokens.primary,
      ),
      PgStatTile(
        label: 'Out of Stock',
        value: outOfStock.toString(),
        subtitle: 'Paused from ordering',
        icon: LucideIcons.pauseCircle,
        accentColor: outOfStock > 0 ? tokens.danger : tokens.textMuted,
      ),
      PgStatTile(
        label: 'Categories',
        value: categoriesCount.toString(),
        subtitle: 'Menu sections',
        icon: LucideIcons.layers,
        accentColor: tokens.secondary,
      ),
    ];

    return _ResponsiveColumnGrid(
      columns: columns,
      spacing: gap,
      children: tiles,
    );
  }

  Widget _buildFilterCard({
    required BuildContext context,
    required List<MenuCategory> categories,
    required Map<String, int> catItemCounts,
    required int totalItemsCount,
    required String activeCategoryId,
    required bool isPhone,
  }) {
    final tokens = context.pgTokens;
    return PgCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.md,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: isPhone ? 0 : 220,
                  maxWidth: isPhone ? double.infinity : 380,
                ),
                child: PgSearchField(
                  controller: _searchCtrl,
                  focusNode: _searchFocus,
                  hintText: 'Search dish, description, SKU... (F4)',
                  onChanged: (v) => setState(() => _searchQuery = v),
                ),
              ),
              // Dietary filter chips
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  _FilterChipButton(
                    label: 'All',
                    selected: _dietaryFilter == null,
                    onTap: () => setState(() => _dietaryFilter = null),
                  ),
                  for (final type in DietaryType.values)
                    _FilterChipButton(
                      label: type.label,
                      selected: _dietaryFilter == type,
                      leading: PgVegIndicator(dietaryType: type, size: 13),
                      onTap: () => setState(
                        () => _dietaryFilter = _dietaryFilter == type ? null : type,
                      ),
                    ),
                ],
              ),
              // Availability filter chips
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: _AvailabilityFilter.values.map((f) {
                  return _FilterChipButton(
                    label: f.label,
                    selected: _availabilityFilter == f,
                    accentColor: switch (f) {
                      _AvailabilityFilter.all => tokens.primary,
                      _AvailabilityFilter.inStock => tokens.primary,
                      _AvailabilityFilter.outOfStock => tokens.danger,
                    },
                    onTap: () => setState(() => _availabilityFilter = f),
                  );
                }).toList(),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          const Divider(),
          const SizedBox(height: AppSpacing.md),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _CategoryTabChip(
                  label: 'All',
                  count: totalItemsCount,
                  selected: activeCategoryId == 'all',
                  onTap: () => setState(() => _selectedCategoryId = 'all'),
                ),
                for (final cat in categories) ...[
                  const SizedBox(width: AppSpacing.sm),
                  _CategoryTabChip(
                    label: cat.name,
                    count: catItemCounts[cat.id] ?? 0,
                    selected: activeCategoryId == cat.id,
                    muted: !cat.isActive,
                    onTap: () => setState(() => _selectedCategoryId = cat.id),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildItemsGrid({
    required List<MenuItem> items,
    required Map<String, MenuCategory> catById,
    required int columns,
    required double gap,
    required bool canEditMenu,
    required String currencySymbol,
  }) {
    final cards = items.map((item) {
      final categoryName = catById[item.categoryId]?.name ?? 'Uncategorized';
      return _MenuItemCard(
        item: item,
        categoryName: categoryName,
        canEditMenu: canEditMenu,
        currencySymbol: currencySymbol,
        onToggleStock: (val) => _toggleStock(item, val),
        onEdit: () => MenuItemDialog.show(context, existing: item),
        onDelete: () => _confirmDeleteItem(item),
      );
    }).toList();

    return _ResponsiveColumnGrid(
      columns: columns,
      spacing: gap,
      children: cards,
    );
  }
}

class _MenuItemCard extends StatelessWidget {
  const _MenuItemCard({
    required this.item,
    required this.categoryName,
    required this.canEditMenu,
    required this.currencySymbol,
    required this.onToggleStock,
    required this.onEdit,
    required this.onDelete,
  });

  final MenuItem item;
  final String categoryName;
  final bool canEditMenu;
  final String currencySymbol;
  final ValueChanged<bool> onToggleStock;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final isInStock = item.isAvailable;

    return PgCard(
      borderColor: isInStock
          ? tokens.hairlineBorder
          : tokens.danger.withValues(alpha: 0.40),
      backgroundColor: isInStock
          ? tokens.surfaceDefault
          : tokens.surfaceLow,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Top meta row
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: PgVegIndicator(dietaryType: item.dietaryType, size: 16),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedDefaultTextStyle(
                      duration: PgMotion.duration(context, PgMotion.fast),
                      style: AppTextStyles.h3.copyWith(
                        color: isInStock
                            ? tokens.textPrimary
                            : tokens.textMuted,
                        decoration: isInStock
                            ? TextDecoration.none
                            : TextDecoration.lineThrough,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      child: Text(item.name),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        PgBadge(label: categoryName, tone: PgBadgeTone.neutral),
                        if (item.isBestSeller)
                          const PgBadge(
                            label: 'Best Seller',
                            tone: PgBadgeTone.brand,
                            icon: LucideIcons.sparkles,
                          ),
                        if (item.sku.isNotEmpty)
                          PgBadge(
                            label: item.sku,
                            tone: PgBadgeTone.neutral,
                            monospace: true,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (item.description.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              item.description,
              style: AppTextStyles.caption.copyWith(
                color: tokens.textSecondary,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: AppSpacing.md),

          // Price + metadata strip
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    PgFormatters.inr(
                      item.price,
                      symbol: currencySymbol,
                      trimZeroDecimals: true,
                    ),
                    style: AppTextStyles.monoMedium.copyWith(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    '+${item.gstPercent.toStringAsFixed(item.gstPercent % 1 == 0 ? 0 : 1)}% GST',
                    style: AppTextStyles.monoSmall.copyWith(
                      color: tokens.textMuted,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  PgBadge(
                    label: '${item.prepTimeMinutes}m',
                    icon: LucideIcons.clock,
                    monospace: true,
                  ),
                  if (item.variants.isNotEmpty)
                    PgBadge(
                      label: '${item.variants.length} var',
                      tone: PgBadgeTone.neutral,
                      monospace: true,
                    ),
                  if (item.addOns.isNotEmpty)
                    PgBadge(
                      label: '+${item.addOns.length} add',
                      tone: PgBadgeTone.neutral,
                      monospace: true,
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          const Divider(),
          const SizedBox(height: AppSpacing.xs),

          // Instant Stock toggle + edit actions
          LayoutBuilder(
            builder: (context, actionConstraints) {
              final tight = actionConstraints.maxWidth < 250;
              final statusGroup = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PgAsyncSwitch(
                    value: isInStock,
                    onChanged: canEditMenu ? onToggleStock : null,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: PgBadge(
                      label: isInStock ? 'In Stock' : 'Out of Stock',
                      tone: isInStock
                          ? PgBadgeTone.success
                          : PgBadgeTone.danger,
                      showDot: true,
                    ),
                  ),
                ],
              );

              final actionButtons = canEditMenu
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PgAsyncIconButton(
                          tooltip: 'Edit ${item.name}',
                          showSuccessFeedback: false,
                          onPressed: () {
                            onEdit();
                          },
                          icon: Icon(
                            LucideIcons.pencil,
                            size: 17,
                            color: tokens.textSecondary,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: AppSpacing.minTouchTarget,
                            minHeight: AppSpacing.minTouchTarget,
                          ),
                        ),
                        PgAsyncIconButton(
                          tooltip: 'Delete ${item.name}',
                          onPressed: () {
                            onDelete();
                          },
                          icon: Icon(
                            LucideIcons.trash2,
                            size: 17,
                            color: tokens.danger,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: AppSpacing.minTouchTarget,
                            minHeight: AppSpacing.minTouchTarget,
                          ),
                        ),
                      ],
                    )
                  : const SizedBox.shrink();

              if (tight && canEditMenu) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    statusGroup,
                    Align(
                      alignment: Alignment.centerRight,
                      child: actionButtons,
                    ),
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: statusGroup),
                  if (canEditMenu) actionButtons,
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

Color _menuChipContrastInk(Color bg, PgDesignTokens tokens) {
  return bg.computeLuminance() > 0.179
      ? tokens.onPrimary
      : const Color(0xFFFFFFFF);
}

class _FilterChipButton extends StatelessWidget {
  const _FilterChipButton({
    required this.label,
    required this.selected,
    required this.onTap,
    this.leading,
    this.accentColor,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final active = accentColor ?? tokens.primary;
    final selectedInk = _menuChipContrastInk(active, tokens);
    return PgAsyncInkWell(
      borderRadius: AppRadius.pillBorder,
      showProgressBar: false,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: selected ? active : tokens.surfaceHigh,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected ? active : tokens.hairlineBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 6)],
            Text(
              label,
              style: AppTextStyles.caption.copyWith(
                color: selected ? selectedInk : tokens.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryTabChip extends StatelessWidget {
  const _CategoryTabChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.muted = false,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PgAsyncInkWell(
      borderRadius: AppRadius.pillBorder,
      showProgressBar: false,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: selected ? tokens.primary : tokens.surfaceHigh,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected ? tokens.primary : tokens.hairlineBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              muted ? '$label (Hidden)' : label,
              style: AppTextStyles.bodyMedium.copyWith(
                color: selected
                    ? tokens.onPrimary
                    : (muted ? tokens.textMuted : tokens.textPrimary),
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: selected
                    ? tokens.onPrimary.withValues(alpha: 0.18)
                    : tokens.surfaceHighest,
                borderRadius: AppRadius.pillBorder,
              ),
              child: Text(
                count.toString(),
                style: AppTextStyles.monoSmall.copyWith(
                  color: selected ? tokens.onPrimary : tokens.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResponsiveColumnGrid extends StatelessWidget {
  const _ResponsiveColumnGrid({
    required this.columns,
    required this.spacing,
    required this.children,
  });

  final int columns;
  final double spacing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (columns <= 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            children[i],
            if (i < children.length - 1) SizedBox(height: spacing),
          ],
        ],
      );
    }

    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += columns) {
      final slice = children.sublist(
        i,
        (i + columns) > children.length ? children.length : i + columns,
      );
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var c = 0; c < columns; c++) ...[
              Expanded(child: c < slice.length ? slice[c] : const SizedBox()),
              if (c < columns - 1) SizedBox(width: spacing),
            ],
          ],
        ),
      );
      if (i + columns < children.length) {
        rows.add(SizedBox(height: spacing));
      }
    }
    return Column(children: rows);
  }
}
