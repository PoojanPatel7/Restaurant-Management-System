import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import 'audit_log_classifier.dart';

/// Virtualized 68%-pane audit ledger table (desktop/tablet) and single-column
/// timeline card list (mobile) with Agave Teal selection and arrow-key stepping.
class AuditLedgerTable extends StatefulWidget {
  const AuditLedgerTable({
    super.key,
    required this.events,
    required this.selectedId,
    required this.isMobile,
    required this.isTodayRange,
    required this.hasActiveFilters,
    required this.flaggedIds,
    required this.onSelectEvent,
    required this.onStepSelection,
    required this.onResetFilters,
  });

  final List<AuditClassifiedEvent> events;
  final String? selectedId;
  final bool isMobile;
  final bool isTodayRange;
  final bool hasActiveFilters;
  final Set<String> flaggedIds;
  final ValueChanged<AuditClassifiedEvent> onSelectEvent;
  final ValueChanged<int> onStepSelection;
  final FutureOr<void> Function() onResetFilters;

  @override
  State<AuditLedgerTable> createState() => _AuditLedgerTableState();
}

class _AuditLedgerTableState extends State<AuditLedgerTable> {
  static final DateFormat _multiDayFormat = DateFormat('dd MMM, hh:mm a');

  String _formatRowTime(DateTime timestamp) {
    final local = timestamp.toLocal();
    if (widget.isTodayRange) {
      return PgFormatters.time(local);
    }
    return _multiDayFormat.format(local);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    if (widget.events.isEmpty) {
      return Container(
        decoration: BoxDecoration(
          color: colors.surfaceContainer,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colors.outlineVariant),
        ),
        child: PgEmptyState(
          icon: LucideIcons.searchX,
          title: 'No Matching Audit Events',
          message:
              'Try adjusting your date range, staff filter, or search term.',
          actionLabel: widget.hasActiveFilters ? 'Reset Filters' : null,
          onAction: widget.hasActiveFilters
              ? () => widget.onResetFilters()
              : null,
        ),
      );
    }

    if (widget.isMobile) {
      return Container(
        decoration: BoxDecoration(
          color: colors.surfaceContainer,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colors.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListView.separated(
          key: const Key('logs_mobile_list'),
          padding: const EdgeInsets.all(AppSpacing.sm),
          itemCount: widget.events.length,
          separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
          itemBuilder: (context, index) {
            final item = widget.events[index];
            final selected = item.entry.id == widget.selectedId;
            return _MobileTimelineCard(
              key: Key('log_row_${item.entry.id}'),
              event: item,
              formattedTime: _formatRowTime(item.entry.timestamp),
              selected: selected,
              flagged: widget.flaggedIds.contains(item.entry.id),
              onTap: () => widget.onSelectEvent(item),
            );
          },
        ),
      );
    }

    final tableContent = Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.md,
            ),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHigh,
              border: Border(
                bottom: BorderSide(color: colors.outlineVariant),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 96,
                  child: Text(
                    'TIME',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                SizedBox(
                  width: 132,
                  child: Text(
                    'STAFF',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                SizedBox(
                  width: 124,
                  child: Text(
                    'EVENT',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    'DETAILS',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              key: const Key('logs_ledger_list'),
              itemCount: widget.events.length,
              separatorBuilder: (_, _) => Divider(
                height: 1,
                color: colors.outlineVariant,
              ),
              itemBuilder: (context, index) {
                final item = widget.events[index];
                final selected = item.entry.id == widget.selectedId;
                return _DesktopLedgerRow(
                  key: Key('log_row_${item.entry.id}'),
                  event: item,
                  formattedTime: _formatRowTime(item.entry.timestamp),
                  selected: selected,
                  flagged: widget.flaggedIds.contains(item.entry.id),
                  onTap: () => widget.onSelectEvent(item),
                );
              },
            ),
          ),
        ],
      ),
    );

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            widget.onStepSelection(-1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            widget.onStepSelection(1),
      },
      child: Focus(
        child: tableContent,
      ),
    );
  }
}

