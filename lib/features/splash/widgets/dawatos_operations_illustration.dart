import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../dawatos_splash_colors.dart';

/// Clean, minimally styled, richly animated architectural illustration of
/// DAWATOS restaurant operations: counter POS, kitchen pass, staff member with
/// tablet, QR-enabled tables, LAN telemetry pulses, and floating status pills.
class DawatosOperationsIllustration extends StatefulWidget {
  const DawatosOperationsIllustration({
    super.key,
    required this.palette,
    this.entranceProgress = 1.0,
    this.storyProgress = 1.0,
  });

  final DawatosSplashColors palette;

  /// Initial scene assembly progression (`0.0` to `1.0`).
  final double entranceProgress;

  /// Continuous 5-second workflow choreography (`0.0` to `1.0`).
  final double storyProgress;

  @override
  State<DawatosOperationsIllustration> createState() =>
      _DawatosOperationsIllustrationState();
}

class _DawatosOperationsIllustrationState
    extends State<DawatosOperationsIllustration>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ambientCtrl;
  bool _ambientRunning = false;

  @override
  void initState() {
    super.initState();
    _ambientCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4000),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shouldAnimate = PgMotion.shouldAnimateAmbient(context);
    if (shouldAnimate && !_ambientRunning) {
      _ambientRunning = true;
      _ambientCtrl.repeat();
    } else if (!shouldAnimate && _ambientRunning) {
      _ambientRunning = false;
      _ambientCtrl.stop();
    }
  }

  @override
  void dispose() {
    _ambientCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    return Semantics(
      label:
          'Animated restaurant floor illustration showing a modern POS counter, dining tables with QR stands, a staff member with tablet, and order status indicators',
      image: true,
      child: Container(
        decoration: BoxDecoration(
          color: palette.stageSurface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: palette.border),
          boxShadow: [
            BoxShadow(
              color: palette.shadowColor,
              blurRadius: palette.isDark ? 36 : 28,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: AspectRatio(
          aspectRatio: 720 / 520,
          child: AnimatedBuilder(
            animation: _ambientCtrl,
            builder: (context, _) {
              return CustomPaint(
                painter: _MinimalOperationsPainter(
                  palette: palette,
                  entrance: widget.entranceProgress.clamp(0.0, 1.0),
                  story: widget.storyProgress.clamp(0.0, 1.0),
                  pulse: _ambientRunning ? _ambientCtrl.value : 0.35,
                  ambientEnabled: _ambientRunning,
                ),
                size: Size.infinite,
              );
            },
          ),
        ),
      ),
    );
  }
}

enum _CalloutIconKind { qr, prep, ready, paid }

class _MinimalOperationsPainter extends CustomPainter {
  const _MinimalOperationsPainter({
    required this.palette,
    required this.entrance,
    required this.story,
    required this.pulse,
    required this.ambientEnabled,
  });

  final DawatosSplashColors palette;
  final double entrance;
  final double story;
  final double pulse;
  final bool ambientEnabled;

  static const double _designW = 720.0;
  static const double _designH = 520.0;

  double _seg(
    double value,
    double start,
    double end, [
    Curve curve = Curves.easeOutCubic,
  ]) {
    if (value >= end) return 1.0;
    if (value <= start) return 0.0;
    return curve.transform((value - start) / (end - start));
  }

  double _bell(double value, double start, double end) {
    if (value <= start || value >= end) return 0.0;
    return math.sin(((value - start) / (end - start)) * math.pi);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final scale = math.min(size.width / _designW, size.height / _designH);
    final dx = (size.width - (_designW * scale)) * 0.5;
    final dy = (size.height - (_designH * scale)) * 0.5;

    canvas.save();
    canvas.translate(dx, dy);
    canvas.scale(scale, scale);

    final bgT = _seg(entrance, 0.0, 0.45);
    final zoneT = _seg(entrance, 0.10, 0.60);
    final counterT = _seg(entrance, 0.10, 0.64, PgMotion.emphasizedDecelerate);
    final t1 = _seg(entrance, 0.22, 0.68, PgMotion.emphasizedDecelerate);
    final t2 = _seg(entrance, 0.30, 0.78, PgMotion.emphasizedDecelerate);
    final t3 = _seg(entrance, 0.38, 0.86, PgMotion.emphasizedDecelerate);
    final staffT = _seg(entrance, 0.32, 0.88, PgMotion.emphasizedDecelerate);

    _drawArchitecturalBackdrop(canvas, bgT, zoneT);
    _drawLanWaves(canvas, math.max(t1, story));
    _drawCounterAndPos(canvas, counterT);
    _drawTables(canvas, t1, t2, t3);
    _drawStaffFigure(canvas, staffT);
    _drawFlowPackets(canvas);
    _drawMinimalCallouts(canvas);

    canvas.restore();
  }

  void _drawArchitecturalBackdrop(Canvas canvas, double t, double zoneT) {
    if (t <= 0) return;

    // Gentle breathing ambient hub light behind POS & floor center.
    final breathe = ambientEnabled
        ? 1.0 + 0.06 * math.sin(pulse * 2 * math.pi)
        : 1.0;
    final hubCenter = const Offset(230, 175);
    canvas.drawCircle(
      hubCenter,
      330 * breathe,
      Paint()
        ..shader = RadialGradient(
          colors: [
            palette.primarySoft.withValues(
              alpha: (palette.isDark ? 0.30 : 0.68) * t,
            ),
            palette.stageSurface.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: hubCenter, radius: 330 * breathe)),
    );

    // Sparse, calm architectural floor lines (wide spacing so scene breathes).
    final linePaint = Paint()
      ..color = palette.gridLine.withValues(
        alpha: (palette.isDark ? 0.34 : 0.52) * t,
      )
      ..strokeWidth = 1.0;

    for (double x = 80; x <= 640; x += 80) {
      final half = 215.0 * t;
      canvas.drawLine(
        Offset(x, 260 - half),
        Offset(x, 260 + half),
        linePaint,
      );
    }
    for (double y = 90; y <= 450; y += 90) {
      final half = 310.0 * t;
      canvas.drawLine(
        Offset(360 - half, y),
        Offset(360 + half, y),
        linePaint,
      );
    }

    // Subtle dining room architectural zone frame.
    final zoneRRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(44, 214, 632, 264),
      const Radius.circular(16),
    );
    canvas.drawRRect(
      zoneRRect,
      Paint()
        ..color = palette.surfaceBlueGray.withValues(
          alpha: (palette.isDark ? 0.22 : 0.38) * zoneT,
        ),
    );
    if (zoneT > 0) {
      final path = Path()..addRRect(zoneRRect);
      for (final metric in path.computeMetrics()) {
        canvas.drawPath(
          metric.extractPath(0.0, metric.length * zoneT),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.1
            ..color = palette.border.withValues(alpha: 0.72 * zoneT),
        );
      }
    }
  }

  void _drawLanWaves(Canvas canvas, double t) {
    if (t <= 0) return;
    const origin = Offset(196, 134);

    for (var i = 0; i < 3; i++) {
      final baseR = 138.0 + i * 96.0;
      final phase = (pulse + i * 0.33) % 1.0;
      final wave = 0.45 + 0.55 * math.sin(phase * 2 * math.pi);
      final syncBoost = _bell(story, 0.74, 0.96) * 0.14;
      final alpha = ((0.14 - i * 0.025) * wave + syncBoost) * t;
      canvas.drawArc(
        Rect.fromCircle(center: origin, radius: baseR),
        -0.16,
        1.48,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.35
          ..color = (syncBoost > 0.02 ? palette.info : palette.primary)
              .withValues(alpha: alpha.clamp(0.0, 0.30)),
      );
    }
  }

  void _drawCounterAndPos(Canvas canvas, double t) {
    if (t <= 0) return;

    canvas.save();
    canvas.translate(0, (1 - t) * 14);

    // Shadow.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(56, 166, 304, 72),
        const Radius.circular(14),
      ),
      Paint()
        ..color = palette.shadowColor.withValues(
          alpha: (palette.isDark ? 0.45 : 0.14) * t,
        ),
    );

    // Navy counter base.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(52, 162, 304, 68),
        const Radius.circular(12),
      ),
      Paint()..color = palette.navyDeep.withValues(alpha: t),
    );

    final slatPaint = Paint()
      ..color = palette.navyMid.withValues(alpha: 0.75 * t)
      ..strokeWidth = 1.5;
    for (double x = 72; x < 342; x += 18) {
      canvas.drawLine(Offset(x, 178), Offset(x, 224), slatPaint);
    }

    // Crisp countertop slab.
    final topSlab = RRect.fromRectAndRadius(
      const Rect.fromLTWH(46, 152, 316, 20),
      const Radius.circular(8),
    );
    canvas.drawRRect(
      topSlab,
      Paint()
        ..color = (palette.isDark ? palette.stageElevated : Colors.white)
            .withValues(alpha: t),
    );
    canvas.drawRRect(
      topSlab,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = palette.borderStrong.withValues(alpha: 0.85 * t),
    );

    // Restrained orange hospitality accent trim.
    final trimLen = 92.0 * _seg(entrance, 0.25, 0.80);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(64, 170, trimLen, 3),
        const Radius.circular(1.5),
      ),
      Paint()..color = palette.orangeAccent.withValues(alpha: 0.92 * t),
    );

    // Kitchen Pass Cloche with gentle rise & steam curls.
    final clocheActive = _bell(story, 0.36, 0.66);
    final clocheLift =
        clocheActive * 3.0 + (ambientEnabled ? (0.5 + 0.5 * math.sin(pulse * 2 * math.pi)) * 1.2 : 0.0);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(68, 145, 48, 7),
        const Radius.circular(3.5),
      ),
      Paint()..color = palette.surfaceBlueGray.withValues(alpha: t),
    );
    canvas.save();
    canvas.translate(0, -clocheLift);
    canvas.drawArc(
      const Rect.fromLTWH(74, 127, 36, 36),
      math.pi,
      math.pi,
      true,
      Paint()..color = palette.navyMid.withValues(alpha: 0.94 * t),
    );
    canvas.drawCircle(
      const Offset(92, 125),
      3.5,
      Paint()..color = palette.orangeAccent.withValues(alpha: t),
    );
    final steamAlpha =
        (0.32 + 0.5 * clocheActive + (ambientEnabled ? 0.16 * math.sin(pulse * 2 * math.pi) : 0.0))
            .clamp(0.0, 0.88) *
        t;
    final steamDrift = ambientEnabled ? math.sin(pulse * 2 * math.pi) * 2.0 : 0.0;
    final steamPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..color = palette.orangeAccent.withValues(alpha: steamAlpha);
    canvas.drawPath(
      Path()
        ..moveTo(98, 120)
        ..quadraticBezierTo(104 + steamDrift, 113, 99, 106),
      steamPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(105, 122)
        ..quadraticBezierTo(111 + steamDrift, 116, 107, 110),
      steamPaint,
    );
    canvas.restore();

    // Digital POS Terminal with unfolding screen & animated live interface.
    final posT = _seg(entrance, 0.25, 0.76, PgMotion.emphasizedDecelerate);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(166, 144, 48, 8),
        const Radius.circular(3),
      ),
      Paint()..color = palette.navyMid.withValues(alpha: t),
    );
    canvas.drawRect(
      const Rect.fromLTWH(185, 130, 10, 16),
      Paint()..color = palette.navyDeep.withValues(alpha: t),
    );

    canvas.save();
    canvas.translate(190, 138);
    canvas.scale(0.92 + 0.08 * posT, posT);
    canvas.translate(-190, -138);

    final monitorBezel = RRect.fromRectAndRadius(
      const Rect.fromLTWH(134, 70, 112, 68),
      const Radius.circular(9),
    );
    canvas.drawRRect(
      monitorBezel,
      Paint()..color = palette.navyDeep.withValues(alpha: t),
    );
    final posHighlight = _bell(story, 0.30, 0.56);
    canvas.drawRRect(
      monitorBezel,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2 + posHighlight * 0.9
        ..color = Color.lerp(palette.borderStrong, palette.primary, posHighlight)!
            .withValues(alpha: 0.85 * t),
    );

    // Screen canvas.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(139, 75, 102, 58),
        const Radius.circular(5.5),
      ),
      Paint()
        ..color = (palette.isDark ? const Color(0xFF0A1529) : Colors.white)
            .withValues(alpha: t),
    );

    // Top bar.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(143, 79, 94, 9),
        const Radius.circular(2.5),
      ),
      Paint()..color = palette.primary.withValues(alpha: t),
    );

    // 2x2 Menu tiles with interactive selection pulse.
    final activeTile = ((story * 4).floor()) % 4;
    for (var row = 0; row < 2; row++) {
      for (var col = 0; col < 2; col++) {
        final idx = row * 2 + col;
        final tileT = _seg(entrance, 0.38 + idx * 0.06, 0.82 + idx * 0.04);
        final selected = idx == activeTile && story > 0.25 && story < 0.92;
        final tileColor = selected
            ? Color.lerp(palette.primarySoft, palette.primary, 0.35)!
            : palette.primarySoft;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              143.0 + col * 28.0,
              92.0 + row * 18.0,
              24.0,
              14.0,
            ),
            const Radius.circular(2.5),
          ),
          Paint()..color = tileColor.withValues(alpha: tileT * t),
        );
      }
    }

    // Ticket rail with animated order lines + Settle button pulse.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(201, 92, 36, 24),
        const Radius.circular(2.5),
      ),
      Paint()..color = palette.surfaceBlueGray.withValues(alpha: t),
    );
    final line1 = _seg(story, 0.25, 0.42);
    final line2 = _seg(story, 0.38, 0.56);
    final line3 = _seg(story, 0.52, 0.70);
    if (line1 > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(204, 96, 28 * line1, 3),
          const Radius.circular(1.5),
        ),
        Paint()..color = palette.primary.withValues(alpha: 0.9 * t),
      );
    }
    if (line2 > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(204, 102, 22 * line2, 3),
          const Radius.circular(1.5),
        ),
        Paint()..color = palette.warning.withValues(alpha: 0.85 * t),
      );
    }
    if (line3 > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(204, 108, 25 * line3, 3),
          const Radius.circular(1.5),
        ),
        Paint()..color = palette.info.withValues(alpha: 0.85 * t),
      );
    }

    final settleGlow = _bell(story, 0.72, 0.94);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(201, 120, 36, 9),
        const Radius.circular(2.5),
      ),
      Paint()
        ..color = Color.lerp(
          palette.success,
          const Color(0xFF34C759),
          settleGlow,
        )!.withValues(alpha: t),
    );
    canvas.restore();

    // Receipt / Payment Dock with animated slip extrusion.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(262, 126, 34, 26),
        const Radius.circular(5),
      ),
      Paint()..color = palette.navyMid.withValues(alpha: t),
    );
    final receiptPrint = _seg(story, 0.65, 0.88);
    final receiptH = 5.0 + 15.0 * receiptPrint;
    final receiptTop = 128.0 - receiptH;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(268, receiptTop, 22, receiptH),
        const Radius.circular(2),
      ),
      Paint()..color = Colors.white.withValues(alpha: t),
    );
    if (receiptPrint > 0.35) {
      final lineA = ((receiptPrint - 0.35) / 0.65).clamp(0.0, 1.0) * t;
      canvas.drawLine(
        Offset(272, receiptTop + 5),
        Offset(286, receiptTop + 5),
        Paint()
          ..color = palette.borderStrong.withValues(alpha: lineA)
          ..strokeWidth = 1.5,
      );
      canvas.drawLine(
        Offset(272, receiptTop + 10),
        Offset(282, receiptTop + 10),
        Paint()
          ..color = palette.primary.withValues(alpha: 0.75 * lineA)
          ..strokeWidth = 1.5,
      );
    }
    canvas.drawCircle(
      const Offset(289, 134),
      2.3,
      Paint()..color = palette.success.withValues(alpha: t),
    );

    canvas.restore();
  }

  void _drawStaffFigure(Canvas canvas, double t) {
    if (t <= 0) return;

    canvas.save();
    canvas.translate((1 - t) * 16, 0);
    const cx = 392.0;

    // Ground shadow.
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(cx, 206), width: 34, height: 10),
      Paint()..color = palette.shadowColor.withValues(alpha: 0.16 * t),
    );

    // Trousers.
    for (final dx in [-11.0, 2.0]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(cx + dx, 158, 9, 44),
          const Radius.circular(4),
        ),
        Paint()..color = palette.navyDeep.withValues(alpha: t),
      );
    }

    // Crisp shirt & navy vest.
    final torso = RRect.fromRectAndRadius(
      const Rect.fromLTWH(cx - 16, 108, 32, 54),
      const Radius.circular(11),
    );
    canvas.drawRRect(torso, Paint()..color = Colors.white.withValues(alpha: t));
    canvas.drawRRect(
      torso,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = palette.borderStrong.withValues(alpha: 0.8 * t),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(cx - 13, 120, 26, 44),
        const Radius.circular(6),
      ),
      Paint()..color = palette.navyMid.withValues(alpha: t),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(cx - 8, 126, 7, 3.5),
        const Radius.circular(1.5),
      ),
      Paint()..color = palette.orangeAccent.withValues(alpha: t),
    );

    // Head.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(cx - 4, 100, 8, 10),
        const Radius.circular(3),
      ),
      Paint()..color = palette.surfaceBlueGray.withValues(alpha: t),
    );
    canvas.drawCircle(
      const Offset(cx, 89),
      11.5,
      Paint()..color = palette.navyDeep.withValues(alpha: t),
    );

    // Animated arm & handheld digital ordering tablet.
    final gestureLift =
        _bell(story, 0.50, 0.78) * 3.5 +
        (ambientEnabled ? math.sin(pulse * 2 * math.pi) * 1.2 : 0.0);
    canvas.drawLine(
      const Offset(cx + 12, 120),
      Offset(cx + 24, 134 - gestureLift),
      Paint()
        ..color = Colors.white.withValues(alpha: t)
        ..strokeWidth = 6.5
        ..strokeCap = StrokeCap.round,
    );

    canvas.save();
    canvas.translate(cx + 28, 130 - gestureLift);
    canvas.rotate(-0.22 + (1 - t) * 0.14);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-11, -15, 22, 30),
        const Radius.circular(4),
      ),
      Paint()..color = palette.navyDeep.withValues(alpha: t),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-8.5, -12.5, 17, 24),
        const Radius.circular(2.5),
      ),
      Paint()..color = palette.primary.withValues(alpha: t),
    );
    canvas.drawLine(
      const Offset(-5.5, -7),
      const Offset(5.5, -7),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.92 * t)
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      const Offset(-5.5, -2),
      const Offset(3.5, -2),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.68 * t)
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();

    canvas.restore();
  }

  void _drawTables(Canvas canvas, double t1, double t2, double t3) {
    if (t1 > 0) {
      _drawRectTable(
        canvas: canvas,
        center: const Offset(168, 344),
        width: 110,
        height: 76,
        statusColor: palette.success,
        t: t1,
        pulseRing: _bell(story, 0.66, 0.88),
        scanBeam: false,
      );
    }

    if (t2 > 0) {
      _drawRoundTable(
        canvas: canvas,
        center: const Offset(536, 244),
        radius: 45,
        statusColor: palette.primary,
        t: t2,
        scanBoost: _bell(story, 0.14, 0.44),
        animateQr: true,
      );
    }

    if (t3 > 0) {
      _drawRectTable(
        canvas: canvas,
        center: const Offset(486, 386),
        width: 120,
        height: 74,
        statusColor: palette.info,
        t: t3,
        pulseRing: _bell(story, 0.78, 0.98),
        scanBeam: false,
      );
    }
  }

  void _drawRectTable({
    required Canvas canvas,
    required Offset center,
    required double width,
    required double height,
    required Color statusColor,
    required double t,
    required double pulseRing,
    required bool scanBeam,
  }) {
    canvas.save();
    canvas.translate(0, (1 - t) * 10);

    final rect = Rect.fromCenter(center: center, width: width, height: height);
    final chairColor = palette.navyMid.withValues(alpha: 0.78 * t);
    final slide = (1 - t) * 6.0;

    for (final dx in [-width * 0.25, width * 0.25]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(center.dx + dx, rect.top - 10 + slide),
            width: 26,
            height: 10,
          ),
          const Radius.circular(5),
        ),
        Paint()..color = chairColor,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(center.dx + dx, rect.bottom + 10 - slide),
            width: 26,
            height: 10,
          ),
          const Radius.circular(5),
        ),
        Paint()..color = chairColor,
      );
    }

    if (pulseRing > 0.02) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          rect.inflate(7 * pulseRing),
          const Radius.circular(18),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = statusColor.withValues(alpha: 0.44 * pulseRing * t),
      );
    }

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.shift(const Offset(0, 5)),
        const Radius.circular(14),
      ),
      Paint()
        ..color = palette.shadowColor.withValues(
          alpha: (palette.isDark ? 0.5 : 0.14) * t,
        ),
    );

    final topRRect = RRect.fromRectAndRadius(rect, const Radius.circular(14));
    canvas.drawRRect(
      topRRect,
      Paint()
        ..color = (palette.isDark ? palette.stageElevated : Colors.white)
            .withValues(alpha: t),
    );
    canvas.drawRRect(
      topRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4 + pulseRing * 0.6
        ..color = statusColor.withValues(alpha: (0.55 + 0.35 * pulseRing) * t),
    );

    final platePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = palette.borderStrong.withValues(alpha: 0.65 * t);
    canvas.drawCircle(
      Offset(center.dx - width * 0.28, center.dy - 6),
      10,
      platePaint,
    );
    canvas.drawCircle(
      Offset(center.dx + width * 0.28, center.dy + 6),
      10,
      platePaint,
    );

    _drawQrStand(
      canvas: canvas,
      center: center,
      accent: statusColor,
      t: t,
      animatePulse: scanBeam,
      scanBoost: 0.0,
    );

    canvas.restore();
  }

  void _drawRoundTable({
    required Canvas canvas,
    required Offset center,
    required double radius,
    required Color statusColor,
    required double t,
    required double scanBoost,
    required bool animateQr,
  }) {
    canvas.save();
    canvas.translate(0, (1 - t) * 10);

    final chairColor = palette.navyMid.withValues(alpha: 0.78 * t);
    final chairRadius = radius + 11 - (1 - t) * 6.0;
    for (var i = 0; i < 4; i++) {
      final angle = (math.pi / 4) + i * (math.pi / 2);
      final pos = Offset(
        center.dx + math.cos(angle) * chairRadius,
        center.dy + math.sin(angle) * chairRadius,
      );
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(angle + math.pi / 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-12, -5, 24, 10),
          const Radius.circular(5),
        ),
        Paint()..color = chairColor,
      );
      canvas.restore();
    }

    canvas.drawCircle(
      center.translate(0, 5),
      radius,
      Paint()
        ..color = palette.shadowColor.withValues(
          alpha: (palette.isDark ? 0.5 : 0.14) * t,
        ),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = (palette.isDark ? palette.stageElevated : Colors.white)
            .withValues(alpha: t),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5 + scanBoost * 0.7
        ..color = statusColor.withValues(alpha: (0.65 + 0.30 * scanBoost) * t),
    );

    _drawQrStand(
      canvas: canvas,
      center: center,
      accent: statusColor,
      t: t,
      animatePulse: animateQr,
      scanBoost: scanBoost,
    );

    canvas.restore();
  }

  void _drawQrStand({
    required Canvas canvas,
    required Offset center,
    required Color accent,
    required double t,
    required bool animatePulse,
    required double scanBoost,
  }) {
    if (animatePulse && (ambientEnabled || scanBoost > 0.05)) {
      final phase = scanBoost > 0.05 ? (1.0 - scanBoost) : pulse;
      final ringR = 17.0 + phase * 24.0;
      final ringAlpha = (1.0 - phase) * (0.38 + 0.25 * scanBoost) * t;
      canvas.drawCircle(
        center,
        ringR,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = accent.withValues(alpha: ringAlpha.clamp(0.0, 0.55)),
      );
    }

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: center, width: 24, height: 24),
        const Radius.circular(5),
      ),
      Paint()..color = palette.navyDeep.withValues(alpha: t),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: center, width: 18, height: 18),
        const Radius.circular(3),
      ),
      Paint()..color = Colors.white.withValues(alpha: t),
    );

    final qrInk = Paint()..color = palette.navyDeep.withValues(alpha: t);
    canvas.drawRect(Rect.fromLTWH(center.dx - 6, center.dy - 6, 4.5, 4.5), qrInk);
    canvas.drawRect(Rect.fromLTWH(center.dx + 1.5, center.dy - 6, 4.5, 4.5), qrInk);
    canvas.drawRect(Rect.fromLTWH(center.dx - 6, center.dy + 1.5, 4.5, 4.5), qrInk);
    canvas.drawRect(
      Rect.fromLTWH(center.dx + 1.5, center.dy + 1.5, 4.5, 4.5),
      Paint()..color = accent.withValues(alpha: t),
    );

    // Animated QR scan laser beam sweeping smoothly inside the active stand.
    if (animatePulse && (ambientEnabled || scanBoost > 0.05)) {
      final scanWave = math.sin((pulse * 2 * math.pi)) * 6.5;
      canvas.drawLine(
        Offset(center.dx - 7.5, center.dy + scanWave),
        Offset(center.dx + 7.5, center.dy + scanWave),
        Paint()
          ..color = accent.withValues(alpha: 0.78 * t)
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _drawFlowPackets(Canvas canvas) {
    // 1. QR Table -> Counter POS
    _drawAnimatedDataLink(
      canvas: canvas,
      path: Path()
        ..moveTo(520, 224)
        ..quadraticBezierTo(370, 148, 242, 114),
      color: palette.primary,
      progress: _seg(story, 0.20, 0.44, Curves.easeInOutCubic),
      fadeOut: _seg(story, 0.44, 0.58),
      ambientPhase: ambientEnabled ? pulse : null,
    );

    // 2. Staff Tablet / Kitchen -> Dining Table
    _drawAnimatedDataLink(
      canvas: canvas,
      path: Path()
        ..moveTo(418, 134)
        ..quadraticBezierTo(335, 255, 214, 326),
      color: palette.success,
      progress: _seg(story, 0.52, 0.74, Curves.easeInOutCubic),
      fadeOut: _seg(story, 0.74, 0.88),
      ambientPhase: ambientEnabled ? ((pulse + 0.5) % 1.0) : null,
    );

    // 3. Counter POS -> Billing Table
    _drawAnimatedDataLink(
      canvas: canvas,
      path: Path()
        ..moveTo(278, 152)
        ..quadraticBezierTo(395, 268, 466, 360),
      color: palette.info,
      progress: _seg(story, 0.70, 0.90, Curves.easeInOutCubic),
      fadeOut: _seg(story, 0.90, 1.0),
    );
  }

  void _drawAnimatedDataLink({
    required Canvas canvas,
    required Path path,
    required Color color,
    required double progress,
    required double fadeOut,
    double? ambientPhase,
  }) {
    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final metric = metrics.first;

    if (progress > 0) {
      final lineAlpha = (0.28 - 0.16 * fadeOut).clamp(0.08, 0.28);
      canvas.drawPath(
        metric.extractPath(0.0, metric.length * progress),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = color.withValues(alpha: lineAlpha),
      );
    }

    if (progress > 0.02 && progress < 0.99) {
      final tangent = metric.getTangentForOffset(metric.length * progress);
      if (tangent != null) {
        final pos = tangent.position;
        canvas.drawCircle(pos, 9.0, Paint()..color = color.withValues(alpha: 0.18));
        canvas.drawCircle(pos, 4.2, Paint()..color = color);
        canvas.drawCircle(pos, 1.8, Paint()..color = Colors.white);
      }
    } else if (ambientPhase != null && story >= 0.95) {
      final tangent = metric.getTangentForOffset(metric.length * ambientPhase);
      if (tangent != null) {
        final env = math.sin(ambientPhase * math.pi);
        canvas.drawCircle(
          tangent.position,
          3.4,
          Paint()..color = color.withValues(alpha: 0.70 * env),
        );
      }
    }
  }

  void _drawMinimalCallouts(Canvas canvas) {
    final floatA = ambientEnabled ? math.sin(pulse * 2 * math.pi) * 2.2 : 0.0;
    final floatB = ambientEnabled ? math.sin((pulse + 0.35) * 2 * math.pi) * 2.2 : 0.0;

    final c1 = _seg(story, 0.18, 0.36, PgMotion.emphasizedDecelerate);
    if (c1 > 0) {
      _drawIconStatusChip(
        canvas: canvas,
        chipTopLeft: Offset(476, 86 + floatA),
        anchor: const Offset(536, 199),
        elbow: const Offset(536, 120),
        color: palette.primary,
        iconKind: _CalloutIconKind.qr,
        label: 'QR Order',
        t: c1,
      );
    }

    final c2 = _seg(story, 0.38, 0.56, PgMotion.emphasizedDecelerate);
    if (c2 > 0) {
      _drawIconStatusChip(
        canvas: canvas,
        chipTopLeft: Offset(52, 50 + floatB),
        anchor: const Offset(92, 121),
        elbow: const Offset(92, 82),
        color: palette.warning,
        iconKind: _CalloutIconKind.prep,
        label: 'Preparing',
        t: c2,
      );
    }

    final c3 = _seg(story, 0.58, 0.76, PgMotion.emphasizedDecelerate);
    if (c3 > 0) {
      _drawIconStatusChip(
        canvas: canvas,
        chipTopLeft: Offset(56, 434 - floatA),
        anchor: const Offset(132, 382),
        elbow: const Offset(132, 434),
        color: palette.success,
        iconKind: _CalloutIconKind.ready,
        label: 'Served',
        t: c3,
      );
    }

    final c4 = _seg(story, 0.76, 0.94, PgMotion.emphasizedDecelerate);
    if (c4 > 0) {
      _drawIconStatusChip(
        canvas: canvas,
        chipTopLeft: Offset(486, 436 - floatB),
        anchor: const Offset(514, 423),
        elbow: const Offset(514, 436),
        color: palette.info,
        iconKind: _CalloutIconKind.paid,
        label: 'Paid',
        t: c4,
      );
    }
  }

  void _drawIconStatusChip({
    required Canvas canvas,
    required Offset chipTopLeft,
    required Offset anchor,
    required Offset elbow,
    required Color color,
    required _CalloutIconKind iconKind,
    required String label,
    required double t,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: palette.textPrimary.withValues(alpha: t),
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          fontFamily: AppTextStyles.uiFontFamily,
          fontFamilyFallback: AppTextStyles.uiFallback,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();

    const chipH = 30.0;
    final chipW = 30.0 + tp.width + 14.0;
    final chipRect = Rect.fromLTWH(chipTopLeft.dx, chipTopLeft.dy, chipW, chipH);

    final lineT = _seg(t, 0.0, 0.65);
    final chipT = _seg(t, 0.25, 1.0, PgMotion.emphasizedDecelerate);

    final leaderEnd = Offset(
      elbow.dx.clamp(chipRect.left + 12, chipRect.right - 12),
      chipRect.center.dy,
    );
    final leaderPath = Path()
      ..moveTo(anchor.dx, anchor.dy)
      ..lineTo(elbow.dx, elbow.dy)
      ..lineTo(leaderEnd.dx, leaderEnd.dy);

    for (final ui.PathMetric metric in leaderPath.computeMetrics()) {
      canvas.drawPath(
        metric.extractPath(0.0, metric.length * lineT),
        Paint()
          ..color = color.withValues(alpha: 0.45 * t)
          ..strokeWidth = 1.25
          ..style = PaintingStyle.stroke,
      );
    }

    canvas.drawCircle(
      anchor,
      3.0 * t,
      Paint()..color = color.withValues(alpha: 0.9 * t),
    );

    if (chipT <= 0.01) return;

    canvas.save();
    canvas.translate(chipRect.center.dx, chipRect.center.dy);
    canvas.scale(0.92 + 0.08 * chipT);
    canvas.translate(-chipRect.center.dx, -chipRect.center.dy);

    final rrect = RRect.fromRectAndRadius(chipRect, const Radius.circular(999));
    canvas.drawRRect(
      rrect.shift(const Offset(0, 4)),
      Paint()
        ..color = palette.shadowColor.withValues(
          alpha: (palette.isDark ? 0.42 : 0.10) * chipT,
        ),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = (palette.isDark ? palette.stageElevated : Colors.white)
            .withValues(alpha: chipT),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = palette.borderStrong.withValues(alpha: 0.85 * chipT),
    );

    // Crisp circular badge with vector glyph inside.
    final iconCenter = Offset(chipRect.left + 15, chipRect.center.dy);
    canvas.drawCircle(
      iconCenter,
      9.0,
      Paint()..color = color.withValues(alpha: 0.14 * chipT),
    );
    _drawChipIcon(canvas, iconCenter, iconKind, color.withValues(alpha: chipT));

    tp.paint(
      canvas,
      Offset(chipRect.left + 29, chipRect.center.dy - tp.height * 0.5),
    );

    canvas.restore();
  }

  void _drawChipIcon(
    Canvas canvas,
    Offset c,
    _CalloutIconKind kind,
    Color color,
  ) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (kind) {
      case _CalloutIconKind.qr:
        final fill = Paint()..color = color;
        canvas.drawRect(Rect.fromLTWH(c.dx - 4, c.dy - 4, 3, 3), fill);
        canvas.drawRect(Rect.fromLTWH(c.dx + 1, c.dy - 4, 3, 3), fill);
        canvas.drawRect(Rect.fromLTWH(c.dx - 4, c.dy + 1, 3, 3), fill);
        canvas.drawRect(Rect.fromLTWH(c.dx + 1.5, c.dy + 1.5, 2.2, 2.2), fill);
      case _CalloutIconKind.prep:
        canvas.drawCircle(c, 4.5, stroke);
        canvas.drawLine(c, Offset(c.dx, c.dy - 2.4), stroke);
        canvas.drawLine(c, Offset(c.dx + 2.0, c.dy + 1.0), stroke);
      case _CalloutIconKind.ready:
        final check = Path()
          ..moveTo(c.dx - 3.6, c.dy + 0.2)
          ..lineTo(c.dx - 1.0, c.dy + 2.8)
          ..lineTo(c.dx + 3.8, c.dy - 2.5);
        canvas.drawPath(check, stroke);
      case _CalloutIconKind.paid:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: c, width: 9.5, height: 7.0),
            const Radius.circular(1.6),
          ),
          stroke,
        );
        canvas.drawLine(
          Offset(c.dx - 4.2, c.dy - 0.8),
          Offset(c.dx + 4.2, c.dy - 0.8),
          stroke,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _MinimalOperationsPainter oldDelegate) {
    return oldDelegate.palette != palette ||
        oldDelegate.entrance != entrance ||
        oldDelegate.story != story ||
        oldDelegate.pulse != pulse ||
        oldDelegate.ambientEnabled != ambientEnabled;
  }
}
