import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import '../reports_calculator.dart';

/// Interactive Live Table Floor Plan Mini-Map rendered on the right 35% of the
/// Command Center middle bento row.
class DashboardFloorMiniMap extends StatelessWidget {
  const DashboardFloorMiniMap({
    super.key,
    required this.entries,
    required this.onOpenFloorPlan,
    required this.onSelectTable,
  });

  final List<DashboardTableEntry> entries;
  final VoidCallback? onOpenFloorPlan;
  final ValueChanged<DashboardTableEntry>? onSelectTable;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    return PgFadeSlideIn(
      beginOffset: const Offset(0, 10),
      child: PgCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  LucideIcons.layoutGrid,
                  size: 18,
                  color: tokens.neonCyan,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Live Table Floor Plan Mini-Map',
                    style: AppTextStyles.h3.copyWith(color: tokens.textPrimary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (onOpenFloorPlan != null)
                  PgButton(
                    label: 'Open Floor',
                    variant: PgButtonVariant.ghost,
                    compact: true,
                    trailingIcon: LucideIcons.arrowRight,
                    onPressed: onOpenFloorPlan,
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            if (entries.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
                child: PgEmptyState(
                  icon: LucideIcons.grid,
                  title: 'No dining tables yet',
                  message:
                      'Add tables in the Floor Plan workspace to monitor live table statuses here.',
                ),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth >= 340 ? 4 : 3;
                  const spacing = AppSpacing.sm;
                  final tileWidth = math.max(
                    68.0,
                    (constraints.maxWidth - (spacing * (cols - 1))) / cols,
                  );

                  final grid = Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: [
                      for (final entry in entries)
                        SizedBox(
                          width: tileWidth,
                          child: _MiniMapTableTile(
                            entry: entry,
                            onTap: onSelectTable != null
                                ? () => onSelectTable!(entry)
                                : onOpenFloorPlan,
                          ),
                        ),
                    ],
                  );

                  if (entries.length > 12) {
                    return ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 248),
                      child: SingleChildScrollView(child: grid),
                    );
                  }
                  return grid;
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _MiniMapTableTile extends StatelessWidget {
  const _MiniMapTableTile({required this.entry, this.onTap});

  final DashboardTableEntry entry;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reducedMotion = PgMotion.reduced(context);

    late final Color borderColor;
    late final Color fillColor;
    late final Color statusColor;
    late final String statusText;
    Color? glowColor;

    if (entry.isOverdue) {
      borderColor = tokens.cyberViolet;
      fillColor = tokens.cyberViolet.withValues(alpha: 0.16);
      statusColor = tokens.isDark ? const Color(0xFFD6C2FF) : tokens.cyberViolet;
      statusText = 'Rush';
      glowColor = tokens.cyberViolet;
    } else {
      switch (entry.effectiveStatus) {
        case TableStatus.free:
          borderColor = tokens.hairlineBorder;
          fillColor = tokens.surfaceLow;
          statusColor = tokens.textSecondary;
          statusText = 'Vacant';
        case TableStatus.draftCart:
          borderColor = tokens.electricApricot;
          fillColor = tokens.electricApricot.withValues(alpha: 0.14);
          statusColor = tokens.electricApricot;
          statusText = 'Occupied';
          glowColor = tokens.electricApricot;
        case TableStatus.activeSession:
          borderColor = tokens.neonCyan;
          fillColor = tokens.neonCyan.withValues(alpha: 0.13);
          statusColor = tokens.neonCyan;
          statusText = 'Dining';
          glowColor = tokens.neonCyan;
        case TableStatus.billPrinted:
          borderColor = tokens.amberWarn;
          fillColor = tokens.amberWarn.withValues(alpha: 0.14);
          statusColor = tokens.amberWarn;
          statusText = 'Billing';
          glowColor = tokens.amberWarn;
      }
    }

    final isLive = glowColor != null;
    final card = AnimatedContainer(
      duration: PgMotion.duration(context, PgMotion.fast),
      curve: PgMotion.standardEasing,
      constraints: const BoxConstraints(minHeight: 62),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: AppRadius.controlBorder,
        border: Border.all(
          color: borderColor,
          width: isLive ? 1.5 : 1.0,
        ),
        boxShadow: isLive && !reducedMotion && tokens.isDark
            ? [
                BoxShadow(
                  color: glowColor.withValues(alpha: 0.26),
                  blurRadius: 14,
                  spreadRadius: 0,
                ),
              ]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  entry.table.code,
                  style: AppTextStyles.monoSmall.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: isLive ? statusColor : tokens.textMuted,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            statusText,
            style: AppTextStyles.caption.copyWith(
              color: statusColor,
              fontSize: 10.5,
              fontWeight: isLive ? FontWeight.w700 : FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );

    if (onTap == null) return card;

    return Tooltip(
      message: '${entry.table.name} (${entry.table.zone}) · $statusText',
      child: PgPressable(
        passThroughPointers: true,
        pressedScale: 0.97,
        borderRadius: AppRadius.controlBorder,
        child: Material(
          color: Colors.transparent,
          borderRadius: AppRadius.controlBorder,
          child: InkWell(
            onTap: onTap,
            borderRadius: AppRadius.controlBorder,
            child: card,
          ),
        ),
      ),
    );
  }
}
