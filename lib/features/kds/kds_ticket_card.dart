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
/// - `10–18 min` -> [KdsTimerSeverity.warning] (`#D97706`)
/// - `> 18 min` -> [KdsTimerSeverity.overdue] (`#DC2626`)
KdsTimerSeverity kdsTimerSeverityFor(Duration elapsed) {
  if (elapsed > const Duration(minutes: 18)) {
    return KdsTimerSeverity.overdue;
  }
  if (elapsed >= const Duration(minutes: 10)) {
    return KdsTimerSeverity.warning;
  }
  return KdsTimerSeverity.normal;
}

/// Returns the canonical PlateGrid Dark Obsidian color for a timer severity.
Color kdsTimerColorFor(KdsTimerSeverity severity) {
  return switch (severity) {
    KdsTimerSeverity.normal => AppColors.textDarkSecondary,
    KdsTimerSeverity.warning => AppColors.warmAmber,
    KdsTimerSeverity.overdue => AppColors.crimson,
  };
}

/// Returns the canonical PlateGrid accent color for a [KotStatus] column.
Color kdsStatusAccentFor(KotStatus status) {
  return switch (status) {
    KotStatus.newOrder => AppColors.burntSaffron,
    KotStatus.preparing => AppColors.warmAmber,
    KotStatus.ready => AppColors.deepTeal,
    KotStatus.served => AppColors.textDarkSecondary,
    KotStatus.voided => AppColors.crimson,
  };
}

/// Elevated Obsidian KDS ticket card with live elapsed timer, source badge,
/// strike-off item rows (`48dp` targets), and workflow action footer.
class KdsTicketCard extends StatelessWidget {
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
  final ValueChanged<int> onToggleItemDone;
  final ValueChanged<KotStatus> onChangeStatus;
  final VoidCallback? onVoidKot;
  final bool canVoid;

  Duration _elapsedAt(DateTime currentTime) {
    final end = kot.status == KotStatus.served || kot.status == KotStatus.voided
        ? (kot.servedAt ?? kot.updatedAt)
        : currentTime;
    final raw = end.difference(kot.createdAt);
    return raw.isNegative ? Duration.zero : raw;
  }

