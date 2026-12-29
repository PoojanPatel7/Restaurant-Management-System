import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/branding/dawatos_emblem.dart';
import '../../../core/theme/plategrid_theme.dart';

/// Living Dawatos sign-in backdrop.
///
/// Light mode: crisp white with drifting indigo / amber aurora blooms (the
/// same palette as the launcher icon). Dark mode: deep navy night-service
/// with soft indigo + amber glows and twinkling sparkles. Motion is skipped
/// for reduced-motion users and inside widget tests.
class LoginBackdrop extends StatefulWidget {
  const LoginBackdrop({super.key, required this.child});

  final Widget child;

  @override
  State<LoginBackdrop> createState() => _LoginBackdropState();
}

class _LoginBackdropState extends State<LoginBackdrop>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animate = PgMotion.shouldAnimateAmbient(context);
    if (animate && _ctrl == null) {
      _ctrl = AnimationController(
        vsync: this,
        duration: const Duration(seconds: 28),
      )..repeat();
    } else if (!animate && _ctrl != null) {
      _ctrl!.dispose();
      _ctrl = null;
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = context.pgTokens.isDark;
    final ctrl = _ctrl;
    final Widget paint = ctrl == null
        ? CustomPaint(
            painter: _AuroraPainter(phase: 0.18, dark: dark),
            size: Size.infinite,
          )
        : AnimatedBuilder(
            animation: ctrl,
            builder: (context, _) => CustomPaint(
              painter: _AuroraPainter(phase: ctrl.value, dark: dark),
              size: Size.infinite,
            ),
          );

    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(child: paint),
        widget.child,
      ],
    );
  }
}

class _AuroraPainter extends CustomPainter {
  _AuroraPainter({required this.phase, required this.dark});

  final double phase;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = Offset.zero & size;

    // Base wash.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xFF050A16), Color(0xFF0A1530), Color(0xFF070D1D)]
              : const [Color(0xFFFFFFFF), Color(0xFFF5F7FF), Color(0xFFEEF2FF)],
        ).createShader(rect),
    );

    final double w = size.width;
    final double h = size.height;
    final double r = math.max(w, h);
    final double a = phase * 2 * math.pi;

    void bloom(Offset c, double radius, Color color) {
      canvas.drawCircle(
        c,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: c, radius: radius)),
      );
    }

    // Indigo bloom (top-left), amber bloom (bottom-right), cool bloom (right).
    bloom(
      Offset(w * (0.12 + 0.05 * math.sin(a)), h * (0.14 + 0.06 * math.cos(a))),
      r * 0.52,
      dark
          ? const Color(0xFF2D4175).withValues(alpha: 0.55)
          : const Color(0xFFB7C6F7).withValues(alpha: 0.60),
    );
    bloom(
      Offset(
        w * (0.92 + 0.04 * math.cos(a * 1.3)),
        h * (0.90 + 0.05 * math.sin(a * 1.1)),
      ),
      r * 0.46,
      dark
          ? const Color(0xFFE8963A).withValues(alpha: 0.20)
          : const Color(0xFFFFD6A5).withValues(alpha: 0.55),
    );
    bloom(
      Offset(
        w * (0.82 + 0.05 * math.sin(a * 0.8 + 1.2)),
        h * (0.18 + 0.05 * math.cos(a * 0.9)),
      ),
      r * 0.34,
      dark
          ? const Color(0xFF1B3A7A).withValues(alpha: 0.38)
          : const Color(0xFFD9E2FF).withValues(alpha: 0.70),
    );

    // Floating speed-line motif echoing the logo.
    final Paint dash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 7
      ..color = (dark ? Colors.white : DawatosColors.indigo).withValues(
        alpha: dark ? 0.035 : 0.045,
      );
    for (var i = 0; i < 3; i++) {
      final double y = h * (0.62 + i * 0.055);
      final double drift = (phase * w * 0.35 + i * w * 0.11) % (w * 0.7);
      final double x0 = -w * 0.1 + drift;
      final double len = w * (0.12 + 0.05 * (i % 2));
      canvas.drawLine(Offset(x0, y), Offset(x0 + len, y), dash);
    }

    // Twinkling amber sparkles.
    final Paint spark = Paint()..isAntiAlias = true;
    const seeds = [
      [0.08, 0.72, 0.0],
      [0.22, 0.30, 0.33],
      [0.68, 0.12, 0.61],
      [0.90, 0.46, 0.17],
      [0.55, 0.88, 0.80],
    ];
    for (final s in seeds) {
      final double tw = (math.sin(a * 2 + s[2] * 2 * math.pi) + 1) / 2;
      final double sz = (6 + 8 * tw) * (math.min(w, h) / 700).clamp(0.7, 1.4);
      spark.color = DawatosColors.amber.withValues(
        alpha: (dark ? 0.55 : 0.50) * tw,
      );
      final Offset c = Offset(w * s[0], h * s[1]);
      final Path p = Path()
        ..moveTo(c.dx, c.dy - sz)
        ..quadraticBezierTo(c.dx + sz * 0.12, c.dy - sz * 0.12, c.dx + sz, c.dy)
        ..quadraticBezierTo(c.dx + sz * 0.12, c.dy + sz * 0.12, c.dx, c.dy + sz)
        ..quadraticBezierTo(c.dx - sz * 0.12, c.dy + sz * 0.12, c.dx - sz, c.dy)
        ..quadraticBezierTo(c.dx - sz * 0.12, c.dy - sz * 0.12, c.dx, c.dy - sz)
        ..close();
      canvas.drawPath(p, spark);
    }
  }

  @override
  bool shouldRepaint(covariant _AuroraPainter old) =>
      old.phase != phase || old.dark != dark;
}
