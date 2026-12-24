import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/widgets.dart';

/// Elapsed-time urgency classification for a KDS ticket.
enum KdsTimerSeverity { normal, warning, overdue }

/// Returns the timer urgency bucket:
/// - `< 10 min` -> [KdsTimerSeverity.normal] (`#94A3B8`)
/// - `10–18 min` -> [KdsTimerSeverity.warning] (`#FFB020`)
/// - `> 18 min` -> [KdsTimerSeverity.overdue] (`#FF3B5C`)
KdsTimerSeverity kdsTimerSeverityFor(Duration elapsed) {
  if (elapsed > const Duration(minutes: 18)) {
    return KdsTimerSeverity.overdue;
  }
  if (elapsed >= const Duration(minutes: 10)) {
    return KdsTimerSeverity.warning;
  }
  return KdsTimerSeverity.normal;
}

/// Returns the canonical Theme 04 color for a timer severity.
Color kdsTimerColorFor(KdsTimerSeverity severity) {
  return switch (severity) {
    KdsTimerSeverity.normal => AppColors.textDarkSecondary,
    KdsTimerSeverity.warning => AppColors.warmAmber,
    KdsTimerSeverity.overdue => AppColors.crimson,
  };
}

/// Returns the canonical Theme 04 accent color for a [KotStatus] column.
Color kdsStatusAccentFor(KotStatus status, {PgDesignTokens? tokens}) {
  final t = tokens ?? PgDesignTokens.dark;
  return switch (status) {
    KotStatus.newOrder => t.neonCyan,
    KotStatus.preparing => t.electricApricot,
    KotStatus.ready => t.neonCyan,
    KotStatus.served => t.textSecondary,
    KotStatus.voided => t.dangerRed,
  };
}

/// Carbon Ink KDS ticket card with `3px` status strip, `RepaintBoundary`-isolated
/// per-second elapsed timer, Cyber Violet rush/overdue glow, and `48dp` item rows.
class KdsTicketCard extends StatefulWidget {
  const KdsTicketCard({
    super.key,
    required this.kot,
    required this.now,
    required this.onToggleItemDone,
    required this.onChangeStatus,
    this.onToggleItemServed,
    this.nowListenable,
    this.onVoidKot,
    this.canVoid = false,
    this.isSettledLocked = false,
  });

  final KotOrder kot;
  final DateTime now;
  final ValueListenable<DateTime>? nowListenable;
  final ValueChanged<int> onToggleItemDone;
  final ValueChanged<int>? onToggleItemServed;
  final ValueChanged<KotStatus> onChangeStatus;
  final VoidCallback? onVoidKot;
  final bool canVoid;
  final bool isSettledLocked;

  @override
  State<KdsTicketCard> createState() => _KdsTicketCardState();
}

class _KdsTicketCardState extends State<KdsTicketCard> {
  late KdsTimerSeverity _severity;

  DateTime get _currentTime => widget.nowListenable?.value ?? widget.now;

  Duration _elapsedAt(DateTime currentTime) {
    final kot = widget.kot;
    final end = kot.status == KotStatus.served || kot.status == KotStatus.voided
        ? (kot.servedAt ?? kot.updatedAt)
        : currentTime;
    final raw = end.difference(kot.createdAt);
    return raw.isNegative ? Duration.zero : raw;
  }

  KdsTimerSeverity _computeSeverity(DateTime currentTime) {
    if (!widget.kot.isActiveOnKds) return KdsTimerSeverity.normal;
    return kdsTimerSeverityFor(_elapsedAt(currentTime));
  }

  @override
  void initState() {
    super.initState();
    _severity = _computeSeverity(_currentTime);
    widget.nowListenable?.addListener(_onTick);
  }

