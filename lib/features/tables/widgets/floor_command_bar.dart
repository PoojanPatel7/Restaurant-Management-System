import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';
import 'table_live_snapshot.dart';

/// Top command bar for the Live Floor Plan: dynamic subtitle telemetry,
/// scrollable zone tabs, interactive status spotlight filters, and actions.
class FloorCommandBar extends StatelessWidget {
  const FloorCommandBar({
    super.key,
    required this.activeZone,
    required this.zones,
    required this.allSnapshots,
    required this.visibleSnapshots,
    required this.spotlightFilter,
    required this.searchController,
    required this.isEditMode,
    required this.canManageTables,
    required this.hasQrStudio,
    required this.now,
    required this.onSelectZone,
    required this.onToggleSpotlight,
    required this.onSearchChanged,
    required this.onToggleEditMode,
    required this.onOpenQrStudio,
    required this.onAddTable,
  });

  final String activeZone;
  final List<String> zones;
  final List<TableLiveSnapshot> allSnapshots;
  final List<TableLiveSnapshot> visibleSnapshots;
  final FloorVisualState? spotlightFilter;
  final TextEditingController searchController;
  final bool isEditMode;
  final bool canManageTables;
  final bool hasQrStudio;
  final DateTime now;
  final ValueChanged<String> onSelectZone;
  final ValueChanged<FloorVisualState> onToggleSpotlight;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onToggleEditMode;
  final VoidCallback onOpenQrStudio;
  final VoidCallback onAddTable;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    var totalSeats = 0;
    var seatedGuests = 0;
    var vacantCount = 0;
    var liveCount = 0;
    var diningCount = 0;
    var billingCount = 0;
    var rushCount = 0;

    for (final s in visibleSnapshots) {
      totalSeats += s.table.capacity;
      seatedGuests += s.activeGuestCount;
      switch (s.visualState) {
        case FloorVisualState.vacant:
        case FloorVisualState.preBooked:
          vacantCount++;
        case FloorVisualState.live:
          liveCount++;
        case FloorVisualState.dining:
          diningCount++;
        case FloorVisualState.billing:
          billingCount++;
        case FloorVisualState.rush:
          rushCount++;
      }
    }

    final occupancyPct =
        totalSeats <= 0 ? 0 : ((seatedGuests / totalSeats) * 100).round().clamp(0, 100);
    final zoneDisplay = activeZone == 'All' ? 'All Zones' : activeZone;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header Row
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.sm,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Live Floor Plan',
                  style: AppTextStyles.h1.copyWith(color: tokens.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  '$zoneDisplay • ${PgFormatters.dateTime(now)} • $seatedGuests/$totalSeats Seated ($occupancyPct% Occupied)',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (hasQrStudio && canManageTables)
                  PgButton(
                    label: 'QR Studio',
                    icon: LucideIcons.qrCode,
                    variant: PgButtonVariant.outline,
                    compact: true,
                    onPressed: onOpenQrStudio,
                  ),
                if (canManageTables)
                  PgButton(
                    label: isEditMode ? 'Editing Layout' : 'Edit Layout',
                    icon: LucideIcons.move,
                    variant: isEditMode
                        ? PgButtonVariant.secondary
                        : PgButtonVariant.outline,
                    compact: true,
                    onPressed: onToggleEditMode,
                  ),
                if (canManageTables)
                  PgButton(
                    label: 'Add Table',
                    icon: LucideIcons.plus,
                    compact: true,
                    onPressed: onAddTable,
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        // Unified Toolbar Card
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: tokens.surfaceLow,
            borderRadius: AppRadius.cardBorder,
            border: Border.all(color: tokens.hairlineBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Row 1: Zone tabs + Search
              LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 780;
                  final zoneStrip = SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _ZoneTabPill(
                          label: 'All Zones',
                          count: allSnapshots.length,
                          selected: activeZone == 'All',
                          onTap: () => onSelectZone('All'),
                        ),
                        for (final z in zones) ...[
                          const SizedBox(width: AppSpacing.sm),
                          _ZoneTabPill(
                            label: z,
                            count: allSnapshots
                                .where((s) => s.table.zone == z)
                                .length,
                            selected: activeZone == z,
                            onTap: () => onSelectZone(z),
                          ),
                        ],
                      ],
                    ),
                  );

