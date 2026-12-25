import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../reports_calculator.dart';

/// Next-generation 4-column Command Center KPI bento row featuring an animated
/// revenue sparkline, circular table occupancy donut ring, QR wait queue, and
/// live KDS prep/ready/overdue breakdown.
class DashboardKpiRow extends StatelessWidget {
  const DashboardKpiRow({
    super.key,
    required this.snapshot,
    required this.currencySymbol,
    required this.innerWidth,
    this.onTapSales,
    this.onTapTables,
    this.onTapDrafts,
    this.onTapKds,
  });

  final DashboardSnapshot snapshot;
  final String currencySymbol;
  final double innerWidth;
  final VoidCallback? onTapSales;
  final VoidCallback? onTapTables;
  final VoidCallback? onTapDrafts;
  final VoidCallback? onTapKds;

  @override
  Widget build(BuildContext context) {
    final cards = <Widget>[
      _NetSalesSparklineCard(
        snapshot: snapshot,
        currencySymbol: currencySymbol,
        onTap: onTapSales,
      ),
      _ActiveTablesRingCard(
        snapshot: snapshot,
        onTap: onTapTables,
      ),
      _DraftCartsQueueCard(
        snapshot: snapshot,
        onTap: onTapDrafts,
      ),
      _OpenKotsQueueCard(
        snapshot: snapshot,
        onTap: onTapKds,
      ),
    ];

    final gap = PgScreenMetrics.gridGapFor(innerWidth);
    if (innerWidth >= 1100) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              Expanded(child: cards[i]),
              if (i < cards.length - 1) SizedBox(width: gap),
            ],
          ],
        ),
      );
    }

    if (innerWidth >= 640) {
      return Column(
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: cards[0]),
                SizedBox(width: gap),
                Expanded(child: cards[1]),
              ],
            ),
          ),
          SizedBox(height: gap),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: cards[2]),
                SizedBox(width: gap),
                Expanded(child: cards[3]),
              ],
            ),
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

class _NetSalesSparklineCard extends StatelessWidget {
  const _NetSalesSparklineCard({
    required this.snapshot,
    required this.currencySymbol,
    this.onTap,
  });

  final DashboardSnapshot snapshot;
  final String currencySymbol;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final delta = snapshot.salesDeltaPercent;
    final hasDelta = delta != null;
    final isPositive = (delta ?? 0) >= 0;
    final deltaColor = !hasDelta
        ? tokens.textSecondary
        : (isPositive ? tokens.success : tokens.danger);
    final deltaLabel = !hasDelta
        ? 'First day tracking'
        : '${isPositive ? '↗ +' : '↘ '}${delta.toStringAsFixed(1)}% vs yesterday';

    final sparkValues = snapshot.hourlyBuckets
        .map((b) => b.totalSales)
        .toList(growable: false);

