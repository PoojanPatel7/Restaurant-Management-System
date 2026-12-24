import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';

/// One-handed smartphone Waiter POS view (`< 760px`) with compact top bar,
/// expandable search, Veg switch, category pills, 2-column quick-tap grid,
/// and thumb-zone [PgFloatingCartBar].
class WaiterMobileOrderView extends StatefulWidget {
  const WaiterMobileOrderView({
    super.key,
    required this.table,
    required this.pendingQrCount,
    required this.searchController,
    required this.searchFocusNode,
    required this.vegOnly,
    required this.categories,
    required this.selectedCategoryId,
    required this.items,
    required this.cartTotal,
    required this.itemCount,
    required this.currencySymbol,
    required this.actionGuard,
    required this.qtyForItem,
    required this.onSearchChanged,
    required this.onVegOnlyChanged,
    required this.onSelectCategory,
    required this.onTapItem,
    required this.onLongPressItem,
    required this.onResetFilters,
    required this.onOpenCartSheet,
    required this.onSendKot,
    this.errorMessage,
    this.onBackOrSwitchTable,
    this.onTapPendingQr,
  });

  final TableModel table;
  final int pendingQrCount;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final bool vegOnly;
  final List<MenuCategory> categories;
  final String? selectedCategoryId;
  final List<MenuItem> items;
  final double cartTotal;
  final int itemCount;
  final String currencySymbol;
  final PgActionGuard actionGuard;
  final int Function(String menuItemId) qtyForItem;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<bool> onVegOnlyChanged;
  final ValueChanged<String?> onSelectCategory;
  final ValueChanged<MenuItem> onTapItem;
  final ValueChanged<MenuItem> onLongPressItem;
  final VoidCallback onResetFilters;
  final VoidCallback onOpenCartSheet;
  final Future<void> Function() onSendKot;
  final String? errorMessage;
  final VoidCallback? onBackOrSwitchTable;
  final VoidCallback? onTapPendingQr;

  @override
  State<WaiterMobileOrderView> createState() => _WaiterMobileOrderViewState();
}

class _WaiterMobileOrderViewState extends State<WaiterMobileOrderView> {
  bool _showSearchBar = false;