  @override
  void didUpdateWidget(covariant KdsTicketCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.nowListenable != widget.nowListenable) {
      oldWidget.nowListenable?.removeListener(_onTick);
      widget.nowListenable?.addListener(_onTick);
    }
    _severity = _computeSeverity(_currentTime);
  }

  @override
  void dispose() {
    widget.nowListenable?.removeListener(_onTick);
    super.dispose();
  }

  void _onTick() {
    final nextSeverity = _computeSeverity(_currentTime);
    if (nextSeverity != _severity && mounted) {
      setState(() => _severity = nextSeverity);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reducedMotion = PgMotion.reduced(context);
    final kot = widget.kot;
    final isActive = kot.isActiveOnKds;
    final severity = _severity;
    final statusAccent = kdsStatusAccentFor(kot.status, tokens: tokens);
    final isOverdue = isActive && severity == KdsTimerSeverity.overdue;
    final stripColor = isOverdue ? tokens.cyberViolet : statusAccent;

    final activeItems = kot.items.where((i) => !i.isVoided).toList();
    final doneCount = activeItems.where((i) => i.isDone || i.isServed).length;
    final servedCount = kot.servedItemLineCount;
    final processingCount = kot.unservedItemLineCount;
    final totalActive = activeItems.length;
    final progress = totalActive == 0
        ? 0.0
        : (servedCount > 0 ? servedCount : doneCount) / totalActive;

    final borderColor = switch (severity) {
      KdsTimerSeverity.overdue => tokens.cyberViolet,
      KdsTimerSeverity.warning => tokens.amberWarn.withValues(alpha: 0.65),
      KdsTimerSeverity.normal =>
        kot.source == KotSource.customerSelfOrder &&
                kot.status == KotStatus.newOrder
            ? tokens.electricApricot.withValues(alpha: 0.62)
            : (kot.status == KotStatus.ready
                  ? tokens.neonCyan.withValues(alpha: 0.45)
                  : tokens.hairlineBorder),
    };

    return AnimatedContainer(
      key: ValueKey('kds_ticket_${kot.id}'),
      duration: PgMotion.duration(context, PgMotion.medium),
      curve: PgMotion.standardEasing,
      decoration: BoxDecoration(
        color: tokens.surfaceDefault,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(
          color: borderColor,
          width: isOverdue ? 1.5 : 1,
        ),
        boxShadow: isOverdue
            ? tokens.glowShadow(
                tokens.statusRushGlow,
                intensity: 0.85,
                reducedMotion: reducedMotion,
              )
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.card - 1),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Top 3px status accent strip
            AnimatedContainer(
              duration: PgMotion.duration(context, PgMotion.fast),
              height: 3,
              color: stripColor,
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildHeader(context, tokens, reducedMotion),
                  const SizedBox(height: AppSpacing.sm),
                  _buildSourceBadges(tokens),
                  const SizedBox(height: AppSpacing.xs),
                  _buildMetaRow(tokens),
                  if (isActive && totalActive > 0) ...[
                    const SizedBox(height: AppSpacing.sm),
                    _buildProgressStrip(
                      tokens,
                      doneCount,
                      servedCount,
                      processingCount,
                      totalActive,
                      progress,
                      statusAccent,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  Divider(color: tokens.hairlineBorder, height: 1),
                  const SizedBox(height: AppSpacing.xs),
                  ...List.generate(
                    kot.items.length,
                    (index) {
                      final item = kot.items[index];
                      final itemServed = kot.isItemEffectivelyServed(item);
                      final canToggleServe =
                          !widget.isSettledLocked &&
                          widget.onToggleItemServed != null &&
                          kot.status != KotStatus.voided &&
                          !item.isVoided;
                      return _KdsItemRow(
                        serveKey: ValueKey('kds_item_serve_${kot.id}_$index'),
                        item: item,
                        kotStatus: kot.status,
                        isEffectivelyServed: itemServed,
                        isSettledLocked: widget.isSettledLocked,
                        interactive:
                            !widget.isSettledLocked &&
                            isActive &&
                            !item.isVoided &&
                            !itemServed,
                        showServeAction: canToggleServe,
                        onTap: () => widget.onToggleItemDone(index),
                        onToggleServed: canToggleServe
                            ? () => widget.onToggleItemServed!(index)
                            : null,
                      );
                    },
                  ),
                  if (kot.notes.trim().isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    _buildNoteBanner(tokens, kot.notes.trim()),
                  ],
                  if (isActive || kot.status == KotStatus.served) ...[
                    const SizedBox(height: AppSpacing.md),
                    _buildFooter(tokens),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    PgDesignTokens tokens,
    bool reducedMotion,
  ) {
    final kot = widget.kot;
    final listenable = widget.nowListenable;

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      children: [
        Text(
          kot.kotNumber,
          style: AppTextStyles.monoMedium.copyWith(
            color: tokens.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        RepaintBoundary(
          child: listenable == null
              ? _buildTimerBadges(tokens, reducedMotion, widget.now)
              : ValueListenableBuilder<DateTime>(
                  valueListenable: listenable,
                  builder: (context, currentTime, _) =>
                      _buildTimerBadges(tokens, reducedMotion, currentTime),
                ),
        ),
      ],
    );
  }

  Widget _buildTimerBadges(
    PgDesignTokens tokens,
    bool reducedMotion,
    DateTime currentTime,
  ) {
    final kot = widget.kot;
    final elapsed = _elapsedAt(currentTime);
    final severity = kot.isActiveOnKds
        ? kdsTimerSeverityFor(elapsed)
        : KdsTimerSeverity.normal;
    final timerColor = kdsTimerColorFor(severity);
    final showWarningIcon =
        severity == KdsTimerSeverity.warning ||
        severity == KdsTimerSeverity.overdue;

    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      children: [
        Container(
          key: ValueKey('kds_timer_${kot.id}'),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: severity == KdsTimerSeverity.normal
                ? tokens.surfaceHigh
                : timerColor.withValues(alpha: 0.16),
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: severity == KdsTimerSeverity.normal
                  ? tokens.hairlineBorder
                  : timerColor.withValues(alpha: 0.55),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                showWarningIcon
                    ? LucideIcons.alertTriangle
                    : LucideIcons.clock,
                size: 13,
                color: timerColor,
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                PgFormatters.elapsed(elapsed),
                style: AppTextStyles.monoSmall.copyWith(
                  color: timerColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        if (severity == KdsTimerSeverity.overdue)
          Container(
            key: ValueKey('kds_overdue_${kot.id}'),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            decoration: BoxDecoration(
              color: tokens.cyberViolet,
              borderRadius: AppRadius.pillBorder,
              boxShadow: tokens.glowShadow(
                tokens.statusRushGlow,
                intensity: 0.55,
                reducedMotion: reducedMotion,
              ),
            ),
            child: Text(
              'OVERDUE',
              style: AppTextStyles.label.copyWith(
                color: tokens.statusRushInk,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSourceBadges(PgDesignTokens tokens) {
    final kot = widget.kot;
    final tableLabel = kot.tableCode ?? kot.tableId;
    return Wrap(
      spacing: AppSpacing.xs + 2,
      runSpacing: AppSpacing.xs,
      children: [
        switch (kot.source) {
          KotSource.customerSelfOrder => _SourcePill(
            label: 'Customer Self-Order',
            icon: LucideIcons.qrCode,
            background: tokens.electricApricot.withValues(alpha: 0.18),
            foreground: tokens.electricApricot,
            border: tokens.electricApricot.withValues(alpha: 0.55),
          ),
          KotSource.takeawayDirectBill => _SourcePill(
            label: 'Takeaway Direct Bill',
            icon: LucideIcons.shoppingBag,
            background: tokens.surfaceHigh,
            foreground: tokens.textPrimary,
            border: tokens.hairlineBorder,
          ),
          KotSource.table => _SourcePill(
            label: 'Table ${tableLabel ?? "-"}',
            icon: LucideIcons.utensils,
            background: tokens.surfaceHigh,
            foreground: tokens.textPrimary,
            border: tokens.hairlineBorder,
            monospace: true,
          ),
        },
        if (kot.source == KotSource.customerSelfOrder &&
            tableLabel != null &&
            tableLabel.isNotEmpty)
          _SourcePill(
            label: 'Table $tableLabel',
            icon: LucideIcons.mapPin,
            background: tokens.surfaceHigh,
            foreground: tokens.textPrimary,
            border: tokens.hairlineBorder,
            monospace: true,
          ),
      ],
    );
  }

  Widget _buildMetaRow(PgDesignTokens tokens) {
    final kot = widget.kot;
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'By ${kot.createdByName}',
          style: AppTextStyles.caption.copyWith(color: tokens.textSecondary),
        ),
        Text(
          PgFormatters.time24(kot.createdAt),
          style: AppTextStyles.monoSmall.copyWith(color: tokens.textSecondary),
        ),
      ],
    );
  }

  Widget _buildProgressStrip(
    PgDesignTokens tokens,
    int doneCount,
    int servedCount,
    int processingCount,
    int totalActive,
    double progress,
    Color accent,
  ) {
    final isPartial = servedCount > 0 && processingCount > 0;
    final allDone = (servedCount > 0 ? servedCount : doneCount) == totalActive;
    final fillColor = allDone ? tokens.neonCyan : accent;
    final summary = isPartial
        ? '$servedCount/$totalActive Served · $processingCount Processing'
        : (servedCount == totalActive && totalActive > 0
              ? '$servedCount/$totalActive Served'
              : '$doneCount/$totalActive');
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: AppRadius.pillBorder,
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 5,
              backgroundColor: tokens.surfaceHigh,
              valueColor: AlwaysStoppedAnimation<Color>(fillColor),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Text(
          summary,
          style: AppTextStyles.monoSmall.copyWith(
            color: isPartial
                ? tokens.electricApricot
                : (allDone ? tokens.neonCyan : tokens.textSecondary),
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildNoteBanner(PgDesignTokens tokens, String note) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm + 2,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: tokens.amberWarn.withValues(alpha: 0.14),
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.amberWarn.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              LucideIcons.messageSquare,
              size: 14,
              color: tokens.amberWarn,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              note,
              style: AppTextStyles.caption.copyWith(
                color: tokens.amberWarn,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(PgDesignTokens tokens) {
    final kot = widget.kot;
    if (widget.isSettledLocked) {
      return Container(
        key: ValueKey('kds_settled_locked_${kot.id}'),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm + 2,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: tokens.surfaceHigh,
          borderRadius: AppRadius.controlBorder,
          border: Border.all(color: tokens.hairlineBorder),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              LucideIcons.lock,
              size: 14,
              color: tokens.textSecondary,
            ),
            const SizedBox(width: AppSpacing.xs + 2),
            Flexible(
              child: Text(
                'Settled & Table Freed · Locked',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final showVoid =
        widget.canVoid && widget.onVoidKot != null && kot.isActiveOnKds;

    if (kot.status == KotStatus.served) {
      return PgButton(
        label: 'Recall to Ready',
        icon: LucideIcons.undo2,
        variant: PgButtonVariant.outline,
        expand: true,
        compact: true,
        onPressed: () => widget.onChangeStatus(KotStatus.ready),
      );
    }

    final primaryAction = switch (kot.status) {
      KotStatus.newOrder => PgButton(
        key: ValueKey('kds_action_${kot.id}'),
        label: 'Start Preparing',
        icon: LucideIcons.flame,
        variant: PgButtonVariant.primary,
        expand: true,
        compact: true,
        onPressed: () => widget.onChangeStatus(KotStatus.preparing),
      ),
      KotStatus.preparing => PgButton(
        key: ValueKey('kds_action_${kot.id}'),
        label: 'Mark Ready',
        icon: LucideIcons.bell,
        variant: PgButtonVariant.secondary,
        expand: true,
        compact: true,
        onPressed: () => widget.onChangeStatus(KotStatus.ready),
      ),
      KotStatus.ready => PgButton(
        key: ValueKey('kds_action_${kot.id}'),
        label: kot.isPartiallyServed
            ? 'Mark Remaining Served (${kot.unservedItemLineCount})'
            : 'Mark Served',
        icon: LucideIcons.checkCircle2,
        variant: PgButtonVariant.secondary,
        expand: true,
        compact: true,
        onPressed: () => widget.onChangeStatus(KotStatus.served),
      ),
      _ => const SizedBox.shrink(),
    };

    if (kot.status != KotStatus.ready && !showVoid) {
      return primaryAction;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final secondaryButtons = <Widget>[
          if (kot.status == KotStatus.ready)
            _FooterIconButton(
              key: ValueKey('kds_bump_back_${kot.id}'),
              icon: LucideIcons.undo2,
              tooltip: 'Bump back to Preparing',
              color: tokens.amberWarn,
              onPressed: () => widget.onChangeStatus(KotStatus.preparing),
            ),
          if (showVoid)
            _FooterIconButton(
              key: ValueKey('kds_void_${kot.id}'),
              icon: LucideIcons.ban,
              tooltip: 'Void KOT',
              color: tokens.dangerRed,
              onPressed: widget.onVoidKot!,
            ),
        ];

        final secondaryWidth =
            secondaryButtons.length *
            (AppSpacing.minTouchTarget + AppSpacing.xs + 2);
        final needsStack = constraints.maxWidth - secondaryWidth < 142;

        if (needsStack) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              primaryAction,
              const SizedBox(height: AppSpacing.xs + 2),
              Row(
                children: [
                  for (var i = 0; i < secondaryButtons.length; i++) ...[
                    if (i > 0) const SizedBox(width: AppSpacing.xs + 2),
                    Expanded(child: secondaryButtons[i]),
                  ],
                ],
              ),
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: primaryAction),
            for (final btn in secondaryButtons) ...[
              const SizedBox(width: AppSpacing.xs + 2),
              btn,
            ],
          ],
        );
      },
    );
  }
}

class _FooterIconButton extends StatelessWidget {
  const _FooterIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: color.withValues(alpha: 0.14),
        borderRadius: AppRadius.controlBorder,
        child: InkWell(
          onTap: onPressed,
          borderRadius: AppRadius.controlBorder,
          child: Container(
            constraints: const BoxConstraints(
              minWidth: AppSpacing.minTouchTarget,
              minHeight: AppSpacing.minTouchTarget,
            ),
            height: AppSpacing.minTouchTarget,
            decoration: BoxDecoration(
              borderRadius: AppRadius.controlBorder,
              border: Border.all(color: color.withValues(alpha: 0.45)),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 18, color: color),
          ),
        ),
      ),
    );
  }
}

class _SourcePill extends StatelessWidget {
  const _SourcePill({
    required this.label,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.border,
    this.monospace = false,
  });

  final String label;
  final IconData icon;
  final Color background;
  final Color foreground;
  final Color border;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: foreground),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: (monospace ? AppTextStyles.monoSmall : AppTextStyles.label)
                  .copyWith(color: foreground, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _KdsItemRow extends StatelessWidget {
  const _KdsItemRow({
    required this.serveKey,
    required this.item,
    required this.kotStatus,
    required this.isEffectivelyServed,
    required this.isSettledLocked,
    required this.interactive,
    required this.showServeAction,
    required this.onTap,
    this.onToggleServed,
  });

  final Key serveKey;
  final OrderLineItem item;
  final KotStatus kotStatus;
  final bool isEffectivelyServed;
  final bool isSettledLocked;
  final bool interactive;
  final bool showServeAction;
  final VoidCallback onTap;
  final VoidCallback? onToggleServed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final struck = item.isDone || isEffectivelyServed || item.isVoided;
    final textColor = struck ? tokens.textSecondary : tokens.textPrimary;
    final isReady = !isEffectivelyServed && (kotStatus == KotStatus.ready || item.isDone);

    final mainPart = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Checkbox indicator inside 48dp row touch target
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: item.isVoided
                  ? tokens.dangerRed.withValues(alpha: 0.2)
                  : ((item.isDone || isEffectivelyServed)
                        ? tokens.neonCyan
                        : Colors.transparent),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: item.isVoided
                    ? tokens.dangerRed
                    : ((item.isDone || isEffectivelyServed)
                          ? tokens.neonCyan
                          : tokens.textSecondary),
                width: 1.5,
              ),
            ),
            alignment: Alignment.center,
            child: item.isVoided
                ? Icon(
                    LucideIcons.x,
                    size: 13,
                    color: tokens.dangerRed,
                  )
                : ((item.isDone || isEffectivelyServed)
                      ? const Icon(
                          LucideIcons.check,
                          size: 14,
                          color: AppColors.carbonInk,
                        )
                      : null),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: PgVegIndicator(dietaryType: item.dietaryType, size: 14),
        ),
        const SizedBox(width: AppSpacing.sm),
        Text(
          '${item.qty}x',
          style: AppTextStyles.mono.copyWith(
            color: struck ? tokens.textSecondary : tokens.electricApricot,
            fontWeight: FontWeight.w700,
            decoration: struck ? TextDecoration.lineThrough : null,
            decorationColor: tokens.textSecondary,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                item.name,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: textColor,
                  fontWeight: FontWeight.w600,
                  decoration: struck ? TextDecoration.lineThrough : null,
                  decorationColor: tokens.textSecondary,
                ),
              ),
              if (item.variantName != null &&
                  item.variantName!.trim().isNotEmpty)
                Text(
                  item.variantName!.trim(),
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              if (item.addOns.isNotEmpty)
                Text(
                  '+ ${item.addOns.map((a) => a.name).join(', ')}',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              if (item.notes.trim().isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xs),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs + 2,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.amberWarn.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    item.notes.trim(),
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.amberWarn,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              if (item.isVoided && item.voidReason.trim().isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Voided: ${item.voidReason.trim()}',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.dangerRed,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (!item.isVoided &&
                  !isEffectivelyServed &&
                  isReady &&
                  kotStatus != KotStatus.ready) ...[
                const SizedBox(height: AppSpacing.xs),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs + 2,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.neonCyan.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: tokens.neonCyan.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    '🔔 Ready · Waiter Notified',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.neonCyan,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ] else if (!item.isVoided &&
                  !isEffectivelyServed &&
                  !isReady &&
                  kotStatus == KotStatus.preparing) ...[
                const SizedBox(height: 2),
                Text(
                  'Cooking · Tap when ready',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textMuted,
                    fontSize: 10,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );

    final serveChipColor = isEffectivelyServed
        ? tokens.neonCyan
        : (isReady ? tokens.electricApricot : tokens.amberWarn);
    final serveLabel = isEffectivelyServed
        ? 'Served ✓'
        : (isReady ? 'Serve' : 'In Process');

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.xs + 2,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: interactive
                  ? Material(
                      color: Colors.transparent,
                      borderRadius: AppRadius.controlBorder,
                      child: InkWell(
                        onTap: onTap,
                        borderRadius: AppRadius.controlBorder,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: mainPart,
                        ),
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: mainPart,
                    ),
            ),
            if (showServeAction && onToggleServed != null) ...[
              const SizedBox(width: AppSpacing.xs + 2),
              Tooltip(
                message: isEffectivelyServed
                    ? 'Tap to return item to Processing'
                    : 'Tap to mark only this item as Served',
                child: Material(
                  color: serveChipColor.withValues(
                    alpha: isEffectivelyServed ? 0.22 : (isReady ? 0.2 : 0.12),
                  ),
                  borderRadius: AppRadius.pillBorder,
                  child: InkWell(
                    key: serveKey,
                    onTap: onToggleServed,
                    borderRadius: AppRadius.pillBorder,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: AppRadius.pillBorder,
                        border: Border.all(
                          color: serveChipColor.withValues(
                            alpha: isEffectivelyServed ? 0.7 : 0.45,
                          ),
                        ),
                      ),
                      child: Text(
                        serveLabel,
                        style: AppTextStyles.label.copyWith(
                          color: serveChipColor,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ] else if (isSettledLocked && isEffectivelyServed && !item.isVoided) ...[
              const SizedBox(width: AppSpacing.xs + 2),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: tokens.neonCyan.withValues(alpha: 0.14),
                  borderRadius: AppRadius.pillBorder,
                  border: Border.all(
                    color: tokens.neonCyan.withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  'Served ✓',
                  style: AppTextStyles.label.copyWith(
                    color: tokens.neonCyan,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
