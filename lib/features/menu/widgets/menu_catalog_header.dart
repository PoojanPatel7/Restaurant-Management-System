import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import 'menu_catalog_models.dart';

/// Top command bar for the 3-pane Menu Catalog workbench:
/// - Left: Title (`Menu Catalog`) + live item/category sync subtitle
/// - Center: Interactive status summary pill cluster (Active, Out of Stock, Modifiers/Categories)
/// - Right: Instant search field (`F4`) + primary Agave Teal `Add Item` CTA
class MenuCatalogHeader extends StatelessWidget {
  const MenuCatalogHeader({
    super.key,
    required this.totalItems,
    required this.activeCount,
    required this.outOfStockCount,
    required this.modifierItemCount,
    required this.categoryCount,
    required this.activeCategoryName,
    required this.availabilityFilter,
    required this.onlyWithModifiers,
    required this.canEditMenu,
    required this.searchController,
    required this.searchFocusNode,
    required this.onSearchChanged,
    required this.onToggleAvailabilityFilter,
    required this.onToggleModifiersFilter,
    required this.onAddItem,
  });

  final int totalItems;
  final int activeCount;
  final int outOfStockCount;
  final int modifierItemCount;
  final int categoryCount;
  final String activeCategoryName;
  final MenuAvailabilityFilter availabilityFilter;
  final bool onlyWithModifiers;
  final bool canEditMenu;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<MenuAvailabilityFilter> onToggleAvailabilityFilter;
  final VoidCallback onToggleModifiersFilter;
  final FutureOr<void> Function() onAddItem;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Menu Catalog',
              style: AppTextStyles.h1.copyWith(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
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
        const SizedBox(height: 3),
        Text(
          '$totalItems Items • $activeCategoryName selected • Synced with KDS & QR',
          style: AppTextStyles.caption.copyWith(
            fontSize: 12,
            color: colors.onSurfaceVariant,
            fontFeatures: AppTextStyles.tabular,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );

    final summaryCluster = _SummaryPillCluster(
      activeCount: activeCount,
      outOfStockCount: outOfStockCount,
      modifierItemCount: modifierItemCount,
      categoryCount: categoryCount,
      availabilityFilter: availabilityFilter,
      onlyWithModifiers: onlyWithModifiers,
      onToggleAvailabilityFilter: onToggleAvailabilityFilter,
      onToggleModifiersFilter: onToggleModifiersFilter,
    );

    final searchField = PgSearchField(
      controller: searchController,
      focusNode: searchFocusNode,
      hintText: 'Search dish, code, tags...',
      onChanged: onSearchChanged,
    );

    final addButton = canEditMenu
        ? PgButton(
            label: 'Add Item',
            icon: LucideIcons.plus,
            onPressed: onAddItem,
          )
        : null;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final isWide = width >= 1160;
          final isPhone = width < 640;

          if (isWide) {
            return Row(
              children: [
                Expanded(flex: 4, child: titleBlock),
                const SizedBox(width: AppSpacing.md),
                Flexible(
                  flex: 5,
                  child: Align(
                    alignment: Alignment.center,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: summaryCluster,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                SizedBox(width: 248, child: searchField),
                if (addButton != null) ...[
                  const SizedBox(width: AppSpacing.sm),
                  addButton,
                ],
              ],
            );
          }

          if (isPhone) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: titleBlock),
                    if (addButton != null) ...[
                      const SizedBox(width: AppSpacing.sm),
                      addButton,
                    ],
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: summaryCluster,
                ),
                const SizedBox(height: AppSpacing.sm),
                searchField,
              ],
            );
          }

          // Tablet / Medium Desktop
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: titleBlock),
                  const SizedBox(width: AppSpacing.md),
                  SizedBox(width: 240, child: searchField),
                  if (addButton != null) ...[
                    const SizedBox(width: AppSpacing.sm),
                    addButton,
                  ],
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: summaryCluster,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SummaryPillCluster extends StatelessWidget {
  const _SummaryPillCluster({
    required this.activeCount,
    required this.outOfStockCount,
    required this.modifierItemCount,
    required this.categoryCount,
    required this.availabilityFilter,
    required this.onlyWithModifiers,
    required this.onToggleAvailabilityFilter,
    required this.onToggleModifiersFilter,
  });

  final int activeCount;
  final int outOfStockCount;
  final int modifierItemCount;
  final int categoryCount;
  final MenuAvailabilityFilter availabilityFilter;
  final bool onlyWithModifiers;
  final ValueChanged<MenuAvailabilityFilter> onToggleAvailabilityFilter;
  final VoidCallback onToggleModifiersFilter;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    final showModifiers = modifierItemCount > 0;

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ClusterSegment(
            dotColor: colors.primary,
            count: activeCount,
            label: 'Active',
            selected: availabilityFilter == MenuAvailabilityFilter.active,
            onTap: () =>
                onToggleAvailabilityFilter(MenuAvailabilityFilter.active),
          ),
          _VerticalHairline(color: colors.outlineVariant),
          _ClusterSegment(
            dotColor: outOfStockCount > 0 ? colors.error : tokens.textMuted,
            count: outOfStockCount,
            label: 'Out of Stock',
            selected: availabilityFilter == MenuAvailabilityFilter.outOfStock,
            onTap: () =>
                onToggleAvailabilityFilter(MenuAvailabilityFilter.outOfStock),
          ),
          _VerticalHairline(color: colors.outlineVariant),
          _ClusterSegment(
            dotColor: colors.secondary,
            count: showModifiers ? modifierItemCount : categoryCount,
            label: showModifiers ? 'Modifiers' : 'Categories',
            selected: showModifiers && onlyWithModifiers,
            onTap: showModifiers ? onToggleModifiersFilter : null,
          ),
        ],
      ),
    );
  }
}

class _ClusterSegment extends StatelessWidget {
  const _ClusterSegment({
    required this.dotColor,
    required this.count,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Color dotColor;
  final int count;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final animDuration = PgMotion.duration(context, PgMotion.fast);

    final inner = AnimatedContainer(
      duration: animDuration,
      curve: PgMotion.standardEasing,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: selected
            ? dotColor.withValues(alpha: 0.14)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: selected
              ? dotColor.withValues(alpha: 0.45)
              : Colors.transparent,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            count.toString(),
            style: AppTextStyles.monoSmall.copyWith(
              color: selected ? dotColor : colors.onSurface,
              fontWeight: FontWeight.w700,
              fontFeatures: AppTextStyles.tabular,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: selected ? dotColor : colors.onSurfaceVariant,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return inner;
    return PgAsyncInkWell(
      borderRadius: BorderRadius.circular(8),
      showProgressBar: false,
      onTap: onTap,
      child: inner,
    );
  }
}

class _VerticalHairline extends StatelessWidget {
  const _VerticalHairline({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: 2),
      color: color,
    );
  }
}