                  final searchField = SizedBox(
                    width: wide ? 260 : double.infinity,
                    child: PgSearchField(
                      controller: searchController,
                      hintText: 'Search table, waiter, order...',
                      onChanged: onSearchChanged,
                    ),
                  );

                  if (wide) {
                    return Row(
                      children: [
                        Expanded(child: zoneStrip),
                        const SizedBox(width: AppSpacing.md),
                        searchField,
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      zoneStrip,
                      const SizedBox(height: AppSpacing.sm),
                      searchField,
                    ],
                  );
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              Divider(height: 1, color: tokens.hairlineBorder),
              const SizedBox(height: AppSpacing.sm),

              // Row 2: Interactive Status Legend / Spotlight Filter Pills
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _StatusFilterPill(
                      label: FloorVisualState.vacant.label,
                      count: vacantCount,
                      dotColor: tokens.textMuted,
                      selected: spotlightFilter == FloorVisualState.vacant,
                      onTap: () => onToggleSpotlight(FloorVisualState.vacant),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    _StatusFilterPill(
                      label: FloorVisualState.live.label,
                      count: liveCount,
                      dotColor: tokens.tableSeatedColor,
                      selected: spotlightFilter == FloorVisualState.live,
                      onTap: () => onToggleSpotlight(FloorVisualState.live),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    _StatusFilterPill(
                      label: FloorVisualState.dining.label,
                      count: diningCount,
                      dotColor: tokens.tableDiningColor,
                      selected: spotlightFilter == FloorVisualState.dining,
                      onTap: () => onToggleSpotlight(FloorVisualState.dining),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    _StatusFilterPill(
                      label: FloorVisualState.billing.label,
                      count: billingCount,
                      dotColor: tokens.tableBillingColor,
                      selected: spotlightFilter == FloorVisualState.billing,
                      onTap: () => onToggleSpotlight(FloorVisualState.billing),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    _StatusFilterPill(
                      label: FloorVisualState.rush.label,
                      count: rushCount,
                      dotColor: tokens.tableOverdueColor,
                      selected: spotlightFilter == FloorVisualState.rush,
                      onTap: () => onToggleSpotlight(FloorVisualState.rush),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ZoneTabPill extends StatelessWidget {
  const _ZoneTabPill({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PgPressable(
      passThroughPointers: true,
      borderRadius: AppRadius.pillBorder,
      pressedScale: 0.96,
      child: PgAsyncInkWell(
        borderRadius: AppRadius.pillBorder,
        showProgressBar: false,
        onTap: onTap,
        child: AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.fast),
          curve: PgMotion.standardEasing,
          constraints: const BoxConstraints(minHeight: 38),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: 6,
          ),
          decoration: BoxDecoration(
            color: selected ? tokens.primary : tokens.surfaceDefault,
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: selected ? tokens.primary : tokens.hairlineBorder,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: AppTextStyles.caption.copyWith(
                  color: selected ? tokens.onPrimary : tokens.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: selected
                      ? tokens.onPrimary.withValues(alpha: 0.16)
                      : tokens.surfaceHigh,
                  borderRadius: AppRadius.pillBorder,
                ),
                child: Text(
                  count.toString(),
                  style: AppTextStyles.monoSmall.copyWith(
                    color: selected
                        ? tokens.onPrimary
                        : tokens.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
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

class _StatusFilterPill extends StatelessWidget {
  const _StatusFilterPill({
    required this.label,
    required this.count,
    required this.dotColor,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final Color dotColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PgAsyncInkWell(
      borderRadius: AppRadius.pillBorder,
      showProgressBar: false,
      onTap: onTap,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? dotColor.withValues(alpha: 0.18)
              : tokens.surfaceDefault,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected ? dotColor : tokens.hairlineBorder,
            width: selected ? 1.4 : 1.0,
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
              label,
              style: AppTextStyles.caption.copyWith(
                color: tokens.textPrimary,
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              count.toString(),
              style: AppTextStyles.monoSmall.copyWith(
                color: selected ? dotColor : tokens.textSecondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
