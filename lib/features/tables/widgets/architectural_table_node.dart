import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';
import 'table_furniture_painter.dart';
import 'table_live_snapshot.dart';

/// Interactive architectural table widget rendered on the live floor canvas.
///
/// Wraps [PgArchitecturalTablePainter] in a [RepaintBoundary], overlays crisp
/// center status/total/timer telemetry, and supports smooth Edit-Layout dragging.
class ArchitecturalTableNode extends StatefulWidget {
  const ArchitecturalTableNode({
    super.key,
    required this.snapshot,
    required this.size,
    required this.currencySymbol,
    required this.isSelected,
    required this.isDimmed,
    required this.isEditMode,
    required this.pulseValue,
    required this.onTap,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
  });

  final TableLiveSnapshot snapshot;
  final Size size;
  final String currencySymbol;
  final bool isSelected;
  final bool isDimmed;
  final bool isEditMode;
  final double pulseValue;
  final VoidCallback onTap;
  final VoidCallback? onDragStart;
  final void Function(Offset delta)? onDragUpdate;
  final VoidCallback? onDragEnd;

  @override
  State<ArchitecturalTableNode> createState() => _ArchitecturalTableNodeState();
}

class _ArchitecturalTableNodeState extends State<ArchitecturalTableNode> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reduced = PgMotion.reduced(context);
    final snap = widget.snapshot;
    final table = snap.table;
    final visual = snap.visualState;
    final isVacant = visual == FloorVisualState.vacant;
    final accent = visual.accentColor(tokens);
    final isCompact = widget.size.width < 150 || widget.size.height < 120;

    final Widget nodeContent = AnimatedOpacity(
      opacity: widget.isDimmed ? 0.25 : 1.0,
      duration: PgMotion.duration(context, PgMotion.fast),
      curve: PgMotion.standardEasing,
      child: SizedBox(
        width: widget.size.width,
        height: widget.size.height,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: PgArchitecturalTablePainter(
                    shape: table.effectiveShape,
                    capacity: table.capacity,
                    isVacant: isVacant,
                    accentColor: accent,
                    isSelected: widget.isSelected,
                    isHovered: _hovered,
                    rotationDeg: table.layoutRotationDeg,
                    guestCount: snap.activeGuestCount,
                    pulseValue:
                        snap.effectiveStatus == TableStatus.draftCart ||
                            visual == FloorVisualState.rush
                        ? widget.pulseValue
                        : 0.0,
                    reducedMotion: reduced,
                    isDark: tokens.isDark,
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: isCompact ? 10 : 18,
                vertical: isCompact ? 14 : 20,
              ),
              child: isVacant
                  ? _buildVacantOverlay(tokens, table, isCompact)
                  : _buildActiveOverlay(
                      tokens,
                      snap,
                      visual,
                      accent,
                      isCompact,
                    ),
            ),
            if (widget.isEditMode)
              Positioned(
                top: 4,
                right: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surfaceHigh.withValues(alpha: 0.92),
                    borderRadius: AppRadius.pillBorder,
                    border: Border.all(color: tokens.primary),
                  ),
                  child: Icon(
                    LucideIcons.move,
                    size: 10,
                    color: tokens.primary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    if (widget.isEditMode) {
      return MouseRegion(
        cursor: SystemMouseCursors.grab,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onPanStart: (_) => widget.onDragStart?.call(),
          onPanUpdate: (details) => widget.onDragUpdate?.call(details.delta),
          onPanEnd: (_) => widget.onDragEnd?.call(),
          child: nodeContent,
        ),
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PgPressable(
        pressedScale: 0.97,
        borderRadius: AppRadius.cardBorder,
        enableHoverTint: false,
        onTap: widget.onTap,
        child: nodeContent,
      ),
    );
  }

  Widget _buildVacantOverlay(
    PgDesignTokens tokens,
    TableModel table,
    bool isCompact,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? 7 : 9,
            vertical: 3,
          ),
          decoration: BoxDecoration(
            color: tokens.surfaceHigh.withValues(alpha: 0.90),
            borderRadius: AppRadius.pillBorder,
            border: Border.all(color: tokens.hairlineBorder),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  table.code,
                  style: AppTextStyles.monoSmall.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: isCompact ? 11 : 12,
                  ),
                ),
                Text(
                  ' • ${table.capacity}p',
                  style: AppTextStyles.monoSmall.copyWith(
                    color: tokens.textSecondary,
                    fontSize: isCompact ? 10 : 11,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (!isCompact) ...[
          const SizedBox(height: 3),
          Text(
            'Vacant',
            style: AppTextStyles.label.copyWith(
              color: tokens.textMuted,
              fontSize: 9.5,
              letterSpacing: 0.4,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ],
    );
  }

  Widget _buildActiveOverlay(
    PgDesignTokens tokens,
    TableLiveSnapshot snap,
    FloorVisualState visual,
    Color accent,
    bool isCompact,
  ) {
    final table = snap.table;
    final amountValue = snap.effectiveStatus == TableStatus.billPrinted
        ? snap.total
        : snap.subtotal;
    final amountLabel = PgFormatters.inr(
      amountValue,
      symbol: widget.currencySymbol,
      trimZeroDecimals: true,
    );
    final elapsedShort = _formatCompactElapsed(snap.elapsed);
    final waiter = snap.waiterName;
    final firstName = waiter == null || waiter.isEmpty
        ? null
        : waiter.split(' ').first;

    final badgeInk = switch (visual) {
      FloorVisualState.rush => tokens.onDanger,
      FloorVisualState.live => tokens.onSecondary,
      FloorVisualState.dining => tokens.onPrimary,
      FloorVisualState.billing => tokens.onInfo,
      FloorVisualState.preBooked => Colors.white,
      FloorVisualState.vacant => tokens.textPrimary,
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Top micro-badge: STATUS • Guests • Live isolated timer
        RepaintBoundary(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.92),
              borderRadius: AppRadius.pillBorder,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    visual == FloorVisualState.rush
                        ? 'RUSH'
                        : visual.badgeTag.toUpperCase(),
                    style: AppTextStyles.label.copyWith(
                      color: badgeInk,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                    ),
                  ),
                  Text(
                    ' • ${snap.activeGuestCount}p • $elapsedShort',
                    style: AppTextStyles.monoSmall.copyWith(
                      color: badgeInk,
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        // Primary row: table code + tabular running amount
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 5,
          children: [
            Text(
              table.code,
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: isCompact ? 11.5 : 13,
              ),
            ),
            Text(
              amountLabel,
              style: AppTextStyles.monoSmall.copyWith(
                color: accent,
                fontWeight: FontWeight.w800,
                fontSize: isCompact ? 11.5 : 13,
              ),
            ),
          ],
        ),
        // Sub-pill on medium/large tables: KOT/kitchen status + waiter
        if (!isCompact) ...[
          const SizedBox(height: 3),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: tokens.canvas.withValues(alpha: 0.72),
              borderRadius: AppRadius.pillBorder,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    snap.kotSummaryText,
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textSecondary,
                      fontSize: 9.5,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (firstName != null)
                    Text(
                      ' • $firstName',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textMuted,
                        fontSize: 9.5,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  String _formatCompactElapsed(Duration d) {
    if (d.inHours >= 1) {
      final mins = d.inMinutes.remainder(60);
      return '${d.inHours}h ${mins}m';
    }
    return '${d.inMinutes}m';
  }
}
