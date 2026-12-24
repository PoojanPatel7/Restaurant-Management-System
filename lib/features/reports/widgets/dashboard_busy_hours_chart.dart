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

/// Interactive "Most Busy Times & Rush Hours" vertical bar chart with
/// independent `Today | 7D | 30D | Custom` range selection, staggered bar
/// morphing animations, hover/tap tooltips, and 4 service-period rush chips.
class DashboardBusyHoursChart extends StatefulWidget {
  const DashboardBusyHoursChart({
    super.key,
    required this.snapshot,
    required this.currencySymbol,
    this.bills = const [],
    this.matchDesktopHeight = false,
  });

  final DashboardSnapshot snapshot;
  final String currencySymbol;
  final List<BillModel> bills;
  final bool matchDesktopHeight;

  @override
  State<DashboardBusyHoursChart> createState() =>
      _DashboardBusyHoursChartState();
}

class _DashboardBusyHoursChartState extends State<DashboardBusyHoursChart>
    with SingleTickerProviderStateMixin {
  DashboardGraphRange _range = const DashboardGraphRange(
    preset: DashboardGraphPreset.days30,
  );
  int? _hoveredIndex;

  late final AnimationController _morphCtrl;
  late final CurvedAnimation _morphCurve;

  List<double> _fromOrders = const [];
  double _fromMax = 4.0;
  late DashboardBusyHoursData _currentData;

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
  void didUpdateWidget(covariant DashboardBusyHoursChart oldWidget) {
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

  DashboardBusyHoursData _computeData(DashboardGraphRange range) {
    return ReportsCalculator.calculateBusyHoursForRange(
      bills: widget.bills,
      range: range.resolve(widget.snapshot.asOf),
    );
  }

  int _maxOrdersFor(DashboardBusyHoursData data) =>
      data.buckets.fold<int>(0, (m, b) => b.orderCount > m ? b.orderCount : m);

  void _snapshotFrom(DashboardBusyHoursData data) {
    _fromOrders = data.buckets
        .map((b) => b.orderCount.toDouble())
        .toList(growable: false);
    final maxO = _maxOrdersFor(data);
    _fromMax = maxO <= 0 ? 4.0 : maxO.toDouble();
  }

  void _transitionTo(DashboardBusyHoursData next, {required bool animate}) {
    final t = _morphCurve.value;
    final currentMax = math.max(1.0, _maxOrdersFor(_currentData).toDouble());
    _fromOrders = _currentData.buckets
        .asMap()
        .entries
        .map((e) {
          final normX = _currentData.buckets.length <= 1
              ? 0.0
              : e.key / (_currentData.buckets.length - 1);
          final prev = _sampleBarLinear(_fromOrders, normX);
          return lerpDouble(prev, e.value.orderCount.toDouble(), t) ??
              e.value.orderCount.toDouble();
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
    const leftPad = 32.0;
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
    final buckets = data.buckets;
    final maxOrders = _maxOrdersFor(data);
    final hasData = maxOrders > 0;

    int? peakIdx;
    if (hasData) {
      var best = 0;
      for (var i = 1; i < buckets.length; i++) {
        if (buckets[i].orderCount > buckets[best].orderCount ||
            (buckets[i].orderCount == buckets[best].orderCount &&
                buckets[i].totalSales > buckets[best].totalSales)) {
          best = i;
        }
      }
      peakIdx = best;
    }

    final activeIdx =
        _hoveredIndex != null && _hoveredIndex! < buckets.length
            ? _hoveredIndex
            : null;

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
                      LucideIcons.flame,
                      size: 17,
                      color: tokens.secondary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: Text(
                        'Most Busy Times & Rush Hours',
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
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (data.busiestWindowLabel != '—')
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.secondaryTint,
                          borderRadius: AppRadius.pillBorder,
                        ),
                        child: Text(
                          'Peak ${data.busiestWindowLabel}',
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.secondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                        ),
                      ),
                    DashboardGraphRangeSelector(
                      keyPrefix: 'busy_range',
                      value: _range,
                      referenceNow: widget.snapshot.asOf,
                      onChanged: _onRangeChanged,
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              height: widget.matchDesktopHeight ? 186 : 168,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return MouseRegion(
                    onHover: hasData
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
                      onTapDown: hasData
                          ? (d) => _updateHoverIndex(
                              d.localPosition,
                              constraints.maxWidth,
                              buckets.length,
                            )
                          : null,
                      onHorizontalDragUpdate: hasData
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
                                  painter: _BusyHoursBarPainter(
                                    buckets: buckets,
                                    fromOrders: _fromOrders,
                                    fromMax: _fromMax,
                                    morphProgress: _morphCurve.value,
                                    maxOrders: maxOrders,
                                    peakIndex: peakIdx,
                                    hoveredIndex: activeIdx,
                                    peakColor: tokens.secondary,
                                    activeColor: tokens.primary,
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
                            _BusyHourTooltip(
                              bucket: buckets[activeIdx],
                              index: activeIdx,
                              totalCount: buckets.length,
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
                                  _range.preset == DashboardGraphPreset.today
                                      ? 'No bills settled yet today'
                                      : 'Rush-hour pattern fills in as bills settle',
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
            const SizedBox(height: AppSpacing.md),
            Divider(height: 1, color: tokens.border),
            const SizedBox(height: AppSpacing.sm + 4),
            LayoutBuilder(
              builder: (context, constraints) {
                final slots = data.serviceSlots;
                if (slots.isEmpty) return const SizedBox.shrink();
                if (constraints.maxWidth >= 520) {
                  return Row(
                    children: [
                      for (var i = 0; i < slots.length; i++) ...[
                        Expanded(child: _ServiceSlotChip(slot: slots[i])),
                        if (i < slots.length - 1) const SizedBox(width: 8),
                      ],
                    ],
                  );
                }
                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(child: _ServiceSlotChip(slot: slots[0])),
                        const SizedBox(width: 8),
                        Expanded(
                          child: slots.length > 1
                              ? _ServiceSlotChip(slot: slots[1])
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                    if (slots.length > 2) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: _ServiceSlotChip(slot: slots[2])),
                          const SizedBox(width: 8),
                          Expanded(
                            child: slots.length > 3
                                ? _ServiceSlotChip(slot: slots[3])
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

double _sampleBarLinear(List<double> values, double tNorm) {
  if (values.isEmpty) return 0.0;
  if (values.length == 1) return values.first;
  final pos = tNorm.clamp(0.0, 1.0) * (values.length - 1);
  final low = pos.floor();
  final high = pos.ceil();
  if (low == high) return values[low];
  return lerpDouble(values[low], values[high], pos - low) ?? values[low];
}

class _ServiceSlotChip extends StatelessWidget {
  const _ServiceSlotChip({required this.slot});

  final DashboardServiceSlot slot;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final bg = slot.isPeak
        ? tokens.secondaryTint
        : (tokens.isDark
              ? tokens.surfaceElevated.withValues(alpha: 0.45)
              : tokens.canvas);
    final accent = slot.isPeak ? tokens.secondary : tokens.textPrimary;

    return AnimatedContainer(
      duration: PgMotion.duration(context, PgMotion.fast),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: slot.isPeak
            ? Border.all(color: tokens.secondary.withValues(alpha: 0.45))
            : Border.all(color: Colors.transparent),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  slot.label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              PgAnimatedNumber(
                value: slot.sharePercent,
                formatter: (v) => '${v.round()}%',
                style: AppTextStyles.monoSmall.copyWith(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: slot.isPeak ? tokens.secondary : tokens.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            slot.timeRange,
            style: AppTextStyles.caption.copyWith(
              fontSize: 10,
              color: tokens.textMuted,
              fontFeatures: AppTextStyles.tabular,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _BusyHourTooltip extends StatelessWidget {
  const _BusyHourTooltip({
    required this.bucket,
    required this.index,
    required this.totalCount,
    required this.chartWidth,
    required this.currencySymbol,
  });

  final DashboardBusyHourBucket bucket;
  final int index;
  final int totalCount;
  final double chartWidth;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final alignRight = totalCount > 1 && index > (totalCount * 0.58);

    return Positioned(
      top: 4,
      left: alignRight ? null : 38,
      right: alignRight ? 10 : null,
      child: IgnorePointer(
        child: Container(
          constraints: BoxConstraints(maxWidth: math.min(196, chartWidth - 48)),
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
                bucket.axisLabel,
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.textPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${bucket.orderCount} ${bucket.orderCount == 1 ? 'order' : 'orders'} · ${PgFormatters.inrCompact(bucket.totalSales, symbol: currencySymbol)}',
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.secondary,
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

class _BusyHoursBarPainter extends CustomPainter {
  const _BusyHoursBarPainter({
    required this.buckets,
    required this.fromOrders,
    required this.fromMax,
    required this.morphProgress,
    required this.maxOrders,
    required this.peakIndex,
    required this.hoveredIndex,
    required this.peakColor,
    required this.activeColor,
    required this.quietColor,
    required this.gridColor,
    required this.labelColor,
  });

  final List<DashboardBusyHourBucket> buckets;
  final List<double> fromOrders;
  final double fromMax;
  final double morphProgress;
  final int maxOrders;
  final int? peakIndex;
  final int? hoveredIndex;
  final Color peakColor;
  final Color activeColor;
  final Color quietColor;
  final Color gridColor;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || buckets.isEmpty) return;

    const leftPad = 32.0;
    const rightPad = 8.0;
    const topPad = 12.0;
    const bottomPad = 24.0;
    final plotRect = Rect.fromLTRB(
      leftPad,
      topPad,
      math.max(leftPad + 1, size.width - rightPad),
      math.max(topPad + 1, size.height - bottomPad),
    );

    final targetMax = maxOrders <= 0 ? 4.0 : maxOrders.toDouble();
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
      final tickVal = (yMax * frac).round();
      final tp = TextPainter(
        text: TextSpan(
          text: '$tickVal',
          style: AppTextStyles.monoSmall.copyWith(
            color: labelColor,
            fontSize: 10,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: leftPad - 6);
      tp.paint(canvas, Offset(leftPad - 6 - tp.width, y - (tp.height / 2)));
    }

    final slotWidth = plotRect.width / buckets.length;
    final barWidth = (slotWidth * 0.62).clamp(6.0, 26.0);
    final stepInterval = plotRect.width < 320
        ? 4
        : (buckets.length > 12 ? 3 : 2);

    for (var i = 0; i < buckets.length; i++) {
      final b = buckets[i];
      final normX = buckets.length == 1 ? 0.0 : i / (buckets.length - 1);
      final staggerStart = normX * 0.25;
      final localT = ((t - staggerStart) / (1.0 - staggerStart)).clamp(
        0.0,
        1.0,
      );
      final prevOrders = _sampleBarLinear(fromOrders, normX);
      final animOrders =
          lerpDouble(prevOrders, b.orderCount.toDouble(), localT) ??
          b.orderCount.toDouble();

      final frac = (animOrders / yMax).clamp(0.0, 1.0);
      final barH = animOrders > 0.05
          ? math.max(6.0, frac * plotRect.height)
          : 4.0;
      final cx = plotRect.left + (i + 0.5) * slotWidth;
      final barRect = Rect.fromLTWH(
        cx - barWidth / 2,
        plotRect.bottom - barH,
        barWidth,
        barH,
      );

      final isPeak = peakIndex == i && b.orderCount > 0;
      final isHovered = hoveredIndex == i;
      Color fill;
      if (b.orderCount <= 0 && animOrders <= 0.05) {
        fill = quietColor;
      } else if (isPeak) {
        fill = peakColor;
      } else {
        final alpha = (0.38 + (frac * 0.52)).clamp(0.38, 0.90);
        fill = activeColor.withValues(alpha: isHovered ? 1.0 : alpha);
      }

      if (isHovered) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              cx - slotWidth * 0.44,
              plotRect.top,
              slotWidth * 0.88,
              plotRect.height,
            ),
            const Radius.circular(6),
          ),
          Paint()..color = activeColor.withValues(alpha: 0.07),
        );
      }

      canvas.drawRRect(
        RRect.fromRectAndCorners(
          barRect,
          topLeft: const Radius.circular(5),
          topRight: const Radius.circular(5),
          bottomLeft: const Radius.circular(2),
          bottomRight: const Radius.circular(2),
        ),
        Paint()..color = fill,
      );

      final showLabel = i == 0 || i == buckets.length - 1 || i % stepInterval == 0;
      if (showLabel) {
        final compactHour = b.shortLabel.replaceAll(' ', '');
        final tp = TextPainter(
          text: TextSpan(
            text: compactHour,
            style: AppTextStyles.monoSmall.copyWith(
              color: isPeak || isHovered ? peakColor : labelColor,
              fontSize: 9.5,
              fontWeight: isPeak || isHovered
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
        tp.paint(canvas, Offset(dx, plotRect.bottom + 7));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BusyHoursBarPainter oldDelegate) {
    return oldDelegate.buckets != buckets ||
        oldDelegate.morphProgress != morphProgress ||
        oldDelegate.maxOrders != maxOrders ||
        oldDelegate.peakIndex != peakIndex ||
        oldDelegate.hoveredIndex != hoveredIndex ||
        oldDelegate.peakColor != peakColor ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.quietColor != quietColor;
  }
}
