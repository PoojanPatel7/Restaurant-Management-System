import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../reports_calculator.dart';

/// Calm, Apple-style Live Table Floor Plan Mini-Map with an animated hover
/// popover showing live status and order summary for any table.
class DashboardFloorMiniMap extends StatelessWidget {
  const DashboardFloorMiniMap({
    super.key,
    required this.entries,
    required this.onOpenFloorPlan,
    required this.onSelectTable,
    this.currencySymbol = '₹',
    this.matchDesktopHeight = false,
  });

  final List<DashboardTableEntry> entries;
  final VoidCallback? onOpenFloorPlan;
  final ValueChanged<DashboardTableEntry>? onSelectTable;
  final String currencySymbol;
  final bool matchDesktopHeight;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    final Widget body = entries.isEmpty
        ? const Center(
            child: PgEmptyState(
              icon: LucideIcons.grid,
              title: 'No dining tables yet',
              message:
                  'Add tables in the Floor Plan workspace to monitor live statuses here.',
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (matchDesktopHeight)
                Expanded(child: _buildTableGrid())
              else
                _buildTableGrid(),
              const SizedBox(height: AppSpacing.md),
              Divider(height: 1, color: tokens.border),
              const SizedBox(height: AppSpacing.sm + 2),
              Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.xs,
                children: [
                  _MiniLegendItem(color: tokens.textMuted, label: 'Vacant'),
                  _MiniLegendItem(
                    color: tokens.tableDiningColor,
                    label: 'Dining',
                  ),
                  _MiniLegendItem(
                    color: tokens.tableSeatedColor,
                    label: 'Occupied',
                  ),
                  _MiniLegendItem(
                    color: tokens.tableBillingColor,
                    label: 'Billing',
                  ),
                  _MiniLegendItem(
                    color: tokens.tableOverdueColor,
                    label: 'Rush',
                  ),
                ],
              ),
            ],
          );

    return PgFadeSlideIn(
      beginOffset: const Offset(0, 8),
      child: PgCard(
        padding: const EdgeInsets.all(AppSpacing.lg + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 28,
              child: Row(
                children: [
                  Icon(
                    LucideIcons.layoutGrid,
                    size: 17,
                    color: tokens.primary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Live Table Floor Plan Mini-Map',
                      style: AppTextStyles.h3.copyWith(
                        color: tokens.textPrimary,
                        fontSize: 15,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (onOpenFloorPlan != null) ...[
                    const SizedBox(width: AppSpacing.sm),
                    PgAsyncInkWell(
                      onTap: onOpenFloorPlan,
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
                              'Open Floor',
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
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md + 4),
            if (matchDesktopHeight)
              SizedBox(height: 266, child: body)
            else
              body,
          ],
        ),
      ),
    );
  }

  Widget _buildTableGrid() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 320 ? 4 : 3;
        const spacing = AppSpacing.sm;
        final tileWidth = math.max(
          64.0,
          (constraints.maxWidth - (spacing * (cols - 1))) / cols,
        );

        final grid = Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final entry in entries)
              SizedBox(
                width: tileWidth,
                child: _MiniMapTableTile(
                  entry: entry,
                  currencySymbol: currencySymbol,
                  onTap: onSelectTable != null
                      ? () => onSelectTable!(entry)
                      : onOpenFloorPlan,
                ),
              ),
          ],
        );

        if (matchDesktopHeight || entries.length > 12) {
          return SingleChildScrollView(child: grid);
        }
        return grid;
      },
    );
  }
}

class _MiniLegendItem extends StatelessWidget {
  const _MiniLegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: AppTextStyles.caption.copyWith(
            color: tokens.textSecondary,
            fontSize: 11,
          ),
        ),
      ],
    );
  }
}

class _MiniMapTableTile extends StatefulWidget {
  const _MiniMapTableTile({
    required this.entry,
    required this.currencySymbol,
    this.onTap,
  });

