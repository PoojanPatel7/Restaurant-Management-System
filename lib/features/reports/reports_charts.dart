import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import 'reports_calculator.dart';

/// Unified 65%-width interactive chart rendering Base Expense Bars (Cyber Violet)
/// aligned with Net Sales (Electric Apricot) and Net Profit (Neon Cyan) curves.
class RevenueProfitTrendChart extends StatefulWidget {
  const RevenueProfitTrendChart({
    super.key,
    required this.summary,
    required this.currencySymbol,
  });

  final ReportSummary summary;
  final String currencySymbol;

  @override
  State<RevenueProfitTrendChart> createState() =>
      _RevenueProfitTrendChartState();
}

class _RevenueProfitTrendChartState extends State<RevenueProfitTrendChart> {
  int? _hoveredIndex;

  void _updateHoverIndex(Offset localPosition, double width, int count) {
    if (count < 1) return;
    if (count == 1) {
      if (_hoveredIndex != 0) setState(() => _hoveredIndex = 0);
      return;
    }
    const leftPad = 56.0;
    const rightPad = 20.0;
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
    final buckets = widget.summary.trendBuckets;
    final hasActivity = buckets.any(
      (b) => b.netSales > 0 || b.expenses > 0 || b.billCount > 0,
    );
    final activeIdx =
        _hoveredIndex != null && _hoveredIndex! < buckets.length
            ? _hoveredIndex
            : null;
    final c = widget.currencySymbol;

    return RepaintBoundary(
      child: PgFadeSlideIn(
        beginOffset: const Offset(0, 10),
        child: Container(
          constraints: const BoxConstraints(minHeight: 332),
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: tokens.surfaceDefault,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.hairlineBorder),
          ),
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
                        size: 17,
                        color: tokens.chartPrimary,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Flexible(
                        child: Text(
                          'Revenue, Profit & Expense Trend',
                          style: AppTextStyles.h3.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.xs,
                    children: [
                      _TrendLegendItem(
                        color: tokens.chartPrimary,
                        label:
                            'Net Sales (${PgFormatters.inrCompact(widget.summary.netSales, symbol: c)})',
                      ),
                      _TrendLegendItem(
                        color: tokens.chartSecondary,
                        label:
                            'Net Profit (${PgFormatters.inrCompact(widget.summary.netProfit, symbol: c)})',
                      ),
                      _TrendLegendItem(
                        color: tokens.chartDanger,
                        isSquare: true,
                        label:
                            'Expenses (${PgFormatters.inrCompact(widget.summary.totalExpenses, symbol: c)})',
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Divider(color: tokens.hairlineBorder, height: 1),
              const SizedBox(height: AppSpacing.md),
              SizedBox(
                height: 236,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return MouseRegion(
                      onHover: hasActivity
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
                        onTapDown: hasActivity
                            ? (d) => _updateHoverIndex(
                                d.localPosition,
                                constraints.maxWidth,
                                buckets.length,
                              )
                            : null,
                        onHorizontalDragUpdate: hasActivity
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
                                  painter: _PnlTrendPainter(
                                    buckets: buckets,
                                    currencySymbol: c,
                                    salesColor: tokens.chartPrimary,
                                    profitColor: tokens.chartSecondary,
                                    expenseColor: tokens.chartDanger,
                                    gridColor: tokens.hairlineBorder,
                                    labelColor: tokens.textMuted,
                                    hoveredIndex: activeIdx,
                                    hasActivity: hasActivity,
                                  ),
                                ),
                              ),
                            ),
                            if (hasActivity && activeIdx != null)
                              _TrendTooltipCard(
                                bucket: buckets[activeIdx],
                                index: activeIdx,
                                totalCount: buckets.length,
                                chartWidth: constraints.maxWidth,
                                currencySymbol: c,
                              ),
                            if (!hasActivity)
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
                                  child: Text(
                                    'No transactions recorded in this period yet',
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
      ),
    );
  }
}

class _TrendLegendItem extends StatelessWidget {
  const _TrendLegendItem({
    required this.color,
    required this.label,
    this.isSquare = false,
  });

  final Color color;
  final String label;
  final bool isSquare;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            shape: isSquare ? BoxShape.rectangle : BoxShape.circle,
            borderRadius: isSquare ? BorderRadius.circular(2) : null,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: AppTextStyles.caption.copyWith(
            color: tokens.textSecondary,
            fontSize: 11.5,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
      ],
    );
  }
}

class _TrendTooltipCard extends StatelessWidget {
  const _TrendTooltipCard({
    required this.bucket,
    required this.index,
    required this.totalCount,
    required this.chartWidth,
    required this.currencySymbol,
  });

