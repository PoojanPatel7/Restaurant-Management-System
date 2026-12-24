import 'dart:async';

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
/// - `< 10 min` -> [KdsTimerSeverity.normal]
/// - `10–18 min` -> [KdsTimerSeverity.warning]
/// - `> 18 min` -> [KdsTimerSeverity.overdue]
KdsTimerSeverity kdsTimerSeverityFor(Duration elapsed) {
  if (elapsed > const Duration(minutes: 18)) {
    return KdsTimerSeverity.overdue;
  }
  if (elapsed >= const Duration(minutes: 10)) {
    return KdsTimerSeverity.warning;
  }
  return KdsTimerSeverity.normal;
}

/// Returns the canonical semantic color for a timer severity.
Color kdsTimerColorFor(KdsTimerSeverity severity, {PgDesignTokens? tokens}) {
  final t = tokens ?? PgDesignTokens.dark;
  return switch (severity) {
    KdsTimerSeverity.normal => t.textSecondary,
    KdsTimerSeverity.warning => t.secondary,
    KdsTimerSeverity.overdue => t.danger,
  };
}

/// Returns the canonical semantic accent color for a [KotStatus] column.
Color kdsStatusAccentFor(KotStatus status, {PgDesignTokens? tokens}) {
  final t = tokens ?? PgDesignTokens.dark;
  return switch (status) {
    KotStatus.newOrder => t.info,
    KotStatus.preparing => t.secondary,
    KotStatus.ready => t.primary,
    KotStatus.served => t.textSecondary,
    KotStatus.voided => t.danger,
  };
}

/// KDS ticket card with `3px` status strip, `RepaintBoundary`-isolated
/// per-second elapsed timer, Crimson rush/overdue alert, and `48dp` item rows.
class KdsTicketCard extends StatefulWidget {
  const KdsTicketCard({
    super.key,
    required this.kot,
    required this.now,
    required this.onToggleItemDone,
    required this.onChangeStatus,
    this.nowListenable,
    this.onVoidKot,
    this.canVoid = false,
  });

  final KotOrder kot;
  final DateTime now;
  final ValueListenable<DateTime>? nowListenable;
  final FutureOr<void> Function(int itemIndex) onToggleItemDone;
  final FutureOr<void> Function(KotStatus nextStatus) onChangeStatus;
  final FutureOr<void> Function()? onVoidKot;
  final bool canVoid;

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
    final stripColor = isOverdue ? tokens.danger : statusAccent;

    final activeItems = kot.items.where((i) => !i.isVoided).toList();
    final doneCount = activeItems.where((i) => i.isDone).length;
    final totalActive = activeItems.length;
    final progress = totalActive == 0 ? 0.0 : doneCount / totalActive;

    final borderColor = switch (severity) {
      KdsTimerSeverity.overdue => tokens.danger,
      KdsTimerSeverity.warning => tokens.secondary.withValues(alpha: 0.65),
      KdsTimerSeverity.normal =>
        kot.source == KotSource.customerSelfOrder &&
                kot.status == KotStatus.newOrder
            ? tokens.secondary.withValues(alpha: 0.62)
            : (kot.status == KotStatus.ready
                  ? tokens.primary.withValues(alpha: 0.45)
                  : tokens.hairlineBorder),
    };

    return AnimatedContainer(
      key: ValueKey('kds_ticket_${kot.id}'),
      duration: PgMotion.duration(context, PgMotion.medium),
      curve: PgMotion.standardEasing,
      decoration: BoxDecoration(
        color: kot.status == KotStatus.voided
            ? tokens.surfaceLow
            : tokens.surfaceDefault,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(
          color: borderColor,
          width: isOverdue ? 1.5 : 1,
        ),
        boxShadow: isOverdue
            ? tokens.subtleGlow(
                tokens.danger,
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
                    (index) => _KdsItemRow(
                      item: kot.items[index],
                      interactive: isActive && !kot.items[index].isVoided,
                      onTap: () => widget.onToggleItemDone(index),
                    ),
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
    final timerColor = kdsTimerColorFor(severity, tokens: tokens);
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
              color: tokens.danger,
              borderRadius: AppRadius.pillBorder,
              boxShadow: tokens.subtleGlow(
                tokens.danger,
                intensity: 0.55,
                reducedMotion: reducedMotion,
              ),
            ),
            child: Text(
              'OVERDUE',
              style: AppTextStyles.label.copyWith(
                color: tokens.onDanger,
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
            background: tokens.secondaryTint,
            foreground: tokens.secondary,
            border: tokens.secondary.withValues(alpha: 0.55),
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
    int totalActive,
    double progress,
    Color accent,
  ) {
    final fillColor = doneCount == totalActive ? tokens.primary : accent;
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
          '$doneCount/$totalActive',
          style: AppTextStyles.monoSmall.copyWith(
            color: doneCount == totalActive
                ? tokens.primary
                : tokens.textSecondary,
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
        color: tokens.secondaryTint,
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.secondary.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              LucideIcons.messageSquare,
              size: 14,
              color: tokens.secondary,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              note,
              style: AppTextStyles.caption.copyWith(
                color: tokens.secondary,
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
        label: 'Mark Served',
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
              color: tokens.secondary,
              onPressed: () => widget.onChangeStatus(KotStatus.preparing),
            ),
          if (showVoid)
            _FooterIconButton(
              key: ValueKey('kds_void_${kot.id}'),
              icon: LucideIcons.ban,
              tooltip: 'Void KOT',
              color: tokens.danger,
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
  final FutureOr<void> Function() onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: color.withValues(alpha: 0.14),
        borderRadius: AppRadius.controlBorder,
        child: PgAsyncInkWell(
          onTap: onPressed,
          borderRadius: AppRadius.controlBorder,
          progressColor: color,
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
    required this.item,
    required this.interactive,
    required this.onTap,
  });

  final OrderLineItem item;
  final bool interactive;
  final FutureOr<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final struck = item.isDone || item.isVoided;
    final textColor = struck ? tokens.textSecondary : tokens.textPrimary;

    final rowContent = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.sm,
        ),
        child: Row(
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
                      ? tokens.danger.withValues(alpha: 0.2)
                      : (item.isDone ? tokens.primary : Colors.transparent),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: item.isVoided
                        ? tokens.danger
                        : (item.isDone
                              ? tokens.primary
                              : tokens.textSecondary),
                    width: 1.5,
                  ),
                ),
                alignment: Alignment.center,
                child: item.isVoided
                    ? Icon(
                        LucideIcons.x,
                        size: 13,
                        color: tokens.danger,
                      )
                    : (item.isDone
                          ? Icon(
                              LucideIcons.check,
                              size: 14,
                              color: tokens.onPrimary,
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
                color: struck ? tokens.textSecondary : tokens.secondary,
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
                        color: tokens.secondaryTint,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        item.notes.trim(),
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.secondary,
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
                        color: tokens.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (!interactive) return rowContent;

    return Material(
      color: Colors.transparent,
      borderRadius: AppRadius.controlBorder,
      child: PgAsyncInkWell(
        onTap: onTap,
        borderRadius: AppRadius.controlBorder,
        progressColor: tokens.primary,
        child: rowContent,
      ),
    );
  }
}
