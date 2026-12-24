import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';

/// High-density semantic audit activity card for the bottom Command Center band.
class DashboardAuditFeed extends StatelessWidget {
  const DashboardAuditFeed({
    super.key,
    required this.logs,
    required this.canViewAllLogs,
    this.onViewAllLogs,
  });

  final List<AuditLog> logs;
  final bool canViewAllLogs;
  final VoidCallback? onViewAllLogs;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    return PgFadeSlideIn(
      beginOffset: const Offset(0, 10),
      child: PgCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              runSpacing: AppSpacing.sm,
              spacing: AppSpacing.md,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.scrollText,
                      size: 18,
                      color: tokens.primary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: Text(
                        'Recent Audit Activity',
                        style: AppTextStyles.h3.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                if (canViewAllLogs && onViewAllLogs != null)
                  PgAsyncInkWell(
                    onTap: onViewAllLogs,
                    borderRadius: AppRadius.pillBorder,
                    showProgressBar: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'View All Logs',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            LucideIcons.chevronRight,
                            size: 14,
                            color: tokens.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            if (logs.isEmpty)
              const PgEmptyState(
                icon: LucideIcons.activity,
                title: 'No activity recorded yet',
                message:
                    'Sign-ins, orders, KOT bumps, bills, and backups appear live here.',
              )
            else
              for (var i = 0; i < logs.length; i++) ...[
                _AuditFeedRow(log: logs[i]),
                if (i < logs.length - 1)
                  Divider(
                    height: 1,
                    indent: 20,
                    color: tokens.border,
                  ),
              ],
          ],
        ),
      ),
    );
  }
}

class _AuditFeedRow extends StatefulWidget {
  const _AuditFeedRow({required this.log});

  final AuditLog log;

  @override
  State<_AuditFeedRow> createState() => _AuditFeedRowState();
}

class _AuditFeedRowState extends State<_AuditFeedRow> {
  bool _hovered = false;

  Color _badgeColor(PgDesignTokens tokens) {
    final action = widget.log.action.toUpperCase();
    if (widget.log.severity == AuditSeverity.critical ||
        action.contains('VOID') ||
        action.contains('DELETE') ||
        action.contains('ERROR') ||
        action.contains('FAILED') ||
        action.contains('LOCKED')) {
      return widget.log.severity == AuditSeverity.critical
          ? tokens.danger
          : tokens.secondary;
    }
    if (action.startsWith('KOT_') ||
        action.startsWith('ORDER_') ||
        widget.log.category == AuditCategory.ordersKot) {
      return tokens.secondary;
    }
    if (action.startsWith('BILL_') ||
        action.startsWith('PAYMENT_') ||
        widget.log.category == AuditCategory.billing) {
      return tokens.primary;
    }
    if (action.startsWith('LOGIN_') ||
        action.startsWith('TERMINAL_') ||
        action.startsWith('SESSION_') ||
        widget.log.category == AuditCategory.auth ||
        widget.log.category == AuditCategory.sessions ||
        widget.log.category == AuditCategory.lanServer) {
      return tokens.primary;
    }
    return tokens.info;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final log = widget.log;
    final accent = _badgeColor(tokens);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.instant),
        decoration: BoxDecoration(
          color: _hovered
              ? tokens.surfaceHigh.withValues(alpha: 0.65)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.sm + 2,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isDesktopRow = constraints.maxWidth >= 680;
            final dot = Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
            );
            final actionPill = Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
                borderRadius: AppRadius.pillBorder,
              ),
              child: Text(
                log.action,
                style: AppTextStyles.monoSmall.copyWith(
                  color: accent,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: AppTextStyles.tabular,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            );
            final timeText = Text(
              PgFormatters.time(log.timestamp),
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.textMuted,
                fontSize: 11,
                fontFeatures: AppTextStyles.tabular,
              ),
            );

            if (isDesktopRow) {
              return Row(
                children: [
                  dot,
                  const SizedBox(width: AppSpacing.sm + 2),
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 132,
                      maxWidth: 180,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: actionPill,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 120),
                    child: Text(
                      log.userName,
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Tooltip(
                      message: log.message,
                      child: Text(
                        log.message,
                        style: AppTextStyles.body.copyWith(
                          color: tokens.textPrimary,
                          fontSize: 13,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  timeText,
                ],
              );
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(padding: const EdgeInsets.only(top: 6), child: dot),
                const SizedBox(width: AppSpacing.sm + 2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          actionPill,
                          Text(
                            log.userName,
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Tooltip(
                        message: log.message,
                        child: Text(
                          log.message,
                          style: AppTextStyles.body.copyWith(
                            color: tokens.textPrimary,
                            fontSize: 13,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                timeText,
              ],
            );
          },
        ),
      ),
    );
  }
}
