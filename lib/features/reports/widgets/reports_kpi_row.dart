import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../reports_calculator.dart';

/// 4 high-hierarchy Bento KPI cards for Executive Reports & P&L.
class ReportsKpiRow extends StatelessWidget {
  const ReportsKpiRow({
    super.key,
    required this.summary,
    required this.currencySymbol,
    required this.innerWidth,
    this.countedCash,
    this.onTapCashDrawer,
  });

  final ReportSummary summary;
  final String currencySymbol;
  final double innerWidth;
  final double? countedCash;
  final VoidCallback? onTapCashDrawer;

  @override
  Widget build(BuildContext context) {
    final cards = <Widget>[
      _NetProfitKpiCard(
        summary: summary,
        currencySymbol: currencySymbol,
      ),
      _SalesMomentumKpiCard(
        summary: summary,
        currencySymbol: currencySymbol,
      ),
      _TaxAovKpiCard(
        summary: summary,
        currencySymbol: currencySymbol,
      ),
      _CashDrawerKpiCard(
        summary: summary,
        currencySymbol: currencySymbol,
        countedCash: countedCash,
        onTap: onTapCashDrawer,
      ),
    ];

    final gap = PgScreenMetrics.gridGapFor(innerWidth);
    if (innerWidth >= 1180) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            Expanded(child: cards[i]),
            if (i < cards.length - 1) SizedBox(width: gap),
          ],
        ],
      );
    }

    if (innerWidth >= 680) {
      return Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: cards[0]),
              SizedBox(width: gap),
              Expanded(child: cards[1]),
            ],
          ),
          SizedBox(height: gap),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: cards[2]),
              SizedBox(width: gap),
              Expanded(child: cards[3]),
            ],
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < cards.length; i++) ...[
          cards[i],
          if (i < cards.length - 1) SizedBox(height: gap),
        ],
      ],
    );
  }
}

class _BentoKpiShell extends StatefulWidget {
  const _BentoKpiShell({
    required this.index,
    required this.child,
    this.onTap,
  });

  final int index;
  final Widget child;
  final VoidCallback? onTap;

  @override
  State<_BentoKpiShell> createState() => _BentoKpiShellState();
}

class _BentoKpiShellState extends State<_BentoKpiShell> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final animDuration = PgMotion.duration(context, PgMotion.fast);

    final card = AnimatedContainer(
      duration: animDuration,
      curve: PgMotion.standardEasing,
      constraints: const BoxConstraints(minHeight: 144),
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: tokens.surfaceDefault,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _hovered ? tokens.focusBorder : tokens.hairlineBorder,
        ),
        boxShadow: _hovered && tokens.isDark
            ? [
                BoxShadow(
                  color: tokens.focusBorder.withValues(alpha: 0.16),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: widget.child,
    );

    final interactive = widget.onTap == null
        ? card
        : Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              onTap: widget.onTap,
              borderRadius: BorderRadius.circular(16),
              child: card,
            ),
          );

    return PgFadeSlideIn(
      index: widget.index,
      child: MouseRegion(
        cursor: widget.onTap != null
            ? SystemMouseCursors.click
            : MouseCursor.defer,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: interactive,
      ),
    );
  }
}

class _NetProfitKpiCard extends StatelessWidget {
  const _NetProfitKpiCard({
    required this.summary,
    required this.currencySymbol,
  });

  final ReportSummary summary;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final margin = summary.profitMarginPercent;
    final isPositive = summary.netProfit >= 0;
    final pillColor = margin == null
        ? tokens.textSecondary
        : (isPositive ? tokens.neonCyan : tokens.dangerRed);
    final pillText = margin == null
        ? '— Margin'
        : '${margin.toStringAsFixed(1)}% Margin';
    final profitValues = summary.trendBuckets
        .map((b) => b.netProfit)
        .toList(growable: false);

