import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/navigation/app_router.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../stock/stock.dart';

/// Main Page (`/dashboard`) Apple Desktop Stock & Inventory Command Section.
///
/// Displays live inventory KPIs, priority stock levels with direct inline
/// `−` / `+` stock adjustment controls, category valuation bars, and latest
/// stock movement activity directly on the main dashboard.
class DashboardStockSectionCard extends ConsumerStatefulWidget {
  const DashboardStockSectionCard({
    super.key,
    required this.stockItems,
    required this.stockMovements,
    required this.currencySymbol,
    required this.innerWidth,
    this.onNavigate,
  });

  final List<StockItem> stockItems;
  final List<StockMovement> stockMovements;
  final String currencySymbol;
  final double innerWidth;
  final void Function(String route)? onNavigate;

  @override
  ConsumerState<DashboardStockSectionCard> createState() =>
      _DashboardStockSectionCardState();
}

class _DashboardStockSectionCardState
    extends ConsumerState<DashboardStockSectionCard> {
  final Set<String> _busyIds = <String>{};

  Future<void> _quickAdjust(StockItem item, double delta) async {
    if (_busyIds.contains(item.id)) return;
    if (item.currentQty + delta < -0.0005) {
      PgToast.warning(
        context,
        'Cannot subtract below 0 (${item.formattedQty} left)',
      );
      return;
    }
    setState(() => _busyIds.add(item.id));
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
                ? 'Dashboard Quick Stock In (+1)'
                : 'Dashboard Quick Stock Out (−1)',
          );
      if (mounted) {
        PgToast.success(
          context,
          '${item.name}: ${delta > 0 ? '+' : '−'}${item.unit.formatQty(delta.abs())}',
          dedupeKey: 'dash_stock_${item.id}',
        );
      }
    } catch (e) {
      if (mounted) PgToast.error(context, e.toString());
    } finally {
      if (mounted) setState(() => _busyIds.remove(item.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final active = widget.stockItems.where((i) => i.isActive).toList();
    final outCount = active.where((i) => i.isOutOfStock).length;
    final lowCount = active.where((i) => i.isLowStock).length;
    final totalValuation = active.fold<double>(
      0,
      (sum, item) => sum + item.totalValue,
    );

    final watchList = List<StockItem>.from(active)
      ..sort((a, b) {
        final s = a.healthStatus.index.compareTo(b.healthStatus.index);
        if (s != 0) return s;
        final fr = a.fillRatio.compareTo(b.fillRatio);
        if (fr != 0) return fr;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final topWatch = watchList.take(6).toList(growable: false);

    // Category valuation breakdown
    final valByCat = <String, double>{};
    for (final item in active) {
      valByCat[item.category] = (valByCat[item.category] ?? 0) + item.totalValue;
    }
    final sortedCats = valByCat.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topCats = sortedCats.take(5).toList(growable: false);
    final maxCatVal = topCats.isNotEmpty && topCats.first.value > 0
        ? topCats.first.value
        : 1.0;

    final recentMovements = widget.stockMovements.take(4).toList(growable: false);
    final isWide = widget.innerWidth >= 960;
    final isCompact = widget.innerWidth < 680;
    final statusBadgeText = outCount > 0 || lowCount > 0
        ? [
            if (outCount > 0) '$outCount Out',
            if (lowCount > 0) '$lowCount Low',
          ].join(' · ')
        : 'All Healthy';
    final statusBadgeColor = outCount > 0
        ? tokens.danger
        : (lowCount > 0 ? const Color(0xFFD97706) : tokens.success);

    return Container(
      key: const Key('dashboard_stock_section'),
      padding: EdgeInsets.all(isCompact ? 16 : 22),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Section Header
          if (isCompact)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: const Color(0xFF007AFF).withValues(
                          alpha: tokens.isDark ? 0.22 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        LucideIcons.package,
                        size: 19,
                        color: Color(0xFF007AFF),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Stock & Inventory Desktop',
                                style: AppTextStyles.h2.copyWith(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.4,
                                  color: tokens.textPrimary,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: statusBadgeColor.withValues(
                                    alpha: tokens.isDark ? 0.22 : 0.12,
                                  ),
                                  borderRadius: AppRadius.pillBorder,
                                  border: Border.all(
                                    color: statusBadgeColor.withValues(
                                      alpha: 0.34,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  statusBadgeText,
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: statusBadgeColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Live kitchen stockroom · Tap − / + to update inventory directly from Home',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    PgButton(
                      key: const Key('dashboard_stock_bulk_btn'),
                      label: 'Bulk + / −',
                      icon: LucideIcons.layers,
                      compact: true,
                      variant: PgButtonVariant.outline,
                      onPressed: () async {
                        final n = await StockBulkCountDialog.show(context);
                        if (n != null && n > 0 && context.mounted) {
                          PgToast.success(
                            context,
                            'Updated $n stock item${n == 1 ? '' : 's'}',
                          );
                        }
                      },
                    ),
                    PgButton(
                      key: const Key('dashboard_stock_add_btn'),
                      label: 'Add Item',
                      icon: LucideIcons.plus,
                      compact: true,
                      variant: PgButtonVariant.outline,
                      onPressed: () async {
                        final saved = await StockItemFormDialog.show(context);
                        if (saved != null && context.mounted) {
                          PgToast.success(
                            context,
                            'Added ${saved.name} to stockroom',
                          );
                        }
                      },
                    ),
                    if (widget.onNavigate != null)
                      PgButton(
                        key: const Key('dashboard_open_stock_hub_btn'),
                        label: 'Open Stock Hub',
                        icon: LucideIcons.arrowRight,
                        compact: true,
                        onPressed: () => widget.onNavigate!(AppRoutes.stock),
                      ),
                  ],
                ),
              ],
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: const Color(0xFF007AFF).withValues(
                      alpha: tokens.isDark ? 0.22 : 0.12,
                    ),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    LucideIcons.package,
                    size: 20,
                    color: Color(0xFF007AFF),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Stock & Inventory Desktop',
                            style: AppTextStyles.h2.copyWith(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.4,
                              color: tokens.textPrimary,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: statusBadgeColor.withValues(
                                alpha: tokens.isDark ? 0.22 : 0.12,
                              ),
                              borderRadius: AppRadius.pillBorder,
                              border: Border.all(
                                color: statusBadgeColor.withValues(alpha: 0.34),
                              ),
                            ),
                            child: Text(
                              statusBadgeText,
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: statusBadgeColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Live kitchen stockroom · Tap − / + to update inventory directly from Home',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    PgButton(
                      key: const Key('dashboard_stock_bulk_btn'),
                      label: 'Bulk + / −',
                      icon: LucideIcons.layers,
                      compact: true,
                      variant: PgButtonVariant.outline,
                      onPressed: () async {
                        final n = await StockBulkCountDialog.show(context);
                        if (n != null && n > 0 && context.mounted) {
                          PgToast.success(
                            context,
                            'Updated $n stock item${n == 1 ? '' : 's'}',
                          );
                        }
                      },
                    ),
                    PgButton(
                      key: const Key('dashboard_stock_add_btn'),
                      label: 'Add Item',
                      icon: LucideIcons.plus,
                      compact: true,
                      variant: PgButtonVariant.outline,
                      onPressed: () async {
                        final saved = await StockItemFormDialog.show(context);
                        if (saved != null && context.mounted) {
                          PgToast.success(
                            context,
                            'Added ${saved.name} to stockroom',
                          );
                        }
                      },
                    ),
                    if (widget.onNavigate != null)
                      PgButton(
                        key: const Key('dashboard_open_stock_hub_btn'),
                        label: 'Open Stock Hub',
                        icon: LucideIcons.arrowRight,
                        compact: true,
                        onPressed: () => widget.onNavigate!(AppRoutes.stock),
                      ),
                  ],
                ),
              ],
            ),
          const SizedBox(height: 16),

          // 4 Mini Apple KPI Bento Tiles
          LayoutBuilder(
            builder: (ctx, c) {
              final cols = c.maxWidth >= 700 ? 4 : 2;
              const gap = 10.0;
              final tileW = (c.maxWidth - gap * (cols - 1)) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  _MiniStockTile(
                    width: tileW,
                    label: 'Tracked SKUs',
                    value: '${active.length}',
                    accent: const Color(0xFF007AFF),
                    icon: LucideIcons.boxes,
                  ),
                  _MiniStockTile(
                    width: tileW,
                    label: 'Inventory Value',
                    value: PgFormatters.inr(
                      totalValuation,
                      symbol: widget.currencySymbol,
                      trimZeroDecimals: true,
                    ),
                    accent: tokens.success,
                    icon: LucideIcons.indianRupee,
                  ),
                  _MiniStockTile(
                    width: tileW,
                    label: 'Low Stock',
                    value: '$lowCount',
                    accent: const Color(0xFFD97706),
                    icon: LucideIcons.alertTriangle,
                  ),
                  _MiniStockTile(
                    width: tileW,
                    label: 'Out of Stock',
                    value: '$outCount',
                    accent: tokens.danger,
                    icon: LucideIcons.packageX,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 18),

          // Desktop 2-Column Body: Priority Stock Watch (with +/−) + Valuation & Recent Ledger
          if (active.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
              decoration: BoxDecoration(
                color: tokens.surfaceLow,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: tokens.hairlineBorder),
              ),
              child: Row(
                children: [
                  Icon(LucideIcons.packagePlus, size: 24, color: tokens.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'No inventory SKUs added yet. Tap "Add Item" to start managing kitchen stock.',
                      style: AppTextStyles.body.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (isWide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 60,
                  child: _buildWatchPanel(tokens, topWatch, isCompact: false),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 40,
                  child: _buildInsightsPanel(
                    tokens,
                    topCats,
                    maxCatVal,
                    recentMovements,
                  ),
                ),
              ],
            )
          else ...[
            _buildWatchPanel(tokens, topWatch, isCompact: isCompact),
            const SizedBox(height: 14),
            _buildInsightsPanel(tokens, topCats, maxCatVal, recentMovements),
          ],
        ],
      ),
    );
  }

  Widget _buildWatchPanel(
    PgDesignTokens tokens,
    List<StockItem> watchItems, {
    required bool isCompact,
  }) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: tokens.surfaceLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'PRIORITY STOCK WATCH',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.label.copyWith(
                    fontSize: 10.5,
                    letterSpacing: 0.7,
                    color: tokens.textMuted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (widget.onNavigate != null)
                GestureDetector(
                  onTap: () => widget.onNavigate!(AppRoutes.stockRestock),
                  child: Text(
                    'Restock Planner ›',
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.primary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < watchItems.length; i++) ...[
            if (i > 0) Divider(height: 14, color: tokens.hairlineBorder),
            () {
              final item = watchItems[i];
              final statusCol = StockUiKit.statusColor(
                item.healthStatus,
                tokens,
              );
              final busy = _busyIds.contains(item.id);
              return Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => StockAdjustDialog.show(
                        context,
                        item: item,
                        initialAddition: item.isOutOfStock || item.isLowStock,
                      ),
                      borderRadius: BorderRadius.circular(8),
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
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                item.formattedQty,
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: statusCol,
                                  fontFeatures: AppTextStyles.tabular,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          StockLevelBar(
                            ratio: item.fillRatio,
                            color: statusCol,
                            height: 5,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${item.category} · Min ${item.formattedMin} · Par ${item.formattedPar}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 10.5,
                              color: tokens.textMuted,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  StockQuickStepButton(
                    key: Key('dash_stock_minus_${item.id}'),
                    icon: LucideIcons.minus,
                    color: const Color(0xFFD97706),
                    tooltip: '−1 ${item.unit.shortLabel}',
                    size: isCompact ? 28 : 30,
                    disabled: busy || item.currentQty < 1,
                    onTap: () => _quickAdjust(item, -1),
                  ),
                  const SizedBox(width: 6),
                  StockQuickStepButton(
                    key: Key('dash_stock_plus_${item.id}'),
                    icon: LucideIcons.plus,
                    color: tokens.success,
                    tooltip: '+1 ${item.unit.shortLabel}',
                    size: isCompact ? 28 : 30,
                    disabled: busy,
                    onTap: () => _quickAdjust(item, 1),
                  ),
                ],
              );
            }(),
          ],
        ],
      ),
    );
  }

  Widget _buildInsightsPanel(
    PgDesignTokens tokens,
    List<MapEntry<String, double>> topCats,
    double maxCatVal,
    List<StockMovement> recentMovements,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Category Valuation Breakdown
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: tokens.surfaceLow,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: tokens.hairlineBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'CATEGORY VALUATION',
                style: AppTextStyles.label.copyWith(
                  fontSize: 10.5,
                  letterSpacing: 0.7,
                  color: tokens.textMuted,
                ),
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < topCats.length; i++) ...[
                if (i > 0) const SizedBox(height: 9),
                () {
                  final entry = topCats[i];
                  final col = StockUiKit.categoryAccent(entry.key);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              entry.key,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: tokens.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            PgFormatters.inr(
                              entry.value,
                              symbol: widget.currencySymbol,
                              trimZeroDecimals: true,
                            ),
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: tokens.textSecondary,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      StockLevelBar(
                        ratio: (entry.value / maxCatVal).clamp(0.0, 1.0),
                        color: col,
                        height: 5,
                      ),
                    ],
                  );
                }(),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Latest Stock Activity Feed
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: tokens.surfaceLow,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: tokens.hairlineBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'RECENT STOCK ACTIVITY',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.label.copyWith(
                        fontSize: 10.5,
                        letterSpacing: 0.7,
                        color: tokens.textMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (widget.onNavigate != null)
                    GestureDetector(
                      onTap: () => widget.onNavigate!(AppRoutes.stockHistory),
                      child: Text(
                        'Full Ledger ›',
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.primary,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (recentMovements.isEmpty)
                Text(
                  'Stock additions and kitchen deductions will appear here.',
                  style: AppTextStyles.caption.copyWith(color: tokens.textMuted),
                )
              else
                for (var i = 0; i < recentMovements.length; i++) ...[
                  if (i > 0) Divider(height: 12, color: tokens.hairlineBorder),
                  () {
                    final m = recentMovements[i];
                    final col = StockUiKit.movementColor(
                      m.type,
                      m.quantityDelta,
                      tokens,
                    );
                    return Row(
                      children: [
                        Icon(
                          StockUiKit.movementIcon(m.type, m.quantityDelta),
                          size: 14,
                          color: col,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                m.stockItemName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.textPrimary,
                                ),
                              ),
                              Text(
                                '${m.performedByName} · ${StockUiKit.formatShortAgo(m.createdAt)}',
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 10.5,
                                  color: tokens.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          m.formattedDelta,
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: col,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                        ),
                      ],
                    );
                  }(),
                ],
            ],
          ),
        ),
      ],
    );
  }
}

class _MiniStockTile extends StatelessWidget {
  const _MiniStockTile({
    required this.width,
    required this.label,
    required this.value,
    required this.accent,
    required this.icon,
  });

  final double width;
  final String label;
  final String value;
  final Color accent;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: tokens.surfaceLow,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: tokens.isDark ? 0.22 : 0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 15, color: accent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 10.5,
                    color: tokens.textMuted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: tokens.textPrimary,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
