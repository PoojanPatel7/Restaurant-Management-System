import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../reports_calculator.dart';
import 'dashboard_graph_range_selector.dart';

/// Interactive dual-curve cubic Bezier area chart with independent
/// `Today | 7D | 30D | Custom` range selection and smooth resampled curve
/// morphing animations.
class DashboardHourlySalesChart extends StatefulWidget {
  const DashboardHourlySalesChart({
    super.key,
    required this.snapshot,
    required this.currencySymbol,
    this.bills = const [],
    this.matchDesktopHeight = false,
    this.onOpenDirectBill,
  });

  final DashboardSnapshot snapshot;
  final String currencySymbol;
  final List<BillModel> bills;
  final bool matchDesktopHeight;
  final VoidCallback? onOpenDirectBill;

  @override
  State<DashboardHourlySalesChart> createState() =>
      _DashboardHourlySalesChartState();
}

class _DashboardHourlySalesChartState extends State<DashboardHourlySalesChart>
    with SingleTickerProviderStateMixin {
  DashboardGraphRange _range = const DashboardGraphRange(
    preset: DashboardGraphPreset.today,
  );
  int? _hoveredIndex;

  late final AnimationController _morphCtrl;
  late final CurvedAnimation _morphCurve;

  List<double> _fromTotal = const [];
  List<double> _fromDigital = const [];
  double _fromMax = 1000.0;
  late DashboardSalesCurveData _currentData;

  @override
  void initState() {
    super.initState();
    _morphCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
      value: 1.0,
    );
    _morphCurve = CurvedAnimation(
      parent: _morphCtrl,
      curve: PgMotion.emphasizedDecelerate,
    );
    _currentData = _computeData(_range);
    _snapshotFrom(_currentData);
  }

  @override
  void didUpdateWidget(covariant DashboardHourlySalesChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bills != widget.bills ||
        oldWidget.snapshot.asOf != widget.snapshot.asOf) {
      final next = _computeData(_range);
      _transitionTo(next, animate: false);
    }
  }

  @override
  void dispose() {
    _morphCurve.dispose();
    _morphCtrl.dispose();
    super.dispose();
  }

  DashboardSalesCurveData _computeData(DashboardGraphRange range) {
    final resolved = range.resolve(widget.snapshot.asOf);
    return ReportsCalculator.calculateSalesCurveForRange(
      bills: widget.bills,
      range: resolved,
      now: widget.snapshot.asOf,
    );
  }

  void _snapshotFrom(DashboardSalesCurveData data) {
    _fromTotal = data.buckets.map((b) => b.totalSales).toList(growable: false);
    _fromDigital =
        data.buckets.map((b) => b.digitalSales).toList(growable: false);
    final rawMax = data.buckets.fold<double>(
      0.0,
      (m, b) => math.max(m, math.max(b.totalSales, b.digitalSales)),
    );
    _fromMax = rawMax <= 0 ? 1000.0 : rawMax * 1.15;
  }

  void _transitionTo(DashboardSalesCurveData next, {required bool animate}) {
    final t = _morphCurve.value;
    final currentMax = _maxForData(_currentData);
    _fromTotal = _currentData.buckets
        .asMap()
        .entries
        .map((e) {
          final normX = _currentData.buckets.length <= 1
              ? 0.0
              : e.key / (_currentData.buckets.length - 1);
          final prev = _sampleLinear(_fromTotal, normX);
          return lerpDouble(prev, e.value.totalSales, t) ?? e.value.totalSales;
        })
        .toList(growable: false);
    _fromDigital = _currentData.buckets
        .asMap()
        .entries
        .map((e) {
          final normX = _currentData.buckets.length <= 1
              ? 0.0
              : e.key / (_currentData.buckets.length - 1);
          final prev = _sampleLinear(_fromDigital, normX);
          return lerpDouble(prev, e.value.digitalSales, t) ??
              e.value.digitalSales;
        })
        .toList(growable: false);
    _fromMax = lerpDouble(_fromMax, currentMax, t) ?? currentMax;

    setState(() {
      _currentData = next;
      _hoveredIndex = null;
    });

    if (animate && !PgMotion.reduced(context)) {
      _morphCtrl.forward(from: 0.0);
    } else {
      _snapshotFrom(next);
      _morphCtrl.value = 1.0;
    }
  }

  double _maxForData(DashboardSalesCurveData data) {
    final rawMax = data.buckets.fold<double>(
      0.0,
      (m, b) => math.max(m, math.max(b.totalSales, b.digitalSales)),
    );
    return rawMax <= 0 ? 1000.0 : rawMax * 1.15;
  }

  void _onRangeChanged(DashboardGraphRange nextRange) {
    if (nextRange == _range) return;
    _range = nextRange;
    _transitionTo(_computeData(nextRange), animate: true);
  }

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
    final data = _currentData;
    final buckets = data.buckets;
    final hasSales = data.billCount > 0;
    final activeIdx =
        _hoveredIndex != null && _hoveredIndex! < buckets.length
            ? _hoveredIndex
            : null;

    final title = _range.preset == DashboardGraphPreset.today
        ? 'Hourly Sales & ${snap.shiftName} Peak'
        : 'Sales Trend · ${_range.labelFor(snap.asOf)}';

    final summaryText =
        'Peak ${data.peakLabel}  ·  Cash ${PgFormatters.inrCompact(data.cashSales, symbol: widget.currencySymbol)}  ·  Digital ${PgFormatters.inrCompact(data.digitalSales, symbol: widget.currencySymbol)}';

    return PgFadeSlideIn(
      beginOffset: const Offset(0, 8),
      child: PgCard(
        padding: const EdgeInsets.all(AppSpacing.lg + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.trendingUp,
                      size: 17,
                      color: tokens.chartPrimary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: Text(
                        title,
                        style: AppTextStyles.h3.copyWith(
                          color: tokens.textPrimary,
                          fontSize: 15,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                DashboardGraphRangeSelector(
                  keyPrefix: 'sales_range',
                  value: _range,
                  referenceNow: snap.asOf,
                  onChanged: _onRangeChanged,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm + 2),
            Wrap(
              spacing: AppSpacing.lg,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _LegendDot(
                  color: tokens.chartPrimary,
                  label: data.isMultiDay ? 'Daily Sales' : 'Total Hourly Sales',
                ),
                _LegendDot(
                  color: tokens.chartSecondary,
                  label: 'Digital / UPI & Card',
                ),
                Text(
                  summaryText,
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                    fontSize: 11.5,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              height: widget.matchDesktopHeight ? 236 : 220,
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
                              child: AnimatedBuilder(
                                animation: _morphCurve,
                                builder: (context, _) => CustomPaint(
                                  painter: _HourlySalesPainter(
                                    buckets: buckets,
                                    fromTotal: _fromTotal,
                                    fromDigital: _fromDigital,
                                    fromMax: _fromMax,
                                    morphProgress: _morphCurve.value,
                                    currencySymbol: widget.currencySymbol,
                                    primaryColor: tokens.chartPrimary,
                                    secondaryColor: tokens.chartSecondary,
                                    gridColor: tokens.hairlineBorder,
                                    labelColor: tokens.textMuted,
                                    peakIndex: data.peakIndex,
                                    hoveredIndex: activeIdx,
                                  ),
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
                                  color: tokens.isDark
                                      ? tokens.surfaceElevated
                                      : tokens.surfaceCard,
                                  borderRadius: AppRadius.pillBorder,
                                  boxShadow: tokens.cardShadow(
                                    elevated: true,
                                    reducedMotion: PgMotion.reduced(context),
                                  ),
                                ),
                                child: Wrap(
                                  spacing: AppSpacing.sm,
                                  runSpacing: AppSpacing.xs,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    Text(
                                      _range.preset ==
                                              DashboardGraphPreset.today
                                          ? 'Sales curve will populate as bills are settled today'
                                          : 'No settled bills in selected range',
                                      style: AppTextStyles.caption.copyWith(
                                        color: tokens.textSecondary,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                    if (widget.onOpenDirectBill != null &&
                                        _range.preset ==
                                            DashboardGraphPreset.today)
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

double _sampleLinear(List<double> values, double tNorm) {
  if (values.isEmpty) return 0.0;
  if (values.length == 1) return values.first;
  final clamped = tNorm.clamp(0.0, 1.0);
  final pos = clamped * (values.length - 1);
  final low = pos.floor();
  final high = pos.ceil();
  if (low == high) return values[low];
  return lerpDouble(values[low], values[high], pos - low) ?? values[low];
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
          constraints: BoxConstraints(maxWidth: math.min(220, chartWidth - 68)),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: tokens.surfaceHigh.withValues(alpha: 0.96),
            borderRadius: AppRadius.controlBorder,
            border: Border.all(color: tokens.borderStrong),
            boxShadow: tokens.cardShadow(
              elevated: true,
              reducedMotion: PgMotion.reduced(context),
            ),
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
    required this.fromTotal,
    required this.fromDigital,
    required this.fromMax,
    required this.morphProgress,
    required this.currencySymbol,
    required this.primaryColor,
    required this.secondaryColor,
    required this.gridColor,
    required this.labelColor,
    this.peakIndex,
    this.hoveredIndex,
  });

  final List<DashboardHourlyBucket> buckets;
  final List<double> fromTotal;
  final List<double> fromDigital;
  final double fromMax;
  final double morphProgress;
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
    final targetMax = rawMax <= 0 ? 1000.0 : rawMax * 1.15;
    final t = morphProgress.clamp(0.0, 1.0);
    final maxVal = (lerpDouble(fromMax, targetMax, t) ?? targetMax).clamp(
      1.0,
      double.infinity,
    );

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

      final tickVal = rawMax <= 0 && t > 0.9 ? 0.0 : maxVal * frac;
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

    // Bottom X-axis labels thinned cleanly on wide/narrow widths.
    final stepInterval = plotRect.width < 320
        ? math.max(2, (buckets.length / 4).ceil())
        : (buckets.length > 14
              ? (buckets.length / 6).ceil()
              : (buckets.length > 10 ? 3 : (buckets.length > 6 ? 2 : 1)));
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
            fontSize: 10,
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

    List<Offset> mapSeries(
      double Function(DashboardHourlyBucket) selector,
      List<double> fromValues,
    ) {
      return [
        for (var i = 0; i < buckets.length; i++)
          () {
            final normX = buckets.length == 1 ? 0.0 : i / (buckets.length - 1);
            final targetVal = selector(buckets[i]);
            final prevVal = _sampleLinear(fromValues, normX);
            final v = lerpDouble(prevVal, targetVal, t) ?? targetVal;
            final y = v <= 0 && rawMax <= 0
                ? plotRect.bottom - 2
                : plotRect.bottom -
                      ((v / maxVal).clamp(0.0, 1.0) * plotRect.height);
            return Offset(plotRect.left + normX * plotRect.width, y);
          }(),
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

      if (rawMax > 0 || t < 0.99) {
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

    final totalPts = mapSeries((b) => b.totalSales, fromTotal);
    final digitalPts = mapSeries((b) => b.digitalSales, fromDigital);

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
        oldDelegate.morphProgress != morphProgress ||
        oldDelegate.currencySymbol != currencySymbol ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.secondaryColor != secondaryColor ||
        oldDelegate.peakIndex != peakIndex ||
        oldDelegate.hoveredIndex != hoveredIndex;
  }
}
