import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';

/// Descriptor for a dynamic KDS station/channel/category tab.
class KdsStationTab {
  const KdsStationTab({
    required this.id,
    required this.label,
    required this.count,
  });

  final String id;
  final String label;
  final int count;
}

/// Interactive status spotlight filters on the KDS metrics strip.
enum KdsStatusSpotlight { queued, preparing, ready, overdue }

/// Dynamic station underline tabs and live kitchen status/performance strip.
class KdsStationMetricsBar extends StatelessWidget {
  const KdsStationMetricsBar({
    super.key,
    required this.tabs,
    required this.selectedTabId,
    required this.onSelectTab,
    required this.queuedCount,
    required this.preparingCount,
    required this.readyCount,
    required this.overdueCount,
    required this.selectedSpotlight,
    required this.onSelectSpotlight,
    required this.avgPrepMinutes,
    required this.loadPercent,
    this.isFullscreen = false,
  });

  final List<KdsStationTab> tabs;
  final String selectedTabId;
  final ValueChanged<String> onSelectTab;
  final int queuedCount;
  final int preparingCount;
  final int readyCount;
  final int overdueCount;
  final KdsStatusSpotlight? selectedSpotlight;
  final ValueChanged<KdsStatusSpotlight?> onSelectSpotlight;
  final int? avgPrepMinutes;
  final int loadPercent;
  final bool isFullscreen;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final width = MediaQuery.sizeOf(context).width;
    final isCompact = width < 720;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      padding: EdgeInsets.fromLTRB(
        isCompact ? AppSpacing.md : AppSpacing.lg,
        AppSpacing.xs + 2,
        isCompact ? AppSpacing.md : AppSpacing.lg,
        AppSpacing.sm + 2,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: isFullscreen ? double.infinity : 1640,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final tab in tabs) ...[
                      _StationUnderlineTab(
                        key: ValueKey('kds_station_${tab.id}'),
                        tab: tab,
                        selected: tab.id == selectedTabId,
                        onTap: () => onSelectTab(tab.id),
                      ),
                      const SizedBox(width: AppSpacing.xs + 2),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              _MetricsStrip(
                queuedCount: queuedCount,
                preparingCount: preparingCount,
                readyCount: readyCount,
                overdueCount: overdueCount,
                selectedSpotlight: selectedSpotlight,
                onSelectSpotlight: onSelectSpotlight,
                avgPrepMinutes: avgPrepMinutes,
                loadPercent: loadPercent,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StationUnderlineTab extends StatelessWidget {
  const _StationUnderlineTab({
    super.key,
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  final KdsStationTab tab;
  final bool selected;
  final FutureOr<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final animDuration = PgMotion.duration(context, PgMotion.fast);

    return Material(
      color: selected
          ? colors.primary.withValues(alpha: 0.10)
          : colors.surface.withValues(alpha: 0),
      borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
      child: PgAsyncInkWell(
        guardKey: 'kds_station_${tab.id}',
        onTap: onTap,
        showProgressBar: false,
        debounceCooldown: Duration.zero,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
        child: AnimatedContainer(
          duration: animDuration,
          curve: PgMotion.standardEasing,
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected
                    ? colors.primary
                    : colors.surface.withValues(alpha: 0),
                width: 2,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${tab.label} (${tab.count})',
                style: AppTextStyles.caption.copyWith(
                  fontSize: 13,
                  color: selected ? colors.onSurface : colors.onSurfaceVariant,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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

class _MetricsStrip extends StatelessWidget {
  const _MetricsStrip({
    required this.queuedCount,
    required this.preparingCount,
    required this.readyCount,
    required this.overdueCount,
    required this.selectedSpotlight,
    required this.onSelectSpotlight,
    required this.avgPrepMinutes,
    required this.loadPercent,
  });

  final int queuedCount;
  final int preparingCount;
  final int readyCount;
  final int overdueCount;
  final KdsStatusSpotlight? selectedSpotlight;
  final ValueChanged<KdsStatusSpotlight?> onSelectSpotlight;
  final int? avgPrepMinutes;
  final int loadPercent;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;

    final loadColor = loadPercent > 85
        ? colors.error
        : (loadPercent >= 60 ? colors.secondary : colors.primary);

    final spotlights = Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _SpotlightPill(
          key: const ValueKey('kds_spotlight_queued'),
          spotlight: KdsStatusSpotlight.queued,
          label: '$queuedCount Queued',
          color: colors.tertiary,
          selected: selectedSpotlight == KdsStatusSpotlight.queued,
          onTap: () => onSelectSpotlight(
            selectedSpotlight == KdsStatusSpotlight.queued
                ? null
                : KdsStatusSpotlight.queued,
          ),
        ),
        _SpotlightPill(
          key: const ValueKey('kds_spotlight_preparing'),
          spotlight: KdsStatusSpotlight.preparing,
          label: '$preparingCount Preparing',
          color: colors.secondary,
          selected: selectedSpotlight == KdsStatusSpotlight.preparing,
          onTap: () => onSelectSpotlight(
            selectedSpotlight == KdsStatusSpotlight.preparing
                ? null
                : KdsStatusSpotlight.preparing,
          ),
        ),
        _SpotlightPill(
          key: const ValueKey('kds_spotlight_ready'),
          spotlight: KdsStatusSpotlight.ready,
          label: '$readyCount Ready',
          color: colors.primary,
          selected: selectedSpotlight == KdsStatusSpotlight.ready,
          onTap: () => onSelectSpotlight(
            selectedSpotlight == KdsStatusSpotlight.ready
                ? null
                : KdsStatusSpotlight.ready,
          ),
        ),
        if (overdueCount > 0)
          _SpotlightPill(
            key: const ValueKey('kds_spotlight_overdue'),
            spotlight: KdsStatusSpotlight.overdue,
            label: '$overdueCount Overdue',
            color: colors.error,
            selected: selectedSpotlight == KdsStatusSpotlight.overdue,
            onTap: () => onSelectSpotlight(
              selectedSpotlight == KdsStatusSpotlight.overdue
                  ? null
                  : KdsStatusSpotlight.overdue,
            ),
          ),
      ],
    );

    final telemetry = Wrap(
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _TelemetryReadout(
          label: 'Avg Prep:',
          value: avgPrepMinutes != null ? '${avgPrepMinutes}m' : '—',
          valueColor: colors.onSurface,
        ),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm + 2,
            vertical: AppSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: loadColor.withValues(alpha: tokens.isDark ? 0.14 : 0.10),
            borderRadius: AppRadius.pillBorder,
            border: Border.all(color: loadColor.withValues(alpha: 0.38)),
          ),
          child: _TelemetryReadout(
            label: 'Load:',
            value: '$loadPercent%',
            valueColor: loadColor,
          ),
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: colors.outlineVariant),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 760) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                spotlights,
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: Alignment.centerLeft,
                  child: telemetry,
                ),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: spotlights),
              const SizedBox(width: AppSpacing.md),
              telemetry,
            ],
          );
        },
      ),
    );
  }
}

