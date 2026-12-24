import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import 'audit_log_classifier.dart';

/// Distinct staff actor entry for the toolbar dropdown.
class AuditStaffOption {
  const AuditStaffOption({
    required this.id,
    required this.label,
  });

  final String id;
  final String label;
}

/// Unified filter toolbar containing search, 5 semantic category pills,
/// date range dropdown, staff actor dropdown, and guarded reset action.
class AuditFilterToolbar extends StatelessWidget {
  const AuditFilterToolbar({
    super.key,
    required this.availableWidth,
    required this.searchController,
    required this.searchFocusNode,
    required this.activeCategory,
    required this.activeDatePreset,
    required this.activeUserId,
    required this.staffOptions,
    required this.hasActiveFilters,
    required this.onSearchChanged,
    required this.onCategorySelected,
    required this.onDatePresetChanged,
    required this.onUserChanged,
    required this.onClearFilters,
  });

  final double availableWidth;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final AuditEventCategory activeCategory;
  final AuditDatePreset activeDatePreset;
  final String? activeUserId;
  final List<AuditStaffOption> staffOptions;
  final bool hasActiveFilters;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<AuditEventCategory> onCategorySelected;
  final ValueChanged<AuditDatePreset> onDatePresetChanged;
  final ValueChanged<String?> onUserChanged;
  final FutureOr<void> Function() onClearFilters;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isWide = availableWidth >= 1120;
    final isMobile = availableWidth < 740;

    final searchField = PgSearchField(
      key: const Key('logs_search_field'),
      controller: searchController,
      focusNode: searchFocusNode,
      hintText: 'Search staff, bill #, action...',
      showShortcutBadge: false,
      onChanged: onSearchChanged,
    );

    final categoryPills = Wrap(
      spacing: AppSpacing.xs + 2,
      runSpacing: AppSpacing.xs + 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final cat in AuditEventCategory.filterPills)
          _CategoryFilterPill(
            key: Key('logs_category_${cat.name}'),
            label: cat.label,
            selected: activeCategory == cat,
            onTap: () => onCategorySelected(cat),
          ),
      ],
    );

    final dateDropdown = _CompactDropdownPill<AuditDatePreset>(
      dropdownKey: const Key('logs_date_dropdown'),
      icon: LucideIcons.calendar,
      value: activeDatePreset,
      items: [
        for (final preset in AuditDatePreset.values)
          DropdownMenuItem<AuditDatePreset>(
            value: preset,
            child: Text(
              preset.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (next) {
        if (next != null) onDatePresetChanged(next);
      },
    );

    final safeUserValue = staffOptions.any((s) => s.id == activeUserId)
        ? activeUserId
        : null;

    final staffDropdown = _CompactDropdownPill<String?>(
      dropdownKey: const Key('logs_user_filter'),
      icon: LucideIcons.user,
      value: safeUserValue,
      items: [
        const DropdownMenuItem<String?>(
          value: null,
          child: Text(
            'All Staff',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        for (final opt in staffOptions)
          DropdownMenuItem<String?>(
            value: opt.id,
            child: Text(
              opt.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: onUserChanged,
    );

    final clearBtn = hasActiveFilters
        ? PgButton(
            key: const Key('logs_clear_filters_btn'),
            label: 'Clear',
            icon: LucideIcons.rotateCcw,
            variant: PgButtonVariant.ghost,
            compact: true,
            actionKey: 'audit_clear_filters',
            onPressedAsync: onClearFilters,
          )
        : null;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: isWide
          ? Row(
              children: [
                SizedBox(
                  width: 248,
                  child: searchField,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: categoryPills),
                const SizedBox(width: AppSpacing.md),
                SizedBox(width: 146, child: dateDropdown),
                const SizedBox(width: AppSpacing.sm),
                SizedBox(width: 172, child: staffDropdown),
                if (clearBtn != null) ...[
                  const SizedBox(width: AppSpacing.xs),
                  clearBtn,
                ],
              ],
            )
          : isMobile
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                searchField,
                const SizedBox(height: AppSpacing.sm + 2),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final cat in AuditEventCategory.filterPills) ...[
                        _CategoryFilterPill(
                          key: Key('logs_category_${cat.name}'),
                          label: cat.label,
                          selected: activeCategory == cat,
                          onTap: () => onCategorySelected(cat),
                        ),
                        const SizedBox(width: AppSpacing.xs + 2),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.sm + 2),
                Row(
                  children: [
                    Expanded(child: dateDropdown),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: staffDropdown),
                  ],
                ),
                if (clearBtn != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Align(alignment: Alignment.centerRight, child: clearBtn),
                ],
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(flex: 3, child: searchField),
                    const SizedBox(width: AppSpacing.sm),
                    SizedBox(width: 146, child: dateDropdown),
                    const SizedBox(width: AppSpacing.sm),
                    SizedBox(width: 172, child: staffDropdown),
                    if (clearBtn != null) ...[
                      const SizedBox(width: AppSpacing.xs),
                      clearBtn,
                    ],
                  ],
                ),
                const SizedBox(height: AppSpacing.sm + 2),
                categoryPills,
              ],
            ),
    );
  }
}

class _CategoryFilterPill extends StatelessWidget {
  const _CategoryFilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final animDuration = PgMotion.duration(context, PgMotion.fast);

    return PgAsyncInkWell(
      onTap: onTap,
      borderRadius: AppRadius.pillBorder,
      showProgressBar: false,
      debounceCooldown: Duration.zero,
      child: AnimatedContainer(
        duration: animDuration,
        curve: PgMotion.standardEasing,
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md + 2,
          vertical: AppSpacing.xs + 2,
        ),
        decoration: BoxDecoration(
          color: selected ? colors.primary : colors.surfaceContainerHigh,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected ? colors.primary : colors.outlineVariant,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            color: selected ? colors.onPrimary : colors.onSurfaceVariant,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _CompactDropdownPill<T> extends StatelessWidget {
  const _CompactDropdownPill({
    required this.dropdownKey,
    required this.icon,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final Key dropdownKey;
  final IconData icon;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm + 2),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: colors.outlineVariant),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          key: dropdownKey,
          value: value,
          isExpanded: true,
          dropdownColor: colors.surfaceContainerHigh,
          icon: Icon(
            LucideIcons.chevronDown,
            size: 16,
            color: colors.onSurfaceVariant,
          ),
          style: AppTextStyles.caption.copyWith(
            color: colors.onSurface,
            fontWeight: FontWeight.w600,
          ),
          selectedItemBuilder: (context) {
            return items.map((item) {
              return Row(
                children: [
                  Icon(icon, size: 14, color: colors.onSurfaceVariant),
                  const SizedBox(width: AppSpacing.xs + 2),
                  Expanded(
                    child: DefaultTextStyle.merge(
                      style: AppTextStyles.caption.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                      child: item.child,
                    ),
                  ),
                ],
              );
            }).toList();
          },
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }
}
