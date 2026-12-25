import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import '../reports_calculator.dart';

/// Live Kitchen Queue (active KOT tickets) + Menu Stock Watch card for the
/// Dashboard.
///
/// Deliberately avoids internal [LayoutBuilder] so it pairs cleanly inside
/// [IntrinsicHeight] rows on desktop.
class DashboardLiveKitchenCard extends StatelessWidget {
  const DashboardLiveKitchenCard({
    super.key,
    required this.kots,
    required this.menuItems,
    required this.now,
    this.onOpenKds,
    this.onOpenMenu,
  });

  final List<KotOrder> kots;
  final List<MenuItem> menuItems;
  final DateTime now;
  final VoidCallback? onOpenKds;
  final VoidCallback? onOpenMenu;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    final activeKots = kots.where((k) => k.isActiveOnKds).toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final previewKots = activeKots.take(4).toList(growable: false);

    final outOfStockItems = menuItems.where((m) => !m.isAvailable).toList();
    final availableCount = menuItems.length - outOfStockItems.length;

    return PgFadeSlideIn(
      beginOffset: const Offset(0, 8),
      child: PgCard(
        padding: const EdgeInsets.all(AppSpacing.lg + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  LucideIcons.chefHat,
                  size: 17,
                  color: tokens.secondary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Live Kitchen Queue',
                    style: AppTextStyles.h3.copyWith(
                      color: tokens.textPrimary,
                      fontSize: 15,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (onOpenKds != null)
                  PgAsyncInkWell(
                    onTap: onOpenKds,
                    borderRadius: AppRadius.pillBorder,
                    showProgressBar: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Open KDS',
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
            if (previewKots.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      LucideIcons.checkCircle2,
                      size: 18,
                      color: tokens.success,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Kitchen queue is clear — no open tickets',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              for (var i = 0; i < previewKots.length; i++) ...[
                _KotQueueRow(
                  kot: previewKots[i],
                  now: now,
                  onTap: onOpenKds,
                ),
                if (i < previewKots.length - 1)
                  Divider(height: 1, color: tokens.border),
              ],
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
              child: Divider(height: 1, color: tokens.border),
            ),
            Row(
              children: [
                Icon(
                  LucideIcons.utensilsCrossed,
                  size: 14,
                  color: outOfStockItems.isEmpty
                      ? tokens.success
                      : tokens.secondary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Menu Stock Watch · $availableCount / ${menuItems.length} available',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textSecondary,
                      fontWeight: FontWeight.w600,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (onOpenMenu != null)
                  PgAsyncInkWell(
                    onTap: onOpenMenu,
                    borderRadius: AppRadius.pillBorder,
                    showProgressBar: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        'Manage',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (outOfStockItems.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: tokens.successTint,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'All dishes in stock',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.success,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
            else
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final item in outOfStockItems.take(3))
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.danger.withValues(
                          alpha: tokens.isDark ? 0.16 : 0.09,
                        ),
                        borderRadius: AppRadius.pillBorder,
                      ),
                      child: Text(
                        'Out: ${item.name}',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.danger,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (outOfStockItems.length > 3)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.isDark
                            ? tokens.surfaceElevated
                            : tokens.surfaceLowest,
                        borderRadius: AppRadius.pillBorder,
                      ),
                      child: Text(
                        '+${outOfStockItems.length - 3} more',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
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

class _KotQueueRow extends StatelessWidget {
  const _KotQueueRow({
    required this.kot,
    required this.now,
    this.onTap,
  });

  final KotOrder kot;
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final activeItems = kot.items.where((i) => !i.isVoided).toList();
    final itemCount = activeItems.fold<int>(0, (s, i) => s + i.qty);
    final preview = activeItems.isEmpty
        ? '$itemCount items'
        : '${activeItems.first.name}${activeItems.length > 1 ? ' +${activeItems.length - 1}' : ''}';
    final sourceLabel = kot.tableCode != null && kot.tableCode!.trim().isNotEmpty
        ? 'Table ${kot.tableCode!.trim()}'
        : (kot.source == KotSource.takeawayDirectBill ? 'Takeaway' : 'Direct');

    final diff = now.difference(kot.createdAt);
    final elapsedMins = diff.isNegative ? 0 : diff.inMinutes;
    final isOverdue = diff > ReportsCalculator.kdsOverdueThreshold;

    final (statusLabel, statusColor) = switch (kot.status) {
      KotStatus.newOrder => ('New', tokens.info),
      KotStatus.preparing => ('Prep', tokens.secondary),
      KotStatus.ready => ('Ready', tokens.success),
      KotStatus.served => ('Served', tokens.textMuted),
      KotStatus.voided => ('Void', tokens.danger),
    };

    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: isOverdue ? tokens.danger : statusColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      kot.kotNumber,
                      style: AppTextStyles.monoSmall.copyWith(
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        sourceLabel,
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 1),
                Text(
                  '$itemCount items · $preview',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textMuted,
                    fontSize: 11.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: statusColor.withValues(
                alpha: tokens.isDark ? 0.18 : 0.11,
              ),
              borderRadius: AppRadius.pillBorder,
            ),
            child: Text(
              statusLabel,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: statusColor,
              ),
            ),
          ),
          const SizedBox(width: 7),
          Text(
            '${elapsedMins}m',
            style: AppTextStyles.monoSmall.copyWith(
              color: isOverdue ? tokens.danger : tokens.textSecondary,
              fontWeight: isOverdue ? FontWeight.w700 : FontWeight.w500,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return row;
    return PgAsyncInkWell(
      onTap: onTap,
      showProgressBar: false,
      borderRadius: BorderRadius.circular(8),
      child: row,
    );
  }
}
