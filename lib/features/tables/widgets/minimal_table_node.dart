import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';
import 'table_live_snapshot.dart';

/// Geometric architectural table node surrounded by procedural minimalist chair pills.
///
/// Enforces strict 2-line (Vacant) or 3-line (Active) typography, controlled
/// status bloom, `RepaintBoundary` isolation on chair pills and live timers,
/// and reduced-motion-safe 240ms transitions.
class MinimalTableNode extends StatelessWidget {
  const MinimalTableNode({
    super.key,
    required this.snapshot,
    required this.currencySymbol,
    required this.isSelected,
    required this.isDimmed,
    required this.onTap,
  });

  final TableLiveSnapshot snapshot;
  final String currencySymbol;
  final bool isSelected;
  final bool isDimmed;
  final VoidCallback onTap;

  /// Computes the outer node footprint (tabletop + 8px gap + 8px chair pills + margin).
  static Size footprintForCapacity(int capacity) {
    final cap = capacity.clamp(1, 24);
    if (cap <= 2) return const Size(140, 140);
    if (cap <= 4) return const Size(148, 148);
    if (cap <= 6) return const Size(156, 204);
    if (cap <= 8) return const Size(172, 220);
    return const Size(188, 236);
  }

  /// Inner tabletop card dimensions centered within [footprintForCapacity].
  static Size _tabletopSizeForCapacity(int capacity) {
    final cap = capacity.clamp(1, 24);
    if (cap <= 2) return const Size(100, 100);
    if (cap <= 4) return const Size(108, 108);
    if (cap <= 6) return const Size(116, 164);
    if (cap <= 8) return const Size(132, 180);
    return const Size(148, 196);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reduced = PgMotion.reduced(context);
    final table = snapshot.table;
    final visual = snapshot.visualState;
    final isVacant = visual == FloorVisualState.vacant;
    final statusColor = visual.accentColor(tokens);

    final outerSize = footprintForCapacity(table.capacity);
    final innerSize = _tabletopSizeForCapacity(table.capacity);

    final animDuration = reduced
        ? Duration.zero
        : const Duration(milliseconds: 240);
    final dimDuration = reduced
        ? Duration.zero
        : const Duration(milliseconds: 180);

    final Color surfaceColor;
    final Color borderColor;
    final double borderWidth;
    final List<BoxShadow> shadows;

    if (isVacant) {
      surfaceColor =
          tokens.isDark ? const Color(0xFF151D2C) : tokens.surfaceDefault;
      borderColor = isSelected
          ? tokens.electricApricot
          : (tokens.isDark ? const Color(0xFF243044) : tokens.hairlineBorder);
      borderWidth = isSelected ? 2.0 : 1.0;
      shadows = isSelected && tokens.isDark && !reduced
          ? [
              BoxShadow(
                color: tokens.electricApricot.withValues(alpha: 0.20),
                blurRadius: 14,
                spreadRadius: 1,
              ),
            ]
          : const [];
    } else {
      final baseDark =
          tokens.isDark ? const Color(0xFF111827) : tokens.surfaceDefault;
      surfaceColor = Color.alphaBlend(
        statusColor.withValues(alpha: 0.10),
        baseDark,
      );
      borderColor = statusColor;
      borderWidth = isSelected ? 2.2 : 1.6;
      shadows = (tokens.isDark && !reduced)
          ? [
              BoxShadow(
                color: statusColor.withValues(alpha: 0.28),
                blurRadius: 20,
                spreadRadius: 1,
              ),
              if (isSelected)
                BoxShadow(
                  color: statusColor.withValues(alpha: 0.22),
                  blurRadius: 6,
                  spreadRadius: 3,
                ),
            ]
          : const [];
    }

    final double cornerRadius = table.capacity <= 4 ? 16 : 18;

    return AnimatedOpacity(
      opacity: isDimmed ? 0.25 : 1.0,
      duration: dimDuration,
      curve: Curves.easeOutCubic,
      child: PgPressable(
        pressedScale: 0.97,
        enableHoverTint: false,
        borderRadius: BorderRadius.circular(cornerRadius),
        onTap: onTap,
        child: SizedBox(
          width: outerSize.width,
          height: outerSize.height,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _ChairPillsPainter(
                      capacity: table.capacity,
                      tabletopSize: innerSize,
                      isVacant: isVacant,
                      statusColor: statusColor,
                      isDark: tokens.isDark,
                      vacantFill: tokens.isDark
                          ? const Color(0xFF151D2C)
                          : tokens.surfaceDefault,
                      vacantStroke: tokens.isDark
                          ? const Color(0xFF263348)
                          : tokens.hairlineBorder,
                    ),
                  ),
                ),
              ),
              AnimatedContainer(
                duration: animDuration,
                curve: Curves.easeOutCubic,
                width: innerSize.width,
                height: innerSize.height,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: surfaceColor,
                  borderRadius: BorderRadius.circular(cornerRadius),
                  border: Border.all(
                    color: borderColor,
                    width: borderWidth,
                  ),
                  boxShadow: shadows,
                ),
                child: Center(
                  child: isVacant
                      ? _buildVacantLines(tokens)
                      : _buildActiveLines(tokens, visual, statusColor),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVacantLines(PgDesignTokens tokens) {
    final table = snapshot.table;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          table.code,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: AppTextStyles.h3.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: tokens.isDark ? const Color(0xFFEBEFF4) : tokens.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${table.capacity} Seats • Free',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: AppTextStyles.caption.copyWith(
            fontSize: 12,
            color: tokens.isDark ? const Color(0xFF64748B) : tokens.textMuted,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
      ],
    );
  }

