import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import 'audit_log_classifier.dart';

/// Clean Apple-style Activity & Security Ledger table (desktop/tablet) and
/// spacious timeline cards (mobile) with staff avatars, clear human-readable
/// event badges, and keyboard arrow stepping.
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
    final tokens = context.pgTokens;

    if (widget.events.isEmpty) {
      return Container(
        decoration: BoxDecoration(
          color: tokens.surfaceCard,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: tokens.hairlineBorder),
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
          color: tokens.surfaceCard,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: tokens.hairlineBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListView.separated(
          key: const Key('logs_mobile_list'),
          padding: const EdgeInsets.all(10),
          itemCount: widget.events.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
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
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: BoxDecoration(
              color: tokens.surfaceLowest,
              border: Border(bottom: BorderSide(color: tokens.hairlineBorder)),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 108,
                  child: Text(
                    'TIME',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.75,
                      color: tokens.textMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 150,
                  child: Text(
                    'STAFF',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.75,
                      color: tokens.textMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 128,
                  child: Text(
                    'EVENT',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.75,
                      color: tokens.textMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'WHAT HAPPENED',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.75,
                      color: tokens.textMuted,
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
                indent: 18,
                endIndent: 18,
                color: tokens.hairlineBorder,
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
      child: Focus(child: tableContent),
    );
  }
}

String _actorInitials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
  return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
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
    final tokens = context.pgTokens;
    final duration = PgMotion.duration(
      context,
      const Duration(milliseconds: 140),
    );

    final bgColor = widget.selected
        ? tokens.primary.withValues(alpha: tokens.isDark ? 0.18 : 0.09)
        : (_hovered
              ? tokens.surfaceLowest.withValues(
                  alpha: tokens.isDark ? 0.72 : 0.9,
                )
              : Colors.transparent);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: duration,
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          decoration: BoxDecoration(
            color: bgColor,
            border: Border(
              left: BorderSide(
                color: widget.selected ? tokens.primary : Colors.transparent,
                width: 3,
              ),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 108,
                child: Text(
                  widget.formattedTime,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.monoSmall.copyWith(
                    fontSize: 11.5,
                    color: widget.selected
                        ? tokens.textPrimary
                        : tokens.textSecondary,
                    fontWeight:
                        widget.selected ? FontWeight.w600 : FontWeight.w500,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 150,
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: tokens.primary.withValues(
                          alpha: tokens.isDark ? 0.22 : 0.12,
                        ),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        _actorInitials(widget.event.entry.userName),
                        style: AppTextStyles.label.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: tokens.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.event.entry.userName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 128,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _SemanticEventPill(
                    label: widget.event.pillLabel,
                    tone: widget.event.pillTone,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  children: [
                    if (widget.flagged) ...[
                      Icon(
                        LucideIcons.shieldAlert,
                        size: 14,
                        color: tokens.danger,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        widget.event.entry.message,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body.copyWith(
                          fontSize: 13.5,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      LucideIcons.chevronRight,
                      size: 14,
                      color: widget.selected
                          ? tokens.primary
                          : tokens.textMuted.withValues(alpha: 0.6),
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
    final tokens = context.pgTokens;
    final duration = PgMotion.duration(
      context,
      const Duration(milliseconds: 140),
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: duration,
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected
              ? tokens.primary.withValues(alpha: tokens.isDark ? 0.18 : 0.09)
              : tokens.surfaceLowest,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? tokens.primary : tokens.hairlineBorder,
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
                      color: tokens.textMuted,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (flagged) ...[
                  Icon(LucideIcons.shieldAlert, size: 14, color: tokens.danger),
                  const SizedBox(width: 6),
                ],
                _SemanticEventPill(
                  label: event.pillLabel,
                  tone: event.pillTone,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              event.headline,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.bodyMedium.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              '${event.entry.userName} · ${event.entry.message}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                fontSize: 12.5,
                color: tokens.textSecondary,
              ),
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
    final tokens = context.pgTokens;
    final tintColor = switch (tone) {
      AuditPillTone.crimson => tokens.danger,
      AuditPillTone.brass => const Color(0xFFD97706),
      AuditPillTone.teal => tokens.primary,
      AuditPillTone.steelBlue => const Color(0xFF007AFF),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: tintColor.withValues(alpha: tokens.isDark ? 0.22 : 0.12),
        borderRadius: AppRadius.pillBorder,
        border: Border.all(
          color: tintColor.withValues(alpha: tokens.isDark ? 0.45 : 0.32),
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTextStyles.label.copyWith(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          color: tintColor,
        ),
      ),
    );
  }
}
