import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';

/// Opens the KDS Completed & Voided History slide-over sheet.
Future<void> showKdsHistorySheet(
  BuildContext context, {
  required List<KotOrder> historyKots,
  required Map<String, TableModel> tablesById,
  required FutureOr<void> Function(KotOrder kot) onRecallTicket,
  bool Function(KotOrder kot)? isSettledLocked,
}) {
  final reduced = PgMotion.reduced(context);
  final duration = reduced ? Duration.zero : PgMotion.medium;

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close KDS history',
    barrierColor: context.pgColors.scrim.withValues(alpha: 0.45),
    transitionDuration: duration,
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      final width = MediaQuery.sizeOf(dialogContext).width;
      final isCompact = width < PgBreakpoints.tabletMin;
      final panelWidth = isCompact ? width : math.min(440.0, width * 0.90);

      return Align(
        alignment: isCompact ? Alignment.bottomCenter : Alignment.centerRight,
        child: Material(
          color: Colors.transparent,
          child: SizedBox(
            width: panelWidth,
            height: isCompact
                ? MediaQuery.sizeOf(dialogContext).height * 0.85
                : double.infinity,
            child: KdsHistorySheet(
              historyKots: historyKots,
              tablesById: tablesById,
              isSettledLocked: isSettledLocked,
              onRecallTicket: (kot) async {
                await onRecallTicket(kot);
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
              },
              onClose: () => Navigator.of(dialogContext).pop(),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (dialogContext, animation, secondaryAnimation, child) {
      if (reduced) return child;
      final isCompact =
          MediaQuery.sizeOf(dialogContext).width < PgBreakpoints.tabletMin;
      final curved = CurvedAnimation(
        parent: animation,
        curve: PgMotion.emphasizedDecelerate,
        reverseCurve: PgMotion.emphasizedAccelerate,
      );
      final begin = isCompact ? const Offset(0, 1) : const Offset(1, 0);
      return SlideTransition(
        position: Tween<Offset>(begin: begin, end: Offset.zero).animate(curved),
        child: child,
      );
    },
  );
}

/// Slide-over sheet showing recently bumped/dispatched and voided KOTs with
/// an anti-double-click guarded one-tap `Recall Ticket` action.
class KdsHistorySheet extends StatelessWidget {
  const KdsHistorySheet({
    super.key,
    required this.historyKots,
    required this.tablesById,
    required this.onRecallTicket,
    required this.onClose,
    this.isSettledLocked,
  });

  final List<KotOrder> historyKots;
  final Map<String, TableModel> tablesById;
  final FutureOr<void> Function(KotOrder kot) onRecallTicket;
  final VoidCallback onClose;
  final bool Function(KotOrder kot)? isSettledLocked;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;
    final isCompact = MediaQuery.sizeOf(context).width < PgBreakpoints.tabletMin;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: isCompact
            ? const BorderRadius.vertical(top: Radius.circular(20))
            : const BorderRadius.horizontal(left: Radius.circular(16)),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
              ),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                border: Border(
                  bottom: BorderSide(color: colors.outlineVariant),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(
                        alpha: tokens.isDark ? 0.14 : 0.10,
                      ),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      LucideIcons.history,
                      size: 17,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Dispatched & Voided History',
                          style: AppTextStyles.h3.copyWith(
                            color: colors.onSurface,
                          ),
                        ),
                        Text(
                          '${historyKots.length} completed ticket(s)',
                          style: AppTextStyles.caption.copyWith(
                            color: colors.onSurfaceVariant,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PgAsyncIconButton(
                    key: const ValueKey('kds_history_close'),
                    tooltip: 'Close history',
                    showSuccessFeedback: false,
                    debounceCooldown: Duration.zero,
                    onPressed: onClose,
                    icon: Icon(
                      LucideIcons.x,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: historyKots.isEmpty
                  ? const PgEmptyState(
                      icon: LucideIcons.clock,
                      title: 'No Completed Tickets',
                      message:
                          'Dispatched and voided KOTs will appear here for quick recall.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      itemCount: historyKots.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.md),
                      itemBuilder: (context, index) {
                        final kot = historyKots[index];
                        return _HistoryTicketTile(
                          kot: kot,
                          table: kot.tableId != null
                              ? tablesById[kot.tableId]
                              : null,
                          isSettledLocked: isSettledLocked?.call(kot) ?? false,
                          onRecallTicket: () => onRecallTicket(kot),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryTicketTile extends StatelessWidget {
  const _HistoryTicketTile({
    required this.kot,
    required this.table,
    required this.onRecallTicket,
    this.isSettledLocked = false,
  });

  final KotOrder kot;
  final TableModel? table;
  final FutureOr<void> Function() onRecallTicket;
  final bool isSettledLocked;

  String _title() {
    final tableCode = kot.tableCode?.trim();
    if (kot.source == KotSource.takeawayDirectBill) {
      return 'Takeaway • ${kot.kotNumber}';
    }
    if (tableCode != null && tableCode.isNotEmpty) {
      final tableName = table?.name.trim();
      if (tableName != null &&
          tableName.isNotEmpty &&
          tableName.toLowerCase() != tableCode.toLowerCase()) {
        return '$tableCode • $tableName';
      }
      return 'Table $tableCode';
    }
    return kot.kotNumber;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;
    final isVoided = kot.status == KotStatus.voided;
    final completedAt = (kot.servedAt ?? kot.updatedAt).toLocal();
    final prepDuration = (kot.readyAt ?? kot.servedAt ?? kot.updatedAt)
        .difference(kot.createdAt);
    final prepMins = prepDuration.isNegative ? 0 : prepDuration.inMinutes;

    final badgeColor = isVoided ? colors.error : colors.primary;
    final badgeLabel = isVoided ? 'VOIDED' : 'DISPATCHED';

    return Container(
      key: ValueKey('kds_history_card_${kot.id}'),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(height: 3, color: badgeColor),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _title(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.h3.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(
                          alpha: tokens.isDark ? 0.16 : 0.10,
                        ),
                        borderRadius: AppRadius.pillBorder,
                        border: Border.all(
                          color: badgeColor.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        badgeLabel,
                        style: AppTextStyles.label.copyWith(
                          fontSize: 10,
                          color: badgeColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '${kot.kotNumber} • ${PgFormatters.time(completedAt)} • ${prepMins}m prep',
                  style: AppTextStyles.caption.copyWith(
                    color: colors.onSurfaceVariant,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Divider(color: colors.outlineVariant, height: 1),
                const SizedBox(height: AppSpacing.sm),
                for (final item in kot.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${item.qty}x',
                          style: AppTextStyles.monoSmall.copyWith(
                            color: colors.secondary,
                            fontWeight: FontWeight.w700,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            item.name,
                            style: AppTextStyles.body.copyWith(
                              fontSize: 13,
                              color: item.isVoided
                                  ? colors.onSurfaceVariant
                                  : colors.onSurface,
                              decoration: item.isVoided
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (!isVoided && isSettledLocked) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Container(
                    key: ValueKey('kds_settled_locked_${kot.id}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm + 2,
                      vertical: AppSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest,
                      borderRadius: AppRadius.controlBorder,
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          LucideIcons.lock,
                          size: 14,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(width: AppSpacing.xs + 2),
                        Flexible(
                          child: Text(
                            'Settled & Table Freed · Locked',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else if (!isVoided) ...[
                  const SizedBox(height: AppSpacing.sm),
                  PgButton(
                    key: ValueKey('kds_history_recall_${kot.id}'),
                    guardKey: 'kds_history_recall_${kot.id}',
                    label: 'Recall Ticket',
                    icon: LucideIcons.undo2,
                    variant: PgButtonVariant.outline,
                    expand: true,
                    compact: true,
                    onPressed: onRecallTicket,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
