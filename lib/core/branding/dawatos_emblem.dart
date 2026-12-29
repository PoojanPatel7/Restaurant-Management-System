import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/pg_motion.dart';
import 'svg_path.dart';

/// Brand palette lifted from the Dawatos logo / intro-animation sheet.
abstract final class DawatosColors {
  static const Color navy = Color(0xFF0B1A36);
  static const Color navyMid = Color(0xFF1A2E57);
  static const Color indigo = Color(0xFF2D4175);
  static const Color amber = Color(0xFFE8963A);
  static const Color amberLight = Color(0xFFF3AE52);
  static const Color slate = Color(0xFF8D9FB5);
  static const Color tagline = Color(0xFF1E2D47);
  static const Color alabaster = Color(0xFFF7F9FC);
}

/// Cubic bezier used throughout the intro (`cubic-bezier(0.22, 1, 0.36, 1)`).
const Curve kDawatosEaseOut = Cubic(0.22, 1.0, 0.36, 1.0);

/// Overshooting spring-ish curve (`cubic-bezier(0.34, 1.56, 0.64, 1)`).
const Curve kDawatosPop = Cubic(0.34, 1.56, 0.64, 1.0);

/// Normalised progress of a timeline segment starting at [start] seconds and
/// lasting [dur] seconds, shaped by [curve].
double dawatosSeg(
  double t,
  double start,
  double dur, [
  Curve curve = Curves.linear,
]) {
  final x = ((t - start) / dur).clamp(0.0, 1.0);
  return curve.transform(x);
}

/// Time value (in seconds) that guarantees every intro segment has finished.
const double kDawatosSettledTime = 10.0;

/// Provides a running clock (seconds) to [builder].
///
/// When [time] is supplied (the intro screen) it is used verbatim. Otherwise
/// the logo is shown fully assembled and, if [idle] is true and ambient motion
/// is allowed, a slow loop drives the steam / sparkle micro-animations.
class DawatosClock extends StatefulWidget {
  const DawatosClock({
    super.key,
    required this.builder,
    this.time,
    this.idle = true,
  });

  final Animation<double>? time;
  final bool idle;
  final Widget Function(BuildContext context, double t) builder;

  @override
  State<DawatosClock> createState() => _DawatosClockState();
}

class _DawatosClockState extends State<DawatosClock>
    with SingleTickerProviderStateMixin {
  static const double _loopSeconds = 14.0; // lcm of the 2.8s / 2.5s idle loops
  AnimationController? _loop;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncLoop();
  }

  @override
  void didUpdateWidget(covariant DawatosClock oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncLoop();
  }

  void _syncLoop() {
    final wantsLoop =
        widget.time == null && widget.idle && PgMotion.shouldAnimateAmbient(context);
    if (wantsLoop && _loop == null) {
      _loop = AnimationController(
        vsync: this,
        duration: const Duration(seconds: 14),
      )..repeat();
    } else if (!wantsLoop && _loop != null) {
      _loop!.dispose();
      _loop = null;
    }
  }

  @override
  void dispose() {
    _loop?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Listenable? source = widget.time ?? _loop;
    if (source == null) {
      return widget.builder(context, kDawatosSettledTime);
    }
    return AnimatedBuilder(
      animation: source,
      builder: (context, _) {
        final double t = widget.time != null
            ? widget.time!.value
            : kDawatosSettledTime + _loop!.value * _loopSeconds;
        return widget.builder(context, t);
      },
    );
  }
}

/// Vector Dawatos emblem (cloche + fork + speed lines + steam) with the
/// "Signature Cloche Reveal" timeline baked in.
class DawatosEmblem extends StatelessWidget {
  const DawatosEmblem({
    super.key,
    this.width = 138,
    this.time,
    this.inverted = false,
    this.idle = true,
  });

  final double width;

  /// Optional external clock (seconds). `null` → fully assembled emblem.
  final Animation<double>? time;

  /// Render in white (for dark surfaces).
  final bool inverted;
  final bool idle;

  static const double aspect = 132 / 106;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: width / aspect,
      child: RepaintBoundary(
        child: DawatosClock(
          time: time,
          idle: idle,
          builder: (context, t) => CustomPaint(
            painter: DawatosEmblemPainter(t: t, inverted: inverted),
          ),
        ),
      ),
    );
  }
}

class DawatosEmblemPainter extends CustomPainter {
  DawatosEmblemPainter({required this.t, this.inverted = false});

  final double t;
  final bool inverted;

  static final Path _cloche = parseSvgPath(
    'M46 42 C49 27, 62 21, 76 21 C99 21, 118 39, 118 61 C118 82, 101 96, 78 96 '
    'L52 96 C57 90, 62 84, 70 81 L78 81 C92 81, 102 72, 102 60 '
    'C102 47, 92 38, 78 38 L52 38 C48 38, 45 40, 46 42 Z',
  );
  static final Path _highlight = parseSvgPath('M82 28 C93 30, 102 37, 107 47');
  static final Path _fork = parseSvgPath(
    'M36 96 C34 94, 35 90, 39 86 L62 67 C63 63, 66 59, 70 56 L84 46 '
    'C85.5 45, 87.5 46, 86.5 47.8 L75 57.5 L77.5 60 L89 50.5 '
    'C90.5 49.5, 92.5 50.8, 91.2 52.5 L79.5 62 L81.8 64.5 L93.2 55.5 '
    'C94.8 54.4, 96.5 56, 95 57.6 L80.5 70 C75.5 74, 70.5 74.5, 66 72.5 '
    'L42 94.5 C39 97, 37 97, 36 96 Z',
  );
  static final Path _steam1 = parseSvgPath(
    'M88 21 C94 17, 97 10, 94 3 C101 7, 102 16, 94 22 Z',
  );
  static final Path _steam2 = parseSvgPath(
    'M98 25 C103 22, 106 16, 105 11 C110 15, 109 22, 102 26 Z',
  );
  static final double _clocheLength = _cloche
      .computeMetrics()
      .fold<double>(0, (sum, m) => sum + m.length);

