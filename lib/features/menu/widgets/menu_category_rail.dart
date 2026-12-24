import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import 'menu_catalog_models.dart';

/// Left category rail for desktop/tablet (`220px` / `200px`) or horizontal
/// scrollable pill strip on mobile (`< 840px`).
class MenuCategoryRail extends StatelessWidget {
  const MenuCategoryRail({
    super.key,
    required this.categories,
    required this.categoryItemCounts,
    required this.totalItemCount,
    required this.activeCategoryId,
    required this.canEditMenu,
    required this.onSelectCategory,
    required this.onOpenCategoryManager,
    this.isHorizontal = false,
  });

  final List<MenuCategory> categories;
  final Map<String, int> categoryItemCounts;
  final int totalItemCount;
  final String activeCategoryId;
  final bool canEditMenu;
  final ValueChanged<String> onSelectCategory;
  final FutureOr<void> Function() onOpenCategoryManager;
  final bool isHorizontal;

  @override
  Widget build(BuildContext context) {
    if (isHorizontal) {
      return _buildHorizontalBar(context);
    }
    return _buildVerticalRail(context);
  }

  Widget _buildVerticalRail(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'CATEGORIES',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                if (canEditMenu)
                  PgAsyncInkWell(
                    borderRadius: AppRadius.controlBorder,
                    showProgressBar: false,
                    onTap: onOpenCategoryManager,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: colors.primary.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.plus,
                            size: 12,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            'Add',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: colors.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.sm),
              children: [
                _VerticalCategoryRow(
                  icon: LucideIcons.layoutGrid,
                  label: 'All Items',
                  count: totalItemCount,
                  selected: activeCategoryId == 'all',
                  isHidden: false,
                  canEdit: false,
                  onTap: () => onSelectCategory('all'),
                ),
                const SizedBox(height: 4),
                for (final cat in categories) ...[
                  _VerticalCategoryRow(
                    icon: resolveMenuCategoryIcon(cat.name),
                    label: cat.name,
                    count: categoryItemCounts[cat.id] ?? 0,
                    selected: activeCategoryId == cat.id,
                    isHidden: !cat.isActive,
                    canEdit: canEditMenu,
                    onTap: () => onSelectCategory(cat.id),
                    onEdit: canEditMenu ? onOpenCategoryManager : null,
                  ),
                  const SizedBox(height: 4),
                ],
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: PgAsyncInkWell(
              borderRadius: AppRadius.controlBorder,
              showProgressBar: false,
              onTap: onOpenCategoryManager,
              child: Container(
                constraints: const BoxConstraints(
                  minHeight: AppSpacing.minTouchTarget - 6,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: AppRadius.controlBorder,
                  border: Border.all(color: colors.outlineVariant),
                ),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.layers,
                      size: 15,
                      color: tokens.secondary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'Manage Categories',
                        style: AppTextStyles.caption.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHigh,
                        borderRadius: AppRadius.pillBorder,
                      ),
                      child: Text(
                        categories.length.toString(),
                        style: AppTextStyles.monoSmall.copyWith(
                          fontSize: 11,
                          color: colors.onSurfaceVariant,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHorizontalBar(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _HorizontalCategoryPill(
              icon: LucideIcons.layoutGrid,
              label: 'All Items',
              count: totalItemCount,
              selected: activeCategoryId == 'all',
              onTap: () => onSelectCategory('all'),
            ),
            for (final cat in categories) ...[
              const SizedBox(width: AppSpacing.xs),
              _HorizontalCategoryPill(
                icon: resolveMenuCategoryIcon(cat.name),
                label: cat.isActive ? cat.name : '${cat.name} (Hidden)',
                count: categoryItemCounts[cat.id] ?? 0,
                selected: activeCategoryId == cat.id,
                muted: !cat.isActive,
                onTap: () => onSelectCategory(cat.id),
              ),
            ],
            const SizedBox(width: AppSpacing.xs),
            PgAsyncInkWell(
              borderRadius: AppRadius.pillBorder,
              showProgressBar: false,
              onTap: onOpenCategoryManager,
              child: Container(
                constraints: const BoxConstraints(minHeight: 40),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: AppRadius.pillBorder,
                  border: Border.all(color: colors.outlineVariant),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.layers,
                      size: 14,
                      color: colors.secondary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Categories',
                      style: AppTextStyles.caption.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VerticalCategoryRow extends StatefulWidget {
  const _VerticalCategoryRow({
    required this.icon,
    required this.label,
    required this.count,
    required this.selected,
    required this.isHidden,
    required this.canEdit,
    required this.onTap,
    this.onEdit,
  });

  final IconData icon;
  final String label;
  final int count;
  final bool selected;
  final bool isHidden;
  final bool canEdit;
  final VoidCallback onTap;
  final FutureOr<void> Function()? onEdit;

  @override
  State<_VerticalCategoryRow> createState() => _VerticalCategoryRowState();
}

class _VerticalCategoryRowState extends State<_VerticalCategoryRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    final animDuration = PgMotion.duration(context, PgMotion.fast);

    final bg = widget.selected
        ? colors.primary.withValues(alpha: 0.14)
        : (_hovered ? colors.surfaceContainerHigh : Colors.transparent);
    final borderColor = widget.selected
        ? colors.primary.withValues(alpha: 0.45)
        : Colors.transparent;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PgAsyncInkWell(
        borderRadius: BorderRadius.circular(11),
        showProgressBar: false,
        onTap: widget.onTap,
        onLongPress: widget.onEdit == null ? null : () => widget.onEdit!(),
        child: AnimatedContainer(
          duration: animDuration,
          curve: PgMotion.standardEasing,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: widget.selected
                      ? colors.primary.withValues(alpha: 0.16)
                      : colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: widget.selected
                        ? colors.primary.withValues(alpha: 0.35)
                        : colors.outlineVariant,
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(
                  widget.icon,
                  size: 14,
                  color: widget.selected
                      ? colors.primary
                      : (widget.isHidden
                            ? tokens.textMuted
                            : colors.onSurfaceVariant),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.label,
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontSize: 13,
                        fontWeight: widget.selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: widget.selected
                            ? colors.primary
                            : (widget.isHidden
                                  ? tokens.textMuted
                                  : colors.onSurface),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (widget.isHidden)
                      Text(
                        'Hidden on QR',
                        style: AppTextStyles.label.copyWith(
                          fontSize: 10,
                          letterSpacing: 0.2,
                          color: tokens.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
              if (_hovered && widget.canEdit && widget.onEdit != null) ...[
                InkWell(
                  onTap: () => widget.onEdit!(),
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      LucideIcons.pencil,
                      size: 13,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
              ],
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: widget.selected
                      ? colors.primary.withValues(alpha: 0.18)
                      : colors.surfaceContainerLow,
                  borderRadius: AppRadius.pillBorder,
                ),
                child: Text(
                  widget.count.toString(),
                  style: AppTextStyles.monoSmall.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: widget.selected
                        ? colors.primary
                        : colors.onSurfaceVariant,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HorizontalCategoryPill extends StatelessWidget {
  const _HorizontalCategoryPill({
    required this.icon,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.muted = false,
  });

  final IconData icon;
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    final animDuration = PgMotion.duration(context, PgMotion.fast);

    return PgAsyncInkWell(
      borderRadius: AppRadius.pillBorder,
      showProgressBar: false,
      onTap: onTap,
      child: AnimatedContainer(
        duration: animDuration,
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: selected
              ? colors.primary.withValues(alpha: 0.14)
              : colors.surfaceContainerLow,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected
                ? colors.primary.withValues(alpha: 0.55)
                : colors.outlineVariant,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: selected
                  ? colors.primary
                  : (muted ? tokens.textMuted : colors.onSurfaceVariant),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: AppTextStyles.caption.copyWith(
                color: selected
                    ? colors.primary
                    : (muted ? tokens.textMuted : colors.onSurface),
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: selected
                    ? colors.primary.withValues(alpha: 0.18)
                    : colors.surfaceContainerHigh,
                borderRadius: AppRadius.pillBorder,
              ),
              child: Text(
                count.toString(),
                style: AppTextStyles.monoSmall.copyWith(
                  fontSize: 11,
                  color: selected ? colors.primary : colors.onSurfaceVariant,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