    return PgFadeSlideIn(
      index: 0,
      child: PgCard(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 132),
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
                          "Today's Net Sales",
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
                            value: snapshot.todayNetSales,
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
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: deltaColor.withValues(alpha: 0.14),
                            borderRadius: AppRadius.pillBorder,
                          ),
                          child: Text(
                            deltaLabel,
                            style: AppTextStyles.monoSmall.copyWith(
                              color: deltaColor,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  RepaintBoundary(
                    child: SizedBox(
                      width: 88,
                      height: 42,
                      child: CustomPaint(
                        painter: _MiniSparklinePainter(
                          values: sparkValues,
                          lineColor: tokens.chartPrimary,
                          baselineColor: tokens.hairlineBorder,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                '${snapshot.todaySettledBillsCount} settled bills • Avg ticket: ${PgFormatters.inr(snapshot.averageTicketValue, symbol: currencySymbol, trimZeroDecimals: true)}',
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
        ),
      ),
    );
  }
}

class _ActiveTablesRingCard extends StatelessWidget {
  const _ActiveTablesRingCard({required this.snapshot, this.onTap});

  final DashboardSnapshot snapshot;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reduced = PgMotion.reduced(context);

    return PgFadeSlideIn(
      index: 1,
      child: PgCard(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 132),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Active Tables',
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            PgAnimatedNumber(
                              value: snapshot.activeTables.toDouble(),
                              formatter: (v) => v.round().toString(),
                              style: AppTextStyles.monoLarge.copyWith(
                                color: tokens.textPrimary,
                                fontSize: 24,
                                fontFeatures: AppTextStyles.tabular,
                              ),
                            ),
                            Text(
                              ' / ${snapshot.totalTables}',
                              style: AppTextStyles.monoMedium.copyWith(
                                color: tokens.textSecondary,
                                fontFeatures: AppTextStyles.tabular,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        PgBadge(
                          label: '${snapshot.vacantTables} free',
                          tone: snapshot.vacantTables > 0
                              ? PgBadgeTone.success
                              : PgBadgeTone.warning,
                          monospace: true,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  RepaintBoundary(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: snapshot.occupancyRatio),
                      duration: reduced
                          ? Duration.zero
                          : PgMotion.medium,
                      curve: PgMotion.emphasizedDecelerate,
                      builder: (context, ratio, _) {
                        final pct = (ratio * 100).clamp(0, 100);
                        final pctText = pct == pct.roundToDouble()
                            ? '${pct.round()}%'
                            : '${pct.toStringAsFixed(1)}%';
                        return SizedBox(
                          width: 64,
                          height: 64,
                          child: CustomPaint(
                            painter: _OccupancyRingPainter(
                              ratio: ratio,
                              activeColor: tokens.primary,
                              trackColor: tokens.hairlineBorder,
                            ),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    pctText,
                                    style: AppTextStyles.monoSmall.copyWith(
                                      color: tokens.textPrimary,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: AppTextStyles.tabular,
                                    ),
                                  ),
                                  Text(
                                    'Occupied',
                                    style: AppTextStyles.caption.copyWith(
                                      color: tokens.textMuted,
                                      fontSize: 8.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                '${snapshot.diningTables} dining • ${snapshot.billingTables} billing • ${snapshot.vacantTables} free tables',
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
        ),
      ),
    );
  }
}

class _DraftCartsQueueCard extends StatelessWidget {
  const _DraftCartsQueueCard({required this.snapshot, this.onTap});

  final DashboardSnapshot snapshot;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final count = snapshot.pendingQrDraftsCount;
    final waitMins = snapshot.avgQrWaitMinutes;

    return PgFadeSlideIn(
      index: 2,
      child: PgCard(
        onTap: onTap,
        borderColor: count > 0
            ? tokens.primary.withValues(alpha: 0.72)
            : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 132),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Draft Carts Waiting',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: (count > 0 ? tokens.primary : tokens.secondary)
                          .withValues(alpha: 0.16),
                      borderRadius: AppRadius.controlBorder,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      LucideIcons.qrCode,
                      size: 16,
                      color: count > 0
                          ? tokens.primary
                          : tokens.secondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  PgAnimatedNumber(
                    value: count.toDouble(),
                    formatter: (v) {
                      final n = v.round();
                      return n > 0 ? '$n Pending' : '0 Waiting';
                    },
                    style: AppTextStyles.monoLarge.copyWith(
                      color: tokens.textPrimary,
                      fontSize: 22,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                  ),
                  PgBadge(
                    label: count > 0 ? '$count QR drafts' : 'Queue clear',
                    tone: count > 0 ? PgBadgeTone.brand : PgBadgeTone.neutral,
                    monospace: true,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                waitMins == null
                    ? 'No pending QR drafts'
                    : 'Avg verification wait: ${waitMins.toStringAsFixed(1)} min',
                style: AppTextStyles.caption.copyWith(
                  color: count > 0 ? tokens.primary : tokens.textMuted,
                  fontSize: 11.5,
                  fontFeatures: AppTextStyles.tabular,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OpenKotsQueueCard extends StatelessWidget {
  const _OpenKotsQueueCard({required this.snapshot, this.onTap});

  final DashboardSnapshot snapshot;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final openCount = snapshot.openKotsCount;

    return PgFadeSlideIn(
      index: 3,
      child: PgCard(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 132),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Open KOTs (Kitchen)',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: (snapshot.overdueCount > 0
                              ? tokens.danger
                              : tokens.primary)
                          .withValues(alpha: 0.16),
                      borderRadius: AppRadius.controlBorder,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      LucideIcons.chefHat,
                      size: 16,
                      color: snapshot.overdueCount > 0
                          ? tokens.danger
                          : tokens.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              PgAnimatedNumber(
                value: openCount.toDouble(),
                formatter: (v) => '${v.round()} Active',
                style: AppTextStyles.monoLarge.copyWith(
                  color: tokens.textPrimary,
                  fontSize: 22,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  _MiniStatusChip(
                    label: '${snapshot.prepCount} Prep',
                    color: tokens.info,
                    active: snapshot.prepCount > 0,
                  ),
                  _MiniStatusChip(
                    label: '${snapshot.readyCount} Ready',
                    color: tokens.primary,
                    active: snapshot.readyCount > 0,
                  ),
                  _MiniStatusChip(
                    label: '${snapshot.overdueCount} Overdue',
                    color: tokens.danger,
                    active: snapshot.overdueCount > 0,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                openCount == 0
                    ? 'Kitchen queue synced'
                    : 'Avg prep time: ${snapshot.avgPrepMinutes.toStringAsFixed(1)} min',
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
        ),
      ),
    );
  }
}

class _MiniStatusChip extends StatelessWidget {
  const _MiniStatusChip({
    required this.label,
    required this.color,
    required this.active,
  });

  final String label;
  final Color color;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final effectiveColor = active ? color : tokens.textMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: active
            ? color.withValues(alpha: tokens.isDark ? 0.18 : 0.11)
            : (tokens.isDark ? tokens.surfaceElevated : tokens.surfaceLowest),
        borderRadius: AppRadius.pillBorder,
      ),
      child: Text(
        label,
        style: AppTextStyles.monoSmall.copyWith(
          color: effectiveColor,
          fontSize: 10,
          fontWeight: FontWeight.w600,
          fontFeatures: AppTextStyles.tabular,
        ),
      ),
    );
  }
}

class _MiniSparklinePainter extends CustomPainter {
  const _MiniSparklinePainter({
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

    final maxVal = values.isEmpty
        ? 0.0
        : values.reduce((a, b) => a > b ? a : b);
    if (values.length < 2 || maxVal <= 0) {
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

    const padV = 4.0;
    final usableH = size.height - padV * 2;
    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = (i / (values.length - 1)) * size.width;
      final norm = (values[i] / maxVal).clamp(0.0, 1.0);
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

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          lineColor.withValues(alpha: 0.28),
          lineColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    final strokePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(linePath, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _MiniSparklinePainter oldDelegate) {
    return oldDelegate.values != values ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.baselineColor != baselineColor;
  }
}

class _OccupancyRingPainter extends CustomPainter {
  const _OccupancyRingPainter({
    required this.ratio,
    required this.activeColor,
    required this.trackColor,
  });

  final double ratio;
  final Color activeColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const stroke = 5.5;
    final radius = (math.min(size.width, size.height) - stroke) / 2;
    if (radius <= 0) return;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawCircle(center, radius, trackPaint);

    final clamped = ratio.clamp(0.0, 1.0);
    if (clamped > 0) {
      final arcPaint = Paint()
        ..color = activeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        math.pi * 2 * clamped,
        false,
        arcPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _OccupancyRingPainter oldDelegate) {
    return oldDelegate.ratio != ratio ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.trackColor != trackColor;
  }
}
