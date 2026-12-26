import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';
import 'table_live_snapshot.dart';

/// One-handed smartphone floor view (`< 680px`) with compact header, conditional
/// Antique Brass pending-QR banner, zone pills, and 2-column chair-pill tiles.
class FloorMobileTablesView extends StatelessWidget {
  const FloorMobileTablesView({
    super.key,
    required this.activeZone,
    required this.zones,
    required this.snapshots,
    required this.pendingQrCount,
    required this.cloudStatus,
    required this.currencySymbol,
    required this.onSelectZone,
    required this.onTapQrBanner,
    required this.onTapTable,
    this.onAddTable,
    this.showThemeToggle = true,
  });

  final String activeZone;
  final List<String> zones;
  final List<TableLiveSnapshot> snapshots;
  final int pendingQrCount;
  final CloudSyncStatus cloudStatus;
  final String currencySymbol;
  final ValueChanged<String> onSelectZone;
  final VoidCallback onTapQrBanner;
  final ValueChanged<TableLiveSnapshot> onTapTable;
  final VoidCallback? onAddTable;
  final bool showThemeToggle;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;

    final statusDotColor = cloudStatus.isOnline
        ? colors.primary
        : (cloudStatus.isPaired ? tokens.lanWarningColor : colors.onSurfaceVariant);

