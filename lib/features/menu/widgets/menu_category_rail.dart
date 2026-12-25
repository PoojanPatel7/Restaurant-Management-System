import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import 'menu_catalog_models.dart';

/// Clean macOS Finder-style category sidebar on desktop/tablet,
/// or horizontal pill strip on mobile (`< 840px`).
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
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;

    return Container(
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.border),
        boxShadow: tokens.cardShadow(reducedMotion: PgMotion.reduced(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.sm + 2,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'CATEGORIES',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.7,
                      color: tokens.textMuted,
                    ),
                  ),
                ),
                if (canEditMenu)
                  InkWell(
                    borderRadius: BorderRadius.circular(7),
                    onTap: () {
                      onOpenCategoryManager();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.plus,
                            size: 13,
                            color: tokens.primary,
                          ),
                          const SizedBox(width: 2),
                          Text(
                            'Add',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.sm,
                2,
                AppSpacing.sm,
                AppSpacing.sm,
              ),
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
                const SizedBox(height: 2),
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
                  const SizedBox(height: 2),
                ],
              ],
            ),
          ),
          Divider(height: 1, color: tokens.border),
          InkWell(
            onTap: () {
              onOpenCategoryManager();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: 12,
              ),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.layers,
                    size: 14,
                    color: tokens.textSecondary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Manage Categories',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 14,
                    color: tokens.textMuted,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHorizontalBar(BuildContext context) {
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          _HorizontalCategoryPill(
            label: 'All Items',
            count: totalItemCount,
            selected: activeCategoryId == 'all',
            onTap: () => onSelectCategory('all'),
          ),
          for (final cat in categories) ...[
            const SizedBox(width: AppSpacing.xs + 2),
            _HorizontalCategoryPill(
              label: cat.isActive ? cat.name : '${cat.name} (Hidden)',
              count: categoryItemCounts[cat.id] ?? 0,
              selected: activeCategoryId == cat.id,
              muted: !cat.isActive,
              onTap: () => onSelectCategory(cat.id),
            ),
          ],
          const SizedBox(width: AppSpacing.xs + 2),
          PgAsyncInkWell(
            borderRadius: AppRadius.pillBorder,
            showProgressBar: false,
            onTap: onOpenCategoryManager,
            child: Container(
              constraints: const BoxConstraints(minHeight: 36),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: tokens.surfaceCard,
                borderRadius: AppRadius.pillBorder,
                border: Border.all(color: tokens.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.layers,
                    size: 13.5,
                    color: tokens.textSecondary,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'Categories',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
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
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    final animDuration = PgMotion.duration(context, PgMotion.fast);

    final bg = widget.selected
        ? tokens.primaryTint
        : (_hovered ? tokens.surfaceHover : Colors.transparent);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PgAsyncInkWell(
        borderRadius: BorderRadius.circular(9),
        showProgressBar: false,
        onTap: widget.onTap,
        onLongPress: widget.onEdit == null ? null : () => widget.onEdit!(),
        child: AnimatedContainer(
          duration: animDuration,
          curve: PgMotion.standardEasing,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            children: [
              Icon(
                widget.icon,
                size: 15,
                color: widget.selected
                    ? tokens.primary
                    : (widget.isHidden
                          ? tokens.textMuted
                          : tokens.textSecondary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.label,
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontSize: 13.5,
                        fontWeight: widget.selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: widget.selected
                            ? tokens.primary
                            : (widget.isHidden
                                  ? tokens.textMuted
                                  : tokens.textPrimary),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (widget.isHidden)
                      Text(
                        'Hidden on QR',
                        style: AppTextStyles.label.copyWith(
                          fontSize: 10,
                          letterSpacing: 0.1,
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
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      LucideIcons.pencil,
                      size: 12.5,
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
              ],
              Text(
                widget.count.toString(),
                style: AppTextStyles.caption.copyWith(
                  fontSize: 12,
                  fontWeight: widget.selected
                      ? FontWeight.w600
                      : FontWeight.w500,
                  color: widget.selected ? tokens.primary : tokens.textMuted,
                  fontFeatures: AppTextStyles.tabular,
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
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.muted = false,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    final animDuration = PgMotion.duration(context, PgMotion.fast);

    return PgAsyncInkWell(
      borderRadius: AppRadius.pillBorder,
      showProgressBar: false,
      onTap: onTap,
      child: AnimatedContainer(
        duration: animDuration,
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? tokens.primaryTint : tokens.surfaceCard,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected
                ? tokens.primary.withValues(alpha: 0.35)
                : tokens.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: AppTextStyles.caption.copyWith(
                color: selected
                    ? tokens.primary
                    : (muted ? tokens.textMuted : tokens.textPrimary),
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              count.toString(),
              style: AppTextStyles.caption.copyWith(
                fontSize: 11.5,
                color: selected ? tokens.primary : tokens.textMuted,
                fontFeatures: AppTextStyles.tabular,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