  Widget _buildCardBody(BuildContext context, DateTime currentTime) {
    final isActive = kot.isActiveOnKds;
    final elapsed = _elapsedAt(currentTime);
    final severity = isActive
        ? kdsTimerSeverityFor(elapsed)
        : KdsTimerSeverity.normal;
    final timerColor = kdsTimerColorFor(severity);
    final statusAccent = kdsStatusAccentFor(kot.status);

    final activeItems = kot.items.where((i) => !i.isVoided).toList();
    final doneCount = activeItems.where((i) => i.isDone).length;
    final totalActive = activeItems.length;
    final progress = totalActive == 0 ? 0.0 : doneCount / totalActive;

    final borderColor = switch (severity) {
      KdsTimerSeverity.overdue => AppColors.crimson.withValues(alpha: 0.78),
      KdsTimerSeverity.warning => AppColors.warmAmber.withValues(alpha: 0.58),
      KdsTimerSeverity.normal =>
        kot.source == KotSource.customerSelfOrder &&
                kot.status == KotStatus.newOrder
            ? AppColors.burntSaffron.withValues(alpha: 0.6)
            : AppColors.borderDark,
    };

    return AnimatedContainer(
      key: ValueKey('kds_ticket_${kot.id}'),
      duration: PgMotion.duration(context, PgMotion.medium),
      curve: PgMotion.standardEasing,
      decoration: BoxDecoration(
        color: AppColors.elevatedObsidian,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(
          color: borderColor,
          width: severity == KdsTimerSeverity.overdue ? 1.5 : 1,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.card - 1),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Top status accent strip
            AnimatedContainer(
              duration: PgMotion.duration(context, PgMotion.fast),
              height: 4,
              color: statusAccent,
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  RepaintBoundary(
                    child: _buildHeader(elapsed, severity, timerColor),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _buildSourceBadges(),
                  const SizedBox(height: AppSpacing.xs),
                  _buildMetaRow(),
                  if (isActive && totalActive > 0) ...[
                    const SizedBox(height: AppSpacing.sm),
                    _buildProgressStrip(
                      doneCount,
                      totalActive,
                      progress,
                      statusAccent,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  const Divider(color: AppColors.borderDark, height: 1),
                  const SizedBox(height: AppSpacing.xs),
                  ...List.generate(
                    kot.items.length,
                    (index) => _KdsItemRow(
                      item: kot.items[index],
                      interactive: isActive && !kot.items[index].isVoided,
                      onTap: () => onToggleItemDone(index),
                    ),
                  ),
                  if (kot.notes.trim().isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    _buildNoteBanner(kot.notes.trim()),
                  ],
                  if (isActive || kot.status == KotStatus.served) ...[
                    const SizedBox(height: AppSpacing.md),
                    _buildFooter(),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final listenable = nowListenable;
    if (listenable == null) {
      return _buildCardBody(context, now);
    }
    return ValueListenableBuilder<DateTime>(
      valueListenable: listenable,
      builder: (context, currentTime, _) => _buildCardBody(context, currentTime),
    );
  }

  Widget _buildHeader(
    Duration elapsed,
    KdsTimerSeverity severity,
    Color timerColor,
  ) {
    final showWarningIcon =
        severity == KdsTimerSeverity.warning ||
        severity == KdsTimerSeverity.overdue;

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      children: [
        Text(
          kot.kotNumber,
          style: AppTextStyles.monoMedium.copyWith(
            color: AppColors.textDarkPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        Wrap(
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
                    ? AppColors.subtleDarkFill
                    : timerColor.withValues(alpha: 0.18),
                borderRadius: AppRadius.pillBorder,
                border: Border.all(
                  color: severity == KdsTimerSeverity.normal
                      ? AppColors.borderDark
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
                  color: AppColors.crimson,
                  borderRadius: AppRadius.pillBorder,
                ),
                child: Text(
                  'OVERDUE',
                  style: AppTextStyles.label.copyWith(
                    color: AppColors.textDarkPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildSourceBadges() {
    final tableLabel = kot.tableCode ?? kot.tableId;
    return Wrap(
      spacing: AppSpacing.xs + 2,
      runSpacing: AppSpacing.xs,
      children: [
        switch (kot.source) {
          KotSource.customerSelfOrder => _SourcePill(
            label: 'Customer Self-Order',
            icon: LucideIcons.qrCode,
            background: AppColors.burntSaffron.withValues(alpha: 0.22),
            foreground: AppColors.warmAmber,
            border: AppColors.burntSaffron.withValues(alpha: 0.65),
          ),
          KotSource.takeawayDirectBill => const _SourcePill(
            label: 'Takeaway Direct Bill',
            icon: LucideIcons.shoppingBag,
            background: AppColors.subtleDarkFill,
            foreground: AppColors.textDarkPrimary,
            border: AppColors.borderDark,
          ),
          KotSource.table => _SourcePill(
            label: 'Table ${tableLabel ?? "-"}',
            icon: LucideIcons.utensils,
            background: AppColors.subtleDarkFill,
            foreground: AppColors.textDarkPrimary,
            border: AppColors.borderDark,
            monospace: true,
          ),
        },
        if (kot.source == KotSource.customerSelfOrder &&
            tableLabel != null &&
            tableLabel.isNotEmpty)
          _SourcePill(
            label: 'Table $tableLabel',
            icon: LucideIcons.mapPin,
            background: AppColors.subtleDarkFill,
            foreground: AppColors.textDarkPrimary,
            border: AppColors.borderDark,
            monospace: true,
          ),
      ],
    );
  }

  Widget _buildMetaRow() {
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'By ${kot.createdByName}',
          style: AppTextStyles.caption.copyWith(
            color: AppColors.textDarkSecondary,
          ),
        ),
        Text(
          PgFormatters.time24(kot.createdAt),
          style: AppTextStyles.monoSmall.copyWith(
            color: AppColors.textDarkSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildProgressStrip(
    int doneCount,
    int totalActive,
    double progress,
    Color accent,
  ) {
    final fillColor = doneCount == totalActive ? AppColors.deepTeal : accent;
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: AppRadius.pillBorder,
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 5,
              backgroundColor: AppColors.subtleDarkFill,
              valueColor: AlwaysStoppedAnimation<Color>(fillColor),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Text(
          '$doneCount/$totalActive',
          style: AppTextStyles.monoSmall.copyWith(
            color: doneCount == totalActive
                ? AppColors.deepTeal
                : AppColors.textDarkSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildNoteBanner(String note) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm + 2,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: AppColors.warmAmber.withValues(alpha: 0.14),
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: AppColors.warmAmber.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(
              LucideIcons.messageSquare,
              size: 14,
              color: AppColors.warmAmber,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              note,
              style: AppTextStyles.caption.copyWith(
                color: AppColors.warmAmber,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    final showVoid =
        canVoid && onVoidKot != null && kot.isActiveOnKds;

    if (kot.status == KotStatus.served) {
      return PgButton(
        label: 'Recall to Ready',
        icon: LucideIcons.undo2,
        variant: PgButtonVariant.outline,
        expand: true,
        compact: true,
        onPressed: () => onChangeStatus(KotStatus.ready),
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
        onPressed: () => onChangeStatus(KotStatus.preparing),
      ),
      KotStatus.preparing => PgButton(
        key: ValueKey('kds_action_${kot.id}'),
        label: 'Mark Ready',
        icon: LucideIcons.bell,
        variant: PgButtonVariant.secondary,
        expand: true,
        compact: true,
        onPressed: () => onChangeStatus(KotStatus.ready),
      ),
      KotStatus.ready => PgButton(
        key: ValueKey('kds_action_${kot.id}'),
        label: 'Mark Served',
        icon: LucideIcons.checkCircle2,
        variant: PgButtonVariant.secondary,
        expand: true,
        compact: true,
        onPressed: () => onChangeStatus(KotStatus.served),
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
              color: AppColors.warmAmber,
              onPressed: () => onChangeStatus(KotStatus.preparing),
            ),
          if (showVoid)
            _FooterIconButton(
              key: ValueKey('kds_void_${kot.id}'),
              icon: LucideIcons.ban,
              tooltip: 'Void KOT',
              color: AppColors.crimson,
              onPressed: onVoidKot!,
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
    required this.item,
    required this.interactive,
    required this.onTap,
  });

  final OrderLineItem item;
  final bool interactive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final struck = item.isDone || item.isVoided;
    final textColor = struck
        ? AppColors.textDarkSecondary
        : AppColors.textDarkPrimary;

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
                      ? AppColors.crimson.withValues(alpha: 0.2)
                      : (item.isDone
                            ? AppColors.deepTeal
                            : Colors.transparent),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: item.isVoided
                        ? AppColors.crimson
                        : (item.isDone
                              ? AppColors.deepTeal
                              : AppColors.textDarkSecondary),
                    width: 1.5,
                  ),
                ),
                alignment: Alignment.center,
                child: item.isVoided
                    ? const Icon(
                        LucideIcons.x,
                        size: 13,
                        color: AppColors.crimson,
                      )
                    : (item.isDone
                          ? const Icon(
                              LucideIcons.check,
                              size: 14,
                              color: AppColors.textDarkPrimary,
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
                color: struck
                    ? AppColors.textDarkSecondary
                    : AppColors.burntSaffron,
                fontWeight: FontWeight.w700,
                decoration: struck ? TextDecoration.lineThrough : null,
                decorationColor: AppColors.textDarkSecondary,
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
                      decorationColor: AppColors.textDarkSecondary,
                    ),
                  ),
                  if (item.variantName != null &&
                      item.variantName!.trim().isNotEmpty)
                    Text(
                      item.variantName!.trim(),
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textDarkSecondary,
                      ),
                    ),
                  if (item.addOns.isNotEmpty)
                    Text(
                      '+ ${item.addOns.map((a) => a.name).join(', ')}',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textDarkSecondary,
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
                        color: AppColors.warmAmber.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        item.notes.trim(),
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.warmAmber,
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
                        color: AppColors.crimson,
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
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.controlBorder,
        child: rowContent,
      ),
    );
  }
}
