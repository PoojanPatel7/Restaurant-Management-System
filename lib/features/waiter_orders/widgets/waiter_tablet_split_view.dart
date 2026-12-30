import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import 'waiter_kot_cart_panel.dart';

/// Tablet & Desktop `58 / 42` split-pane Waiter POS view (`>= 760px`).
class WaiterTabletSplitView extends StatelessWidget {
  const WaiterTabletSplitView({
    super.key,
    required this.table,
    required this.hasActiveSession,
    required this.guestCount,
    required this.elapsedLabel,
    required this.pendingQrCount,
    required this.searchController,
    required this.searchFocusNode,
    required this.vegOnly,
    required this.categories,
    required this.selectedCategoryId,
    required this.items,
    required this.cart,
    required this.cartTotal,
    required this.itemCount,
    required this.currencySymbol,
    required this.ticketNoteController,
    required this.actionGuard,
    required this.qtyForItem,
    required this.onSearchChanged,
    required this.onVegOnlyChanged,
    required this.onSelectCategory,
    required this.onTapItem,
    required this.onLongPressItem,
    required this.onResetFilters,
    required this.onUpdateQty,
    required this.onEditItemNote,
    this.onTogglePrepTag,
    required this.onChangeGuestCount,
    required this.onClearCart,
    required this.onSendKot,
    this.errorMessage,
    this.onSwitchTable,
    this.onTapPendingQr,
    this.onClose,
    this.showThemeToggle = true,
  });

  final TableModel table;
  final bool hasActiveSession;
  final int guestCount;
  final String? elapsedLabel;
  final int pendingQrCount;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final bool vegOnly;
  final List<MenuCategory> categories;
  final String? selectedCategoryId;
  final List<MenuItem> items;
  final List<OrderLineItem> cart;
  final double cartTotal;
  final int itemCount;
  final String currencySymbol;
  final TextEditingController ticketNoteController;
  final PgActionGuard actionGuard;
  final int Function(String menuItemId) qtyForItem;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<bool> onVegOnlyChanged;
  final ValueChanged<String?> onSelectCategory;
  final ValueChanged<MenuItem> onTapItem;
  final ValueChanged<MenuItem> onLongPressItem;
  final VoidCallback onResetFilters;
  final void Function(int index, int delta) onUpdateQty;
  final Future<void> Function(int index) onEditItemNote;
  final void Function(int index, String tag)? onTogglePrepTag;
  final ValueChanged<int> onChangeGuestCount;
  final Future<void> Function() onClearCart;
  final Future<void> Function() onSendKot;
  final String? errorMessage;
  final VoidCallback? onSwitchTable;
  final VoidCallback? onTapPendingQr;
  final VoidCallback? onClose;
  final bool showThemeToggle;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final statusText = hasActiveSession
        ? (elapsedLabel != null ? 'Dining • $elapsedLabel' : 'Dining')
        : 'New Table';

