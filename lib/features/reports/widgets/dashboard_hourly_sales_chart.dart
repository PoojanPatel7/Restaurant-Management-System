import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../reports_calculator.dart';

/// Interactive dual-curve cubic Bezier area chart showing today's Total Hourly
/// Sales (Electric Apricot) and Digital/UPI+Card Sales (Neon Cyan) with hover/tap
/// tooltips and a calm zero-data empty baseline.
class DashboardHourlySalesChart extends StatefulWidget {
  const DashboardHourlySalesChart({
    super.key,
    required this.snapshot,
    required this.currencySymbol,
    this.onOpenDirectBill,
  });

  final DashboardSnapshot snapshot;
  final String currencySymbol;
  final VoidCallback? onOpenDirectBill;

  @override
  State<DashboardHourlySalesChart> createState() =>
      _DashboardHourlySalesChartState();
}

class _DashboardHourlySalesChartState extends State<DashboardHourlySalesChart> {
  int? _hoveredIndex;

  void _updateHoverIndex(Offset localPosition, double width, int count) {
    if (count < 2) return;
    const leftPad = 48.0;
    const rightPad = 14.0;
    final usableWidth = (width - leftPad - rightPad).clamp(1.0, width);
    final relX = (localPosition.dx - leftPad).clamp(0.0, usableWidth);
    final idx = ((relX / usableWidth) * (count - 1)).round().clamp(
      0,
      count - 1,
    );
    if (idx != _hoveredIndex) {
      setState(() => _hoveredIndex = idx);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final snap = widget.snapshot;
    final buckets = snap.hourlyBuckets;
    final hasSales = snap.todaySettledBillsCount > 0;
    final activeIdx =
        _hoveredIndex != null && _hoveredIndex! < buckets.length
            ? _hoveredIndex
            : null;

    return PgFadeSlideIn(
      beginOffset: const Offset(0, 10),
      child: PgCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.sm,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.trendingUp,
                      size: 18,
                      color: tokens.chartPrimary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: Text(
                        'Hourly Sales & ${snap.shiftName} Peak',
                        style: AppTextStyles.h3.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    _MetaPill(
                      icon: LucideIcons.clock,
                      label: 'Peak Hour: ${snap.peakHourLabel}',
                      accent: tokens.chartPrimary,
                    ),
                    _MetaPill(
                      label:
                          'Cash: ${PgFormatters.inrCompact(snap.cashSalesToday, symbol: widget.currencySymbol)}',
                      accent: tokens.textSecondary,
                    ),
                    _MetaPill(
                      label:
                          'Digital: ${PgFormatters.inrCompact(snap.digitalSalesToday, symbol: widget.currencySymbol)}',
                      accent: tokens.chartSecondary,
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.lg,
              runSpacing: AppSpacing.xs,
              children: [
                _LegendDot(
                  color: tokens.chartPrimary,
                  label: 'Total Hourly Sales',
                ),
                _LegendDot(
                  color: tokens.chartSecondary,
                  label: 'Digital / UPI & Card',
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              height: 224,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return MouseRegion(
                    onHover: hasSales
                        ? (e) => _updateHoverIndex(
                            e.localPosition,
                            constraints.maxWidth,
                            buckets.length,
                          )
                        : null,
                    onExit: (_) {
                      if (_hoveredIndex != null) {
                        setState(() => _hoveredIndex = null);
                      }
                    },
                    child: GestureDetector(
                      onTapDown: hasSales
                          ? (d) => _updateHoverIndex(
                              d.localPosition,
                              constraints.maxWidth,
                              buckets.length,
                            )
                          : null,
                      onHorizontalDragUpdate: hasSales
                          ? (d) => _updateHoverIndex(
                              d.localPosition,
                              constraints.maxWidth,
                              buckets.length,
                            )
                          : null,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: RepaintBoundary(
                              child: CustomPaint(
                                painter: _HourlySalesPainter(
                                  buckets: buckets,
                                  currencySymbol: widget.currencySymbol,
                                  primaryColor: tokens.chartPrimary,
                                  secondaryColor: tokens.chartSecondary,
                                  gridColor: tokens.hairlineBorder,
                                  labelColor: tokens.textMuted,
                                  peakIndex: snap.peakHourIndex,
                                  hoveredIndex: activeIdx,
                                ),
                              ),
                            ),
                          ),
                          if (hasSales && activeIdx != null)
                            _ChartHoverTooltip(
                              bucket: buckets[activeIdx],
                              index: activeIdx,
                              totalCount: buckets.length,
                              chartWidth: constraints.maxWidth,
                              currencySymbol: widget.currencySymbol,
                            ),
                          if (!hasSales)
                            Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.lg,
                                  vertical: AppSpacing.sm + 2,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.surfaceLow.withValues(
                                    alpha: 0.94,
                                  ),
                                  borderRadius: AppRadius.pillBorder,
                                  border: Border.all(
                                    color: tokens.hairlineBorder,
                                  ),
                                ),
                                child: Wrap(
                                  spacing: AppSpacing.sm,
                                  runSpacing: AppSpacing.xs,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    Text(
                                      'Sales curve will populate as bills are settled today',
                                      style: AppTextStyles.caption.copyWith(
                                        color: tokens.textSecondary,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                    if (widget.onOpenDirectBill != null)
                                      PgAsyncInkWell(
                                        onTap: widget.onOpenDirectBill,
                                        borderRadius: AppRadius.pillBorder,
                                        showProgressBar: false,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          child: Text(
                                            'Open Direct Bill (F2)',
                                            style: AppTextStyles.caption
                                                .copyWith(
                                              color: tokens.primary,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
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

class _MetaPill extends StatelessWidget {
  const _MetaPill({
    this.icon,
    required this.label,
    required this.accent,
  });

  final IconData? icon;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: tokens.surfaceLow,
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: accent),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: AppTextStyles.monoSmall.copyWith(
              color: accent,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              fontFeatures: AppTextStyles.tabular,
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: AppTextStyles.caption.copyWith(
            color: tokens.textSecondary,
            fontSize: 11.5,
          ),
        ),
      ],
    );
  }
}

class _ChartHoverTooltip extends StatelessWidget {
  const _ChartHoverTooltip({
    required this.bucket,
    required this.index,
    required this.totalCount,
    required this.chartWidth,
    required this.currencySymbol,
  });

  final DashboardHourlyBucket bucket;
  final int index;
  final int totalCount;
  final double chartWidth;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final alignRight = totalCount > 1 && index > (totalCount * 0.6);

    return Positioned(
      top: 6,
      left: alignRight ? null : 56,
      right: alignRight ? 16 : null,
      child: IgnorePointer(
        child: Container(
          constraints: BoxConstraints(
            maxWidth: math.min(220, chartWidth - 68),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: tokens.surfaceHigh.withValues(alpha: 0.96),
            borderRadius: AppRadius.controlBorder,
            border: Border.all(color: tokens.focusBorder),
            boxShadow: [
              BoxShadow(
                color: (tokens.isDark
                        ? AppColors.darkCanvas
                        : AppColors.lightTextPrimary)
                    .withValues(alpha: tokens.isDark ? 0.28 : 0.10),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${bucket.axisLabel} • ${bucket.billCount} bill${bucket.billCount == 1 ? '' : 's'}',
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.textPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'Total: ${PgFormatters.inr(bucket.totalSales, symbol: currencySymbol, trimZeroDecimals: true)}',
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.chartPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                'Digital: ${PgFormatters.inr(bucket.digitalSales, symbol: currencySymbol, trimZeroDecimals: true)}',
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.chartSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HourlySalesPainter extends CustomPainter {
  const _HourlySalesPainter({
    required this.buckets,
    required this.currencySymbol,
    required this.primaryColor,
    required this.secondaryColor,
    required this.gridColor,
    required this.labelColor,
    this.peakIndex,
    this.hoveredIndex,
  });

  final List<DashboardHourlyBucket> buckets;
  final String currencySymbol;
  final Color primaryColor;
  final Color secondaryColor;
  final Color gridColor;
  final Color labelColor;
  final int? peakIndex;
  final int? hoveredIndex;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || buckets.isEmpty) return;

    const leftPad = 48.0;
    const rightPad = 14.0;
    const topPad = 12.0;
    const bottomPad = 26.0;

    final plotRect = Rect.fromLTRB(
      leftPad,
      topPad,
      math.max(leftPad + 1, size.width - rightPad),
      math.max(topPad + 1, size.height - bottomPad),
    );

    final rawMax = buckets.fold<double>(
      0.0,
      (m, b) => math.max(m, math.max(b.totalSales, b.digitalSales)),
    );
    final maxVal = rawMax <= 0 ? 1000.0 : rawMax * 1.15;

    // Subtle horizontal dashed gridlines + Y labels.
    const gridSteps = 3;
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0;

    for (var step = 0; step <= gridSteps; step++) {
      final frac = step / gridSteps;
      final y = plotRect.bottom - (frac * plotRect.height);
      const dashW = 4.0;
      const dashGap = 4.0;
      var x = plotRect.left;
      while (x < plotRect.right) {
        final nextX = math.min(x + dashW, plotRect.right);
        canvas.drawLine(Offset(x, y), Offset(nextX, y), gridPaint);
        x += dashW + dashGap;
      }

      final tickVal = rawMax <= 0 ? 0.0 : maxVal * frac;
      final yText = TextPainter(
        text: TextSpan(
          text: PgFormatters.inrCompact(tickVal, symbol: currencySymbol),
          style: AppTextStyles.monoSmall.copyWith(
            color: labelColor,
            fontSize: 10.5,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: leftPad - 6);
      yText.paint(
        canvas,
        Offset(leftPad - 6 - yText.width, y - (yText.height / 2)),
      );
    }

    // Bottom X-axis time labels (keep readable spacing on compact widths).
    final stepInterval = buckets.length > 10 ? 3 : (buckets.length > 6 ? 2 : 1);
    for (var i = 0; i < buckets.length; i++) {
      final isEdge = i == 0 || i == buckets.length - 1;
      if (!isEdge && i % stepInterval != 0) continue;
      final x = buckets.length == 1
          ? plotRect.center.dx
          : plotRect.left + (i / (buckets.length - 1)) * plotRect.width;

      final xText = TextPainter(
        text: TextSpan(
          text: buckets[i].shortLabel,
          style: AppTextStyles.monoSmall.copyWith(
            color: labelColor,
            fontSize: 10.5,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = (x - (xText.width / 2))
          .clamp(
            plotRect.left,
            math.max(plotRect.left, size.width - xText.width - 2.0),
          )
          .toDouble();
      xText.paint(canvas, Offset(dx, plotRect.bottom + 7));
    }

    List<Offset> mapSeries(double Function(DashboardHourlyBucket) selector) {
      return [
        for (var i = 0; i < buckets.length; i++)
          Offset(
            buckets.length == 1
                ? plotRect.center.dx
                : plotRect.left + (i / (buckets.length - 1)) * plotRect.width,
            rawMax <= 0
                ? plotRect.bottom - 2
                : plotRect.bottom -
                    ((selector(buckets[i]) / maxVal).clamp(0.0, 1.0) *
                        plotRect.height),
          ),
      ];
    }

    void drawSmoothSeries(
      List<Offset> pts,
      Color color, {
      required double topAlpha,
      double strokeWidth = 2.2,
    }) {
      if (pts.isEmpty) return;
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 0; i < pts.length - 1; i++) {
        final p0 = pts[i];
        final p1 = pts[i + 1];
        final midX = (p0.dx + p1.dx) / 2;
        path.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
      }

      if (rawMax > 0) {
        final area = Path.from(path)
          ..lineTo(pts.last.dx, plotRect.bottom)
          ..lineTo(pts.first.dx, plotRect.bottom)
          ..close();
        canvas.drawPath(
          area,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                color.withValues(alpha: topAlpha),
                color.withValues(alpha: 0.0),
              ],
            ).createShader(plotRect),
        );
      }

      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round,
      );
    }

    final totalPts = mapSeries((b) => b.totalSales);
    final digitalPts = mapSeries((b) => b.digitalSales);

    drawSmoothSeries(digitalPts, secondaryColor, topAlpha: 0.18, strokeWidth: 2);
    drawSmoothSeries(totalPts, primaryColor, topAlpha: 0.24, strokeWidth: 2.5);

    // Highlight peak point or hovered point.
    final markerIdx = hoveredIndex ?? peakIndex;
    if (rawMax > 0 && markerIdx != null && markerIdx < totalPts.length) {
      final pt = totalPts[markerIdx];
      if (hoveredIndex != null) {
        canvas.drawLine(
          Offset(pt.dx, plotRect.top),
          Offset(pt.dx, plotRect.bottom),
          Paint()
            ..color = primaryColor.withValues(alpha: 0.45)
            ..strokeWidth = 1.2,
        );
      }
      canvas.drawCircle(
        pt,
        6.5,
        Paint()..color = primaryColor.withValues(alpha: 0.25),
      );
      canvas.drawCircle(pt, 3.8, Paint()..color = primaryColor);
    }
  }

  @override
  bool shouldRepaint(covariant _HourlySalesPainter oldDelegate) {
    return oldDelegate.buckets != buckets ||
        oldDelegate.currencySymbol != currencySymbol ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.secondaryColor != secondaryColor ||
        oldDelegate.peakIndex != peakIndex ||
        oldDelegate.hoveredIndex != hoveredIndex;
  }
}
