import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/formatters.dart';

/// Default KDS overdue threshold aligned with reporting telemetry.
const Duration kdsOverdueThreshold = Duration(minutes: 18);

/// Elapsed-time urgency classification for a KDS ticket.
enum KdsTimerSeverity { normal, warning, overdue }

/// Returns the timer urgency bucket:
/// - `< 10 min` -> [KdsTimerSeverity.normal]
/// - `10–18 min` -> [KdsTimerSeverity.warning]
/// - `> 18 min` -> [KdsTimerSeverity.overdue]
KdsTimerSeverity kdsTimerSeverityFor(
  Duration elapsed, {
  Duration overdueThreshold = kdsOverdueThreshold,
}) {
  if (elapsed > overdueThreshold) {
    return KdsTimerSeverity.overdue;
  }
  if (elapsed >= const Duration(minutes: 10)) {
    return KdsTimerSeverity.warning;
  }
  return KdsTimerSeverity.normal;
}

/// Returns the canonical semantic color for a timer severity.
Color kdsTimerColorFor(KdsTimerSeverity severity, {PgDesignTokens? tokens}) {
  final t = tokens ?? PgDesignTokens.dark;
  return switch (severity) {
    KdsTimerSeverity.normal => t.textSecondary,
    KdsTimerSeverity.warning => t.secondary,
    KdsTimerSeverity.overdue => t.danger,
  };
}

/// Returns the canonical semantic accent color for a [KotStatus] stage.
Color kdsStatusAccentFor(KotStatus status, {PgDesignTokens? tokens}) {
  final t = tokens ?? PgDesignTokens.dark;
  return switch (status) {
    KotStatus.newOrder => t.info,
    KotStatus.preparing => t.secondary,
    KotStatus.ready => t.primary,
    KotStatus.served => t.textSecondary,
    KotStatus.voided => t.danger,
  };
}

/// Computes elapsed prep duration for a [KotOrder] at [currentTime].
Duration kdsElapsedForKot(KotOrder kot, DateTime currentTime) {
  final end =
      kot.status == KotStatus.served || kot.status == KotStatus.voided
          ? (kot.servedAt ?? kot.updatedAt)
          : currentTime;
  final raw = end.difference(kot.createdAt);
  return raw.isNegative ? Duration.zero : raw;
}

/// Self-contained, `RepaintBoundary`-isolated live elapsed timer badge.
///
/// Only this badge rebuilds on 1-second clock ticks so the surrounding KDS
/// ticket grid and item checklists stay completely untouched at 60/120 FPS.
class KdsElapsedTimerBadge extends StatelessWidget {
  const KdsElapsedTimerBadge({
    super.key,
    required this.kot,
    required this.now,
    this.nowListenable,
    this.overdueThreshold = kdsOverdueThreshold,
  });

  final KotOrder kot;
  final DateTime now;
  final ValueListenable<DateTime>? nowListenable;
  final Duration overdueThreshold;

  @override
  Widget build(BuildContext context) {
    final listenable = nowListenable;
    return RepaintBoundary(
      child: listenable == null
          ? _buildForTime(context, now)
          : ValueListenableBuilder<DateTime>(
              valueListenable: listenable,
              builder: (context, currentTime, _) =>
                  _buildForTime(context, currentTime),
            ),
    );
  }

  Widget _buildForTime(BuildContext context, DateTime currentTime) {
    final tokens = context.pgTokens;
    final colors = context.pgColors;
    final reducedMotion = PgMotion.reduced(context);

    final elapsed = kdsElapsedForKot(kot, currentTime);
    final severity = kot.isActiveOnKds
        ? kdsTimerSeverityFor(elapsed, overdueThreshold: overdueThreshold)
        : KdsTimerSeverity.normal;

    final elapsedText = PgFormatters.elapsed(elapsed);

    if (severity == KdsTimerSeverity.overdue) {
      return Container(
        key: ValueKey('kds_overdue_${kot.id}'),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm + 2,
          vertical: AppSpacing.xs + 1,
        ),
        decoration: BoxDecoration(
          color: colors.error.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
          borderRadius: AppRadius.controlBorder,
          border: Border.all(
            color: colors.error.withValues(alpha: 0.72),
            width: 1.25,
          ),
          boxShadow: tokens.subtleGlow(
            colors.error,
            intensity: 0.55,
            reducedMotion: reducedMotion,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.alertTriangle,
                  size: 13,
                  color: colors.error,
                ),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  elapsedText,
                  key: ValueKey('kds_timer_${kot.id}'),
                  style: AppTextStyles.monoSmall.copyWith(
                    color: colors.error,
                    fontWeight: FontWeight.w700,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: colors.error,
                borderRadius: AppRadius.pillBorder,
              ),
              child: Text(
                'OVERDUE',
                style: AppTextStyles.label.copyWith(
                  fontSize: 9.5,
                  letterSpacing: 0.7,
                  color: colors.onError,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final timerColor = switch (severity) {
      KdsTimerSeverity.normal => colors.onSurfaceVariant,
      KdsTimerSeverity.warning => colors.secondary,
      KdsTimerSeverity.overdue => colors.error,
    };

    final stageBorder = switch (kot.status) {
      KotStatus.newOrder => colors.tertiary.withValues(alpha: 0.40),
      KotStatus.preparing => colors.secondary.withValues(alpha: 0.48),
      KotStatus.ready => colors.primary.withValues(alpha: 0.48),
      _ => colors.outlineVariant,
    };

    final effectiveBorder = severity == KdsTimerSeverity.warning
        ? colors.secondary.withValues(alpha: 0.65)
        : stageBorder;

    final effectiveBg = severity == KdsTimerSeverity.warning
        ? colors.secondary.withValues(alpha: tokens.isDark ? 0.16 : 0.12)
        : colors.surfaceContainerHigh;

    return Container(
      key: ValueKey('kds_timer_${kot.id}'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm + 2,
        vertical: AppSpacing.xs + 2,
      ),
      decoration: BoxDecoration(
        color: effectiveBg,
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: effectiveBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            severity == KdsTimerSeverity.warning
                ? LucideIcons.alertTriangle
                : LucideIcons.clock,
            size: 13,
            color: timerColor,
          ),
          const SizedBox(width: AppSpacing.xs + 1),
          Text(
            elapsedText,
            style: AppTextStyles.monoSmall.copyWith(
              color: timerColor,
              fontWeight: FontWeight.w700,
              fontFeatures: AppTextStyles.tabular,
            ),
          ),
        ],
      ),
    );
  }
}