    return _BentoKpiShell(
      index: 0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Net Profit (P&L)',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: PgAnimatedNumber(
                        value: summary.netProfit,
                        formatter: (v) => PgFormatters.inr(
                          v,
                          symbol: currencySymbol,
                          trimZeroDecimals: true,
                        ),
                        style: AppTextStyles.monoLarge.copyWith(
                          color: tokens.textPrimary,
                          fontSize: 24,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    _KpiPillBadge(
                      label: pillText,
                      color: pillColor,
                      filled: margin != null,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              RepaintBoundary(
                child: SizedBox(
                  width: 84,
                  height: 38,
                  child: CustomPaint(
                    painter: _CyanSparklinePainter(
                      values: profitValues,
                      lineColor: isPositive
                          ? tokens.neonCyan
                          : tokens.dangerRed,
                      baselineColor: tokens.hairlineBorder,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Net Sales ${PgFormatters.inrCompact(summary.netSales, symbol: currencySymbol)} • Expenses ${PgFormatters.inrCompact(summary.totalExpenses, symbol: currencySymbol)}',
            style: AppTextStyles.caption.copyWith(
              color: tokens.textMuted,
              fontSize: 11.5,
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

class _SalesMomentumKpiCard extends StatelessWidget {
  const _SalesMomentumKpiCard({
    required this.summary,
    required this.currencySymbol,
  });

  final ReportSummary summary;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final delta = summary.netSalesDeltaPercent;
    final isPositive = (delta ?? 0) >= 0;
    final pillColor = delta == null
        ? tokens.textSecondary
        : (isPositive ? tokens.neonCyan : tokens.dangerRed);
    final pillText = delta == null
        ? 'No prior baseline'
        : '${isPositive ? '+' : ''}${delta.toStringAsFixed(1)}% vs ${summary.previousPeriodLabel}';

    final salesValues = _recentBars(
      summary.trendBuckets.map((b) => b.netSales).toList(growable: false),
      maxBars: 10,
    );

    return _BentoKpiShell(
      index: 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Gross & Net Sales',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: PgAnimatedNumber(
                        value: summary.netSales,
                        formatter: (v) => PgFormatters.inr(
                          v,
                          symbol: currencySymbol,
                          trimZeroDecimals: true,
                        ),
                        style: AppTextStyles.monoLarge.copyWith(
                          color: tokens.textPrimary,
                          fontSize: 24,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    _KpiPillBadge(
                      label: pillText,
                      color: pillColor,
                      filled: delta != null,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              RepaintBoundary(
                child: SizedBox(
                  width: 84,
                  height: 38,
                  child: CustomPaint(
                    painter: _ApricotMiniBarsPainter(
                      values: salesValues,
                      barColor: tokens.electricApricot,
                      trackColor: tokens.hairlineBorder,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Gross ${PgFormatters.inrCompact(summary.grossSales, symbol: currencySymbol)} • Discounts ${PgFormatters.inrCompact(summary.totalDiscounts, symbol: currencySymbol)} • ${summary.voidedBillCount} Void',
            style: AppTextStyles.caption.copyWith(
              color: tokens.textMuted,
              fontSize: 11.5,
              fontFeatures: AppTextStyles.tabular,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  static List<double> _recentBars(List<double> raw, {int maxBars = 10}) {
    if (raw.isEmpty) return const [];
    if (raw.length <= maxBars) return raw;
    return raw.sublist(raw.length - maxBars);
  }
}

class _TaxAovKpiCard extends StatelessWidget {
  const _TaxAovKpiCard({
    required this.summary,
    required this.currencySymbol,
  });

  final ReportSummary summary;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    return _BentoKpiShell(
      index: 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'GST Tax & Avg Order',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(
                    LucideIcons.fileText,
                    size: 15,
                    color: tokens.cyberViolet,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: PgAnimatedNumber(
                  value: summary.totalTax,
                  formatter: (v) => PgFormatters.inr(
                    v,
                    symbol: currencySymbol,
                    trimZeroDecimals: true,
                  ),
                  style: AppTextStyles.monoLarge.copyWith(
                    color: tokens.textPrimary,
                    fontSize: 24,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: tokens.neonCyan.withValues(alpha: 0.10),
                  borderRadius: AppRadius.pillBorder,
                  border: Border.all(
                    color: tokens.neonCyan.withValues(alpha: 0.24),
                  ),
                ),
                child: Text(
                  'CGST ${PgFormatters.inrCompact(summary.totalCgst, symbol: currencySymbol)} • SGST ${PgFormatters.inrCompact(summary.totalSgst, symbol: currencySymbol)}',
                  style: AppTextStyles.monoSmall.copyWith(
                    color: tokens.textSecondary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'AOV ${PgFormatters.inr(summary.aov, symbol: currencySymbol, trimZeroDecimals: true)} • ${summary.channels.tableCount} Dine-In / ${summary.channels.directAndTakeawayCount} Direct',
            style: AppTextStyles.caption.copyWith(
              color: tokens.textMuted,
              fontSize: 11.5,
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

class _CashDrawerKpiCard extends StatelessWidget {
  const _CashDrawerKpiCard({
    required this.summary,
    required this.currencySymbol,
    this.countedCash,
    this.onTap,
  });

  final ReportSummary summary;
  final String currencySymbol;
  final double? countedCash;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final p = summary.paymentBreakdown;
    final expected = p.expectedCashInDrawer;
    final variance = countedCash == null ? 0.0 : countedCash! - expected;
    final hasVariance = countedCash != null && variance.abs() >= 0.01;
    final isNegativeExpected = expected < 0;

    final Color statusColor;
    final String statusLabel;
    if (isNegativeExpected || (hasVariance && variance < 0)) {
      statusColor = tokens.dangerRed;
      statusLabel = hasVariance
          ? 'Short ${PgFormatters.inr(variance.abs(), symbol: currencySymbol, trimZeroDecimals: true)}'
          : 'Check Count';
    } else if (hasVariance) {
      statusColor = tokens.amberWarn;
      statusLabel =
          'Over +${PgFormatters.inr(variance, symbol: currencySymbol, trimZeroDecimals: true)}';
    } else {
      statusColor = tokens.neonCyan;
      statusLabel = 'Balanced';
    }

    return _BentoKpiShell(
      index: 3,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Cash Drawer Reconciliation',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(
                    LucideIcons.calculator,
                    size: 15,
                    color: tokens.electricApricot,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: PgAnimatedNumber(
                  value: expected,
                  formatter: (v) => PgFormatters.inr(
                    v,
                    symbol: currencySymbol,
                    trimZeroDecimals: true,
                  ),
                  style: AppTextStyles.monoLarge.copyWith(
                    color: tokens.textPrimary,
                    fontSize: 24,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.14),
                      borderRadius: AppRadius.pillBorder,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: statusColor,
                            shape: BoxShape.circle,
                            boxShadow: tokens.isDark
                                ? [
                                    BoxShadow(
                                      color: statusColor.withValues(alpha: 0.65),
                                      blurRadius: 6,
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          statusLabel,
                          style: AppTextStyles.monoSmall.copyWith(
                            color: statusColor,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'Adjust',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.electricApricot,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Opening ${PgFormatters.inrCompact(p.openingFloat, symbol: currencySymbol)} • Cash In ${PgFormatters.inrCompact(p.cash, symbol: currencySymbol)} • Out ${PgFormatters.inrCompact(p.cashExpenses, symbol: currencySymbol)}',
            style: AppTextStyles.caption.copyWith(
              color: tokens.textMuted,
              fontSize: 11.5,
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

class _KpiPillBadge extends StatelessWidget {
  const _KpiPillBadge({
    required this.label,
    required this.color,
    required this.filled,
  });

  final String label;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: filled
            ? color.withValues(alpha: 0.14)
            : tokens.surfaceHigh,
        borderRadius: AppRadius.pillBorder,
      ),
      child: Text(
        label,
        style: AppTextStyles.monoSmall.copyWith(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          fontFeatures: AppTextStyles.tabular,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class _CyanSparklinePainter extends CustomPainter {
  const _CyanSparklinePainter({
    required this.values,
    required this.lineColor,
    required this.baselineColor,
  });

  final List<double> values;
  final Color lineColor;
  final Color baselineColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final hasActivity = values.any((v) => v != 0);
    if (values.length < 2 || !hasActivity) {
      final y = size.height * 0.78;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        Paint()
          ..color = baselineColor
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round,
      );
      return;
    }

    var minVal = values.reduce((a, b) => a < b ? a : b);
    var maxVal = values.reduce((a, b) => a > b ? a : b);
    if (minVal > 0) minVal = 0;
    if (maxVal < 0) maxVal = 0;
    final span = (maxVal - minVal).abs();
    final safeSpan = span <= 0 ? 1.0 : span;

    const padV = 4.0;
    final usableH = size.height - padV * 2;
    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = (i / (values.length - 1)) * size.width;
      final norm = ((values[i] - minVal) / safeSpan).clamp(0.0, 1.0);
      final y = size.height - padV - (norm * usableH);
      points.add(Offset(x, y));
    }

    final linePath = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final midX = (p0.dx + p1.dx) / 2;
      linePath.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }

    final fillPath = Path.from(linePath)
      ..lineTo(points.last.dx, size.height)
      ..lineTo(points.first.dx, size.height)
      ..close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            lineColor.withValues(alpha: 0.28),
            lineColor.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );

    canvas.drawPath(
      linePath,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _CyanSparklinePainter oldDelegate) {
    return oldDelegate.values != values ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.baselineColor != baselineColor;
  }
}

class _ApricotMiniBarsPainter extends CustomPainter {
  const _ApricotMiniBarsPainter({
    required this.values,
    required this.barColor,
    required this.trackColor,
  });

  final List<double> values;
  final Color barColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final maxVal = values.isEmpty
        ? 0.0
        : values.reduce((a, b) => a > b ? a : b);
    final barCount = values.isEmpty ? 8 : values.length;
    final slotWidth = size.width / barCount;
    final barWidth = math.max(3.0, math.min(6.0, slotWidth * 0.62));

    for (var i = 0; i < barCount; i++) {
      final v = values.isEmpty ? 0.0 : values[i];
      final ratio = maxVal <= 0 ? 0.0 : (v / maxVal).clamp(0.0, 1.0);
      final h = maxVal <= 0
          ? 3.5
          : math.max(3.5, ratio * (size.height - 2));
      final left = (i * slotWidth) + (slotWidth - barWidth) / 2;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, size.height - h, barWidth, h),
        const Radius.circular(2),
      );
      canvas.drawRRect(
        rect,
        Paint()
          ..color = maxVal <= 0 || v <= 0
              ? trackColor.withValues(alpha: 0.75)
              : barColor.withValues(alpha: 0.35 + (ratio * 0.65)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ApricotMiniBarsPainter oldDelegate) {
    return oldDelegate.values != values ||
        oldDelegate.barColor != barColor ||
        oldDelegate.trackColor != trackColor;
  }
}
