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

/// Interactive sales momentum column chart with independent
/// `Today | 7D | 30D | Custom` range selection and smooth staggered bar
/// morphing animations.
class DashboardWeeklyTrendCard extends StatefulWidget {
  const DashboardWeeklyTrendCard({
    super.key,
    required this.snapshot,
    required this.currencySymbol,
    this.bills = const [],
    this.matchDesktopHeight = false,
    this.onOpenReports,
  });

  final DashboardSnapshot snapshot;
  final String currencySymbol;
  final List<BillModel> bills;
  final bool matchDesktopHeight;
  final VoidCallback? onOpenReports;

  @override
  State<DashboardWeeklyTrendCard> createState() =>
      _DashboardWeeklyTrendCardState();
}

class _DashboardWeeklyTrendCardState extends State<DashboardWeeklyTrendCard>
    with SingleTickerProviderStateMixin {
  DashboardGraphRange _range = const DashboardGraphRange(
    preset: DashboardGraphPreset.days7,
  );
  int? _hoveredIndex;

  late final AnimationController _morphCtrl;
  late final CurvedAnimation _morphCurve;

  List<double> _fromSales = const [];
  double _fromMax = 1000.0;
  late DashboardMomentumData _currentData;

  @override
  void initState() {
    super.initState();
    _morphCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 480),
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
  void didUpdateWidget(covariant DashboardWeeklyTrendCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bills != widget.bills ||
        oldWidget.snapshot.asOf != widget.snapshot.asOf) {
      _transitionTo(_computeData(_range), animate: false);
    }
  }

  @override
  void dispose() {
    _morphCurve.dispose();
    _morphCtrl.dispose();
    super.dispose();
  }

  DashboardMomentumData _computeData(DashboardGraphRange range) {
    return ReportsCalculator.calculateMomentumForRange(
      bills: widget.bills,
      range: range.resolve(widget.snapshot.asOf),
      now: widget.snapshot.asOf,
    );
  }

  double _maxSalesFor(DashboardMomentumData data) {
    final raw = data.points.fold<double>(
      0.0,
      (m, p) => p.netSales > m ? p.netSales : m,
    );
    return raw <= 0 ? 1000.0 : raw * 1.12;
  }

  void _snapshotFrom(DashboardMomentumData data) {
    _fromSales = data.points.map((p) => p.netSales).toList(growable: false);
    _fromMax = _maxSalesFor(data);
  }

  void _transitionTo(DashboardMomentumData next, {required bool animate}) {
    final t = _morphCurve.value;
    final currentMax = _maxSalesFor(_currentData);
    _fromSales = _currentData.points
        .asMap()
        .entries
        .map((e) {
          final normX = _currentData.points.length <= 1
              ? 0.0
              : e.key / (_currentData.points.length - 1);
          final prev = _sampleMomentumLinear(_fromSales, normX);
          return lerpDouble(prev, e.value.netSales, t) ?? e.value.netSales;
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

  void _onRangeChanged(DashboardGraphRange nextRange) {
    if (nextRange == _range) return;
    _range = nextRange;
    _transitionTo(_computeData(nextRange), animate: true);
  }

  void _updateHoverIndex(Offset localPosition, double width, int count) {
    if (count == 0) return;
    const leftPad = 42.0;
    const rightPad = 8.0;
    final usableWidth = (width - leftPad - rightPad).clamp(1.0, width);
    final relX = (localPosition.dx - leftPad).clamp(0.0, usableWidth - 0.01);
    final idx = ((relX / usableWidth) * count).floor().clamp(0, count - 1);
    if (idx != _hoveredIndex) {
      setState(() => _hoveredIndex = idx);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final data = _currentData;
    final points = data.points;
    final maxSales = points.fold<double>(
      0.0,
      (m, p) => p.netSales > m ? p.netSales : m,
    );
    final hasData = maxSales > 0;
    final activeIdx =
        _hoveredIndex != null && _hoveredIndex! < points.length
            ? _hoveredIndex
            : null;

    final title = switch (_range.preset) {
      DashboardGraphPreset.today => 'Today Sales Momentum',
      DashboardGraphPreset.days7 => '7-Day Sales Momentum',
      DashboardGraphPreset.days30 => '30-Day Sales Momentum',
      DashboardGraphPreset.custom => 'Custom Sales Momentum',
    };
    final totalLabel = switch (_range.preset) {
      DashboardGraphPreset.today => 'Today',
      DashboardGraphPreset.days7 => '7d Total',
      DashboardGraphPreset.days30 => '30d Total',
      DashboardGraphPreset.custom => 'Total',
    };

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
                      LucideIcons.barChart3,
                      size: 17,
                      color: tokens.primary,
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
                  keyPrefix: 'momentum_range',
                  value: _range,
                  referenceNow: widget.snapshot.asOf,
                  onChanged: _onRangeChanged,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs + 2),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _CompactStatLabel(
                  label: totalLabel,
                  value: PgFormatters.inrCompact(
                    data.totalSales,
                    symbol: widget.currencySymbol,
                  ),
                  valueColor: tokens.textPrimary,
                ),
                _CompactStatLabel(
                  label: data.isSingleDay ? 'Avg/2h' : 'Avg/day',
                  value: PgFormatters.inrCompact(
                    data.avgPerSlot,
                    symbol: widget.currencySymbol,
                  ),
                  valueColor: tokens.textSecondary,
                ),
                if (data.bestPoint != null)
                  _CompactStatLabel(
                    label: 'Best',
                    value:
                        '${data.bestPoint!.dayLabel} (${PgFormatters.inrCompact(data.bestPoint!.netSales, symbol: widget.currencySymbol)})',
                    valueColor: tokens.success,
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              height: widget.matchDesktopHeight ? 235 : 186,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return MouseRegion(
                    onHover: hasData
                        ? (e) => _updateHoverIndex(
                            e.localPosition,
                            constraints.maxWidth,
                            points.length,
                          )
                        : null,
                    onExit: (_) {
                      if (_hoveredIndex != null) {
                        setState(() => _hoveredIndex = null);
                      }
                    },
                    child: GestureDetector(
                      onTapDown: hasData
                          ? (d) => _updateHoverIndex(
                              d.localPosition,
                              constraints.maxWidth,
                              points.length,
                            )
                          : null,
                      onHorizontalDragUpdate: hasData
                          ? (d) => _updateHoverIndex(
                              d.localPosition,
                              constraints.maxWidth,
                              points.length,
                            )
                          : null,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: RepaintBoundary(
                              child: AnimatedBuilder(
                                animation: _morphCurve,
                                builder: (context, _) => CustomPaint(
                                  painter: _WeeklyTrendBarPainter(
                                    points: points,
                                    fromSales: _fromSales,
                                    fromMax: _fromMax,
                                    morphProgress: _morphCurve.value,
                                    maxSales: maxSales,
                                    hoveredIndex: activeIdx,
                                    currencySymbol: widget.currencySymbol,
                                    todayColor: tokens.primary,
                                    barColor: tokens.chartSecondary,
                                    quietColor: tokens.isDark
                                        ? tokens.surfaceElevated
                                        : tokens.surfaceLowest,
                                    gridColor: tokens.hairlineBorder,
                                    labelColor: tokens.textMuted,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (hasData && activeIdx != null)
                            _WeeklyTrendTooltip(
                              point: points[activeIdx],
                              index: activeIdx,
                              totalCount: points.length,
                              chartWidth: constraints.maxWidth,
                              currencySymbol: widget.currencySymbol,
                            ),
                          if (!hasData)
                            Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.md + 2,
                                  vertical: AppSpacing.sm,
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
                                child: Text(
                                  'No sales recorded in this range',
                                  style: AppTextStyles.caption.copyWith(
                                    color: tokens.textSecondary,
                                  ),
                                  textAlign: TextAlign.center,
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

double _sampleMomentumLinear(List<double> values, double tNorm) {
  if (values.isEmpty) return 0.0;
  if (values.length == 1) return values.first;
  final pos = tNorm.clamp(0.0, 1.0) * (values.length - 1);
  final low = pos.floor();
  final high = pos.ceil();
  if (low == high) return values[low];
  return lerpDouble(values[low], values[high], pos - low) ?? values[low];
}

class _CompactStatLabel extends StatelessWidget {
  const _CompactStatLabel({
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
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label ',
          style: AppTextStyles.caption.copyWith(
            color: tokens.textMuted,
            fontSize: 11.5,
          ),
        ),
        Text(
          value,
          style: AppTextStyles.monoSmall.copyWith(
            color: valueColor,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _WeeklyTrendTooltip extends StatelessWidget {
  const _WeeklyTrendTooltip({
    required this.point,
    required this.index,
    required this.totalCount,
    required this.chartWidth,
    required this.currencySymbol,
  });

  final DashboardDailyTrendPoint point;
  final int index;
  final int totalCount;
  final double chartWidth;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final alignRight = totalCount > 1 && index > (totalCount * 0.55);

    return Positioned(
      top: 4,
      left: alignRight ? null : 46,
      right: alignRight ? 8 : null,
      child: IgnorePointer(
        child: Container(
          constraints: BoxConstraints(maxWidth: math.min(185, chartWidth - 54)),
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
                '${point.dayLabel} · ${point.shortDate}',
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.textPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${PgFormatters.inr(point.netSales, symbol: currencySymbol, trimZeroDecimals: true)} · ${point.billCount} ${point.billCount == 1 ? 'bill' : 'bills'}',
                style: AppTextStyles.monoSmall.copyWith(
                  color: point.isToday ? tokens.primary : tokens.textSecondary,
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

class _WeeklyTrendBarPainter extends CustomPainter {
  const _WeeklyTrendBarPainter({
    required this.points,
    required this.fromSales,
    required this.fromMax,
    required this.morphProgress,
    required this.maxSales,
    required this.hoveredIndex,
    required this.currencySymbol,
    required this.todayColor,
    required this.barColor,
    required this.quietColor,
    required this.gridColor,
    required this.labelColor,
  });

  final List<DashboardDailyTrendPoint> points;
  final List<double> fromSales;
  final double fromMax;
  final double morphProgress;
  final double maxSales;
  final int? hoveredIndex;
  final String currencySymbol;
  final Color todayColor;
  final Color barColor;
  final Color quietColor;
  final Color gridColor;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || points.isEmpty) return;

    const leftPad = 42.0;
    const rightPad = 8.0;
    const topPad = 14.0;
    const bottomPad = 26.0;
    final plotRect = Rect.fromLTRB(
      leftPad,
      topPad,
      math.max(leftPad + 1, size.width - rightPad),
      math.max(topPad + 1, size.height - bottomPad),
    );

    final targetMax = maxSales <= 0 ? 1000.0 : maxSales * 1.12;
    final t = morphProgress.clamp(0.0, 1.0);
    final yMax = (lerpDouble(fromMax, targetMax, t) ?? targetMax).clamp(
      1.0,
      double.infinity,
    );
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0;

    for (var step = 0; step <= 2; step++) {
      final frac = step / 2;
      final y = plotRect.bottom - (frac * plotRect.height);
      canvas.drawLine(
        Offset(plotRect.left, y),
        Offset(plotRect.right, y),
        gridPaint,
      );
      final tickVal = maxSales <= 0 && t > 0.9 ? 0.0 : yMax * frac;
      final tp = TextPainter(
        text: TextSpan(
          text: PgFormatters.inrCompact(tickVal, symbol: currencySymbol),
          style: AppTextStyles.monoSmall.copyWith(
            color: labelColor,
            fontSize: 10,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: leftPad - 6);
      tp.paint(canvas, Offset(leftPad - 6 - tp.width, y - (tp.height / 2)));
    }

    final slotWidth = plotRect.width / points.length;
    final barWidth = (slotWidth * (points.length > 14 ? 0.68 : 0.56)).clamp(
      4.0,
      38.0,
    );
    final labelStep = points.length <= 8
        ? 1
        : (plotRect.width < 320
              ? (points.length / 5).ceil()
              : (points.length / 8).ceil());

    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final normX = points.length == 1 ? 0.0 : i / (points.length - 1);
      final staggerStart = normX * 0.22;
      final localT = ((t - staggerStart) / (1.0 - staggerStart)).clamp(
        0.0,
        1.0,
      );
      final prevVal = _sampleMomentumLinear(fromSales, normX);
      final animVal = lerpDouble(prevVal, p.netSales, localT) ?? p.netSales;

      final frac = (animVal / yMax).clamp(0.0, 1.0);
      final barH = animVal > 0.5
          ? math.max(6.0, frac * plotRect.height)
          : 4.0;
      final cx = plotRect.left + (i + 0.5) * slotWidth;
      final barRect = Rect.fromLTWH(
        cx - barWidth / 2,
        plotRect.bottom - barH,
        barWidth,
        barH,
      );

      final isHovered = hoveredIndex == i;
      final fill = p.netSales <= 0 && animVal <= 0.5
          ? quietColor
          : (p.isToday
                ? todayColor
                : barColor.withValues(alpha: isHovered ? 0.95 : 0.50));

      canvas.drawRRect(
        RRect.fromRectAndCorners(
          barRect,
          topLeft: Radius.circular(points.length > 14 ? 3 : 7),
          topRight: Radius.circular(points.length > 14 ? 3 : 7),
          bottomLeft: const Radius.circular(2),
          bottomRight: const Radius.circular(2),
        ),
        Paint()..color = fill,
      );

      final showLabel =
          labelStep == 1 || i == 0 || i == points.length - 1 || i % labelStep == 0;
      if (showLabel) {
        final tp = TextPainter(
          text: TextSpan(
            text: p.dayLabel,
            style: AppTextStyles.monoSmall.copyWith(
              color: p.isToday || isHovered ? todayColor : labelColor,
              fontSize: points.length > 14 ? 9 : 10,
              fontWeight: p.isToday || isHovered
                  ? FontWeight.w700
                  : FontWeight.w500,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final dx = (cx - tp.width / 2)
            .clamp(
              plotRect.left,
              math.max(plotRect.left, size.width - tp.width - 2),
            )
            .toDouble();
        tp.paint(canvas, Offset(dx, plotRect.bottom + 8));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WeeklyTrendBarPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.morphProgress != morphProgress ||
        oldDelegate.maxSales != maxSales ||
        oldDelegate.hoveredIndex != hoveredIndex ||
        oldDelegate.todayColor != todayColor ||
        oldDelegate.barColor != barColor ||
        oldDelegate.quietColor != quietColor;
  }
}