    return ColoredBox(
      color: colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Slim Header
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.sm + 2,
            ),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              border: Border(bottom: BorderSide(color: colors.outlineVariant)),
            ),
            child: Row(
              children: [
                if (onClose != null) ...[
                  PgAsyncIconButton(
                    tooltip: 'Back',
                    showSuccessFeedback: false,
                    onPressed: onClose,
                    icon: Icon(
                      LucideIcons.arrowLeft,
                      size: 18,
                      color: colors.onSurface,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                ],
                Flexible(
                  child: PgPressable(
                    enabled: onSwitchTable != null,
                    pressedScale: 0.98,
                    borderRadius: AppRadius.pillBorder,
                    onTap: onSwitchTable,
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
                        border: Border.all(color: colors.outlineVariant),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.utensils,
                            size: 15,
                            color: colors.primary,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Flexible(
                            child: Text(
                              'Waiter POS • Table ${table.code} • ${guestCount}p',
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
                          if (onSwitchTable != null) ...[
                            const SizedBox(width: AppSpacing.xs),
                            Icon(
                              LucideIcons.chevronDown,
                              size: 15,
                              color: colors.onSurfaceVariant,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm + 4,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: hasActiveSession
                        ? colors.primaryContainer
                        : colors.secondaryContainer,
                    borderRadius: AppRadius.pillBorder,
                    border: Border.all(
                      color: (hasActiveSession
                              ? colors.primary
                              : colors.secondary)
                          .withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    statusText,
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: hasActiveSession
                          ? colors.primary
                          : colors.secondary,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                  ),
                ),
                const Spacer(),
                if (pendingQrCount > 0 && onTapPendingQr != null) ...[
                  PgPressable(
                    key: const ValueKey('waiter_header_qr_pending_badge'),
                    pressedScale: 0.96,
                    borderRadius: AppRadius.pillBorder,
                    onTap: onTapPendingQr,
                    child: Container(
                      constraints: const BoxConstraints(
                        minHeight: AppSpacing.minTouchTarget,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: colors.secondaryContainer,
                        borderRadius: AppRadius.pillBorder,
                        border: Border.all(
                          color: colors.secondary.withValues(alpha: 0.55),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.qrCode,
                            size: 14,
                            color: colors.secondary,
                          ),
                          const SizedBox(width: AppSpacing.xs + 2),
                          Text(
                            '$pendingQrCount QR Pending',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: colors.secondary,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                ],
                if (showThemeToggle) const PgThemeToggleButton(),
              ],
            ),
          ),

          // 58 / 42 Split Body
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Left 58%: Search + Veg Only + Categories + PgQuickMenuTile Grid
                Expanded(
                  flex: 58,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg,
                          AppSpacing.md,
                          AppSpacing.md,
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
                                    shortcutHint: 'F4',
                                    onChanged: onSearchChanged,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm + 2),
                                _WaiterVegSwitchPill(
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
                                message:
                                    'Try clearing the search or category filters.',
                                actionLabel: 'Reset Filters',
                                onAction: onResetFilters,
                              )
                            : LayoutBuilder(
                                builder: (context, gridConstraints) {
                                  final cols =
                                      gridConstraints.maxWidth >= 600 ? 3 : 2;
                                  return GridView.builder(
                                    padding: const EdgeInsets.fromLTRB(
                                      AppSpacing.lg,
                                      AppSpacing.md,
                                      AppSpacing.md,
                                      AppSpacing.lg,
                                    ),
                                    gridDelegate:
                                        SliverGridDelegateWithFixedCrossAxisCount(
                                          crossAxisCount: cols,
                                          crossAxisSpacing: AppSpacing.md,
                                          mainAxisSpacing: AppSpacing.md,
                                          childAspectRatio:
                                              cols >= 3 ? 1.18 : 1.24,
                                        ),
                                    itemCount: items.length,
                                    itemBuilder: (context, idx) {
                                      final item = items[idx];
                                      return PgQuickMenuTile(
                                        key: ValueKey(
                                          'waiter_menu_item_${item.id}',
                                        ),
                                        item: item,
                                        cartQty: qtyForItem(item.id),
                                        currencySymbol: currencySymbol,
                                        enableHaptics: true,
                                        onTap: () => onTapItem(item),
                                        onLongPress: () =>
                                            onLongPressItem(item),
                                      );
                                    },
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),

                // Right 42%: Docked WaiterKotCartPanel
                Expanded(
                  flex: 42,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      0,
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.md,
                    ),
                    child: WaiterKotCartPanel(
                      table: table,
                      hasActiveSession: hasActiveSession,
                      guestCount: guestCount,
                      cart: cart,
                      cartTotal: cartTotal,
                      itemCount: itemCount,
                      currencySymbol: currencySymbol,
                      ticketNoteController: ticketNoteController,
                      actionGuard: actionGuard,
                      onUpdateQty: onUpdateQty,
                      onEditItemNote: onEditItemNote,
                      onTogglePrepTag: onTogglePrepTag,
                      onChangeGuestCount: onChangeGuestCount,
                      onClearCart: onClearCart,
                      onSendKot: onSendKot,
                      errorMessage: errorMessage,
                    ),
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

class _WaiterVegSwitchPill extends StatelessWidget {
  const _WaiterVegSwitchPill({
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
      key: const ValueKey('waiter_veg_only_pill'),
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
