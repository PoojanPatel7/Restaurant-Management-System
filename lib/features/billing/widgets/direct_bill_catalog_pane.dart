import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';

/// Left catalog browser for Direct Bill featuring search, `Veg Only` switch pill,
/// horizontal [PgCategoryPillStrip], and responsive photo-free [PgQuickMenuTile] grid.
class DirectBillCatalogPane extends StatelessWidget {
  const DirectBillCatalogPane({
    super.key,
    required this.searchController,
    required this.searchFocusNode,
    required this.vegOnly,
    required this.categories,
    required this.selectedCategoryId,
    required this.items,
    required this.currencySymbol,
    required this.qtyForItem,
    required this.onSearchChanged,
    required this.onVegOnlyChanged,
    required this.onSelectCategory,
    required this.onTapItem,
    required this.onLongPressItem,
    required this.onResetFilters,
  });

  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final bool vegOnly;
  final List<MenuCategory> categories;
  final String? selectedCategoryId;
  final List<MenuItem> items;
  final String currencySymbol;
  final int Function(String menuItemId) qtyForItem;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<bool> onVegOnlyChanged;
  final ValueChanged<String?> onSelectCategory;
  final ValueChanged<MenuItem> onTapItem;
  final ValueChanged<MenuItem> onLongPressItem;
  final VoidCallback onResetFilters;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final width = MediaQuery.sizeOf(context).width;
    final isPhone = width < 760;
    final isTouch = width < 1024;
    final horizontalPad = isPhone ? AppSpacing.md : AppSpacing.lg;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            horizontalPad,
            AppSpacing.md,
            horizontalPad,
            AppSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: PgSearchField(
                      controller: searchController,
                      focusNode: searchFocusNode,
                      hintText: 'Search dish or code...',
                      shortcutHint: '/',
                      onChanged: onSearchChanged,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm + 2),
                  _VegOnlySwitchPill(
                    value: vegOnly,
                    onChanged: onVegOnlyChanged,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              PgCategoryPillStrip(
                categories: categories,
                selectedCategoryId: selectedCategoryId,
                onSelected: onSelectCategory,
                allLabel: 'All Popular',
              ),
            ],
          ),
        ),
        Divider(height: 1, color: colors.outlineVariant),
        Expanded(
          child: items.isEmpty
              ? PgEmptyState(
                  icon: LucideIcons.utensilsCrossed,
                  title: 'No matching menu items',
                  message: 'Try clearing the search or category filters.',
                  actionLabel: 'Reset Filters',
                  onAction: onResetFilters,
                )
              : LayoutBuilder(
                  builder: (context, gridConstraints) {
                    final w = gridConstraints.maxWidth;
                    final gap = isPhone ? AppSpacing.md : 14.0;
                    final int crossAxisCount;
                    final double mainAxisExtent;
                    if (w < 300) {
                      crossAxisCount = 1;
                      mainAxisExtent = 122;
                    } else if (width >= 1060 && w >= 580) {
                      crossAxisCount = 3;
                      mainAxisExtent = 134;
                    } else {
                      crossAxisCount = 2;
                      mainAxisExtent = isPhone ? 132 : 136;
                    }

                    return GridView.builder(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPad,
                        AppSpacing.md,
                        horizontalPad,
                        isPhone ? 96 : AppSpacing.lg,
                      ),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        crossAxisSpacing: gap,
                        mainAxisSpacing: gap,
                        mainAxisExtent: mainAxisExtent,
                      ),
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final item = items[index];
                        return PgQuickMenuTile(
                          key: ValueKey('direct_bill_tile_${item.id}'),
                          item: item,
                          cartQty: qtyForItem(item.id),
                          currencySymbol: currencySymbol,
                          enableHaptics: isTouch,
                          onTap: () => onTapItem(item),
                          onLongPress: () => onLongPressItem(item),
                        );
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _VegOnlySwitchPill extends StatelessWidget {
  const _VegOnlySwitchPill({
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final duration = PgMotion.duration(context, PgMotion.fast);

    return PgPressable(
      key: const ValueKey('direct_bill_veg_only_pill'),
      pressedScale: 0.97,
      borderRadius: AppRadius.controlBorder,
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: duration,
        curve: PgMotion.standardEasing,
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: value
              ? Color.alphaBlend(
                  colors.primary.withValues(alpha: 0.10),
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
            const PgVegIndicator(dietaryType: DietaryType.veg, size: 14),
            const SizedBox(width: AppSpacing.xs + 2),
            Text(
              'Veg Only',
              style: AppTextStyles.caption.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: value ? colors.primary : colors.onSurface,
              ),
            ),
            const SizedBox(width: AppSpacing.xs + 2),
            SizedBox(
              height: 24,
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