  final PnlTrendBucket bucket;
  final int index;
  final int totalCount;
  final double chartWidth;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final alignRight = totalCount > 1 && index > (totalCount * 0.58);

    return Positioned(
      top: 6,
      left: alignRight ? null : 64,
      right: alignRight ? 20 : null,
      child: IgnorePointer(
        child: Container(
          constraints: BoxConstraints(
            maxWidth: math.min(230, chartWidth - 76),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: tokens.surfaceLow.withValues(alpha: 0.96),
            borderRadius: AppRadius.controlBorder,
            border: Border.all(color: tokens.focusBorder),
            boxShadow: [
              BoxShadow(
                color: (tokens.isDark
                        ? AppColors.darkCanvas
                        : AppColors.lightTextPrimary)
                    .withValues(alpha: tokens.isDark ? 0.30 : 0.10),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${bucket.label} • ${bucket.billCount} bill${bucket.billCount == 1 ? '' : 's'}',
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.textPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '• Net Sales: ${PgFormatters.inr(bucket.netSales, symbol: currencySymbol, trimZeroDecimals: true)}',
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.chartPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
              Text(
                '• Profit: ${PgFormatters.inr(bucket.netProfit, symbol: currencySymbol, trimZeroDecimals: true)}',
                style: AppTextStyles.monoSmall.copyWith(
                  color: bucket.netProfit >= 0
                      ? tokens.chartSecondary
                      : tokens.danger,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
              Text(
                '• Exp: ${PgFormatters.inr(bucket.expenses, symbol: currencySymbol, trimZeroDecimals: true)}',
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.chartDanger,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PnlTrendPainter extends CustomPainter {
  const _PnlTrendPainter({
    required this.buckets,
    required this.currencySymbol,
    required this.salesColor,
    required this.profitColor,
    required this.expenseColor,
    required this.gridColor,
    required this.labelColor,
    required this.hasActivity,
    this.hoveredIndex,
  });

  final List<PnlTrendBucket> buckets;
  final String currencySymbol;
  final Color salesColor;
  final Color profitColor;
  final Color expenseColor;
  final Color gridColor;
  final Color labelColor;
  final bool hasActivity;
  final int? hoveredIndex;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || buckets.isEmpty) return;

    const leftPad = 56.0;
    const rightPad = 20.0;
    const topPad = 14.0;
    const bottomPad = 26.0;

    final plotRect = Rect.fromLTRB(
      leftPad,
      topPad,
      math.max(leftPad + 1, size.width - rightPad),
      math.max(topPad + 1, size.height - bottomPad),
    );

    double rawMax = 0.0;
    double rawMin = 0.0;
    for (final b in buckets) {
      rawMax = math.max(rawMax, math.max(b.netSales, b.expenses));
      rawMax = math.max(rawMax, b.netProfit);
      rawMin = math.min(rawMin, b.netProfit);
    }

    final maxVal = !hasActivity ? 1000.0 : math.max(100.0, rawMax * 1.15);
    final minVal = !hasActivity ? 0.0 : (rawMin < 0 ? rawMin * 1.15 : 0.0);
    final span = math.max(1.0, maxVal - minVal);

    double yForValue(double val) {
      final norm = ((val - minVal) / span).clamp(0.0, 1.0);
      return plotRect.bottom - (norm * plotRect.height);
    }

    final zeroY = yForValue(0.0);

    // Subtle horizontal dashed gridlines + Y-axis labels.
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

      final tickVal = !hasActivity ? 0.0 : minVal + (span * frac);
      final yText = TextPainter(
        text: TextSpan(
          text: PgFormatters.inrCompact(tickVal, symbol: currencySymbol),
          style: AppTextStyles.monoSmall.copyWith(
            color: labelColor,
            fontSize: 10.5,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: leftPad - 8);
      yText.paint(
        canvas,
        Offset(leftPad - 8 - yText.width, y - (yText.height / 2)),
      );
    }

    double xForIndex(int i) {
      if (buckets.length == 1) return plotRect.center.dx;
      return plotRect.left + (i / (buckets.length - 1)) * plotRect.width;
    }

    // X-axis labels.
    final stepInterval = buckets.length > 10
        ? (buckets.length / 5).ceil()
        : (buckets.length > 6 ? 2 : 1);
    for (var i = 0; i < buckets.length; i++) {
      final isEdge = i == 0 || i == buckets.length - 1;
      if (!isEdge && i % stepInterval != 0) continue;
      final x = xForIndex(i);
      final xText = TextPainter(
        text: TextSpan(
          text: buckets[i].shortLabel,
          style: AppTextStyles.monoSmall.copyWith(
            color: labelColor,
            fontSize: 10.5,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = (x - (xText.width / 2))
          .clamp(
            plotRect.left - 10,
            math.max(plotRect.left, size.width - xText.width - 2.0),
          )
          .toDouble();
      xText.paint(canvas, Offset(dx, plotRect.bottom + 7));
    }

    // 1. Base Expense Bars (Cyber Violet).
    if (hasActivity) {
      final slotW = buckets.length <= 1
          ? 24.0
          : plotRect.width / (buckets.length - 1);
      final barW = math.max(5.0, math.min(18.0, slotW * 0.44));
      final fillPaint = Paint()
        ..color = expenseColor.withValues(alpha: 0.35);
      final topBorderPaint = Paint()
        ..color = expenseColor.withValues(alpha: 0.72)
        ..strokeWidth = 1.5;

      for (var i = 0; i < buckets.length; i++) {
        final exp = buckets[i].expenses;
        if (exp <= 0) continue;
        final cx = xForIndex(i);
        final topY = yForValue(exp);
        final barH = (zeroY - topY).clamp(2.0, plotRect.height);
        final rect = Rect.fromLTWH(cx - (barW / 2), zeroY - barH, barW, barH);
        final rrect = RRect.fromRectAndCorners(
          rect,
          topLeft: const Radius.circular(3),
          topRight: const Radius.circular(3),
        );
        canvas.drawRRect(rrect, fillPaint);
        canvas.drawLine(
          Offset(rect.left + 1, rect.top),
          Offset(rect.right - 1, rect.top),
          topBorderPaint,
        );
      }
    }

    List<Offset> mapSeries(double Function(PnlTrendBucket) selector) {
      return [
        for (var i = 0; i < buckets.length; i++)
          Offset(
            xForIndex(i),
            !hasActivity ? plotRect.bottom - 2 : yForValue(selector(buckets[i])),
          ),
      ];
    }

    void drawSmoothCurve(
      List<Offset> pts,
      Color color, {
      required double topAlpha,
      required double strokeWidth,
    }) {
      if (pts.isEmpty) return;
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 0; i < pts.length - 1; i++) {
        final p0 = pts[i];
        final p1 = pts[i + 1];
        final midX = (p0.dx + p1.dx) / 2;
        path.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
      }

      if (hasActivity && pts.length > 1) {
        final area = Path.from(path)
          ..lineTo(pts.last.dx, zeroY)
          ..lineTo(pts.first.dx, zeroY)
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

    final salesPts = mapSeries((b) => b.netSales);
    final profitPts = mapSeries((b) => b.netProfit);

    // 2. Net Profit Curve (Neon Cyan).
    drawSmoothCurve(
      profitPts,
      profitColor,
      topAlpha: 0.16,
      strokeWidth: 2.2,
    );

    // 3. Net Sales Curve (Electric Apricot).
    drawSmoothCurve(
      salesPts,
      salesColor,
      topAlpha: 0.22,
      strokeWidth: 2.5,
    );

    // Interactive hairline + active Apricot & Cyan rings.
    if (hasActivity &&
        hoveredIndex != null &&
        hoveredIndex! >= 0 &&
        hoveredIndex! < buckets.length) {
      final idx = hoveredIndex!;
      final sp = salesPts[idx];
      final pp = profitPts[idx];

      canvas.drawLine(
        Offset(sp.dx, plotRect.top),
        Offset(sp.dx, plotRect.bottom),
        Paint()
          ..color = labelColor.withValues(alpha: 0.65)
          ..strokeWidth = 1.0,
      );

      for (final pair in [(sp, salesColor), (pp, profitColor)]) {
        final pt = pair.$1;
        final col = pair.$2;
        canvas.drawCircle(
          pt,
          6.5,
          Paint()..color = col.withValues(alpha: 0.24),
        );
        canvas.drawCircle(
          pt,
          4.0,
          Paint()
            ..color = col
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0,
        );
        canvas.drawCircle(pt, 2.2, Paint()..color = AppColors.lightSurfaceCard);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PnlTrendPainter oldDelegate) {
    return oldDelegate.buckets != buckets ||
        oldDelegate.currencySymbol != currencySymbol ||
        oldDelegate.salesColor != salesColor ||
        oldDelegate.profitColor != profitColor ||
        oldDelegate.expenseColor != expenseColor ||
        oldDelegate.hoveredIndex != hoveredIndex ||
        oldDelegate.hasActivity != hasActivity;
  }
}

/// Unified 35%-width panel combining Sales Channels Donut Ring & Payment Modes Bar.
class ChannelPaymentMixCard extends StatelessWidget {
  const ChannelPaymentMixCard({
    super.key,
    required this.channels,
    required this.breakdown,
    this.currencySymbol = '₹',
  });

  final ChannelBreakdown channels;
  final PaymentBreakdown breakdown;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final channelTotal = channels.grandTotal;
    final paymentTotal = breakdown.totalCollected;

    final channelItems = <_MixSegment>[
      _MixSegment(
        label: 'Dine-In',
        count: channels.tableCount,
        amount: channels.tableTotal,
        sharePercent: channels.tableSharePercent,
        color: tokens.chartPrimary,
      ),
      _MixSegment(
        label: 'Direct',
        count: channels.directCounterCount,
        amount: channels.directCounterTotal,
        sharePercent: channels.directCounterSharePercent,
        color: tokens.chartSecondary,
      ),
      _MixSegment(
        label: 'Takeaway',
        count: channels.takeawayCount,
        amount: channels.takeawayTotal,
        sharePercent: channels.takeawaySharePercent,
        color: tokens.chartTertiary,
      ),
    ];

    final paymentItems = <_MixSegment>[
      _MixSegment(
        label: 'UPI',
        count: breakdown.upiBillCount,
        amount: breakdown.upi,
        sharePercent: breakdown.upiSharePercent,
        color: tokens.chartPrimary,
      ),
      _MixSegment(
        label: 'Cash',
        count: breakdown.cashBillCount,
        amount: breakdown.cash,
        sharePercent: breakdown.cashSharePercent,
        color: tokens.chartSecondary,
      ),
      _MixSegment(
        label: 'Card',
        count: breakdown.cardBillCount,
        amount: breakdown.card,
        sharePercent: breakdown.cardSharePercent,
        color: tokens.chartTertiary,
      ),
    ];

    final activePayments =
        paymentItems.where((p) => p.amount > 0).toList(growable: false);

    return RepaintBoundary(
      child: PgFadeSlideIn(
        beginOffset: const Offset(0, 10),
        child: Container(
          constraints: const BoxConstraints(minHeight: 332),
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: tokens.surfaceDefault,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.hairlineBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        LucideIcons.pieChart,
                        size: 17,
                        color: tokens.primary,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          'Channel & Payment Mix',
                          style: AppTextStyles.h3.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Divider(color: tokens.hairlineBorder, height: 1),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'Sales Channels',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      RepaintBoundary(
                        child: SizedBox(
                          width: 132,
                          height: 132,
                          child: CustomPaint(
                            painter: _ChannelDonutPainter(
                              segments: channelItems,
                              total: channelTotal,
                              emptyRingColor: tokens.hairlineBorder,
                            ),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    channelTotal <= 0
                                        ? '${currencySymbol}0'
                                        : PgFormatters.inrCompact(
                                            channelTotal,
                                            symbol: currencySymbol,
                                          ),
                                    style: AppTextStyles.monoMedium.copyWith(
                                      color: tokens.textPrimary,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: AppTextStyles.tabular,
                                    ),
                                  ),
                                  Text(
                                    'Total',
                                    style: AppTextStyles.caption.copyWith(
                                      color: tokens.textMuted,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < channelItems.length; i++) ...[
                              _ChannelLegendRow(
                                item: channelItems[i],
                                currencySymbol: currencySymbol,
                              ),
                              if (i < channelItems.length - 1)
                                const SizedBox(height: AppSpacing.sm),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(
                        'Payment Modes',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      if (breakdown.splitBillCount > 0)
                        PgBadge(
                          label: '${breakdown.splitBillCount} split',
                          tone: PgBadgeTone.warning,
                          monospace: true,
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Container(
                    height: 10,
                    decoration: BoxDecoration(
                      color: tokens.surfaceHigh,
                      borderRadius: AppRadius.pillBorder,
                    ),
                    child: ClipRRect(
                      borderRadius: AppRadius.pillBorder,
                      child: paymentTotal <= 0 || activePayments.isEmpty
                          ? ColoredBox(color: tokens.hairlineBorder)
                          : Row(
                              children: [
                                for (var i = 0;
                                    i < activePayments.length;
                                    i++) ...[
                                  Expanded(
                                    flex: ((activePayments[i].amount /
                                                paymentTotal) *
                                            1000)
                                        .round()
                                        .clamp(1, 1000),
                                    child: ColoredBox(
                                      color: activePayments[i].color,
                                    ),
                                  ),
                                  if (i < activePayments.length - 1)
                                    SizedBox(
                                      width: 2,
                                      child: ColoredBox(
                                        color: tokens.surfaceDefault,
                                      ),
                                    ),
                                ],
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final p in paymentItems)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: p.color,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '${p.label}: ${PgFormatters.inrCompact(p.amount, symbol: currencySymbol)} (${p.sharePercent.toStringAsFixed(0)}%) · ${p.count} bill${p.count == 1 ? '' : 's'}',
                              style: AppTextStyles.monoSmall.copyWith(
                                color: tokens.textSecondary,
                                fontSize: 11,
                                fontFeatures: AppTextStyles.tabular,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MixSegment {
  const _MixSegment({
    required this.label,
    required this.count,
    required this.amount,
    required this.sharePercent,
    required this.color,
  });

  final String label;
  final int count;
  final double amount;
  final double sharePercent;
  final Color color;
}

class _ChannelLegendRow extends StatelessWidget {
  const _ChannelLegendRow({
    required this.item,
    required this.currencySymbol,
  });

  final _MixSegment item;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Tooltip(
      message:
          '${item.label}: ${PgFormatters.inr(item.amount, symbol: currencySymbol)} (${item.count} bill${item.count == 1 ? '' : 's'})',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: item.color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  item.label,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: tokens.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                '${item.sharePercent.toStringAsFixed(0)}%',
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.textPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 14),
            child: Text(
              '${PgFormatters.inr(item.amount, symbol: currencySymbol, trimZeroDecimals: true)} • ${item.count} bill${item.count == 1 ? '' : 's'}',
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.textMuted,
                fontSize: 10.5,
                fontFeatures: AppTextStyles.tabular,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _ChannelDonutPainter extends CustomPainter {
  const _ChannelDonutPainter({
    required this.segments,
    required this.total,
    required this.emptyRingColor,
  });

  final List<_MixSegment> segments;
  final double total;
  final Color emptyRingColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const stroke = 14.0;
    final radius = (math.min(size.width, size.height) - stroke) / 2;
    if (radius <= 0) return;

    final active = segments.where((s) => s.amount > 0).toList(growable: false);
    if (total <= 0 || active.isEmpty) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = emptyRingColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke,
      );
      return;
    }

    final gapRadians = active.length > 1 ? 0.06 : 0.0;
    final availableSweep = (math.pi * 2) - (gapRadians * active.length);
    var startAngle = -math.pi / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    for (final seg in active) {
      final sweep = (seg.amount / total) * availableSweep;
      canvas.drawArc(
        rect,
        startAngle,
        sweep,
        false,
        Paint()
          ..color = seg.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.butt,
      );
      startAngle += sweep + gapRadians;
    }
  }

  @override
  bool shouldRepaint(covariant _ChannelDonutPainter oldDelegate) {
    return oldDelegate.segments != segments ||
        oldDelegate.total != total ||
        oldDelegate.emptyRingColor != emptyRingColor;
  }
}