    return ColoredBox(
      color: colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Compact Header
          Container(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm + 2,
              AppSpacing.md,
              AppSpacing.sm + 2,
            ),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              border: Border(
                bottom: BorderSide(color: colors.outlineVariant),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Tables • $activeZone',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.h2.copyWith(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: colors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: statusDotColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '${snapshots.length} Tables • '
                              '${cloudStatus.isOnline ? 'Cloud Live' : (cloudStatus.isPaired ? 'Offline Outbox' : 'Local Mode')}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 11.5,
                                color: colors.onSurfaceVariant,
                                fontFeatures: AppTextStyles.tabular,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (onAddTable != null) ...[
                  PgAsyncIconButton(
                    tooltip: 'Add Table',
                    showSuccessFeedback: false,
                    onPressed: onAddTable,
                    icon: Icon(
                      LucideIcons.plus,
                      size: 18,
                      color: colors.primary,
                    ),
                  ),
                ],
                if (showThemeToggle) ...[
                  if (onAddTable != null) const SizedBox(width: AppSpacing.xs),
                  const PgThemeToggleButton(),
                ],
              ],
            ),
          ),

          // 2. Sticky Pending QR Alert Banner (Conditional)
          if (pendingQrCount > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm + 2,
                AppSpacing.md,
                0,
              ),
              child: PgPressable(
                key: const ValueKey('floor_mobile_qr_banner'),
                pressedScale: 0.985,
                borderRadius: AppRadius.controlBorder,
                onTap: onTapQrBanner,
                child: Container(
                  constraints: const BoxConstraints(
                    minHeight: AppSpacing.minTouchTarget,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm + 2,
                  ),
                  decoration: BoxDecoration(
                    color: colors.secondaryContainer,
                    borderRadius: AppRadius.controlBorder,
                    border: Border.all(
                      color: colors.secondary.withValues(alpha: 0.65),
                      width: 1.4,
                    ),
                    boxShadow: tokens.subtleGlow(
                      colors.secondary,
                      intensity: tokens.isDark ? 0.35 : 0.45,
                      reducedMotion: PgMotion.reduced(context),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '⚡ $pendingQrCount ${pendingQrCount == 1 ? 'QR Cart' : 'QR Carts'} Waiting • Tap to Review',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: colors.secondary,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Icon(
                        LucideIcons.chevronRight,
                        size: 18,
                        color: colors.secondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // 3. Zone Filter Strip
          if (zones.length > 1)
            SizedBox(
              height: 52,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm + 2,
                  AppSpacing.md,
                  AppSpacing.xs,
                ),
                itemCount: zones.length + 1,
                separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
                itemBuilder: (context, idx) {
                  final zoneName = idx == 0 ? 'All' : zones[idx - 1];
                  final selected = activeZone == zoneName;
                  return PgPressable(
                    pressedScale: 0.96,
                    borderRadius: AppRadius.pillBorder,
                    onTap: () => onSelectZone(zoneName),
                    child: Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? colors.primary
                            : colors.surfaceContainer,
                        borderRadius: AppRadius.pillBorder,
                        border: Border.all(
                          color: selected
                              ? colors.primary
                              : colors.outlineVariant,
                        ),
                      ),
                      child: Text(
                        zoneName,
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 12.5,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w600,
                          color: selected
                              ? colors.onPrimary
                              : colors.onSurface,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

          // 4. Touch-Friendly Chair-Pill Table Grid
          Expanded(
            child: snapshots.isEmpty
                ? const PgEmptyState(
                    icon: LucideIcons.armchair,
                    title: 'No tables in this zone',
                    message: 'Switch zone or add a table to begin service.',
                  )
                : LayoutBuilder(
                    builder: (context, gridConstraints) {
                      final isCompactPhone =
                          gridConstraints.maxWidth < PgBreakpoints.compactPhoneMax;
                      final cols = gridConstraints.maxWidth >= 520 ? 3 : 2;
                      return GridView.builder(
                        padding: EdgeInsets.fromLTRB(
                          isCompactPhone ? AppSpacing.sm + 2 : AppSpacing.md,
                          AppSpacing.md,
                          isCompactPhone ? AppSpacing.sm + 2 : AppSpacing.md,
                          AppSpacing.xl,
                        ),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          crossAxisSpacing:
                              isCompactPhone ? AppSpacing.sm + 2 : AppSpacing.md,
                          mainAxisSpacing:
                              isCompactPhone ? AppSpacing.sm + 2 : AppSpacing.md,
                          childAspectRatio: isCompactPhone ? 0.96 : 1.08,
                        ),
                        itemCount: snapshots.length,
                        itemBuilder: (context, idx) {
                          final snap = snapshots[idx];
                          return _MobileChairTableTile(
                            snapshot: snap,
                            currencySymbol: currencySymbol,
                            onTap: () => onTapTable(snap),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _MobileChairTableTile extends StatelessWidget {
  const _MobileChairTableTile({
    required this.snapshot,
    required this.currencySymbol,
    required this.onTap,
  });

  final TableLiveSnapshot snapshot;
  final String currencySymbol;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;

    final hasPendingQr = snapshot.session?.status == SessionStatus.draftQr;
    final visual = snapshot.visualState;
    final isFree = snapshot.effectiveStatus == TableStatus.free;
    final isDining =
        visual == FloorVisualState.dining || visual == FloorVisualState.billing;
    final isRush = visual == FloorVisualState.rush;

    final Color accent;
    final Color tint;
    final String statusLabel;
    if (hasPendingQr) {
      accent = colors.secondary;
      tint = colors.secondaryContainer;
      statusLabel = 'QR Review';
    } else if (isRush) {
      accent = colors.error;
      tint = colors.errorContainer;
      statusLabel = 'Rush';
    } else if (isDining) {
      accent = colors.primary;
      tint = colors.primaryContainer;
      statusLabel = visual.label;
    } else if (!isFree) {
      accent = colors.secondary;
      tint = colors.secondaryContainer;
      statusLabel = 'Seated';
    } else {
      accent = colors.onSurfaceVariant;
      tint = colors.surfaceContainerLowest;
      statusLabel = 'Free';
    }

    final activeKotCount = snapshot.linkedKots
        .where((k) => k.status != KotStatus.voided)
        .length;
    final chairs = snapshot.table.capacity.clamp(2, 6);

    return PgPressable(
      key: ValueKey('mobile_table_tile_${snapshot.table.id}'),
      pressedScale: 0.97,
      enableHaptics: true,
      borderRadius: AppRadius.cardBorder,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: isFree
              ? colors.surfaceContainer
              : Color.alphaBlend(
                  accent.withValues(alpha: tokens.isDark ? 0.12 : 0.08),
                  colors.surfaceContainer,
                ),
          borderRadius: AppRadius.cardBorder,
          border: Border.all(
            color: isFree
                ? colors.outlineVariant
                : accent.withValues(alpha: 0.65),
            width: isFree ? 1.0 : 1.5,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Minimalist chair-pill row
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < chairs; i++) ...[
                  Container(
                    width: 14,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isFree
                          ? colors.outlineVariant
                          : accent.withValues(alpha: 0.75),
                      borderRadius: AppRadius.pillBorder,
                    ),
                  ),
                  if (i < chairs - 1) const SizedBox(width: 4),
                ],
              ],
            ),
            const SizedBox(height: AppSpacing.sm),

            // Code + KOT count badge
            Row(
              children: [
                Expanded(
                  child: Text(
                    snapshot.table.code,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.h2.copyWith(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: colors.onSurface,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                  ),
                ),
                if (activeKotCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primary,
                      borderRadius: AppRadius.pillBorder,
                    ),
                    child: Text(
                      '$activeKotCount KOT',
                      style: AppTextStyles.monoSmall.copyWith(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: colors.onPrimary,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                    ),
                  ),
              ],
            ),
            if (snapshot.table.name.trim().isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                snapshot.table.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(
                  fontSize: 11.5,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
            const Spacer(),

            // Status pill + running total
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: tint,
                    borderRadius: AppRadius.pillBorder,
                    border: Border.all(
                      color: isFree
                          ? colors.outlineVariant
                          : accent.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    statusLabel,
                    style: AppTextStyles.label.copyWith(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: isFree ? colors.onSurfaceVariant : accent,
                    ),
                  ),
                ),
                const Spacer(),
                if (!isFree && snapshot.total > 0)
                  Text(
                    PgFormatters.inr(
                      snapshot.total,
                      symbol: currencySymbol,
                      trimZeroDecimals: true,
                    ),
                    style: AppTextStyles.monoMedium.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: accent,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                  )
                else
                  Text(
                    '${snapshot.table.capacity}p',
                    style: AppTextStyles.monoSmall.copyWith(
                      fontSize: 11.5,
                      color: colors.onSurfaceVariant,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
