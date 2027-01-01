import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import '../reports_calculator.dart';

/// Descriptor for a role-filtered quick-action tile on the Home page.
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

/// Calm, Apple-style Home page header and aligned 4-column quick-action row.
class DashboardHeroBanner extends StatelessWidget {
  const DashboardHeroBanner({
    super.key,
    required this.config,
    required this.user,
    this.cloudStatus = const CloudSyncStatus(),
    this.liveMenuStatus = const LiveWebMenuStatus(),
    required this.snapshot,
    required this.actions,
    required this.onNavigate,
    required this.isCompact,
    this.onCloudTap,
    this.onWebMenuTap,
  });

  final RestaurantConfig config;
  final UserAccount? user;
  final CloudSyncStatus cloudStatus;
  final LiveWebMenuStatus liveMenuStatus;
  final DashboardSnapshot snapshot;
  final List<DashboardQuickAction> actions;
  final ValueChanged<String> onNavigate;
  final VoidCallback? onCloudTap;
  final VoidCallback? onWebMenuTap;
  final bool isCompact;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    final endpointLabel = cloudStatus.isOnline
        ? 'Cloud Live • ${cloudStatus.displayEndpoint}'
        : (cloudStatus.isPaired
              ? 'Offline Outbox (${cloudStatus.pendingOutboxCount})'
              : 'Local Mode');
    final statusColor = cloudStatus.isOnline
        ? tokens.lanOnlineColor
        : (cloudStatus.isPaired ? tokens.lanWarningColor : tokens.danger);
    final hasPending = liveMenuStatus.pendingChangesCount > 0;
    final webBadgeColor = !liveMenuStatus.isConfigured
        ? tokens.textMuted
        : (hasPending ? tokens.secondary : tokens.success);
    final webBadgeLabel = !liveMenuStatus.isConfigured
        ? 'Web Menu Setup'
        : (hasPending
            ? '${liveMenuStatus.pendingChangesCount} Pending Push · ${liveMenuStatus.displayHost}'
            : (liveMenuStatus.liveVersion > 0
                ? 'Live Web v${liveMenuStatus.liveVersion} · ${liveMenuStatus.displayHost}'
                : 'Live Web · ${liveMenuStatus.displayHost}'));

    final userPart = user == null
        ? 'Guest'
        : '${user!.displayName} (${user!.role.label})';
    final billsLabel = snapshot.todaySettledBillsCount == 1
        ? '1 bill settled'
        : '${snapshot.todaySettledBillsCount} bills settled';

    final insideShell =
        context.findAncestorWidgetOfExactType<AdaptiveShell>() != null;

    return PgFadeSlideIn(
      beginOffset: const Offset(0, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Clean borderless Apple page header sitting directly on the canvas.
          // When hosted inside AdaptiveShell, the restaurant name lives in the
          // top page header so we avoid repeating it twice here.
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!insideShell) ...[
                    Text(
                      config.name,
                      style: AppTextStyles.display.copyWith(
                        color: tokens.textPrimary,
                        fontSize: isCompact ? 22 : 26,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.6,
                      ),
                    ),
                    const SizedBox(height: 3),
                  ],
                  Text(
                    '${snapshot.shiftName} · $billsLabel · $userPart',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textSecondary,
                      fontSize: 13,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
              Wrap(
                spacing: AppSpacing.xs + 2,
                runSpacing: AppSpacing.xs,
                children: [
                  if (cloudStatus.isPaired || onCloudTap != null)
                    _HeroWebMenuBadge(
                      label: endpointLabel,
                      color: statusColor,
                      onTap: onCloudTap,
                    ),
                  _HeroWebMenuBadge(
                    label: webBadgeLabel,
                    color: webBadgeColor,
                    onTap: onWebMenuTap,
                  ),
                ],
              ),
            ],
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final gap = PgScreenMetrics.gridGapFor(width);
                if (width >= 1040) {
                  return Row(
                    children: [
                      for (var i = 0; i < actions.length; i++) ...[
                        Expanded(
                          child: _QuickActionTile(
                            action: actions[i],
                            onTap: () => onNavigate(actions[i].route),
                          ),
                        ),
                        if (i < actions.length - 1) SizedBox(width: gap),
                      ],
                    ],
                  );
                }

                // Tablet & phone: clean 2-column grid
                final rows = <Widget>[];
                for (var i = 0; i < actions.length; i += 2) {
                  final first = actions[i];
                  final second = i + 1 < actions.length ? actions[i + 1] : null;
                  if (rows.isNotEmpty) rows.add(SizedBox(height: gap));
                  rows.add(
                    Row(
                      children: [
                        Expanded(
                          child: _QuickActionTile(
                            action: first,
                            onTap: () => onNavigate(first.route),
                          ),
                        ),
                        SizedBox(width: gap),
                        Expanded(
                          child: second != null
                              ? _QuickActionTile(
                                  action: second,
                                  onTap: () => onNavigate(second.route),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  );
                }
                return Column(children: rows);
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _HeroWebMenuBadge extends StatelessWidget {
  const _HeroWebMenuBadge({
    required this.label,
    required this.color,
    this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
        borderRadius: AppRadius.pillBorder,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.textPrimary,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                fontFeatures: AppTextStyles.tabular,
              ),
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return badge;
    return PgAsyncInkWell(
      onTap: onTap,
      borderRadius: AppRadius.pillBorder,
      showProgressBar: false,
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
        ? tokens.primary
        : (_hovered ? tokens.borderStrong : tokens.border);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PgAsyncInkWell(
        onTap: widget.onTap,
        enablePressable: true,
        pressedScale: 0.98,
        showProgressBar: false,
        borderRadius: AppRadius.cardBorder,
        child: AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.fast),
          curve: PgMotion.standardEasing,
          constraints: const BoxConstraints(minHeight: 68),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg - 2,
            vertical: AppSpacing.md,
          ),
          decoration: BoxDecoration(
            color: tokens.surfaceCard,
            borderRadius: AppRadius.cardBorder,
            border: Border.all(
              color: borderColor,
              width: attention ? 1.5 : 1,
            ),
            boxShadow: tokens.cardShadow(
              elevated: _hovered,
              reducedMotion: PgMotion.reduced(context),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: action.color.withValues(
                    alpha: tokens.isDark ? 0.18 : 0.11,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(action.icon, size: 18, color: action.color),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      action.label,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: tokens.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      action.subtitle,
                      style: AppTextStyles.caption.copyWith(
                        color: attention
                            ? tokens.primary
                            : tokens.textSecondary,
                        fontSize: 11.5,
                        fontWeight: attention
                            ? FontWeight.w600
                            : FontWeight.w400,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Icon(
                LucideIcons.chevronRight,
                size: 15,
                color: tokens.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
