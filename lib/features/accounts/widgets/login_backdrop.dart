import 'package:flutter/material.dart';

import '../../../core/theme/plategrid_theme.dart';

/// Full-screen Carbon Ink / White architectural backdrop with a cached dot-grid
/// [CustomPainter] and subtle radial corner blooms.
class LoginBackdrop extends StatelessWidget {
  const LoginBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final gridAlpha = tokens.isDark ? 0.35 : 0.30;
    final gridColor = tokens.borderStrong.withValues(alpha: gridAlpha);
    final primaryAlpha = tokens.isDark ? 0.08 : 0.06;
    final secondaryAlpha = tokens.isDark ? 0.06 : 0.05;

    return ColoredBox(
      color: tokens.canvas,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              painter: _ArchitecturalDotGridPainter(dotColor: gridColor),
            ),
          ),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0.92, -0.88),
                  radius: 0.95,
                  colors: [
                    tokens.primary.withValues(alpha: primaryAlpha),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.92, 0.88),
                  radius: 0.95,
                  colors: [
                    tokens.secondary.withValues(alpha: secondaryAlpha),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _ArchitecturalDotGridPainter extends CustomPainter {
  const _ArchitecturalDotGridPainter({required this.dotColor});

  final Color dotColor;

  @override
  void paint(Canvas canvas, Size size) {
    const spacing = 26.0;
    final paint = Paint()..color = dotColor;
    for (double y = spacing / 2; y < size.height; y += spacing) {
      for (double x = spacing / 2; x < size.width; x += spacing) {
        canvas.drawCircle(Offset(x, y), 1.0, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_ArchitecturalDotGridPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor;
}
