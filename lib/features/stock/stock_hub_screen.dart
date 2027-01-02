import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/navigation/app_router.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import '../settings/widgets/apple_settings_kit.dart';
import 'widgets/stock_adjust_dialog.dart';
import 'widgets/stock_bulk_count_dialog.dart';
import 'widgets/stock_inspector_panel.dart';
import 'widgets/stock_item_form_dialog.dart';
import 'widgets/stock_ui_kit.dart';

enum _StockSortMode {
  urgency('Urgency (Low First)'),
  name('Name (A–Z)'),
  valuation('Highest Valuation'),
  quantity('Lowest Quantity');

  const _StockSortMode(this.label);
  final String label;
}

/// Full Apple HIG Stock & Inventory Management Hub (`/stock`).
///
/// Features KPI Bento cards, instant `+` / `−` steppers on every SKU, category
/// & health filtering, desktop master-detail Inspector pane, Bulk Stock In/Out,
/// Restock Planner shortcut, Movement Ledger shortcut, and CSV export.
class StockHubScreen extends ConsumerStatefulWidget {
  const StockHubScreen({super.key, this.onNavigate});

  final void Function(String route)? onNavigate;

  @override
  ConsumerState<StockHubScreen> createState() => _StockHubScreenState();
}

class _StockHubScreenState extends ConsumerState<StockHubScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  StockHealthStatus? _statusFilter;
  String? _categoryFilter;
  _StockSortMode _sortMode = _StockSortMode.urgency;
  bool _gridView = false;
  String? _selectedItemId;
  final Set<String> _busyItemIds = <String>{};

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _go(String route) {
    final cb = widget.onNavigate;
    if (cb != null) {
      cb(route);
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(route);
    }
  }

  Future<void> _quickAdjust(StockItem item, double delta) async {
    if (_busyItemIds.contains(item.id)) return;
    if (item.currentQty + delta < -0.0005) {
      PgToast.warning(
        context,
        'Cannot subtract below 0 (${item.formattedQty} left)',
      );
      return;
    }
    setState(() => _busyItemIds.add(item.id));
    try {
      await ref
          .read(appDataProvider.notifier)
          .adjustStockQuantity(
            stockItemId: item.id,
            delta: delta,
            type: delta > 0
                ? StockMovementType.stockIn
                : StockMovementType.stockOut,
            reason: delta > 0
                ? 'Quick +1 Stock In'
                : 'Quick −1 Kitchen Usage',
          );
      if (mounted) {
        PgToast.success(
          context,
          '${item.name}: ${delta > 0 ? '+' : '−'}${item.unit.formatQty(delta.abs())}',
          dedupeKey: 'hub_quick_${item.id}',
        );
      }
    } catch (e) {
      if (mounted) PgToast.error(context, e.toString());
    } finally {
      if (mounted) setState(() => _busyItemIds.remove(item.id));
    }
  }

  Future<void> _exportStockCsv(List<StockItem> items) async {
    const headers = <String>[
      'SKU',
      'Name',
      'Category',
      'Status',
      'Current Qty',
      'Unit',
      'Min Alert',
      'Par Level',
      'Unit Cost',
      'Total Valuation',
      'Storage Location',
      'Supplier',
    ];
    final rows = items
        .map(
          (i) => <Object?>[
            i.sku,
            i.name,
            i.category,
            i.healthStatus.label,
            i.currentQty,
            i.unit.shortLabel,
            i.minThreshold,
            i.parLevel,
            i.unitCost,
            i.totalValue,
            i.storageLocation,
            i.supplierName,
          ],
        )
        .toList(growable: false);
    final csv = CsvJsonUtils.toCsv(headers, rows);
    await Clipboard.setData(ClipboardData(text: csv));
    if (mounted) {
      PgToast.success(
        context,
        'Copied ${items.length} inventory SKUs as CSV to clipboard',
      );
    }
  }

  void _openInspectorSheet(StockItem item) {
    showPgBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.88,
          ),
          child: StockInspectorPanel(
            item: item,
            embeddedInSheet: true,
            onOpenHistory: () {
              Navigator.of(ctx).pop();
              _go(AppRoutes.stockHistory);
            },
            onDeleted: () => Navigator.of(ctx).pop(),
          ),
        ),
      ),
    );
  }

  List<StockItem> _filterAndSort(List<StockItem> all) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final active = all.where((i) {
      if (!i.isActive) return false;
      if (_statusFilter != null && i.healthStatus != _statusFilter) {
        return false;
      }
      if (_categoryFilter != null && i.category != _categoryFilter) {
        return false;
      }
      if (q.isNotEmpty) {
        final match =
            i.name.toLowerCase().contains(q) ||
            i.sku.toLowerCase().contains(q) ||
            i.category.toLowerCase().contains(q) ||
            i.supplierName.toLowerCase().contains(q) ||
            i.storageLocation.toLowerCase().contains(q);
        if (!match) return false;
      }
      return true;
    }).toList();

    active.sort((a, b) {
      switch (_sortMode) {
        case _StockSortMode.urgency:
          final sa = a.healthStatus.index;
          final sb = b.healthStatus.index;
          if (sa != sb) return sa.compareTo(sb);
          final fr = a.fillRatio.compareTo(b.fillRatio);
          if (fr != 0) return fr;
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case _StockSortMode.name:
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case _StockSortMode.valuation:
          return b.totalValue.compareTo(a.totalValue);
        case _StockSortMode.quantity:
          return a.currentQty.compareTo(b.currentQty);
      }
    });
    return active;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final currency = state.config.currencySymbol;
    final allActive = state.stockItems.where((i) => i.isActive).toList();
    final filtered = _filterAndSort(state.stockItems);

    final outCount = state.outOfStockCount;
    final lowCount = state.lowStockCount;
    final inStockCount = allActive
        .where((i) => i.healthStatus == StockHealthStatus.inStock)
        .length;
    final totalValuation = state.totalStockValuation;

    final categories = <String>{
      for (final i in allActive) i.category,
    }.toList()..sort();

    final selectedItem = _selectedItemId != null
        ? (filtered.where((i) => i.id == _selectedItemId).firstOrNull ??
              (filtered.isNotEmpty ? filtered.first : null))
        : (filtered.isNotEmpty ? filtered.first : null);

    return ColoredBox(
      key: const Key('stock_hub_screen'),
      color: tokens.canvas,
      child: SingleChildScrollView(
        child: PgContentContainer(
          maxWidth: 1440,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final showInspectorSide = w >= 1100;
              final compact = w < 680;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Apple Hero Card
                  AppleSettingsHeroCard(
                    icon: LucideIcons.package,
                    accentColor: const Color(0xFF007AFF),
                    title: 'Stock & Inventory',
                    subtitle:
                        'Live kitchen stockroom, instant + / − adjustments, low-stock alerts, valuation & supplier restock planning.',
                    badges: [
                      _HeroBadge(
                        label: '${allActive.length} SKUs',
                        color: tokens.primary,
                      ),
                      if (outCount > 0)
                        _HeroBadge(
                          label: '$outCount Out of Stock',
                          color: tokens.danger,
                        ),
                      if (lowCount > 0)
                        _HeroBadge(
                          label: '$lowCount Low Stock',
                          color: const Color(0xFFD97706),
                        ),
                      if (outCount == 0 && lowCount == 0 && allActive.isNotEmpty)
                        _HeroBadge(
                          label: 'All Healthy',
                          color: tokens.success,
                        ),
                    ],
                    actions: [
                      PgButton(
                        key: const Key('stock_add_item_btn'),
                        label: 'Add Item',
                        icon: LucideIcons.plus,
                        onPressed: () async {
                          final created = await StockItemFormDialog.show(
                            context,
                          );
                          if (created != null && context.mounted) {
                            setState(() => _selectedItemId = created.id);
                            PgToast.success(
                              context,
                              'Added ${created.name} (${created.formattedQty})',
                            );
                          }
                        },
                      ),
                      PgButton(
                        key: const Key('stock_bulk_btn'),
                        label: 'Bulk + / −',
                        icon: LucideIcons.layers,
                        variant: PgButtonVariant.outline,
                        onPressed: () async {
                          final count = await StockBulkCountDialog.show(
                            context,
                          );
                          if (count != null && count > 0 && context.mounted) {
                            PgToast.success(
                              context,
                              'Applied $count stock adjustment${count == 1 ? '' : 's'}',
                            );
                          }
                        },
                      ),
                      PgButton(
                        key: const Key('stock_restock_planner_btn'),
                        label: 'Restock Planner',
                        icon: LucideIcons.truck,
                        variant: PgButtonVariant.outline,
                        onPressed: () => _go(AppRoutes.stockRestock),
                      ),
                      PgButton(
                        key: const Key('stock_history_btn'),
                        label: 'Ledger',
                        icon: LucideIcons.history,
                        variant: PgButtonVariant.outline,
                        onPressed: () => _go(AppRoutes.stockHistory),
                      ),
                      PgButton(
                        label: 'CSV',
                        icon: LucideIcons.download,
                        variant: PgButtonVariant.ghost,
                        onPressed: allActive.isEmpty
                            ? null
                            : () => _exportStockCsv(filtered),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // 4 Interactive Apple KPI Bento Cards
                  _buildKpiStrip(
                    tokens: tokens,
                    width: w,
                    currency: currency,
                    totalValuation: totalValuation,
                    totalSkus: allActive.length,
                    inStockCount: inStockCount,
                    lowCount: lowCount,
                    outCount: outCount,
                  ),
                  const SizedBox(height: 16),

                  // Filter, Search & Sort Control Bar
                  Container(
                    padding: EdgeInsets.all(compact ? 12 : 14),
                    decoration: BoxDecoration(
                      color: tokens.surfaceCard,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: tokens.hairlineBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SizedBox(
                              width: compact ? w - 48 : 270,
                              child: TextField(
                                key: const Key('stock_search_field'),
                                controller: _searchCtrl,
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  isDense: true,
                                  hintText:
                                      'Search item, SKU, supplier, rack...',
                                  prefixIcon: const Icon(
                                    LucideIcons.search,
                                    size: 15,
                                  ),
                                  suffixIcon: _searchCtrl.text.isNotEmpty
                                      ? IconButton(
                                          icon: const Icon(
                                            LucideIcons.x,
                                            size: 14,
                                          ),
                                          onPressed: () {
                                            _searchCtrl.clear();
                                            setState(() {});
                                          },
                                        )
                                      : null,
                                ),
                              ),
                            ),
                            // Status Filter Pills
                            _StatusFilterPill(
                              label: 'All (${allActive.length})',
                              selected: _statusFilter == null,
                              color: tokens.primary,
                              onTap: () =>
                                  setState(() => _statusFilter = null),
                            ),
                            _StatusFilterPill(
                              label: 'In Stock ($inStockCount)',
                              selected:
                                  _statusFilter == StockHealthStatus.inStock,
                              color: tokens.success,
                              onTap: () => setState(
                                () => _statusFilter =
                                    _statusFilter == StockHealthStatus.inStock
                                    ? null
                                    : StockHealthStatus.inStock,
                              ),
                            ),
                            _StatusFilterPill(
                              label: 'Low ($lowCount)',
                              selected:
                                  _statusFilter == StockHealthStatus.lowStock,
                              color: const Color(0xFFD97706),
                              onTap: () => setState(
                                () => _statusFilter =
                                    _statusFilter == StockHealthStatus.lowStock
                                    ? null
                                    : StockHealthStatus.lowStock,
                              ),
                            ),
                            _StatusFilterPill(
                              label: 'Out ($outCount)',
                              selected:
                                  _statusFilter == StockHealthStatus.outOfStock,
                              color: tokens.danger,
                              onTap: () => setState(
                                () => _statusFilter =
                                    _statusFilter ==
                                        StockHealthStatus.outOfStock
                                    ? null
                                    : StockHealthStatus.outOfStock,
                              ),
                            ),
                            // Sort Dropdown
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.surfaceLowest,
                                borderRadius: AppRadius.pillBorder,
                                border: Border.all(
                                  color: tokens.hairlineBorder,
                                ),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<_StockSortMode>(
                                  value: _sortMode,
                                  isDense: true,
                                  dropdownColor: tokens.surfaceCard,
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.textPrimary,
                                  ),
                                  items: [
                                    for (final m in _StockSortMode.values)
                                      DropdownMenuItem(
                                        value: m,
                                        child: Text(m.label),
                                      ),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() => _sortMode = v);
                                    }
                                  },
                                ),
                              ),
                            ),
                            // View Toggle
                            Container(
                              decoration: BoxDecoration(
                                color: tokens.surfaceLowest,
                                borderRadius: AppRadius.pillBorder,
                                border: Border.all(
                                  color: tokens.hairlineBorder,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'List View',
                                    constraints: const BoxConstraints.tightFor(
                                      width: 34,
                                      height: 32,
                                    ),
                                    padding: EdgeInsets.zero,
                                    icon: Icon(
                                      LucideIcons.list,
                                      size: 15,
                                      color: !_gridView
                                          ? tokens.primary
                                          : tokens.textMuted,
                                    ),
                                    onPressed: () =>
                                        setState(() => _gridView = false),
                                  ),
                                  IconButton(
                                    tooltip: 'Card Grid View',
                                    constraints: const BoxConstraints.tightFor(
                                      width: 34,
                                      height: 32,
                                    ),
                                    padding: EdgeInsets.zero,
                                    icon: Icon(
                                      LucideIcons.layoutGrid,
                                      size: 15,
                                      color: _gridView
                                          ? tokens.primary
                                          : tokens.textMuted,
                                    ),
                                    onPressed: () =>
                                        setState(() => _gridView = true),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (categories.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                _CategoryChip(
                                  label: 'All Categories',
                                  selected: _categoryFilter == null,
                                  accent: tokens.primary,
                                  onTap: () =>
                                      setState(() => _categoryFilter = null),
                                ),
                                const SizedBox(width: 6),
                                for (final cat in categories) ...[
                                  _CategoryChip(
                                    label: cat,
                                    selected: _categoryFilter == cat,
                                    accent: StockUiKit.categoryAccent(cat),
                                    onTap: () => setState(
                                      () => _categoryFilter =
                                          _categoryFilter == cat ? null : cat,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Master-Detail Inventory Workspace
                  if (filtered.isEmpty)
                    _buildEmptyState(tokens, allActive.isEmpty)
                  else if (showInspectorSide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _buildItemsSurface(
                            items: filtered,
                            selectedId: selectedItem?.id,
                            currency: currency,
                            compact: false,
                            openSheetOnTap: false,
                          ),
                        ),
                        const SizedBox(width: 16),
                        SizedBox(
                          width: 376,
                          child: selectedItem != null
                              ? StockInspectorPanel(
                                  item: selectedItem,
                                  onOpenHistory: () =>
                                      _go(AppRoutes.stockHistory),
                                  onDeleted: () =>
                                      setState(() => _selectedItemId = null),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    )
                  else
                    _buildItemsSurface(
                      items: filtered,
                      selectedId: selectedItem?.id,
                      currency: currency,
                      compact: compact,
                      openSheetOnTap: true,
                    ),
                  const SizedBox(height: 24),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildKpiStrip({
    required PgDesignTokens tokens,
    required double width,
    required String currency,
    required double totalValuation,
    required int totalSkus,
    required int inStockCount,
    required int lowCount,
    required int outCount,
  }) {
    final cols = width >= 920 ? 4 : 2;
    const gap = 12.0;
    final cardW = (width - gap * (cols - 1)) / cols;

    return Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [
        _StockKpiCard(
          width: cardW,
          title: 'Inventory Value',
          value: PgFormatters.inr(
            totalValuation,
            symbol: currency,
            trimZeroDecimals: true,
          ),
          subtitle: '$totalSkus active tracked SKUs',
          icon: LucideIcons.indianRupee,
          accent: const Color(0xFF007AFF),
          selected: _statusFilter == null,
          onTap: () => setState(() => _statusFilter = null),
        ),
        _StockKpiCard(
          width: cardW,
          title: 'Healthy In Stock',
          value: '$inStockCount',
          subtitle: 'Above minimum alert threshold',
          icon: LucideIcons.packageCheck,
          accent: tokens.success,
          selected: _statusFilter == StockHealthStatus.inStock,
          onTap: () => setState(
            () => _statusFilter =
                _statusFilter == StockHealthStatus.inStock
                ? null
                : StockHealthStatus.inStock,
          ),
        ),
        _StockKpiCard(
          width: cardW,
          title: 'Low Stock Alerts',
          value: '$lowCount',
          subtitle: lowCount > 0 ? 'Reorder soon to hit par' : 'No low alerts',
          icon: LucideIcons.alertTriangle,
          accent: const Color(0xFFD97706),
          selected: _statusFilter == StockHealthStatus.lowStock,
          onTap: () => setState(
            () => _statusFilter =
                _statusFilter == StockHealthStatus.lowStock
                ? null
                : StockHealthStatus.lowStock,
          ),
        ),
        _StockKpiCard(
          width: cardW,
          title: 'Out of Stock',
          value: '$outCount',
          subtitle: outCount > 0
              ? 'Immediate restock required'
              : 'Zero stockouts today',
          icon: LucideIcons.packageX,
          accent: tokens.danger,
          selected: _statusFilter == StockHealthStatus.outOfStock,
          onTap: () => setState(
            () => _statusFilter =
                _statusFilter == StockHealthStatus.outOfStock
                ? null
                : StockHealthStatus.outOfStock,
          ),
        ),
      ],
    );
  }

  Widget _buildItemsSurface({
    required List<StockItem> items,
    required String? selectedId,
    required String currency,
    required bool compact,
    required bool openSheetOnTap,
  }) {
    final tokens = context.pgTokens;
    if (_gridView) {
      return LayoutBuilder(
        builder: (ctx, c) {
          final cols = c.maxWidth >= 740 ? 2 : 1;
          const gap = 12.0;
          final cardW = (c.maxWidth - gap * (cols - 1)) / cols;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final item in items)
                SizedBox(
                  width: cardW,
                  child: _StockSkuCard(
                    item: item,
                    currency: currency,
                    selected: !openSheetOnTap && item.id == selectedId,
                    busy: _busyItemIds.contains(item.id),
                    onTap: () {
                      setState(() => _selectedItemId = item.id);
                      if (openSheetOnTap) _openInspectorSheet(item);
                    },
                    onQuickMinus: () => _quickAdjust(item, -1),
                    onQuickPlus: () => _quickAdjust(item, 1),
                    onOpenAdjust: () => StockAdjustDialog.show(
                      context,
                      item: item,
                      initialAddition: item.isOutOfStock || item.isLowStock,
                    ),
                  ),
                ),
            ],
          );
        },
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) Divider(height: 1, color: tokens.hairlineBorder),
            _StockSkuRow(
              item: items[i],
              currency: currency,
              compact: compact,
              selected: !openSheetOnTap && items[i].id == selectedId,
              busy: _busyItemIds.contains(items[i].id),
              onTap: () {
                setState(() => _selectedItemId = items[i].id);
                if (openSheetOnTap) _openInspectorSheet(items[i]);
              },
              onQuickMinus: () => _quickAdjust(items[i], -1),
              onQuickPlus: () => _quickAdjust(items[i], 1),
              onOpenAdjust: () => StockAdjustDialog.show(
                context,
                item: items[i],
                initialAddition: items[i].isOutOfStock || items[i].isLowStock,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyState(PgDesignTokens tokens, bool completelyEmpty) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 46),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(22),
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
              borderRadius: BorderRadius.circular(16),
            ),
            alignment: Alignment.center,
            child: Icon(LucideIcons.package, size: 26, color: tokens.primary),
          ),
          const SizedBox(height: 14),
          Text(
            completelyEmpty
                ? 'Your Stockroom is Empty'
                : 'No Stock Items Match These Filters',
            style: AppTextStyles.h3.copyWith(
              color: tokens.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            completelyEmpty
                ? 'Add your first ingredient, beverage, or packaging SKU to start tracking live quantities.'
                : 'Clear search or status filters to view all tracked inventory items.',
            textAlign: TextAlign.center,
            style: AppTextStyles.body.copyWith(color: tokens.textSecondary),
          ),
          const SizedBox(height: 16),
          if (completelyEmpty)
            PgButton(
              label: 'Add First Stock Item',
              icon: LucideIcons.plus,
              onPressed: () => StockItemFormDialog.show(context),
            )
          else
            PgButton(
              label: 'Reset Filters',
              variant: PgButtonVariant.outline,
              onPressed: () => setState(() {
                _searchCtrl.clear();
                _statusFilter = null;
                _categoryFilter = null;
              }),
            ),
        ],
      ),
    );
  }
}

class _HeroBadge extends StatelessWidget {
  const _HeroBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: tokens.isDark ? 0.22 : 0.12),
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: color.withValues(alpha: 0.34)),
      ),
      child: Text(
        label,
        style: AppTextStyles.caption.copyWith(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: color,
          fontFeatures: AppTextStyles.tabular,
        ),
      ),
    );
  }
}

