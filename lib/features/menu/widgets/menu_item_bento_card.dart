import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import 'menu_catalog_models.dart';

/// Clean, scannable Apple HIG Menu Item Card (Grid) & Horizontal Row (List).
///
/// Grid cards use a calm 3-zone layout:
/// 1. Veg/Non-Veg indicator + Dish name (left) and Price (right)
/// 2. Single quiet subtitle line (code, category, prep time, GST, options)
/// 3. Footer divider + availability toggle + edit/duplicate icons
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

  String _metaLine(MenuItem item) {
    final modifierCount = item.variants.length + item.addOns.length;
    final gstText = item.gstPercent % 1 == 0
        ? item.gstPercent.toInt().toString()
        : item.gstPercent.toStringAsFixed(1);
    final parts = <String>[
      if (item.sku.isNotEmpty) item.sku,
      if (widget.showCategoryBadge) widget.categoryName,
      '${item.prepTimeMinutes}m',
      '+$gstText% GST',
      if (modifierCount > 0)
        '$modifierCount ${modifierCount == 1 ? 'option' : 'options'}',
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    return widget.viewMode == MenuViewMode.list
        ? _buildListRow(context)
        : _buildGridCard(context);
  }

  Widget _buildGridCard(BuildContext context) {
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    final reduced = PgMotion.reduced(context);
    final animDuration = PgMotion.duration(context, PgMotion.fast);
    final item = widget.item;
    final isInStock = item.isAvailable;
    final isHighlighted = widget.isBulkMode
        ? widget.isBulkChecked
        : widget.isSelected;
    final borderColor = isHighlighted
        ? tokens.primary
        : (!isInStock
              ? tokens.danger.withValues(alpha: 0.30)
              : (_hovered ? tokens.borderStrong : tokens.border));

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PgPressable(
        pressedScale: 0.988,
        enableHoverTint: false,
        borderRadius: BorderRadius.circular(14),
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: animDuration,
          curve: PgMotion.standardEasing,
          padding: const EdgeInsets.fromLTRB(15, 15, 15, 10),
          decoration: BoxDecoration(
            color: isInStock ? tokens.surfaceCard : tokens.surfaceLow,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: borderColor,
              width: isHighlighted ? 1.5 : 1.0,
            ),
            boxShadow: tokens.cardShadow(
              elevated: isHighlighted || _hovered,
              reducedMotion: reduced,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Zones 1 & 2 dim slightly when out of stock; footer switch stays crisp.
              Opacity(
                opacity: isInStock ? 1.0 : 0.65,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Zone 1: Dietary dot + Name + Price
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (widget.isBulkMode) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: _BulkCheckPill(checked: widget.isBulkChecked),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: PgVegIndicator(
                            dietaryType: item.dietaryType,
                            size: 13,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            item.name,
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              height: 1.25,
                              color: tokens.textPrimary,
                              decoration: isInStock
                                  ? TextDecoration.none
                                  : TextDecoration.lineThrough,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          PgFormatters.inr(
                            item.price,
                            symbol: widget.currencySymbol,
                            trimZeroDecimals: true,
                          ),
                          style: AppTextStyles.monoMedium.copyWith(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.textPrimary,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // Zone 2: Single quiet subtitle line + optional Popular marker
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _metaLine(item),
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 12,
                              color: tokens.textSecondary,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (item.isBestSeller && isInStock) ...[
                          const SizedBox(width: 8),
                          Text(
                            '★ Popular',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: tokens.secondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),

              // Zone 3: Calm availability switch & quick actions
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 12),
                  Divider(height: 1, color: tokens.border),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      PgAsyncSwitch(
                        value: isInStock,
                        onChanged: widget.canEditMenu
                            ? widget.onToggleStock
                            : null,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          isInStock ? 'Available' : 'Out of Stock',
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: isInStock
                                ? tokens.textSecondary
                                : tokens.danger,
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
                            size: 15,
                            color: tokens.textSecondary,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          padding: EdgeInsets.zero,
                        ),
                        const SizedBox(width: 2),
                        PgAsyncIconButton(
                          tooltip: 'Duplicate ${item.name}',
                          onPressed: widget.onDuplicate,
                          icon: Icon(
                            LucideIcons.copy,
                            size: 15,
                            color: tokens.textSecondary,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          padding: EdgeInsets.zero,
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildListRow(BuildContext context) {
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    final animDuration = PgMotion.duration(context, PgMotion.fast);
    final item = widget.item;
    final isInStock = item.isAvailable;
    final isHighlighted = widget.isBulkMode
        ? widget.isBulkChecked
        : widget.isSelected;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PgAsyncInkWell(
        borderRadius: BorderRadius.circular(12),
        showProgressBar: false,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: animDuration,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: isInStock ? tokens.surfaceCard : tokens.surfaceLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isHighlighted
                  ? tokens.primary
                  : (_hovered ? tokens.borderStrong : tokens.border),
              width: isHighlighted ? 1.5 : 1.0,
            ),
            boxShadow: tokens.cardShadow(
              elevated: isHighlighted || _hovered,
              reducedMotion: PgMotion.reduced(context),
            ),
          ),
          child: Row(
            children: [
              if (widget.isBulkMode) ...[
                _BulkCheckPill(checked: widget.isBulkChecked),
                const SizedBox(width: 10),
              ],
              PgVegIndicator(dietaryType: item.dietaryType, size: 13),
              const SizedBox(width: 10),
              Expanded(
                child: Opacity(
                  opacity: isInStock ? 1.0 : 0.65,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              item.name,
                              style: AppTextStyles.bodyMedium.copyWith(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: tokens.textPrimary,
                                decoration: isInStock
                                    ? TextDecoration.none
                                    : TextDecoration.lineThrough,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (item.isBestSeller && isInStock) ...[
                            const SizedBox(width: 6),
                            Text(
                              '★',
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 11.5,
                                color: tokens.secondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(
                        _metaLine(item),
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 11.5,
                          color: tokens.textSecondary,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                PgFormatters.inr(
                  item.price,
                  symbol: widget.currencySymbol,
                  trimZeroDecimals: true,
                ),
                style: AppTextStyles.mono.copyWith(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.textPrimary,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
              const SizedBox(width: 12),
              PgAsyncSwitch(
                value: isInStock,
                onChanged: widget.canEditMenu ? widget.onToggleStock : null,
              ),
              if (widget.canEditMenu) ...[
                const SizedBox(width: 4),
                PgAsyncIconButton(
                  tooltip: 'Edit ${item.name}',
                  showSuccessFeedback: false,
                  onPressed: widget.onEdit,
                  icon: Icon(
                    LucideIcons.pencil,
                    size: 15,
                    color: tokens.textSecondary,
                  ),
                  constraints: const BoxConstraints(
                    minWidth: 34,
                    minHeight: 34,
                  ),
                  padding: EdgeInsets.zero,
                ),
                PgAsyncIconButton(
                  tooltip: 'Duplicate ${item.name}',
                  onPressed: widget.onDuplicate,
                  icon: Icon(
                    LucideIcons.copy,
                    size: 15,
                    color: tokens.textSecondary,
                  ),
                  constraints: const BoxConstraints(
                    minWidth: 34,
                    minHeight: 34,
                  ),
                  padding: EdgeInsets.zero,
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
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    return AnimatedContainer(
      duration: PgMotion.duration(context, PgMotion.instant),
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        color: checked ? tokens.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: checked ? tokens.primary : tokens.borderStrong,
          width: 1.5,
        ),
      ),
      alignment: Alignment.center,
      child: checked
          ? const Icon(LucideIcons.check, size: 13, color: Colors.white)
          : null,
    );
  }
}