  Widget _buildActiveLines(
    PgDesignTokens tokens,
    FloorVisualState visual,
    Color statusColor,
  ) {
    final totalText = PgFormatters.inr(
      snapshot.total,
      symbol: currencySymbol,
      trimZeroDecimals: true,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${snapshot.table.code} • ${visual.badgeTag}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: AppTextStyles.caption.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: statusColor,
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            totalText,
            maxLines: 1,
            textAlign: TextAlign.center,
            style: AppTextStyles.h2.copyWith(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: tokens.isDark
                  ? const Color(0xFFFFFFFF)
                  : tokens.textPrimary,
              fontFeatures: AppTextStyles.tabular,
              height: 1.15,
            ),
          ),
        ),
        const SizedBox(height: 4),
        _IsolatedLiveTimerText(
          guestCount: snapshot.activeGuestCount,
          startedAt: snapshot.startedAt,
          fallbackElapsed: snapshot.elapsed,
          textColor: tokens.isDark
              ? const Color(0xFF94A3B8)
              : tokens.textSecondary,
        ),
      ],
    );
  }
}

/// Self-contained guest + live minute timer isolated in a [RepaintBoundary]
/// so periodic ticks never rebuild the surrounding floor canvas.
class _IsolatedLiveTimerText extends StatefulWidget {
  const _IsolatedLiveTimerText({
    required this.guestCount,
    required this.startedAt,
    required this.fallbackElapsed,
    required this.textColor,
  });

  final int guestCount;
  final DateTime? startedAt;
  final Duration fallbackElapsed;
  final Color textColor;

  @override
  State<_IsolatedLiveTimerText> createState() => _IsolatedLiveTimerTextState();
}

class _IsolatedLiveTimerTextState extends State<_IsolatedLiveTimerText> {
  Timer? _timer;
  late Duration _elapsed;

  @override
  void initState() {
    super.initState();
    _elapsed = _computeElapsed();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _IsolatedLiveTimerText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.startedAt != widget.startedAt ||
        oldWidget.fallbackElapsed != widget.fallbackElapsed) {
      _elapsed = _computeElapsed();
      _syncTimer();
    }
  }

  Duration _computeElapsed() {
    final start = widget.startedAt;
    if (start == null) return widget.fallbackElapsed;
    final diff = DateTime.now().difference(start);
    return diff.isNegative ? Duration.zero : diff;
  }

  void _syncTimer() {
    if (PgMotion.isTestEnvironment || widget.startedAt == null) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      final next = _computeElapsed();
      if (next.inMinutes != _elapsed.inMinutes) {
        setState(() => _elapsed = next);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _formatMinutes(Duration d) {
    if (d.inHours >= 1) {
      final mins = d.inMinutes.remainder(60);
      return '${d.inHours}h ${mins}m';
    }
    return '${d.inMinutes}m';
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Text(
        '${widget.guestCount}p • ${_formatMinutes(_elapsed)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: AppTextStyles.caption.copyWith(
          fontSize: 12,
          color: widget.textColor,
          fontFeatures: AppTextStyles.tabular,
        ),
      ),
    );
  }
}

class _ChairPillsPainter extends CustomPainter {
  const _ChairPillsPainter({
    required this.capacity,
    required this.tabletopSize,
    required this.isVacant,
    required this.statusColor,
    required this.isDark,
    required this.vacantFill,
    required this.vacantStroke,
  });