class _StockKpiCard extends StatelessWidget {
  const _StockKpiCard({
    required this.width,
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.selected,
    required this.onTap,
  });

  final double width;
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return SizedBox(
      width: width,
      child: PgPressable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: AnimatedContainer(
          duration: PgMotion.duration(
            context,
            const Duration(milliseconds: 160),
          ),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: tokens.surfaceCard,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? accent : tokens.hairlineBorder,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: accent.withValues(
                        alpha: tokens.isDark ? 0.22 : 0.12,
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Icon(icon, size: 17, color: accent),
                  ),
                  const Spacer(),
                  if (selected)
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.display.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: tokens.textPrimary,
                  letterSpacing: -0.5,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(
                  fontSize: 11,
                  color: tokens.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusFilterPill extends StatelessWidget {
  const _StatusFilterPill({
    required this.label,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.pillBorder,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, const Duration(milliseconds: 140)),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: tokens.isDark ? 0.24 : 0.14)
              : tokens.surfaceLowest,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected
                ? color.withValues(alpha: 0.48)
                : tokens.hairlineBorder,
          ),
        ),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? color : tokens.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.pillBorder,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: tokens.isDark ? 0.22 : 0.12)
              : tokens.surfaceLow,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: 0.45)
                : tokens.hairlineBorder,
          ),
        ),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? accent : tokens.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _StockSkuRow extends StatelessWidget {
  const _StockSkuRow({
    required this.item,
    required this.currency,
    required this.compact,
    required this.selected,
    required this.busy,
    required this.onTap,
    required this.onQuickMinus,
    required this.onQuickPlus,
    required this.onOpenAdjust,
  });

  final StockItem item;
  final String currency;
  final bool compact;
  final bool selected;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onQuickMinus;
  final VoidCallback onQuickPlus;
  final VoidCallback onOpenAdjust;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final statusCol = StockUiKit.statusColor(item.healthStatus, tokens);
    final catCol = StockUiKit.categoryAccent(item.category);

    return Material(
      color: selected
          ? tokens.primary.withValues(alpha: tokens.isDark ? 0.14 : 0.06)
          : Colors.transparent,
      child: InkWell(
        key: Key('stock_row_${item.id}'),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 16,
            vertical: 12,
          ),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _CatBadge(category: item.category, color: catCol),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: tokens.textPrimary,
                                ),
                              ),
                              Text(
                                '${item.category} · ${item.storageLocation}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 11,
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        _StatusPill(
                          label: item.healthStatus.label,
                          color: statusCol,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    StockLevelBar(
                      ratio: item.fillRatio,
                      color: statusCol,
                      height: 6,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${item.formattedQty} / ${item.formattedPar} · ${PgFormatters.inr(item.totalValue, symbol: currency, trimZeroDecimals: true)}',
                            style: AppTextStyles.caption.copyWith(
                              fontWeight: FontWeight.w700,
                              color: tokens.textPrimary,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                        ),
                        StockQuickStepButton(
                          key: Key('stock_minus_${item.id}'),
                          icon: LucideIcons.minus,
                          color: const Color(0xFFD97706),
                          tooltip: '−1 ${item.unit.shortLabel}',
                          disabled: busy || item.currentQty < 1,
                          onTap: onQuickMinus,
                        ),
                        const SizedBox(width: 6),
                        StockQuickStepButton(
                          key: Key('stock_plus_${item.id}'),
                          icon: LucideIcons.plus,
                          color: tokens.success,
                          tooltip: '+1 ${item.unit.shortLabel}',
                          disabled: busy,
                          onTap: onQuickPlus,
                        ),
                        const SizedBox(width: 6),
                        PgButton(
                          label: 'Adjust',
                          compact: true,
                          variant: PgButtonVariant.outline,
                          onPressed: onOpenAdjust,
                        ),
                      ],
                    ),
                  ],
                )
              : Row(
                  children: [
                    _CatBadge(category: item.category, color: catCol),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 42,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  item.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              _StatusPill(
                                label: item.healthStatus.label,
                                color: statusCol,
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${item.sku.isNotEmpty ? '${item.sku} · ' : ''}${item.category} · ${item.storageLocation}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11.5,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      flex: 28,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                item.formattedQty,
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: statusCol,
                                  fontFeatures: AppTextStyles.tabular,
                                ),
                              ),
                              Text(
                                'Par ${item.formattedPar}',
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 11,
                                  color: tokens.textMuted,
                                  fontFeatures: AppTextStyles.tabular,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          StockLevelBar(
                            ratio: item.fillRatio,
                            color: statusCol,
                            height: 6,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    SizedBox(
                      width: 84,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            PgFormatters.inr(
                              item.totalValue,
                              symbol: currency,
                              trimZeroDecimals: true,
                            ),
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.textPrimary,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                          Text(
                            '${PgFormatters.inr(item.unitCost, symbol: currency, trimZeroDecimals: true)}/${item.unit.shortLabel}',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 10.5,
                              color: tokens.textMuted,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    StockQuickStepButton(
                      key: Key('stock_minus_${item.id}'),
                      icon: LucideIcons.minus,
                      color: const Color(0xFFD97706),
                      tooltip: '−1 ${item.unit.shortLabel}',
                      disabled: busy || item.currentQty < 1,
                      onTap: onQuickMinus,
                    ),
                    const SizedBox(width: 6),
                    StockQuickStepButton(
                      key: Key('stock_plus_${item.id}'),
                      icon: LucideIcons.plus,
                      color: tokens.success,
                      tooltip: '+1 ${item.unit.shortLabel}',
                      disabled: busy,
                      onTap: onQuickPlus,
                    ),
                    const SizedBox(width: 8),
                    PgButton(
                      label: 'Adjust',
                      compact: true,
                      variant: PgButtonVariant.outline,
                      onPressed: onOpenAdjust,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _StockSkuCard extends StatelessWidget {
  const _StockSkuCard({
    required this.item,
    required this.currency,
    required this.selected,
    required this.busy,
    required this.onTap,
    required this.onQuickMinus,
    required this.onQuickPlus,
    required this.onOpenAdjust,
  });

  final StockItem item;
  final String currency;
  final bool selected;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onQuickMinus;
  final VoidCallback onQuickPlus;
  final VoidCallback onOpenAdjust;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final statusCol = StockUiKit.statusColor(item.healthStatus, tokens);
    final catCol = StockUiKit.categoryAccent(item.category);

    return PgPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: tokens.surfaceCard,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? tokens.primary : tokens.hairlineBorder,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                _CatBadge(category: item.category, color: catCol),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontWeight: FontWeight.w700,
                          color: tokens.textPrimary,
                        ),
                      ),
                      Text(
                        '${item.category} · ${item.storageLocation}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 11,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                _StatusPill(label: item.healthStatus.label, color: statusCol),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  item.formattedQty,
                  style: AppTextStyles.h2.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: statusCol,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '/ ${item.formattedPar} par',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textMuted,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
                const Spacer(),
                Text(
                  PgFormatters.inr(
                    item.totalValue,
                    symbol: currency,
                    trimZeroDecimals: true,
                  ),
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w700,
                    color: tokens.textPrimary,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            StockLevelBar(ratio: item.fillRatio, color: statusCol, height: 6),
            const SizedBox(height: 12),
            Row(
              children: [
                StockQuickStepButton(
                  icon: LucideIcons.minus,
                  color: const Color(0xFFD97706),
                  tooltip: '−1 ${item.unit.shortLabel}',
                  disabled: busy || item.currentQty < 1,
                  onTap: onQuickMinus,
                ),
                const SizedBox(width: 6),
                StockQuickStepButton(
                  icon: LucideIcons.plus,
                  color: tokens.success,
                  tooltip: '+1 ${item.unit.shortLabel}',
                  disabled: busy,
                  onTap: onQuickPlus,
                ),
                const Spacer(),
                PgButton(
                  label: 'Add / Minus',
                  compact: true,
                  variant: PgButtonVariant.outline,
                  onPressed: onOpenAdjust,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CatBadge extends StatelessWidget {
  const _CatBadge({required this.category, required this.color});

  final String category;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: color.withValues(alpha: tokens.isDark ? 0.20 : 0.11),
        borderRadius: BorderRadius.circular(11),
      ),
      alignment: Alignment.center,
      child: Icon(StockUiKit.categoryIcon(category), size: 18, color: color),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: tokens.isDark ? 0.20 : 0.12),
        borderRadius: AppRadius.pillBorder,
      ),
      child: Text(
        label,
        style: AppTextStyles.caption.copyWith(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
