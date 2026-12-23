import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../reports_calculator.dart';

/// Descriptor for a role-filtered quick-navigation bento tile on the dashboard.
class DashboardQuickAction {
  const DashboardQuickAction({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.route,
    this.needsAttention = false,
  });

  final String label;
  final String subtitle;
  final IconData icon;
  final Color color;
  final String route;
  final bool needsAttention;
}

/// Top Command Center hero banner displaying brand identity, LAN host pill,
/// shift summary pill, and 7 role-filtered quick-action bento tiles.
class DashboardHeroBanner extends StatelessWidget {
  const DashboardHeroBanner({
    super.key,
    required this.config,
    required this.user,
    required this.lanStatus,
    required this.snapshot,
    required this.actions,
    required this.onNavigate,
    required this.isCompact,
    this.onLanTap,
  });

  final RestaurantConfig config;
  final UserAccount? user;
  final LanStatus lanStatus;
  final DashboardSnapshot snapshot;
  final List<DashboardQuickAction> actions;
  final ValueChanged<String> onNavigate;
  final VoidCallback? onLanTap;
  final bool isCompact;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reducedMotion = PgMotion.reduced(context);

    final isAdminOrManager =
        user != null &&
        (user!.role == UserRole.admin ||
            user!.role == UserRole.manager ||
            user!.permissions.canManageLanAndBackups);
    final effectiveLan = lanStatus.copyWith(
      hostAlias: config.hostAlias,
      maskHostIp: config.maskHostIpInUi,
    );
    final endpointLabel = effectiveLan.mode == AppMode.offline
        ? 'Local JSON only'
        : effectiveLan.displayEndpoint(isAdminOrManager: isAdminOrManager);
    final lanColor = effectiveLan.isOnline
        ? tokens.lanSyncColor
        : tokens.dangerRed;
    final lanPrefix = switch (effectiveLan.mode) {
      AppMode.host => effectiveLan.isOnline ? 'HOST ACTIVE' : 'HOST OFF',
      AppMode.client => effectiveLan.isOnline ? 'CLIENT SYNC' : 'SYNC LOST',
      AppMode.offline => 'HOST OFF',
    };

    final shiftText = snapshot.shiftDuration > Duration.zero
        ? PgFormatters.uptime(snapshot.shiftDuration)
        : '0m';

