import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import 'audit_log_classifier.dart';

/// Apple-style row (desktop) or 2x2 grid (tablet/mobile) of 4 clickable KPI
/// spotlight cards with squircle category icons and anti-double-click protection.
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
    final tokens = context.pgTokens;

    final cards = [
      _AuditKpiCard(
        key: const Key('logs_kpi_today'),
        actionKey: 'audit_kpi_today',
        icon: LucideIcons.activity,
        label: 'Events Today',
        count: metrics.eventsToday,
        accent: tokens.primary,
        valueColor: tokens.textPrimary,
        isActive: activeSpotlight == AuditKpiSpotlight.eventsToday,
        onTap: () => onSelectSpotlight(AuditKpiSpotlight.eventsToday),
      ),
      _AuditKpiCard(
        key: const Key('logs_kpi_voids'),
        actionKey: 'audit_kpi_voids',
        icon: LucideIcons.ban,
        label: 'Voids & Refunds',
        count: metrics.voidsAndRefunds,
        accent: tokens.danger,
        valueColor: tokens.danger,
        isActive: activeSpotlight == AuditKpiSpotlight.voidsRefunds,
        onTap: () => onSelectSpotlight(AuditKpiSpotlight.voidsRefunds),
      ),
      _AuditKpiCard(
        key: const Key('logs_kpi_discounts'),
        actionKey: 'audit_kpi_discounts',
        icon: LucideIcons.tag,
        label: 'Discounts & Edits',
        count: metrics.discountsAndEdits,
        accent: const Color(0xFFD97706),
        valueColor: const Color(0xFFD97706),
        isActive: activeSpotlight == AuditKpiSpotlight.discountsEdits,
        onTap: () => onSelectSpotlight(AuditKpiSpotlight.discountsEdits),
      ),
      _AuditKpiCard(
        key: const Key('logs_kpi_security'),
        actionKey: 'audit_kpi_security',
        icon: LucideIcons.shieldAlert,
        label: 'Security Alerts',
        count: metrics.securityAlerts,
        accent: tokens.danger,
        valueColor: tokens.danger,
        isActive: activeSpotlight == AuditKpiSpotlight.securityAlerts,
        onTap: () => onSelectSpotlight(AuditKpiSpotlight.securityAlerts),
      ),
    ];

    final isDesktop = availableWidth >= 1120;
    final gap = availableWidth < 740 ? 10.0 : 12.0;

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
    required this.icon,
    required this.label,
    required this.count,
    required this.accent,
    required this.valueColor,
    required this.isActive,
    required this.onTap,
  });

  final String actionKey;
  final IconData icon;
  final String label;
  final int count;
  final Color accent;
  final Color valueColor;
  final bool isActive;
  final FutureOr<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final radius = BorderRadius.circular(18);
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
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        decoration: BoxDecoration(
          color: isActive
              ? accent.withValues(alpha: tokens.isDark ? 0.18 : 0.09)
              : tokens.surfaceCard,
          borderRadius: radius,
          border: Border.all(
            color: isActive ? accent : tokens.hairlineBorder,
            width: isActive ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: tokens.isDark ? 0.22 : 0.12),
                borderRadius: BorderRadius.circular(9),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 15, color: accent),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(
                  fontSize: 12.5,
                  color: isActive ? tokens.textPrimary : tokens.textSecondary,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$count',
              style: AppTextStyles.h3.copyWith(
                fontSize: 19,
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