  final int capacity;
  final Size tabletopSize;
  final bool isVacant;
  final Color statusColor;
  final bool isDark;
  final Color vacantFill;
  final Color vacantStroke;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final tableRect = Rect.fromCenter(
      center: center,
      width: tabletopSize.width,
      height: tabletopSize.height,
    );

    const pillThickness = 8.0;
    const gapFromTable = 8.0;
    final cap = capacity.clamp(1, 24);

    // Compute seat count per edge cleanly so pills never collide.
    int topCount = 0;
    int bottomCount = 0;
    int leftCount = 0;
    int rightCount = 0;

    if (cap <= 2) {
      topCount = 1;
      bottomCount = cap == 2 ? 1 : 0;
    } else if (cap <= 4) {
      topCount = 1;
      bottomCount = 1;
      leftCount = 1;
      rightCount = cap >= 4 ? 1 : 0;
    } else if (cap <= 6) {
      topCount = 1;
      bottomCount = 1;
      leftCount = 2;
      rightCount = cap >= 6 ? 2 : 1;
    } else {
      // 8+ seats: distribute evenly across top/bottom (max 3) and left/right (max 4).
      topCount = math.min(3, cap >= 10 ? 3 : 2);
      bottomCount = math.min(3, cap >= 10 ? 3 : 2);
      final remaining = math.max(2, cap - topCount - bottomCount);
      leftCount = math.min(4, (remaining / 2).ceil());
      rightCount = math.min(4, math.max(1, remaining - leftCount));
    }

    final fillPaint = Paint()
      ..color = isVacant
          ? vacantFill
          : statusColor.withValues(alpha: 0.14)
      ..style = PaintingStyle.fill;

    final strokePaint = Paint()
      ..color = isVacant
          ? vacantStroke
          : statusColor.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    void drawPill(Rect rect) {
      final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(99));
      canvas.drawRRect(rrect, fillPaint);
      canvas.drawRRect(rrect, strokePaint);
    }

    double pillLengthFor(double edgeLength, int count) {
      if (count <= 0) return 32.0;
      if (count == 1) return math.min(36.0, edgeLength * 0.48);
      final available = edgeLength - ((count + 1) * 8.0);
      return (available / count).clamp(18.0, 34.0);
    }

    // Top edge pills
    final topLen = pillLengthFor(tableRect.width, topCount);
    final topY = tableRect.top - gapFromTable - pillThickness / 2;
    for (var i = 0; i < topCount; i++) {
      final cx = tableRect.left + tableRect.width * ((i + 1) / (topCount + 1));
      drawPill(
        Rect.fromCenter(
          center: Offset(cx, topY),
          width: topLen,
          height: pillThickness,
        ),
      );
    }

    // Bottom edge pills
    final botLen = pillLengthFor(tableRect.width, bottomCount);
    final botY = tableRect.bottom + gapFromTable + pillThickness / 2;
    for (var i = 0; i < bottomCount; i++) {
      final cx =
          tableRect.left + tableRect.width * ((i + 1) / (bottomCount + 1));
      drawPill(
        Rect.fromCenter(
          center: Offset(cx, botY),
          width: botLen,
          height: pillThickness,
        ),
      );
    }

    // Left edge pills
    final leftLen = pillLengthFor(tableRect.height, leftCount);
    final leftX = tableRect.left - gapFromTable - pillThickness / 2;
    for (var i = 0; i < leftCount; i++) {
      final cy = tableRect.top + tableRect.height * ((i + 1) / (leftCount + 1));
      drawPill(
        Rect.fromCenter(
          center: Offset(leftX, cy),
          width: pillThickness,
          height: leftLen,
        ),
      );
    }

    // Right edge pills
    final rightLen = pillLengthFor(tableRect.height, rightCount);
    final rightX = tableRect.right + gapFromTable + pillThickness / 2;
    for (var i = 0; i < rightCount; i++) {
      final cy =
          tableRect.top + tableRect.height * ((i + 1) / (rightCount + 1));
      drawPill(
        Rect.fromCenter(
          center: Offset(rightX, cy),
          width: pillThickness,
          height: rightLen,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ChairPillsPainter oldDelegate) {
    return oldDelegate.capacity != capacity ||
        oldDelegate.tabletopSize != tabletopSize ||
        oldDelegate.isVacant != isVacant ||
        oldDelegate.statusColor != statusColor ||
        oldDelegate.isDark != isDark;
  }
}
