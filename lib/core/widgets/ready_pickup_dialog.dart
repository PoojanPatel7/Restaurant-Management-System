import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../providers/app_providers.dart';
import '../theme/plategrid_theme.dart';
import '../utils/utils.dart';
import 'pg_badge.dart';
import 'pg_button.dart';
import 'pg_empty_state.dart';
import 'pg_toast.dart';

/// Top-bar pickup notification bell surfaced globally whenever any table has
/// dishes ready at the kitchen pass (including split-timing partial readiness).
class ShellReadyPickupBellButton extends StatelessWidget {
  const ShellReadyPickupBellButton({
    super.key,
    required this.alerts,
    required this.onTap,
  });

  final List<ReadyPickupAlert> alerts;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final compact = MediaQuery.sizeOf(context).width < 720;
    final totalReadyItems = alerts.fold<int>(
      0,
      (sum, a) => sum + a.readyItems.length,
    );
    final tablePreview = alerts
        .map((a) => a.tableCode?.trim().isNotEmpty == true ? a.tableCode!.trim() : a.tableLabel)
        .toSet()
        .take(2)
        .join(', ');

    return Tooltip(
      message:
          '$totalReadyItems ready item${totalReadyItems == 1 ? '' : 's'} for pickup ($tablePreview)',
      child: Material(
        color: tokens.neonCyan.withValues(alpha: 0.16),
        borderRadius: AppRadius.pillBorder,
        child: InkWell(
          key: const ValueKey('shell_ready_bell_btn'),
          onTap: onTap,
          borderRadius: AppRadius.pillBorder,
          child: Container(
            height: 36,
            constraints: BoxConstraints(maxWidth: compact ? 56 : 210),
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : AppSpacing.sm + 4,
            ),
            decoration: BoxDecoration(
              borderRadius: AppRadius.pillBorder,
              border: Border.all(
                color: tokens.neonCyan.withValues(alpha: 0.72),
                width: 1.2,
              ),
              boxShadow: tokens.glowShadow(
                tokens.neonCyan,
                intensity: 0.35,
                reducedMotion: PgMotion.reduced(context),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.bellRing,
                  size: 15,
                  color: tokens.neonCyan,
                ),
                const SizedBox(width: 5),
                if (compact)
                  Text(
                    '${alerts.length}',
                    style: AppTextStyles.monoSmall.copyWith(
                      color: tokens.neonCyan,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  )
                else
                  Flexible(
                    child: Text(
                      '${alerts.length} Ready • $tablePreview',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.label.copyWith(
                        color: tokens.neonCyan,
                        fontWeight: FontWeight.w700,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens a live dialog listing all table-specific ready-for-pickup alerts with
/// 1-tap `Serve Ready` actions.
Future<void> showReadyPickupDialog(BuildContext context) {
  final tokens = context.pgTokens;
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: tokens.surfaceHigh,
      insetPadding: const EdgeInsets.all(AppSpacing.lg),
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.cardBorder,
        side: BorderSide(color: tokens.hairlineBorder),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 640),
        child: const _ReadyPickupDialogBody(),
      ),
    ),
  );
}

class _ReadyPickupDialogBody extends ConsumerWidget {
  const _ReadyPickupDialogBody();

  Future<void> _serveReady(
    BuildContext context,
    WidgetRef ref,
    ReadyPickupAlert alert,
  ) async {
    try {
      await ref
          .read(appDataProvider.notifier)
          .serveReadyItemsForKot(alert.kot.id);
      if (!context.mounted) return;
      PgToast.success(
        context,
        alert.cookingItems.isNotEmpty
            ? 'Served ready items for ${alert.tableLabel} (${alert.cookingItems.length} still cooking).'
            : '${alert.tableLabel} (${alert.kot.kotNumber}) marked Served.',
        dedupeKey: 'ready_dialog_served_${alert.kot.id}',
      );
    } on LanMutationException catch (e) {
      if (!context.mounted) return;
      PgToast.error(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.pgTokens;
    final alerts = ref.watch(readyPickupAlertsProvider);
    final now = DateTime.now();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.md,
          ),
          decoration: BoxDecoration(
            color: tokens.surfaceLow,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppRadius.card),
            ),
            border: Border(bottom: BorderSide(color: tokens.hairlineBorder)),
          ),
          child: Row(
            children: [
              Icon(LucideIcons.bellRing, size: 18, color: tokens.neonCyan),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Ready for Pickup (${alerts.length})',
                  style: AppTextStyles.h3.copyWith(color: tokens.textPrimary),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                constraints: const BoxConstraints(
                  minWidth: AppSpacing.minTouchTarget,
                  minHeight: AppSpacing.minTouchTarget,
                ),
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(LucideIcons.x, color: tokens.textSecondary),
              ),
            ],
          ),
        ),
        Flexible(
          child: alerts.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(AppSpacing.xl),
                  child: PgEmptyState(
                    icon: LucideIcons.checkCircle2,
                    title: 'All Caught Up',
                    message: 'No dishes are currently waiting at the kitchen pass.',
                  ),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(AppSpacing.md),
                  itemCount: alerts.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.sm + 2),
                  itemBuilder: (context, index) {
                    final alert = alerts[index];
                    final elapsed = now.difference(alert.readySince);
                    final hasCooking = alert.cookingItems.isNotEmpty;
                    return Container(
                      key: ValueKey('ready_dialog_card_${alert.kot.id}'),
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: tokens.surfaceDefault,
                        borderRadius: AppRadius.controlBorder,
                        border: Border.all(
                          color: tokens.neonCyan.withValues(alpha: 0.55),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              PgBadge(
                                label: alert.tableLabel,
                                tone: PgBadgeTone.success,
                                showDot: true,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  alert.kot.kotNumber,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.monoSmall.copyWith(
                                    color: tokens.textPrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Text(
                                PgFormatters.elapsed(
                                  elapsed.isNegative ? Duration.zero : elapsed,
                                ),
                                style: AppTextStyles.monoSmall.copyWith(
                                  color: tokens.neonCyan,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            'Ready: ${alert.readyItemsSummary}',
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: tokens.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (hasCooking) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Still cooking: ${alert.cookingItemsSummary}',
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.amberWarn,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          const SizedBox(height: AppSpacing.sm + 2),
                          PgButton(
                            key: ValueKey('ready_dialog_serve_${alert.kot.id}'),
                            label: hasCooking
                                ? 'Serve Ready (${alert.readyItems.length})'
                                : 'Mark Served',
                            icon: LucideIcons.checkCircle2,
                            variant: PgButtonVariant.secondary,
                            compact: true,
                            expand: true,
                            onPressed: () =>
                                unawaited(_serveReady(context, ref, alert)),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
