import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import 'menu_catalog_models.dart';

/// Photo-free Menu Item Bento Card (Grid) & Dense Row (List) with Agave Teal
/// selection highlight, inset price chip, and anti-double-click footer controls.
class MenuItemBentoCard extends StatefulWidget {
  const MenuItemBentoCard({
    super.key,
    required this.item,
    required this.categoryName,
    required this.currencySymbol,
    required this.isSelected,
    required this.isBulkMode,
    required this.isBulkChecked,
    required this.canEditMenu,
    required this.showCategoryBadge,
    required this.viewMode,
    required this.onTap,
    required this.onToggleStock,
    required this.onEdit,
    required this.onDuplicate,
  });

  final MenuItem item;
  final String categoryName;
  final String currencySymbol;
  final bool isSelected;
  final bool isBulkMode;
  final bool isBulkChecked;
  final bool canEditMenu;
  final bool showCategoryBadge;
  final MenuViewMode viewMode;
  final VoidCallback onTap;
  final FutureOr<void> Function(bool nextValue) onToggleStock;
  final FutureOr<void> Function() onEdit;
  final FutureOr<void> Function() onDuplicate;

  @override
  State<MenuItemBentoCard> createState() => _MenuItemBentoCardState();
}

class _MenuItemBentoCardState extends State<MenuItemBentoCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return widget.viewMode == MenuViewMode.list
        ? _buildListRow(context)
        : _buildGridCard(context);
  }

  (String label, Color color, IconData? icon) _semanticBadge(
    ColorScheme colors,
  ) {
    final item = widget.item;
    if (!item.isAvailable) {
      return ('Out of Stock', colors.error, LucideIcons.pauseCircle);
    }
    if (item.isBestSeller) {
      return ('Best Seller', colors.secondary, LucideIcons.sparkles);
    }
    return switch (item.dietaryType) {
      DietaryType.veg => ('Veg', colors.primary, null),
      DietaryType.nonVeg => ('Non-Veg', colors.error, null),
      DietaryType.egg => ('Egg', colors.secondary, null),
    };
  }

  Widget _buildGridCard(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    final reduced = PgMotion.reduced(context);
    final animDuration = PgMotion.duration(context, PgMotion.fast);
    final item = widget.item;
    final isInStock = item.isAvailable;
    final isHighlighted = widget.isBulkMode
        ? widget.isBulkChecked
        : widget.isSelected;
    final borderColor = isHighlighted
        ? colors.primary
        : (!isInStock
              ? colors.error.withValues(alpha: 0.35)
              : (_hovered ? tokens.borderStrong : colors.outlineVariant));
    final (badgeLabel, badgeColor, badgeIcon) = _semanticBadge(colors);
    final modifierCount = item.variants.length + item.addOns.length;
    final gstText = item.gstPercent % 1 == 0
        ? item.gstPercent.toInt().toString()
        : item.gstPercent.toStringAsFixed(1);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PgPressable(
        pressedScale: 0.988,
        enableHoverTint: false,
        borderRadius: BorderRadius.circular(16),
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: animDuration,
          curve: PgMotion.standardEasing,
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: isInStock
                ? colors.surfaceContainer
                : colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: borderColor,
              width: isHighlighted ? 1.6 : 1.0,
            ),
            boxShadow: isHighlighted
                ? tokens.subtleGlow(
                    colors.primary,
                    intensity: tokens.isDark ? 0.55 : 0.75,
                    reducedMotion: reduced,
                  )
                : (_hovered
                      ? tokens.subtleGlow(
                          tokens.borderStrong,
                          intensity: 0.35,
                          reducedMotion: reduced,
                        )
                      : null),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Body dims gently when out of stock while keeping footer switch crisp.
              Opacity(
                opacity: isInStock ? 1.0 : 0.72,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 1. Top Badge Row
                    Row(
                      children: [
                        if (widget.isBulkMode) ...[
                          _BulkCheckPill(checked: widget.isBulkChecked),
                          const SizedBox(width: AppSpacing.xs),
                        ],
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: colors.outlineVariant),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            resolveMenuCategoryIcon(widget.categoryName),
                            size: 17,
                            color: item.isBestSeller
                                ? colors.secondary
                                : colors.primary,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: _SemanticPill(
                                label: badgeLabel,
                                color: badgeColor,
                                icon: badgeIcon,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // 2. Identity Block
                    if (item.sku.isNotEmpty) ...[
                      Text(
                        item.sku,
                        style: AppTextStyles.monoSmall.copyWith(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: colors.primary,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                    ],
                    Text(
                      item.name,
                      style: AppTextStyles.h3.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                        decoration: isInStock
                            ? TextDecoration.none
                            : TextDecoration.lineThrough,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (item.description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        item.description,
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),

                    // 3. Inset Price Chip
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLowest,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: colors.outlineVariant),
                      ),
                      child: Row(
                        children: [
                          Text(
                            PgFormatters.inr(
                              item.price,
                              symbol: widget.currencySymbol,
                              trimZeroDecimals: true,
                            ),
                            style: AppTextStyles.monoMedium.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: colors.onSurface,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '+$gstText% GST',
                            style: AppTextStyles.monoSmall.copyWith(
                              fontSize: 11,
                              color: colors.onSurfaceVariant,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),

                    // 4. Compact Operational Meta Row
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            PgVegIndicator(
                              dietaryType: item.dietaryType,
                              size: 13,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              item.dietaryType.label,
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 11.5,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        _MetaLabel(
                          icon: LucideIcons.clock,
                          text: '${item.prepTimeMinutes}m prep',
                          color: colors.onSurfaceVariant,
                        ),
                        if (modifierCount > 0)
                          _MetaLabel(
                            icon: LucideIcons.slidersHorizontal,
                            text:
                                '$modifierCount ${modifierCount == 1 ? 'Modifier' : 'Modifiers'}',
                            color: colors.secondary,
                          ),
                        if (widget.showCategoryBadge)
                          _MetaLabel(
                            icon: LucideIcons.tag,
                            text: widget.categoryName,
                            color: colors.onSurfaceVariant,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Divider(height: 1, color: colors.outlineVariant),
              const SizedBox(height: AppSpacing.xs),

              // 5. Interactive Action Footer
              Row(
                children: [
                  PgAsyncSwitch(
                    value: isInStock,
                    onChanged: widget.canEditMenu ? widget.onToggleStock : null,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      isInStock ? 'Available' : 'Out of Stock',
                      style: AppTextStyles.caption.copyWith(
                        fontWeight: FontWeight.w600,
                        color: isInStock ? colors.onSurface : colors.error,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (widget.canEditMenu) ...[
                    PgAsyncIconButton(
                      tooltip: 'Edit ${item.name}',
                      showSuccessFeedback: false,
                      onPressed: widget.onEdit,
                      icon: Icon(
                        LucideIcons.pencil,
                        size: 16,
                        color: colors.onSurfaceVariant,
                      ),
                      constraints: const BoxConstraints(
                        minWidth: 40,
                        minHeight: 40,
                      ),
                    ),
                    PgAsyncIconButton(
                      tooltip: 'Duplicate ${item.name}',
                      onPressed: widget.onDuplicate,
                      icon: Icon(
                        LucideIcons.copy,
                        size: 16,
                        color: colors.onSurfaceVariant,
                      ),
                      constraints: const BoxConstraints(
                        minWidth: 40,
                        minHeight: 40,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildListRow(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    final animDuration = PgMotion.duration(context, PgMotion.fast);
    final item = widget.item;
    final isInStock = item.isAvailable;
    final isHighlighted = widget.isBulkMode
        ? widget.isBulkChecked
        : widget.isSelected;
    final modifierCount = item.variants.length + item.addOns.length;
    final gstText = item.gstPercent % 1 == 0
        ? item.gstPercent.toInt().toString()
        : item.gstPercent.toStringAsFixed(1);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PgAsyncInkWell(
        borderRadius: BorderRadius.circular(12),
        showProgressBar: false,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: animDuration,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: isInStock
                ? colors.surfaceContainer
                : colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isHighlighted
                  ? colors.primary
                  : (_hovered ? tokens.borderStrong : colors.outlineVariant),
              width: isHighlighted ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            children: [
              if (widget.isBulkMode) ...[
                _BulkCheckPill(checked: widget.isBulkChecked),
                const SizedBox(width: AppSpacing.sm),
              ],
              PgVegIndicator(dietaryType: item.dietaryType, size: 15),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                flex: 4,
                child: Opacity(
                  opacity: isInStock ? 1.0 : 0.72,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          if (item.sku.isNotEmpty) ...[
                            Text(
                              item.sku,
                              style: AppTextStyles.monoSmall.copyWith(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: colors.primary,
                                fontFeatures: AppTextStyles.tabular,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: Text(
                              item.name,
                              style: AppTextStyles.bodyMedium.copyWith(
                                fontWeight: FontWeight.w700,
                                color: colors.onSurface,
                                decoration: isInStock
                                    ? TextDecoration.none
                                    : TextDecoration.lineThrough,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: AppSpacing.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            widget.categoryName,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            '${item.prepTimeMinutes}m prep',
                            style: AppTextStyles.monoSmall.copyWith(
                              fontSize: 11,
                              color: colors.onSurfaceVariant,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                          if (modifierCount > 0)
                            Text(
                              '$modifierCount mod',
                              style: AppTextStyles.monoSmall.copyWith(
                                fontSize: 11,
                                color: colors.secondary,
                                fontFeatures: AppTextStyles.tabular,
                              ),
                            ),
                          if (item.isBestSeller)
                            Text(
                              '★ Best Seller',
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: colors.secondary,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colors.outlineVariant),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      PgFormatters.inr(
                        item.price,
                        symbol: widget.currencySymbol,
                        trimZeroDecimals: true,
                      ),
                      style: AppTextStyles.mono.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                    ),
                    Text(
                      '+$gstText% GST',
                      style: AppTextStyles.monoSmall.copyWith(
                        fontSize: 10,
                        color: colors.onSurfaceVariant,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              PgAsyncSwitch(
                value: isInStock,
                onChanged: widget.canEditMenu ? widget.onToggleStock : null,
              ),
              if (widget.canEditMenu) ...[
                PgAsyncIconButton(
                  tooltip: 'Edit ${item.name}',
                  showSuccessFeedback: false,
                  onPressed: widget.onEdit,
                  icon: Icon(
                    LucideIcons.pencil,
                    size: 16,
                    color: colors.onSurfaceVariant,
                  ),
                  constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                ),
                PgAsyncIconButton(
                  tooltip: 'Duplicate ${item.name}',
                  onPressed: widget.onDuplicate,
                  icon: Icon(
                    LucideIcons.copy,
                    size: 16,
                    color: colors.onSurfaceVariant,
                  ),
                  constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BulkCheckPill extends StatelessWidget {
  const _BulkCheckPill({required this.checked});
  final bool checked;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: PgMotion.duration(context, PgMotion.instant),
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: checked ? colors.primary : colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: checked ? colors.primary : colors.outline,
          width: 1.5,
        ),
      ),
      alignment: Alignment.center,
      child: checked
          ? Icon(LucideIcons.check, size: 14, color: colors.onPrimary)
          : null,
    );
  }
}

class _SemanticPill extends StatelessWidget {
  const _SemanticPill({
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: color.withValues(alpha: 0.42)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: AppTextStyles.label.copyWith(
              fontSize: 10.5,
              letterSpacing: 0.3,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaLabel extends StatelessWidget {
  const _MetaLabel({
    required this.icon,
    required this.text,
    required this.color,
  });

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: color),
        const SizedBox(width: 3),
        Text(
          text,
          style: AppTextStyles.caption.copyWith(
            fontSize: 11.5,
            color: color,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
      ],
    );
  }
}
