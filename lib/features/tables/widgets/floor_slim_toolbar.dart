import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import 'table_live_snapshot.dart';

/// Single slim toolbar for the Live Floor Plan:
/// - Left: Dynamic zone pills (`All Zones` + every live zone)
/// - Center: Clickable color-dot status filter legend (`Free`, `Seated`, `Dining`, `Billing`, `Rush`)
/// - Right: Compact search input + `+ Add Table` action
class FloorSlimToolbar extends StatelessWidget {
  const FloorSlimToolbar({
    super.key,
    required this.activeZone,
    required this.zones,
    required this.spotlightFilter,
    required this.searchController,
    this.searchFocusNode,
    required this.canManageTables,
    required this.onSelectZone,
    required this.onToggleSpotlight,
    required this.onSearchChanged,
    required this.onAddTable,
  });

  final String activeZone;
  final List<String> zones;
  final FloorVisualState? spotlightFilter;
  final TextEditingController searchController;
  final FocusNode? searchFocusNode;
  final bool canManageTables;
  final ValueChanged<String> onSelectZone;
  final ValueChanged<FloorVisualState> onToggleSpotlight;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onAddTable;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final cardBg = tokens.isDark ? const Color(0xFF121A28) : tokens.surfaceLow;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final isDesktopSingleRow = width >= 1200 && zones.length <= 3;
          final isPhone = width < 640;

          final zoneStrip = SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ZonePill(
                  label: 'All Zones',
                  selected: activeZone == 'All',
                  onTap: () => onSelectZone('All'),
                ),
                for (final z in zones) ...[
                  const SizedBox(width: 6),
                  _ZonePill(
                    label: z,
                    selected: activeZone == z,
                    onTap: () => onSelectZone(z),
                  ),
                ],
              ],
            ),
          );

          final statusLegend = SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < FloorVisualState.values.length; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  _StatusDotFilter(
                    state: FloorVisualState.values[i],
                    selected: spotlightFilter == FloorVisualState.values[i],
                    onTap: () =>
                        onToggleSpotlight(FloorVisualState.values[i]),
                  ),
                ],
              ],
            ),
          );

          final searchBox = _CompactTableSearch(
            controller: searchController,
            focusNode: searchFocusNode,
            width: isPhone ? double.infinity : 185,
            onChanged: onSearchChanged,
          );

          final addButton = canManageTables
              ? _AddTableButton(onPressed: onAddTable)
              : const SizedBox.shrink();

          if (isDesktopSingleRow) {
            return Row(
              children: [
                Expanded(child: zoneStrip),
                const SizedBox(width: 12),
                statusLegend,
                const SizedBox(width: 12),
                searchBox,
                if (canManageTables) ...[
                  const SizedBox(width: 8),
                  addButton,
                ],
              ],
            );
          }

          if (isPhone) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                zoneStrip,
                const SizedBox(height: 10),
                statusLegend,
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: searchBox),
                    if (canManageTables) ...[
                      const SizedBox(width: 8),
                      addButton,
                    ],
                  ],
                ),
              ],
            );
          }

          // Tablet: clean 2-row wrap
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: zoneStrip),
                  const SizedBox(width: 12),
                  searchBox,
                  if (canManageTables) ...[
                    const SizedBox(width: 8),
                    addButton,
                  ],
                ],
              ),
              const SizedBox(height: 10),
              statusLegend,
            ],
          );
        },
      ),
    );
  }
}

class _ZonePill extends StatelessWidget {
  const _ZonePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final duration = PgMotion.duration(context, PgMotion.fast);

    final bg = selected
        ? tokens.electricApricot
        : (tokens.isDark ? const Color(0xFF151D2C) : tokens.surfaceDefault);
    final borderColor =
        selected ? tokens.electricApricot : tokens.hairlineBorder;
    final textColor = selected
        ? const Color(0xFFFFFFFF)
        : tokens.textSecondary;

    return PgPressable(
      passThroughPointers: true,
      pressedScale: 0.96,
      borderRadius: AppRadius.pillBorder,
      enableHoverTint: false,
      child: InkWell(
        borderRadius: AppRadius.pillBorder,
        onTap: onTap,
        child: AnimatedContainer(
          duration: duration,
          curve: PgMotion.standardEasing,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: AppRadius.pillBorder,
            border: Border.all(color: borderColor),
          ),
          child: Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: textColor,
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusDotFilter extends StatelessWidget {
  const _StatusDotFilter({
    required this.state,
    required this.selected,
    required this.onTap,
  });

  final FloorVisualState state;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final dotColor = state.accentColor(tokens);
    final duration = PgMotion.duration(context, PgMotion.fast);

    return Tooltip(
      message: selected
          ? 'Clear ${state.label} filter'
          : 'Spotlight ${state.label} tables',
      child: InkWell(
        borderRadius: AppRadius.pillBorder,
        onTap: onTap,
        child: AnimatedContainer(
          duration: duration,
          curve: PgMotion.standardEasing,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? dotColor.withValues(alpha: 0.16)
                : Colors.transparent,
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: selected
                  ? dotColor.withValues(alpha: 0.75)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                state.label,
                style: AppTextStyles.caption.copyWith(
                  color: selected ? tokens.textPrimary : tokens.textSecondary,
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactTableSearch extends StatefulWidget {
  const _CompactTableSearch({
    required this.controller,
    this.focusNode,
    required this.width,
    required this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final double width;
  final ValueChanged<String> onChanged;

  @override
  State<_CompactTableSearch> createState() => _CompactTableSearchState();
}

class _CompactTableSearchState extends State<_CompactTableSearch> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void didUpdateWidget(covariant _CompactTableSearch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final fillColor =
        tokens.isDark ? const Color(0xFF0F1623) : tokens.surfaceDefault;
    final hasText = widget.controller.text.isNotEmpty;

    return SizedBox(
      width: widget.width,
      height: 38,
      child: TextField(
        controller: widget.controller,
        focusNode: widget.focusNode,
        onChanged: widget.onChanged,
        style: AppTextStyles.caption.copyWith(
          color: tokens.textPrimary,
          fontSize: 12.5,
        ),
        decoration: InputDecoration(
          hintText: 'Search table...',
          hintStyle: AppTextStyles.caption.copyWith(
            color: tokens.textMuted,
            fontSize: 12.5,
          ),
          filled: true,
          fillColor: fillColor,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 9,
          ),
          prefixIcon: Icon(
            LucideIcons.search,
            size: 14,
            color: tokens.textMuted,
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 34,
            minHeight: 36,
          ),
          suffixIcon: hasText
              ? IconButton(
                  tooltip: 'Clear search',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 30,
                    minHeight: 30,
                  ),
                  icon: Icon(
                    LucideIcons.x,
                    size: 14,
                    color: tokens.textSecondary,
                  ),
                  onPressed: () {
                    widget.controller.clear();
                    widget.onChanged('');
                  },
                )
              : null,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: tokens.hairlineBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: tokens.hairlineBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: tokens.electricApricot, width: 1.4),
          ),
        ),
      ),
    );
  }
}

class _AddTableButton extends StatelessWidget {
  const _AddTableButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final bg = tokens.isDark ? const Color(0xFF151D2C) : tokens.surfaceDefault;

    return PgPressable(
      passThroughPointers: true,
      pressedScale: 0.97,
      borderRadius: BorderRadius.circular(10),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: tokens.hairlineBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.plus,
                  size: 15,
                  color: tokens.electricApricot,
                ),
                const SizedBox(width: 6),
                Text(
                  'Add Table',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
