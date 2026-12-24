import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import 'audit_log_classifier.dart';

/// Single slim row (desktop) or 2x2 grid (tablet/mobile) of 4 clickable KPI
/// risk spotlight cards with anti-double-click protection.
class AuditKpiStrip extends StatelessWidget {
  const AuditKpiStrip({
    super.key,
    required this.metrics,
    required this.activeSpotlight,
    required this.availableWidth,
    required this.onSelectSpotlight,
  });

  final AuditKpiMetrics metrics;
  final AuditKpiSpotlight activeSpotlight;
  final double availableWidth;
  final FutureOr<void> Function(AuditKpiSpotlight spotlight) onSelectSpotlight;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final cards = [
      _AuditKpiCard(
        key: const Key('logs_kpi_today'),
        actionKey: 'audit_kpi_today',
        label: 'Events Today',
        count: metrics.eventsToday,
        dotColor: colors.primary,
        valueColor: colors.onSurface,
        accentBorderColor: colors.primary,
        isActive: activeSpotlight == AuditKpiSpotlight.eventsToday,
        onTap: () => onSelectSpotlight(AuditKpiSpotlight.eventsToday),
      ),
      _AuditKpiCard(
        key: const Key('logs_kpi_voids'),
        actionKey: 'audit_kpi_voids',
        label: 'Voids & Refunds',
        count: metrics.voidsAndRefunds,
        dotColor: colors.error,
        valueColor: colors.error,
        accentBorderColor: colors.error,
        isActive: activeSpotlight == AuditKpiSpotlight.voidsRefunds,
        onTap: () => onSelectSpotlight(AuditKpiSpotlight.voidsRefunds),
      ),
      _AuditKpiCard(
        key: const Key('logs_kpi_discounts'),
        actionKey: 'audit_kpi_discounts',
        label: 'Discounts & Edits',
        count: metrics.discountsAndEdits,
        dotColor: colors.secondary,
        valueColor: colors.secondary,
        accentBorderColor: colors.secondary,
        isActive: activeSpotlight == AuditKpiSpotlight.discountsEdits,
        onTap: () => onSelectSpotlight(AuditKpiSpotlight.discountsEdits),
      ),
      _AuditKpiCard(
        key: const Key('logs_kpi_security'),
        actionKey: 'audit_kpi_security',
        label: 'Security Alerts',
        count: metrics.securityAlerts,
        dotColor: colors.error,
        valueColor: colors.error,
        accentBorderColor: colors.error,
        isActive: activeSpotlight == AuditKpiSpotlight.securityAlerts,
        onTap: () => onSelectSpotlight(AuditKpiSpotlight.securityAlerts),
      ),
    ];

    final isDesktop = availableWidth >= 1120;
    final gap = availableWidth < 740 ? AppSpacing.sm : AppSpacing.md;

    if (isDesktop) {
      return Row(
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            Expanded(child: cards[i]),
            if (i < cards.length - 1) SizedBox(width: gap),
          ],
        ],
      );
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(child: cards[0]),
            SizedBox(width: gap),
            Expanded(child: cards[1]),
          ],
        ),
        SizedBox(height: gap),
        Row(
          children: [
            Expanded(child: cards[2]),
            SizedBox(width: gap),
            Expanded(child: cards[3]),
          ],
        ),
      ],
    );
  }
}

class _AuditKpiCard extends StatelessWidget {
  const _AuditKpiCard({
    super.key,
    required this.actionKey,
    required this.label,
    required this.count,
    required this.dotColor,
    required this.valueColor,
    required this.accentBorderColor,
    required this.isActive,
    required this.onTap,
  });

  final String actionKey;
  final String label;
  final int count;
  final Color dotColor;
  final Color valueColor;
  final Color accentBorderColor;
  final bool isActive;
  final FutureOr<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(12);
    final animDuration = PgMotion.duration(context, PgMotion.fast);

    return PgAsyncInkWell(
      guardKey: actionKey,
      borderRadius: radius,
      showProgressBar: false,
      enablePressable: true,
      pressedScale: 0.985,
      onTap: onTap,
      child: AnimatedContainer(
        duration: animDuration,
        curve: PgMotion.standardEasing,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isActive
              ? accentBorderColor.withValues(alpha: 0.08)
              : colors.surfaceContainer,
          borderRadius: radius,
          border: Border.all(
            color: isActive ? accentBorderColor : colors.outlineVariant,
            width: isActive ? 1.4 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(
                  color: isActive ? colors.onSurface : colors.onSurfaceVariant,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              '$count',
              style: AppTextStyles.h3.copyWith(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: valueColor,
                fontFeatures: AppTextStyles.tabular,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