  void _toggleSearch() {
    setState(() {
      _showSearchBar = !_showSearchBar;
      if (_showSearchBar) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.searchFocusNode.requestFocus();
        });
      } else if (widget.searchController.text.isNotEmpty) {
        widget.searchController.clear();
        widget.onSearchChanged('');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final hasSearchText = widget.searchController.text.trim().isNotEmpty;
    final searchOpen = _showSearchBar || hasSearchText;

    return ColoredBox(
      color: colors.surface,
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Compact Top Bar: `← Table {code}` + inline search + Veg switch pill
              Container(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm + 2,
                  AppSpacing.md,
                  AppSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  border: Border(
                    bottom: BorderSide(color: colors.outlineVariant),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: PgPressable(
                              key: const ValueKey('waiter_mobile_table_btn'),
                              pressedScale: 0.97,
                              borderRadius: AppRadius.pillBorder,
                              onTap: widget.onBackOrSwitchTable,
                              child: Container(
                                constraints: const BoxConstraints(
                                  minHeight: AppSpacing.minTouchTarget,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.md,
                                  vertical: AppSpacing.xs,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.surfaceContainer,
                                  borderRadius: AppRadius.pillBorder,
                                  border: Border.all(
                                    color: colors.outlineVariant,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      LucideIcons.arrowLeft,
                                      size: 16,
                                      color: colors.primary,
                                    ),
                                    const SizedBox(width: AppSpacing.xs + 2),
                                    Flexible(
                                      child: Text(
                                        'Table ${widget.table.code}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyles.bodyMedium.copyWith(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: colors.onSurface,
                                          fontFeatures: AppTextStyles.tabular,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (widget.pendingQrCount > 0 &&
                            widget.onTapPendingQr != null) ...[
                          PgPressable(
                            pressedScale: 0.96,
                            borderRadius: AppRadius.pillBorder,
                            onTap: widget.onTapPendingQr,
                            child: Container(
                              constraints: const BoxConstraints(
                                minHeight: AppSpacing.minTouchTarget,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.sm + 2,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: colors.secondaryContainer,
                                borderRadius: AppRadius.pillBorder,
                                border: Border.all(
                                  color: colors.secondary.withValues(
                                    alpha: 0.55,
                                  ),
                                ),
                              ),
                              child: Text(
                                '${widget.pendingQrCount} QR',
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: colors.secondary,
                                  fontFeatures: AppTextStyles.tabular,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs + 2),
                        ],
                        PgAsyncIconButton(
                          key: const ValueKey('waiter_mobile_search_toggle'),
                          tooltip: searchOpen ? 'Hide search' : 'Search menu',
                          showSuccessFeedback: false,
                          onPressed: _toggleSearch,
                          icon: Icon(
                            searchOpen ? LucideIcons.x : LucideIcons.search,
                            size: 18,
                            color: searchOpen
                                ? colors.primary
                                : colors.onSurface,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        _CompactVegSwitchPill(
                          value: widget.vegOnly,
                          onChanged: widget.onVegOnlyChanged,
                        ),
                      ],
                    ),
                    if (searchOpen) ...[
                      const SizedBox(height: AppSpacing.sm),
                      PgSearchField(
                        controller: widget.searchController,
                        focusNode: widget.searchFocusNode,
                        hintText: 'Search dish or code...',
                        onChanged: widget.onSearchChanged,
                      ),
                    ],
                  ],
                ),
              ),

              // 2. Category Strip
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                child: PgCategoryPillStrip(
                  categories: widget.categories,
                  selectedCategoryId: widget.selectedCategoryId,
                  onSelected: widget.onSelectCategory,
                  allLabel: 'Popular',
                ),
              ),

              if (widget.errorMessage != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    0,
                    AppSpacing.md,
                    AppSpacing.sm,
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(AppSpacing.sm + 2),
                    decoration: BoxDecoration(
                      color: colors.errorContainer,
                      borderRadius: AppRadius.controlBorder,
                      border: Border.all(
                        color: colors.error.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          LucideIcons.alertCircle,
                          size: 16,
                          color: colors.error,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            widget.errorMessage!,
                            style: AppTextStyles.caption.copyWith(
                              color: colors.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              // 3. 2-Column Photo-Free Grid
              Expanded(
                child: widget.items.isEmpty
                    ? PgEmptyState(
                        icon: LucideIcons.utensilsCrossed,
                        title: 'No matching dishes',
                        message:
                            'Clear filters to view all active menu items.',
                        actionLabel: 'Reset Filters',
                        onAction: widget.onResetFilters,
                      )
                    : GridView.builder(
                        padding: EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          AppSpacing.xs,
                          AppSpacing.md,
                          widget.itemCount > 0 ? 96 : AppSpacing.lg,
                        ),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              crossAxisSpacing: 12,
                              mainAxisSpacing: 12,
                              childAspectRatio: 1.12,
                            ),
                        itemCount: widget.items.length,
                        itemBuilder: (context, idx) {
                          final item = widget.items[idx];
                          return PgQuickMenuTile(
                            key: ValueKey('waiter_menu_item_${item.id}'),
                            item: item,
                            cartQty: widget.qtyForItem(item.id),
                            currencySymbol: widget.currencySymbol,
                            enableHaptics: true,
                            onTap: () => widget.onTapItem(item),
                            onLongPress: () => widget.onLongPressItem(item),
                          );
                        },
                      ),
              ),
            ],
          ),

          // 4. Floating Thumb-Zone Cart Bar
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: ListenableBuilder(
              listenable: widget.actionGuard,
              builder: (context, _) => PgFloatingCartBar(
                key: const ValueKey('waiter_floating_cart_bar'),
                totalItems: widget.itemCount,
                totalAmount: widget.cartTotal,
                currencySymbol: widget.currencySymbol,
                actionLabel: 'SEND KOT →',
                actionKey: 'waiter_kot_${widget.table.id}',
                actionButtonKey: const ValueKey('waiter_fire_kot_button'),
                guard: widget.actionGuard,
                onSummaryTap: widget.onOpenCartSheet,
                onActionTap: widget.onSendKot,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactVegSwitchPill extends StatelessWidget {
  const _CompactVegSwitchPill({
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    return PgPressable(
      key: const ValueKey('waiter_mobile_veg_pill'),
      pressedScale: 0.96,
      borderRadius: AppRadius.controlBorder,
      onTap: () => onChanged(!value),
      child: Container(
        constraints: const BoxConstraints(
          minHeight: AppSpacing.minTouchTarget,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm + 2,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: value
              ? Color.alphaBlend(
                  colors.primary.withValues(alpha: 0.12),
                  colors.surfaceContainer,
                )
              : colors.surfaceContainer,
          borderRadius: AppRadius.controlBorder,
          border: Border.all(
            color: value ? colors.primary : colors.outlineVariant,
            width: value ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const PgVegIndicator(dietaryType: DietaryType.veg, size: 13),
            const SizedBox(width: 4),
            Text(
              'Veg',
              style: AppTextStyles.caption.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: value ? colors.primary : colors.onSurface,
              ),
            ),
            const SizedBox(width: 4),
            SizedBox(
              height: 22,
              child: FittedBox(
                fit: BoxFit.contain,
                child: Switch(
                  value: value,
                  activeThumbColor: colors.onPrimary,
                  activeTrackColor: colors.primary,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: onChanged,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