class _SpotlightPill extends StatelessWidget {
  const _SpotlightPill({
    super.key,
    required this.spotlight,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final KdsStatusSpotlight spotlight;
  final String label;
  final Color color;
  final bool selected;
  final FutureOr<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;

    return Material(
      color: selected
          ? color.withValues(alpha: tokens.isDark ? 0.22 : 0.14)
          : colors.surfaceContainerHigh,
      borderRadius: AppRadius.pillBorder,
      child: PgAsyncInkWell(
        guardKey: 'kds_spotlight_${spotlight.name}',
        onTap: onTap,
        showProgressBar: false,
        debounceCooldown: Duration.zero,
        borderRadius: AppRadius.pillBorder,
        child: Container(
          constraints: const BoxConstraints(minHeight: 34),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md - 2,
            vertical: AppSpacing.xs + 1,
          ),
          decoration: BoxDecoration(
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: selected ? color : colors.outlineVariant,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: AppSpacing.xs + 2),
              Text(
                label,
                style: AppTextStyles.caption.copyWith(
                  color: selected ? colors.onSurface : colors.onSurfaceVariant,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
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

class _TelemetryReadout extends StatelessWidget {
  const _TelemetryReadout({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: AppTextStyles.caption.copyWith(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Text(
          value,
          style: AppTextStyles.monoSmall.copyWith(
            color: valueColor,
            fontWeight: FontWeight.w700,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
      ],
    );
  }
}