    return PgFadeSlideIn(
      beginOffset: const Offset(0, 8),
      child: Container(
        padding: EdgeInsets.all(isCompact ? AppSpacing.lg : AppSpacing.xl),
        decoration: BoxDecoration(
          color: tokens.surfaceDefault,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tokens.hairlineBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.md,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: tokens.electricApricot,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              LucideIcons.grid,
                              size: 15,
                              color: AppColors.carbonInk,
                            ),
                          ),
                          Text(
                            'PLATEGRID LOCAL',
                            style: AppTextStyles.label.copyWith(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: tokens.electricApricot,
                              letterSpacing: 1.2,
                            ),
                          ),
                          _HeroLanBadge(
                            prefix: lanPrefix,
                            endpoint: endpointLabel,
                            color: lanColor,
                            isOnline: effectiveLan.isOnline,
                            onTap: onLanTap,
                            reducedMotion: reducedMotion,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        config.name,
                        style: AppTextStyles.h1.copyWith(
                          color: tokens.textPrimary,
                          fontSize: isCompact ? 20 : 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs + 2),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Logged in as ${user?.displayName ?? 'Guest'} • System Role:',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                          if (user != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.electricApricot.withValues(
                                  alpha: tokens.isDark ? 0.16 : 0.12,
                                ),
                                borderRadius: AppRadius.pillBorder,
                                border: Border.all(
                                  color: tokens.electricApricot.withValues(
                                    alpha: 0.48,
                                  ),
                                ),
                              ),
                              child: Text(
                                user!.role.label,
                                style: AppTextStyles.label.copyWith(
                                  color: tokens.isDark
                                      ? tokens.electricApricot
                                      : const Color(0xFF9F310A),
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md + 2,
                    vertical: AppSpacing.sm + 2,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surfaceLow,
                    borderRadius: AppRadius.controlBorder,
                    border: Border.all(color: tokens.hairlineBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        LucideIcons.clock,
                        size: 15,
                        color: tokens.neonCyan,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Flexible(
                        child: Text(
                          'Shift Active: $shiftText • ${snapshot.todaySettledBillsCount} Bills Settled',
                          style: AppTextStyles.monoSmall.copyWith(
                            color: tokens.textPrimary,
                            fontWeight: FontWeight.w600,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.lg),
              LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth >= 1040 && actions.length >= 4) {
                    return Row(
                      children: [
                        for (var i = 0; i < actions.length; i++) ...[
                          Expanded(
                            child: _QuickActionTile(
                              action: actions[i],
                              onTap: () => onNavigate(actions[i].route),
                            ),
                          ),
                          if (i < actions.length - 1)
                            const SizedBox(width: AppSpacing.sm),
                        ],
                      ],
                    );
                  }
                  return Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      for (final action in actions)
                        _QuickActionTile(
                          action: action,
                          onTap: () => onNavigate(action.route),
                        ),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HeroLanBadge extends StatelessWidget {
  const _HeroLanBadge({
    required this.prefix,
    required this.endpoint,
    required this.color,
    required this.isOnline,
    required this.reducedMotion,
    this.onTap,
  });

  final String prefix;
  final String endpoint;
  final Color color;
  final bool isOnline;
  final bool reducedMotion;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: tokens.surfaceLow,
        borderRadius: AppRadius.pillBorder,
        border: Border.all(
          color: isOnline
              ? color.withValues(alpha: 0.42)
              : tokens.dangerRed.withValues(alpha: 0.42),
        ),
        boxShadow: isOnline
            ? tokens.glowShadow(
                color,
                intensity: 0.22,
                reducedMotion: reducedMotion,
              )
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            '$prefix • ',
            style: AppTextStyles.label.copyWith(
              color: color,
              fontSize: 10,
              letterSpacing: 0.5,
            ),
          ),
          Text(
            endpoint,
            style: AppTextStyles.monoSmall.copyWith(
              color: tokens.textPrimary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              fontFeatures: AppTextStyles.tabular,
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return badge;
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.pillBorder,
      child: badge,
    );
  }
}

class _QuickActionTile extends StatefulWidget {
  const _QuickActionTile({required this.action, required this.onTap});

  final DashboardQuickAction action;
  final VoidCallback onTap;

  @override
  State<_QuickActionTile> createState() => _QuickActionTileState();
}

class _QuickActionTileState extends State<_QuickActionTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final action = widget.action;
    final attention = action.needsAttention;
    final borderColor = attention
        ? tokens.electricApricot
        : (_hovered ? tokens.focusBorder : tokens.hairlineBorder);
    final fillColor = attention
        ? tokens.electricApricot.withValues(alpha: 0.10)
        : tokens.surfaceLow;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PgPressable(
        passThroughPointers: true,
        pressedScale: 0.97,
        borderRadius: AppRadius.controlBorder,
        child: Material(
          color: Colors.transparent,
          borderRadius: AppRadius.controlBorder,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: AppRadius.controlBorder,
            child: AnimatedContainer(
              duration: PgMotion.duration(context, PgMotion.fast),
              curve: PgMotion.standardEasing,
              constraints: const BoxConstraints(
                minHeight: AppSpacing.minTouchTarget,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm + 2,
              ),
              decoration: BoxDecoration(
                color: fillColor,
                borderRadius: AppRadius.controlBorder,
                border: Border.all(color: borderColor),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: action.color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Icon(action.icon, size: 15, color: action.color),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          action.label,
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 1),
                        Text(
                          action.subtitle,
                          style: AppTextStyles.monoSmall.copyWith(
                            color: attention
                                ? tokens.electricApricot
                                : tokens.textSecondary,
                            fontSize: 10.5,
                            fontWeight: attention
                                ? FontWeight.w700
                                : FontWeight.w500,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
