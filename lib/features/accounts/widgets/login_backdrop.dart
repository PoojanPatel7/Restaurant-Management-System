import 'package:flutter/material.dart';

import '../../../core/theme/plategrid_theme.dart';

/// Clean Apple HIG dual-mode backdrop for the sign-in console.
///
/// Uses subtle neutral luminance framing without dot grids or neon corner
/// blooms so the split terminal console remains legible in both modes.
class LoginBackdrop extends StatelessWidget {
  const LoginBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final topColor = tokens.isDark
        ? const Color(0xFF070709)
        : const Color(0xFFF5F5FA);
    final bottomColor = tokens.isDark
        ? tokens.canvas
        : const Color(0xFFE9E9F0);
    final subtleHighlight = tokens.isDark
        ? tokens.primary.withValues(alpha: 0.045)
        : Colors.white.withValues(alpha: 0.65);

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [topColor, bottomColor],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.75, -0.85),
                  radius: 1.35,
                  colors: [subtleHighlight, Colors.transparent],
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