class _DesktopLedgerRow extends StatefulWidget {
  const _DesktopLedgerRow({
    super.key,
    required this.event,
    required this.formattedTime,
    required this.selected,
    required this.flagged,
    required this.onTap,
  });

  final AuditClassifiedEvent event;
  final String formattedTime;
  final bool selected;
  final bool flagged;
  final VoidCallback onTap;

  @override
  State<_DesktopLedgerRow> createState() => _DesktopLedgerRowState();
}

class _DesktopLedgerRowState extends State<_DesktopLedgerRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final duration = PgMotion.duration(
      context,
      const Duration(milliseconds: 160),
    );

    final bgColor = widget.selected
        ? colors.primary.withValues(alpha: 0.10)
        : (_hovered
              ? colors.surfaceContainerHigh.withValues(alpha: 0.6)
              : colors.surfaceContainer);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: duration,
          curve: PgMotion.standardEasing,
          constraints: const BoxConstraints(minHeight: 54),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm + 2,
          ),
          decoration: BoxDecoration(
            color: bgColor,
            border: widget.selected
                ? Border.all(color: colors.primary, width: 1.5)
                : Border.all(
                    color: colors.surfaceContainer.withValues(alpha: 0),
                    width: 1.5,
                  ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 96,
                child: Text(
                  widget.formattedTime,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.monoSmall.copyWith(
                    fontSize: 11.5,
                    color: widget.selected
                        ? colors.onSurface
                        : colors.onSurfaceVariant,
                    fontWeight:
                        widget.selected ? FontWeight.w600 : FontWeight.w500,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              SizedBox(
                width: 132,
                child: Text(
                  widget.event.entry.userName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              SizedBox(
                width: 124,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _SemanticEventPill(
                    label: widget.event.pillLabel,
                    tone: widget.event.pillTone,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Row(
                  children: [
                    if (widget.flagged) ...[
                      Icon(
                        LucideIcons.shieldAlert,
                        size: 14,
                        color: colors.error,
                      ),
                      const SizedBox(width: AppSpacing.xs + 2),
                    ],
                    Expanded(
                      child: Text(
                        widget.event.entry.message,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body.copyWith(
                          fontSize: 13.5,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MobileTimelineCard extends StatelessWidget {
  const _MobileTimelineCard({
    super.key,
    required this.event,
    required this.formattedTime,
    required this.selected,
    required this.flagged,
    required this.onTap,
  });

  final AuditClassifiedEvent event;
  final String formattedTime;
  final bool selected;
  final bool flagged;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final duration = PgMotion.duration(
      context,
      const Duration(milliseconds: 160),
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: duration,
        curve: PgMotion.standardEasing,
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: selected
              ? colors.primary.withValues(alpha: 0.10)
              : colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? colors.primary : colors.outlineVariant,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    formattedTime,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.monoSmall.copyWith(
                      fontSize: 11.5,
                      color: colors.onSurfaceVariant,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                if (flagged) ...[
                  Icon(
                    LucideIcons.shieldAlert,
                    size: 14,
                    color: colors.error,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                ],
                _SemanticEventPill(
                  label: event.pillLabel,
                  tone: event.pillTone,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs + 2),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  event.entry.userName,
                  style: AppTextStyles.caption.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  ' • ',
                  style: AppTextStyles.caption.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                Expanded(
                  child: Text(
                    event.entry.message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.body.copyWith(
                      fontSize: 13,
                      color: colors.onSurfaceVariant,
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

class _SemanticEventPill extends StatelessWidget {
  const _SemanticEventPill({
    required this.label,
    required this.tone,
  });

  final String label;
  final AuditPillTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tintColor = switch (tone) {
      AuditPillTone.crimson => colors.error,
      AuditPillTone.brass => colors.secondary,
      AuditPillTone.teal => colors.primary,
      AuditPillTone.steelBlue => colors.tertiary,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: tintColor.withValues(alpha: 0.14),
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: tintColor.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTextStyles.label.copyWith(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
          color: tintColor,
        ),
      ),
    );
  }
}