  final DashboardTableEntry entry;
  final String currencySymbol;
  final VoidCallback? onTap;

  @override
  State<_MiniMapTableTile> createState() => _MiniMapTableTileState();
}

class _MiniMapTableTileState extends State<_MiniMapTableTile>
    with SingleTickerProviderStateMixin {
  final LayerLink _layerLink = LayerLink();
  final OverlayPortalController _overlayCtrl = OverlayPortalController();
  late final AnimationController _popoverCtrl;
  late final CurvedAnimation _popoverScale;
  late final CurvedAnimation _popoverFade;

  bool _hovered = false;
  Alignment _targetAnchor = Alignment.topCenter;
  Alignment _followerAnchor = Alignment.bottomCenter;
  Offset _popoverOffset = const Offset(0, -10);

  @override
  void initState() {
    super.initState();
    _popoverCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 140),
    )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed &&
            mounted &&
            _overlayCtrl.isShowing) {
          _overlayCtrl.hide();
        }
      });
    _popoverScale = CurvedAnimation(
      parent: _popoverCtrl,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeIn,
    );
    _popoverFade = CurvedAnimation(
      parent: _popoverCtrl,
      curve: Curves.easeOut,
      reverseCurve: Curves.easeIn,
    );
  }

  @override
  void dispose() {
    if (_overlayCtrl.isShowing) {
      _overlayCtrl.hide();
    }
    _popoverScale.dispose();
    _popoverFade.dispose();
    _popoverCtrl.dispose();
    super.dispose();
  }

  void _computePopoverPlacement() {
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return;
    final screen = MediaQuery.sizeOf(context);
    final topLeft = renderBox.localToGlobal(Offset.zero);
    final centerX = topLeft.dx + renderBox.size.width / 2;

    final openBelow = topLeft.dy < 230;
    const halfPopover = 132.0;
    const edgeMargin = 12.0;

    var dx = 0.0;
    if (centerX - halfPopover < edgeMargin) {
      dx = edgeMargin - (centerX - halfPopover);
    } else if (centerX + halfPopover > screen.width - edgeMargin) {
      dx = (screen.width - edgeMargin) - (centerX + halfPopover);
    }

    _targetAnchor = openBelow ? Alignment.bottomCenter : Alignment.topCenter;
    _followerAnchor = openBelow ? Alignment.topCenter : Alignment.bottomCenter;
    _popoverOffset = Offset(dx, openBelow ? 10 : -10);
  }

  void _showPopover() {
    if (!mounted) return;
    _computePopoverPlacement();
    setState(() => _hovered = true);
    if (!_overlayCtrl.isShowing) {
      _overlayCtrl.show();
    }
    if (PgMotion.reduced(context)) {
      _popoverCtrl.value = 1.0;
    } else {
      _popoverCtrl.forward();
    }
  }

  void _hidePopover({bool immediate = false}) {
    if (!mounted) return;
    setState(() => _hovered = false);
    if (immediate) {
      _popoverCtrl.stop();
      _popoverCtrl.value = 0.0;
      if (_overlayCtrl.isShowing) {
        _overlayCtrl.hide();
      }
      return;
    }
    if (PgMotion.reduced(context)) {
      _popoverCtrl.value = 0.0;
      if (_overlayCtrl.isShowing) _overlayCtrl.hide();
    } else {
      _popoverCtrl.reverse();
    }
  }

  (Color borderColor, Color fillColor, Color statusColor, String statusText, bool isLive)
  _statusPalette(PgDesignTokens tokens) {
    final entry = widget.entry;
    if (entry.isOverdue) {
      return (
        tokens.tableOverdueColor.withValues(alpha: 0.60),
        tokens.tableOverdueColor.withValues(alpha: tokens.isDark ? 0.18 : 0.11),
        tokens.tableOverdueColor,
        'Rush',
        true,
      );
    }
    return switch (entry.effectiveStatus) {
      TableStatus.free => (
        tokens.border,
        tokens.isDark
            ? tokens.surfaceElevated.withValues(alpha: 0.55)
            : tokens.canvas,
        tokens.textMuted,
        'Vacant',
        false,
      ),
      TableStatus.preBooked => (
        const Color(0xFFAF52DE).withValues(alpha: 0.55),
        const Color(0xFFAF52DE).withValues(alpha: tokens.isDark ? 0.16 : 0.10),
        const Color(0xFFAF52DE),
        'Pre-Booked',
        true,
      ),
      TableStatus.draftCart => (
        tokens.tableSeatedColor.withValues(alpha: 0.55),
        tokens.tableSeatedColor.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
        tokens.tableSeatedColor,
        'Occupied',
        true,
      ),
      TableStatus.activeSession => (
        tokens.tableDiningColor.withValues(alpha: 0.55),
        tokens.tableDiningColor.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
        tokens.tableDiningColor,
        'Dining',
        true,
      ),
      TableStatus.billPrinted => (
        tokens.tableBillingColor.withValues(alpha: 0.55),
        tokens.tableBillingColor.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
        tokens.tableBillingColor,
        'Billing',
        true,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final entry = widget.entry;
    final (borderColor, fillColor, statusColor, statusText, isLive) =
        _statusPalette(tokens);

    final tileBody = AnimatedScale(
      scale: _hovered ? 1.03 : 1.0,
      duration: PgMotion.duration(context, PgMotion.fast),
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        curve: PgMotion.standardEasing,
        constraints: const BoxConstraints(minHeight: 62),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm + 2,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: fillColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: _hovered
                ? (isLive ? statusColor : tokens.primary)
                : borderColor,
            width: _hovered ? 1.5 : (isLive ? 1.25 : 0.75),
          ),
          boxShadow: _hovered
              ? [
                  BoxShadow(
                    color: (isLive ? statusColor : tokens.primary)
                        .withValues(alpha: tokens.isDark ? 0.25 : 0.16),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    entry.table.code,
                    style: AppTextStyles.monoSmall.copyWith(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: isLive ? statusColor : tokens.borderStrong,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              statusText,
              style: AppTextStyles.caption.copyWith(
                color: statusColor,
                fontSize: 10.5,
                fontWeight: isLive ? FontWeight.w600 : FontWeight.w500,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );

    return OverlayPortal(
      controller: _overlayCtrl,
      overlayChildBuilder: (_) => CompositedTransformFollower(
        link: _layerLink,
        showWhenUnlinked: false,
        targetAnchor: _targetAnchor,
        followerAnchor: _followerAnchor,
        offset: _popoverOffset,
        child: Align(
          alignment: _followerAnchor,
          child: IgnorePointer(
            child: FadeTransition(
              opacity: _popoverFade,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.90, end: 1.0).animate(
                  _popoverScale,
                ),
                alignment: _followerAnchor,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: Offset(
                      0,
                      _targetAnchor == Alignment.bottomCenter ? -0.06 : 0.06,
                    ),
                    end: Offset.zero,
                  ).animate(_popoverFade),
                  child: _TableHoverPopoverCard(
                    key: ValueKey('table_hover_popover_${entry.table.code}'),
                    entry: entry,
                    statusText: statusText,
                    statusColor: statusColor,
                    isLive: isLive,
                    currencySymbol: widget.currencySymbol,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      child: CompositedTransformTarget(
        link: _layerLink,
        child: MouseRegion(
          onEnter: (_) => _showPopover(),
          onExit: (_) => _hidePopover(),
          child: GestureDetector(
            onLongPress: _showPopover,
            onLongPressUp: () => _hidePopover(),
            child: widget.onTap == null
                ? tileBody
                : PgAsyncInkWell(
                    onTap: () {
                      _hidePopover(immediate: true);
                      widget.onTap?.call();
                    },
                    enablePressable: true,
                    pressedScale: 0.97,
                    showProgressBar: false,
                    borderRadius: BorderRadius.circular(12),
                    child: tileBody,
                  ),
          ),
        ),
      ),
    );
  }
}

class _TableHoverPopoverCard extends StatelessWidget {
  const _TableHoverPopoverCard({
    super.key,
    required this.entry,
    required this.statusText,
    required this.statusColor,
    required this.isLive,
    required this.currencySymbol,
  });

  final DashboardTableEntry entry;
  final String statusText;
  final Color statusColor;
  final bool isLive;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final table = entry.table;
    final insetBg = tokens.isDark
        ? tokens.surfaceElevated.withValues(alpha: 0.45)
        : tokens.canvas;

    // Collect up to 3 active line items from linked KOTs or draft cart.
    final previewItems = <OrderLineItem>[];
    if (entry.linkedKots.isNotEmpty) {
      for (final kot in entry.linkedKots) {
        for (final item in kot.items) {
          if (!item.isVoided) previewItems.add(item);
        }
      }
    } else if (entry.session != null) {
      for (final item in entry.session!.draftItems) {
        if (!item.isVoided) previewItems.add(item);
      }
    }

    final elapsedMins = entry.elapsed.inMinutes;
    final elapsedText = elapsedMins < 60
        ? '${elapsedMins}m'
        : '${elapsedMins ~/ 60}h ${elapsedMins % 60}m';

    return Material(
      color: Colors.transparent,
      child: Container(
        width: 264,
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: tokens.surfaceCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isLive
                ? statusColor.withValues(alpha: 0.45)
                : tokens.borderStrong,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: tokens.isDark ? 0.50 : 0.16,
              ),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(
                      alpha: tokens.isDark ? 0.20 : 0.12,
                    ),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    table.code,
                    style: AppTextStyles.monoSmall.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        table.name,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: tokens.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${table.zone} · ${table.capacity} seats',
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 10.5,
                          color: tokens.textMuted,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(
                      alpha: tokens.isDark ? 0.20 : 0.12,
                    ),
                    borderRadius: AppRadius.pillBorder,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: statusColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        statusText,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: statusColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (!isLive)
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: insetBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Available · ${table.capacity} seats in ${table.zone}',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Ready for walk-in or QR guests',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textMuted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: insetBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _MiniPopoverStat(
                        label: 'Total',
                        value: PgFormatters.inr(
                          entry.total,
                          symbol: currencySymbol,
                          trimZeroDecimals: true,
                        ),
                        valueColor: tokens.textPrimary,
                      ),
                    ),
                    Expanded(
                      child: _MiniPopoverStat(
                        label: 'Items',
                        value: '${entry.itemCount}',
                        valueColor: tokens.textPrimary,
                      ),
                    ),
                    Expanded(
                      child: _MiniPopoverStat(
                        label: 'Time',
                        value: elapsedText,
                        valueColor: entry.isOverdue
                            ? tokens.danger
                            : tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (previewItems.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final item in previewItems.take(3))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 1.5),
                    child: Row(
                      children: [
                        Text(
                          '${item.qty}×',
                          style: AppTextStyles.monoSmall.copyWith(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.primary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            item.name,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11.5,
                              color: tokens.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (previewItems.length > 3)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '+${previewItems.length - 3} more items',
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 10.5,
                        color: tokens.textMuted,
                      ),
                    ),
                  ),
              ],
            ],
            const SizedBox(height: 8),
            Divider(height: 1, color: tokens.border),
            const SizedBox(height: 6),
            Text(
              'Tap table to open Floor Plan →',
              style: AppTextStyles.caption.copyWith(
                fontSize: 10.5,
                color: tokens.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniPopoverStat extends StatelessWidget {
  const _MiniPopoverStat({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: AppTextStyles.caption.copyWith(
            fontSize: 10,
            color: tokens.textMuted,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          value,
          style: AppTextStyles.monoSmall.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: valueColor,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}
