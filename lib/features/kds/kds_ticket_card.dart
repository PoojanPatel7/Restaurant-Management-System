import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/widgets.dart';
import 'widgets/kds_elapsed_timer_badge.dart';

export 'widgets/kds_elapsed_timer_badge.dart';

/// Builds the canonical display title for a [KotOrder] (e.g., `"T04 • Table 4"`
/// or `"Takeaway • KOT-0012"`).
String kdsTicketTitle(KotOrder kot, {TableModel? table}) {
  final tableCode = kot.tableCode?.trim();
  if (kot.source == KotSource.takeawayDirectBill) {
    final prefix = kot.kotNumber.toUpperCase().startsWith('DIRECT')
        ? 'Direct'
        : 'Takeaway';
    return '$prefix • ${kot.kotNumber}';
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

/// High-readability KDS ticket card with four semantic zones:
/// 1. `3.5px` top semantic accent bar (`Queued`, `Preparing`, `Overdue`, `Ready`)
/// 2. Ticket header with table/channel title, metadata, status pill & isolated timer
/// 3. Touch-friendly `>= 42px` item checklist with tabular quantities & modifiers
/// 4. Pinned full-width anti-double-click stage CTA (`PgButton`)
class KdsTicketCard extends StatefulWidget {
  const KdsTicketCard({
    super.key,
    required this.kot,
    required this.now,
    required this.onToggleItemDone,
    required this.onChangeStatus,
    this.nowListenable,
    this.table,
    this.session,
    this.onVoidKot,
    this.canVoid = false,
    this.isNewlyArrived = false,
    this.isExiting = false,
    this.overdueThreshold = kdsOverdueThreshold,
  });

  final KotOrder kot;
  final DateTime now;
  final ValueListenable<DateTime>? nowListenable;
  final TableModel? table;
  final TableSession? session;
  final FutureOr<void> Function(int itemIndex) onToggleItemDone;
  final FutureOr<void> Function(KotStatus nextStatus) onChangeStatus;
  final FutureOr<void> Function()? onVoidKot;
  final bool canVoid;
  final bool isNewlyArrived;
  final bool isExiting;
  final Duration overdueThreshold;

  @override
  State<KdsTicketCard> createState() => _KdsTicketCardState();
}

class _KdsTicketCardState extends State<KdsTicketCard>
    with TickerProviderStateMixin {
  late KdsTimerSeverity _severity;
  AnimationController? _arrivalFlashCtrl;
  AnimationController? _exitCtrl;
  bool _hasStartedArrivalFlash = false;

  DateTime get _currentTime => widget.nowListenable?.value ?? widget.now;

  KdsTimerSeverity _computeSeverity(DateTime currentTime) {
    if (!widget.kot.isActiveOnKds) return KdsTimerSeverity.normal;
    return kdsTimerSeverityFor(
      kdsElapsedForKot(widget.kot, currentTime),
      overdueThreshold: widget.overdueThreshold,
    );
  }

  @override
  void initState() {
    super.initState();
    _severity = _computeSeverity(_currentTime);
    widget.nowListenable?.addListener(_onTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncArrivalFlash();
    _syncExitAnimation();
  }

  @override
  void didUpdateWidget(covariant KdsTicketCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.nowListenable != widget.nowListenable) {
      oldWidget.nowListenable?.removeListener(_onTick);
      widget.nowListenable?.addListener(_onTick);
    }
    _severity = _computeSeverity(_currentTime);
    if (widget.isNewlyArrived && !oldWidget.isNewlyArrived) {
      _hasStartedArrivalFlash = false;
      _syncArrivalFlash();
    }
    if (widget.isExiting != oldWidget.isExiting) {
      _syncExitAnimation();
    }
  }

  void _syncArrivalFlash() {
    if (!widget.isNewlyArrived || _hasStartedArrivalFlash) return;
    _hasStartedArrivalFlash = true;
    if (PgMotion.reduced(context)) return;

    _arrivalFlashCtrl ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _arrivalFlashCtrl!.forward(from: 0.0);
  }

  void _syncExitAnimation() {
    if (!widget.isExiting) return;
    final dur = PgMotion.duration(context, const Duration(milliseconds: 260));
    if (dur == Duration.zero) return;

    _exitCtrl ??= AnimationController(vsync: this, duration: dur);
    _exitCtrl!.forward(from: 0.0);
  }

  @override
  void dispose() {
    widget.nowListenable?.removeListener(_onTick);
    _arrivalFlashCtrl?.dispose();
    _exitCtrl?.dispose();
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
    final colors = context.pgColors;
    final reducedMotion = PgMotion.reduced(context);
    final kot = widget.kot;
    final isActive = kot.isActiveOnKds;
    final severity = _severity;
    final isOverdue = isActive && severity == KdsTimerSeverity.overdue;

    final Color stageAccent = switch (kot.status) {
      KotStatus.newOrder => colors.tertiary,
      KotStatus.preparing => colors.secondary,
      KotStatus.ready => colors.primary,
      KotStatus.served => colors.onSurfaceVariant,
      KotStatus.voided => colors.error,
    };

    final Color stripColor = isOverdue ? colors.error : stageAccent;

    final activeItems = kot.items.where((i) => !i.isVoided).toList();
    final doneCount = activeItems.where((i) => i.isDone).length;
    final totalActive = activeItems.length;
    final allItemsChecked = totalActive > 0 && doneCount == totalActive;

    final Color baseBorderColor = switch (severity) {
      KdsTimerSeverity.overdue => colors.error,
      KdsTimerSeverity.warning => colors.secondary.withValues(alpha: 0.65),
      KdsTimerSeverity.normal =>
        kot.status == KotStatus.ready
            ? colors.primary.withValues(alpha: 0.55)
            : (kot.source == KotSource.customerSelfOrder &&
                      kot.status == KotStatus.newOrder
                  ? colors.secondary.withValues(alpha: 0.55)
                  : colors.outlineVariant),
    };

    Widget cardBody = _buildCardSurface(
      context: context,
      tokens: tokens,
      colors: colors,
      reducedMotion: reducedMotion,
      kot: kot,
      isActive: isActive,
      isOverdue: isOverdue,
      stripColor: stripColor,
      stageAccent: stageAccent,
      baseBorderColor: baseBorderColor,
      doneCount: doneCount,
      totalActive: totalActive,
      allItemsChecked: allItemsChecked,
    );

    final exitCtrl = _exitCtrl;
    if (widget.isExiting) {
      cardBody = IgnorePointer(
        ignoring: true,
        child: exitCtrl == null
            ? Opacity(opacity: 0.0, child: cardBody)
            : AnimatedBuilder(
                animation: exitCtrl,
                builder: (context, child) {
                  final t = Curves.easeInCubic.transform(
                    exitCtrl.value.clamp(0.0, 1.0),
                  );
                  return ClipRect(
                    child: Align(
                      alignment: Alignment.topCenter,
                      heightFactor: (1.0 - t).clamp(0.0, 1.0),
                      child: Opacity(
                        opacity: (1.0 - t).clamp(0.0, 1.0),
                        child: Transform.translate(
                          offset: Offset(0, -14.0 * t),
                          child: child,
                        ),
                      ),
                    ),
                  );
                },
                child: cardBody,
              ),
      );
    }

    return cardBody;
  }

  Widget _buildCardSurface({
    required BuildContext context,
    required PgDesignTokens tokens,
    required ColorScheme colors,
    required bool reducedMotion,
    required KotOrder kot,
    required bool isActive,
    required bool isOverdue,
    required Color stripColor,
    required Color stageAccent,
    required Color baseBorderColor,
    required int doneCount,
    required int totalActive,
    required bool allItemsChecked,
  }) {
    final arrivalCtrl = _arrivalFlashCtrl;

    Widget buildDecoration(double flashStrength) {
      final borderColor = flashStrength > 0.01
          ? Color.lerp(baseBorderColor, colors.primary, flashStrength)!
          : baseBorderColor;
      final borderWidth = isOverdue || flashStrength > 0.35 ? 1.5 : 1.0;

      final List<BoxShadow>? shadows;
      if (flashStrength > 0.05) {
        shadows = tokens.subtleGlow(
          colors.primary,
          intensity: 0.85 * flashStrength,
          reducedMotion: reducedMotion,
        );
      } else if (isOverdue) {
        shadows = tokens.subtleGlow(
          colors.error,
          intensity: 0.80,
          reducedMotion: reducedMotion,
        );
      } else {
        shadows = null;
      }

      return AnimatedContainer(
        key: ValueKey('kds_ticket_${kot.id}'),
        duration: PgMotion.duration(context, PgMotion.medium),
        curve: PgMotion.standardEasing,
        decoration: BoxDecoration(
          color: kot.status == KotStatus.voided
              ? colors.surfaceContainerLow
              : colors.surfaceContainer,
          borderRadius: AppRadius.cardBorder,
          border: Border.all(color: borderColor, width: borderWidth),
          boxShadow: shadows,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Zone 1: 3.5px Top Semantic Accent Bar
                AnimatedContainer(
                  duration: PgMotion.duration(context, PgMotion.fast),
                  height: 3.5,
                  color: stripColor,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md + 2,
                    AppSpacing.md,
                    AppSpacing.md + 2,
                    AppSpacing.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Zone 2: Ticket Header & Isolated Live Timer
                      _buildZone2Header(
                        context: context,
                        colors: colors,
                        tokens: tokens,
                        isOverdue: isOverdue,
                        stageAccent: stageAccent,
                      ),
                      if (isActive && totalActive > 0) ...[
                        const SizedBox(height: AppSpacing.sm),
                        _buildProgressStrip(
                          colors: colors,
                          doneCount: doneCount,
                          totalActive: totalActive,
                          accent: stageAccent,
                        ),
                      ],
                      const SizedBox(height: AppSpacing.sm),
                      Divider(color: colors.outlineVariant, height: 1),
                      const SizedBox(height: AppSpacing.xs),
                      // Zone 3: Touch-Friendly Item Checklist
                      ...List.generate(
                        kot.items.length,
                        (index) => _KdsItemRow(
                          key: ValueKey('kds_item_${kot.id}_$index'),
                          guardKey: 'kot_${kot.id}_item_$index',
                          item: kot.items[index],
                          interactive:
                              isActive &&
                              !kot.items[index].isVoided &&
                              !widget.isExiting,
                          onTap: () => widget.onToggleItemDone(index),
                        ),
                      ),
                      if (kot.notes.trim().isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.sm),
                        _buildNoteBanner(colors, tokens, kot.notes.trim()),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            // Zone 4: Pinned Full-Width Stage CTA
            if (isActive || kot.status == KotStatus.served)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md + 2,
                  AppSpacing.xs,
                  AppSpacing.md + 2,
                  AppSpacing.md,
                ),
                child: _buildZone4Footer(
                  context: context,
                  colors: colors,
                  tokens: tokens,
                  allItemsChecked: allItemsChecked,
                ),
              ),
          ],
        ),
      );
    }

    if (arrivalCtrl == null) {
      return buildDecoration(0.0);
    }

    return AnimatedBuilder(
      animation: arrivalCtrl,
      builder: (context, _) {
        final strength = (1.0 - arrivalCtrl.value).clamp(0.0, 1.0);
        return buildDecoration(strength);
      },
    );
  }

  Widget _buildZone2Header({
    required BuildContext context,
    required ColorScheme colors,
    required PgDesignTokens tokens,
    required bool isOverdue,
    required Color stageAccent,
  }) {
    final kot = widget.kot;
    final title = kdsTicketTitle(kot, table: widget.table);
    final orderTypeLabel = switch (kot.source) {
      KotSource.table => 'Dine-In',
      KotSource.customerSelfOrder => 'Table QR',
      KotSource.takeawayDirectBill => 'Takeaway / Direct',
    };

    final metaParts = <String>[
      orderTypeLabel,
      if (widget.session != null && widget.session!.guestCount > 0)
        '${widget.session!.guestCount}p',
      if (kot.createdByName.trim().isNotEmpty) kot.createdByName.trim(),
      if (kot.source != KotSource.takeawayDirectBill) kot.kotNumber,
      PgFormatters.time24(kot.createdAt),
    ];

    final statusPillLabel = switch (kot.status) {
      _ when isOverdue => 'OVERDUE • RUSH',
      KotStatus.newOrder => 'QUEUED',
      KotStatus.preparing => 'PREPARING',
      KotStatus.ready => 'READY',
      KotStatus.served => 'DISPATCHED',
      KotStatus.voided => 'VOIDED',
    };
    final statusPillColor = isOverdue ? colors.error : stageAccent;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.h3.copyWith(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                metaParts.join(' • '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(
                  fontSize: 12,
                  color: colors.onSurfaceVariant,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
              const SizedBox(height: AppSpacing.xs + 2),
              Wrap(
                spacing: AppSpacing.xs + 2,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: statusPillColor.withValues(
                        alpha: tokens.isDark ? 0.16 : 0.10,
                      ),
                      borderRadius: AppRadius.pillBorder,
                      border: Border.all(
                        color: statusPillColor.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      statusPillLabel,
                      style: AppTextStyles.label.copyWith(
                        fontSize: 10.5,
                        letterSpacing: 0.6,
                        fontWeight: FontWeight.w700,
                        color: statusPillColor,
                      ),
                    ),
                  ),
                  if (kot.source == KotSource.customerSelfOrder)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: colors.secondary.withValues(
                          alpha: tokens.isDark ? 0.16 : 0.10,
                        ),
                        borderRadius: AppRadius.pillBorder,
                        border: Border.all(
                          color: colors.secondary.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.qrCode,
                            size: 11,
                            color: colors.secondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'QR ORDER',
                            style: AppTextStyles.label.copyWith(
                              fontSize: 10,
                              letterSpacing: 0.5,
                              fontWeight: FontWeight.w700,
                              color: colors.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        KdsElapsedTimerBadge(
          kot: kot,
          now: widget.now,
          nowListenable: widget.nowListenable,
          overdueThreshold: widget.overdueThreshold,
        ),
      ],
    );
  }

  Widget _buildProgressStrip({
    required ColorScheme colors,
    required int doneCount,
    required int totalActive,
    required Color accent,
  }) {
    final progress = totalActive == 0 ? 0.0 : doneCount / totalActive;
    final allDone = doneCount == totalActive;
    final fillColor = allDone ? colors.primary : accent;

    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: AppRadius.pillBorder,
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 5,
              backgroundColor: colors.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation<Color>(fillColor),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Text(
          '$doneCount/$totalActive',
          style: AppTextStyles.monoSmall.copyWith(
            color: allDone ? colors.primary : colors.onSurfaceVariant,
            fontWeight: FontWeight.w700,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
      ],
    );
  }

  Widget _buildNoteBanner(
    ColorScheme colors,
    PgDesignTokens tokens,
    String note,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm + 2,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.secondary.withValues(alpha: tokens.isDark ? 0.14 : 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.secondary.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              LucideIcons.messageSquare,
              size: 14,
              color: colors.secondary,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              note,
              style: AppTextStyles.caption.copyWith(
                color: colors.secondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildZone4Footer({
    required BuildContext context,
    required ColorScheme colors,
    required PgDesignTokens tokens,
    required bool allItemsChecked,
  }) {
    final kot = widget.kot;
    final showVoid =
        widget.canVoid && widget.onVoidKot != null && kot.isActiveOnKds;

    if (kot.status == KotStatus.served) {
      return PgButton(
        key: ValueKey('kds_action_${kot.id}'),
        guardKey: 'kot_${kot.id}',
        label: 'Recall to Ready',
        icon: LucideIcons.undo2,
        variant: PgButtonVariant.outline,
        expand: true,
        compact: true,
        onPressed: () => widget.onChangeStatus(KotStatus.ready),
      );
    }

    final Widget primaryAction = switch (kot.status) {
      KotStatus.newOrder => PgButton(
        key: ValueKey('kds_action_${kot.id}'),
        guardKey: 'kot_${kot.id}',
        label: 'Start Prep',
        icon: LucideIcons.play,
        variant: PgButtonVariant.outline,
        expand: true,
        compact: true,
        onPressed: widget.isExiting
            ? null
            : () => widget.onChangeStatus(KotStatus.preparing),
      ),
      KotStatus.preparing => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: AppRadius.controlBorder,
          boxShadow: allItemsChecked
              ? tokens.subtleGlow(
                  colors.primary,
                  intensity: 0.70,
                  reducedMotion: PgMotion.reduced(context),
                )
              : null,
        ),
        child: PgButton(
          key: ValueKey('kds_action_${kot.id}'),
          guardKey: 'kot_${kot.id}',
          label: 'Mark Ready',
          icon: LucideIcons.check,
          variant: PgButtonVariant.primary,
          expand: true,
          compact: true,
          onPressed: widget.isExiting
              ? null
              : () => widget.onChangeStatus(KotStatus.ready),
        ),
      ),
      KotStatus.ready => PgButton(
        key: ValueKey('kds_action_${kot.id}'),
        guardKey: 'kot_${kot.id}',
        label: 'Bump / Dispatch',
        icon: LucideIcons.arrowUpRight,
        variant: PgButtonVariant.primary,
        expand: true,
        compact: true,
        onPressed: widget.isExiting
            ? null
            : () => widget.onChangeStatus(KotStatus.served),
      ),
      _ => const SizedBox.shrink(),
    };

    final secondaryButtons = <Widget>[
      if (kot.status == KotStatus.ready)
        _FooterIconButton(
          key: ValueKey('kds_bump_back_${kot.id}'),
          guardKey: 'kot_${kot.id}_back',
          icon: LucideIcons.undo2,
          tooltip: 'Return to Preparing',
          color: colors.secondary,
          onPressed: () => widget.onChangeStatus(KotStatus.preparing),
        ),
      if (showVoid)
        _FooterIconButton(
          key: ValueKey('kds_void_${kot.id}'),
          guardKey: 'kot_${kot.id}_void',
          icon: LucideIcons.ban,
          tooltip: 'Void KOT',
          color: colors.error,
          onPressed: widget.onVoidKot!,
        ),
    ];

    if (secondaryButtons.isEmpty) {
      return primaryAction;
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
  }
}

class _FooterIconButton extends StatelessWidget {
  const _FooterIconButton({
    super.key,
    required this.guardKey,
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onPressed,
  });

  final Object guardKey;
  final IconData icon;
  final String tooltip;
  final Color color;
  final FutureOr<void> Function() onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: color.withValues(alpha: tokens.isDark ? 0.14 : 0.10),
        borderRadius: AppRadius.controlBorder,
        child: PgAsyncInkWell(
          guardKey: guardKey,
          onTap: onPressed,
          borderRadius: AppRadius.controlBorder,
          progressColor: color,
          child: Container(
            width: AppSpacing.minTouchTarget,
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

class _KdsItemRow extends StatelessWidget {
  const _KdsItemRow({
    super.key,
    required this.guardKey,
    required this.item,
    required this.interactive,
    required this.onTap,
  });

  final Object guardKey;
  final OrderLineItem item;
  final bool interactive;
  final FutureOr<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;
    final struck = item.isDone || item.isVoided;
    final textColor = struck ? colors.onSurfaceVariant : colors.onSurface;

    final modifiers = <String>[
      if (item.variantName != null && item.variantName!.trim().isNotEmpty)
        item.variantName!.trim(),
      if (item.addOns.isNotEmpty)
        item.addOns.map((a) => a.name).join(' • '),
    ];

    final rowContent = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 42),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.xs + 3,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: item.isVoided
                      ? colors.error.withValues(alpha: 0.18)
                      : (item.isDone
                            ? colors.primary
                            : colors.surface.withValues(alpha: 0)),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: item.isVoided
                        ? colors.error
                        : (item.isDone ? colors.primary : colors.outline),
                    width: 1.5,
                  ),
                ),
                alignment: Alignment.center,
                child: item.isVoided
                    ? Icon(LucideIcons.x, size: 12, color: colors.error)
                    : (item.isDone
                          ? Icon(
                              LucideIcons.check,
                              size: 13,
                              color: colors.onPrimary,
                            )
                          : null),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: PgVegIndicator(dietaryType: item.dietaryType, size: 13),
            ),
            const SizedBox(width: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '${item.qty}x',
                style: AppTextStyles.monoSmall.copyWith(
                  color: struck ? colors.onSurfaceVariant : colors.onSurface,
                  fontWeight: FontWeight.w700,
                  fontFeatures: AppTextStyles.tabular,
                  decoration: struck ? TextDecoration.lineThrough : null,
                  decorationColor: colors.onSurfaceVariant,
                ),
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
                      fontSize: 14,
                      color: textColor,
                      fontWeight: FontWeight.w600,
                      decoration: struck ? TextDecoration.lineThrough : null,
                      decorationColor: colors.onSurfaceVariant,
                    ),
                  ),
                  if (modifiers.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      '↳ ${modifiers.join(' • ')}',
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (item.notes.trim().isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs + 2,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colors.secondary.withValues(
                          alpha: tokens.isDark ? 0.14 : 0.10,
                        ),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '↳ ${item.notes.trim()}',
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 12,
                          color: colors.secondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  if (item.isVoided && item.voidReason.trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Voided: ${item.voidReason.trim()}',
                      style: AppTextStyles.caption.copyWith(
                        color: colors.error,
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
      color: colors.surface.withValues(alpha: 0),
      borderRadius: AppRadius.controlBorder,
      child: PgAsyncInkWell(
        guardKey: guardKey,
        onTap: onTap,
        borderRadius: AppRadius.controlBorder,
        progressColor: colors.primary,
        child: rowContent,
      ),
    );
  }
}