  static const List<RRect> _speedLines = <RRect>[
    RRect.fromLTRBXY(14, 42, 41, 50, 4, 4),
    RRect.fromLTRBXY(3, 55, 13, 63, 4, 4),
    RRect.fromLTRBXY(16, 55, 42, 63, 4, 4),
    RRect.fromLTRBXY(18, 68, 41, 76, 4, 4),
  ];

  void _group(Canvas canvas, double opacity, VoidCallback draw) {
    if (opacity <= 0.001) return;
    if (opacity >= 0.999) {
      draw();
      return;
    }
    canvas.saveLayer(
      null,
      Paint()..color = Color.fromRGBO(255, 255, 255, opacity.clamp(0.0, 1.0)),
    );
    draw();
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double s = math.min(size.width / 132, size.height / 106);
    canvas.save();
    canvas.translate((size.width - 132 * s) / 2, (size.height - 106 * s) / 2);
    canvas.scale(s);

    final Paint primary = Paint()..isAntiAlias = true;
    if (inverted) {
      primary.color = Colors.white;
    } else {
      primary.shader = ui.Gradient.linear(
        const Offset(28, 18),
        const Offset(112, 96),
        const [DawatosColors.navy, DawatosColors.navyMid, DawatosColors.indigo],
        const [0.0, 0.58, 1.0],
      );
    }
    final Paint solid = Paint()
      ..isAntiAlias = true
      ..color = inverted ? Colors.white : DawatosColors.navy;
    final Color highlight = inverted ? DawatosColors.navy : Colors.white;

    // 0. Blueprint outline that draws itself, then dissolves into the fill.
    final double drawP = dawatosSeg(t, 0.45, 0.9, kDawatosEaseOut);
    final double outlineFade = 1.0 - dawatosSeg(t, 1.3, 0.35);
    if (drawP > 0 && outlineFade > 0.001) {
      final Paint stroke = Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = (inverted ? Colors.white : DawatosColors.indigo).withValues(
          alpha: outlineFade,
        );
      double remaining = _clocheLength * drawP;
      for (final m in _cloche.computeMetrics()) {
        if (remaining <= 0) break;
        final double take = math.min(remaining, m.length);
        canvas.drawPath(m.extractPath(0, take), stroke);
        remaining -= take;
      }
    }

    // 1. Speed lines slide in from the left.
    const speedStart = [1.35, 1.43, 1.43, 1.51];
    const speedFrom = [-34.0, -40.0, -40.0, -30.0];
    for (var i = 0; i < _speedLines.length; i++) {
      final double p = dawatosSeg(
        t,
        speedStart[i],
        0.45,
        const Cubic(0.22, 1.35, 0.36, 1.0),
      );
      if (p <= 0) continue;
      canvas.save();
      canvas.translate(speedFrom[i] * (1 - p), 0);
      _group(canvas, p.clamp(0.0, 1.0), () {
        canvas.drawRRect(_speedLines[i], primary);
      });
      canvas.restore();
    }

    // 2. Cloche body fades in once the outline has been traced.
    _group(canvas, dawatosSeg(t, 1.05, 0.55), () {
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(76, 21), width: 13, height: 9),
        solid,
      );
      canvas.drawPath(_cloche, primary);
      canvas.drawPath(
        _highlight,
        Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round
          ..color = highlight.withValues(alpha: 0.92),
      );
    });

    // 3. Fork glides up from the bottom-left.
    final double forkP = dawatosSeg(t, 1.15, 0.65, kDawatosEaseOut);
    if (forkP > 0) {
      canvas.save();
      canvas.translate(-28 * (1 - forkP), 24 * (1 - forkP));
      _group(canvas, forkP, () => canvas.drawPath(_fork, solid));
      canvas.restore();
    }

    // 4. Twin amber steam wisps with an idle float.
    final Paint steamPaint = Paint()
      ..isAntiAlias = true
      ..shader = ui.Gradient.linear(
        const Offset(88, 24),
        const Offset(106, 4),
        const [DawatosColors.amber, DawatosColors.amberLight],
      );
    void steam(Path path, double start, double idleStart) {
      final double p = dawatosSeg(t, start, 0.5, Curves.easeOut);
      if (p <= 0) return;
      double dy = 10 * (1 - p);
      double scale = 1.0;
      double extraFade = 1.0;
      if (t > idleStart) {
        final double u = ((t - idleStart) % 2.8) / 2.8;
        final double wave = (1 - math.cos(u * 2 * math.pi)) / 2;
        dy += -3.5 * wave;
        scale = 1 + 0.04 * wave;
        extraFade = 1 - 0.18 * wave;
      }
      canvas.save();
      final Rect b = path.getBounds();
      canvas.translate(b.center.dx, b.bottom + dy);
      canvas.scale(scale);
      canvas.translate(-b.center.dx, -b.bottom);
      _group(canvas, p * extraFade, () => canvas.drawPath(path, steamPaint));
      canvas.restore();
    }

    steam(_steam1, 1.6, 2.2);
    steam(_steam2, 1.72, 2.45);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant DawatosEmblemPainter old) =>
      old.t != t || old.inverted != inverted;
}
