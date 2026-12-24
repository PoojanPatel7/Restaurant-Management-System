import 'package:flutter/material.dart';

import '../../../core/theme/plategrid_theme.dart';

/// Clean Apple-style neutral grouped backdrop for the sign-in console.
///
/// Uses pure neutral luminance depth with zero dot-grid textures or neon
/// corner blooms so the sign-in cards sit calmly in both Light and Dark mode.
class LoginBackdrop extends StatelessWidget {
  const LoginBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final topColor = tokens.isDark
        ? const Color(0xFF0A0A0C)
        : const Color(0xFFF5F5F7);
    final bottomColor = tokens.isDark
        ? tokens.canvas
        : const Color(0xFFEBEBF0);

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [topColor, bottomColor],
        ),
      ),
      child: child,
    );
  }
}
