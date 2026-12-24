import 'package:flutter/material.dart';

import '../../models/menu_models.dart';
import '../../theme/plategrid_theme.dart';
import '../pg_motion_widgets.dart';

/// Horizontal scrollable category pill bar (`All` / `All Popular` + live categories)
/// shared between Direct Bill and Waiter POS screens.
class PgCategoryPillStrip extends StatelessWidget {
  const PgCategoryPillStrip({
    super.key,
    required this.categories,
    required this.selectedCategoryId,
    required this.onSelected,
    this.allLabel = 'All Popular',
    this.padding = EdgeInsets.zero,
  });

  final List<MenuCategory> categories;
  final String? selectedCategoryId;
  final ValueChanged<String?> onSelected;
  final String allLabel;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: AppSpacing.minTouchTarget,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: padding,
        itemCount: categories.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (context, index) {
          if (index == 0) {
            return _CategoryPill(
              label: allLabel,
              selected: selectedCategoryId == null,
              onTap: () => onSelected(null),
            );
          }
          final cat = categories[index - 1];
          final selected = selectedCategoryId == cat.id;
          return _CategoryPill(
            label: cat.name,
            selected: selected,
            onTap: () => onSelected(selected ? null : cat.id),
          );
        },
      ),
    );
  }
}

class _CategoryPill extends StatelessWidget {
  const _CategoryPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final duration = PgMotion.duration(context, PgMotion.fast);

    return PgPressable(
      pressedScale: 0.96,
      borderRadius: AppRadius.pillBorder,
      enableHoverTint: !selected,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: AppSpacing.minTouchTarget,
        ),
        child: Center(
          child: AnimatedContainer(
            duration: duration,
            curve: PgMotion.standardEasing,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md + 2,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: selected ? colors.primary : colors.surfaceContainer,
              borderRadius: AppRadius.pillBorder,
              border: Border.all(
                color: selected ? colors.primary : colors.outlineVariant,
              ),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                fontSize: 13,
                color: selected ? colors.onPrimary : colors.onSurfaceVariant,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
