import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';

/// Calm Apple HIG top header for the Menu Catalog:
/// - Left: Title (`Menu Catalog`) + concise dish availability summary
/// - Right: Instant search field (`F4`) + primary `Add Item` button
class MenuCatalogHeader extends StatelessWidget {
  const MenuCatalogHeader({
    super.key,
    required this.totalItems,
    required this.activeCount,
    required this.outOfStockCount,
    required this.canEditMenu,
    required this.searchController,
    required this.searchFocusNode,
    required this.onSearchChanged,
    required this.onAddItem,
  });

  final int totalItems;
  final int activeCount;
  final int outOfStockCount;
  final bool canEditMenu;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final ValueChanged<String> onSearchChanged;
  final FutureOr<void> Function() onAddItem;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    final subtitle = outOfStockCount > 0
        ? '$totalItems dishes · $activeCount available · $outOfStockCount out of stock'
        : '$totalItems dishes · $activeCount available';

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
              style: AppTextStyles.display.copyWith(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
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
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: AppTextStyles.caption.copyWith(
            fontSize: 13,
            color: tokens.textSecondary,
            fontFeatures: AppTextStyles.tabular,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );

    final searchField = PgSearchField(
      controller: searchController,
      focusNode: searchFocusNode,
      hintText: 'Search dishes...',
      onChanged: onSearchChanged,
    );

    final addButton = canEditMenu
        ? PgButton(
            label: 'Add Item',
            icon: LucideIcons.plus,
            antiDoubleClick: false,
            showSuccessFeedback: false,
            onPressed: () {
              onAddItem();
            },
          )
        : null;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isPhone = constraints.maxWidth < 680;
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
                const SizedBox(height: AppSpacing.sm + 2),
                searchField,
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: titleBlock),
              const SizedBox(width: AppSpacing.md),
              SizedBox(width: 260, child: searchField),
              if (addButton != null) ...[
                const SizedBox(width: AppSpacing.sm),
                addButton,
              ],
            ],
          );
        },
      ),
    );
  }
}
