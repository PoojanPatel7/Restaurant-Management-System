import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';

/// Strict Apple-style Light-Mode color palette for the Dawatos Landing Page
/// and 5-second White-Theme Multi-Scene Intro.
abstract final class LandingColors {
  static const Color background = Color(0xFFFFFFFF);
  static const Color tile = Color(0xFFF5F5F7);
  static const Color darkTile = Color(0xFF04291D);
  static const Color green = Color(0xFF0F5C43);
  static const Color greenPressed = Color(0xFF0B4935);
  static const Color orange = Color(0xFF8F5600);
  static const Color text = Color(0xFF04291D);
  static const Color secondary = Color(0xFF6E6E73);

  // Tonal helpers strictly derived from the core palette above.
  static const Color white = Color(0xFFFFFFFF);
  static const Color darkTileSurface = Color(0xFF0A3A2B);
  static const Color darkTileSecondary = Color(0xFFB5CBC2);
  static const Color greenSoft = Color(0x140F5C43);
  static const Color orangeSoft = Color(0x168F5600);
  static const Color hairline = Color(0x1404291D);
  static const Color hoverShadow = Color(0x1404291D);
}

/// Canonical official Dawatos logo asset path (used unmodified).
const String kDawatosLandingLogoAsset = 'assets/images/dawatos_logo.png';

/// Spacing, layout, and responsive breakpoints for the Dawatos Landing Page.
abstract final class LandingMetrics {
  static const double maxWidth = 1200.0;
  static const double tileRadius = 28.0;
  static const double pillRadius = 999.0;
  static const double headerHeight = 64.0;
  static const double minTouchTarget = 44.0;

  static bool isDesktop(double width) => width >= 1024.0;
  static bool isTablet(double width) => width >= 600.0 && width < 1024.0;
  static bool isPhone(double width) => width < 600.0;

  static double horizontalPadding(double width) {
    if (width >= 1024.0) return 40.0;
    if (width >= 600.0) return 28.0;
    return 20.0;
  }

  static int gridColumns(double width) {
    if (width >= 1024.0) return 3;
    if (width >= 600.0) return 2;
    return 1;
  }
}

/// Apple SF Pro (on iOS/macOS) with clean Inter fallback across Windows/Web/Android.
abstract final class LandingTypography {
  static bool get _isApplePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  static String get displayFontFamily =>
      _isApplePlatform ? '.SF Pro Display' : 'SF Pro Display';

  static String get textFontFamily =>
      _isApplePlatform ? '.SF Pro Text' : 'SF Pro Text';

  static const List<String> fontFallback = <String>[
    'Inter',
    '-apple-system',
    'BlinkMacSystemFont',
    'Segoe UI',
    'Roboto',
    'Helvetica Neue',
    'Arial',
    'sans-serif',
  ];

  static TextStyle display({
    required double size,
    FontWeight weight = FontWeight.w700,
    Color color = LandingColors.text,
    double height = 1.05,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontFamily: displayFontFamily,
      fontFamilyFallback: fontFallback,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      letterSpacing: letterSpacing ?? -(size * 0.032),
      decoration: TextDecoration.none,
    );
  }

  static TextStyle body({
    double size = 17.0,
    FontWeight weight = FontWeight.w400,
    Color color = LandingColors.secondary,
    double height = 1.48,
    double? letterSpacing,
    bool tabular = false,
  }) {
    return TextStyle(
      fontFamily: textFontFamily,
      fontFamilyFallback: fontFallback,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      letterSpacing: letterSpacing ?? -0.15,
      fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
      decoration: TextDecoration.none,
    );
  }

  static TextStyle eyebrow({
    double size = 15.0,
    Color color = LandingColors.orange,
  }) {
    return TextStyle(
      fontFamily: textFontFamily,
      fontFamilyFallback: fontFallback,
      fontSize: size,
      fontWeight: FontWeight.w600,
      color: color,
      height: 1.25,
      letterSpacing: 0.1,
      decoration: TextDecoration.none,
    );
  }

  static TextStyle heroHeadline(double viewportWidth) {
    final size = viewportWidth >= 1024.0
        ? 84.0
        : viewportWidth >= 600.0
        ? 58.0
        : 38.0;
    return display(
      size: size,
      weight: FontWeight.w700,
      height: 1.04,
      letterSpacing: viewportWidth >= 1024.0
          ? -3.0
          : viewportWidth >= 600.0
          ? -2.0
          : -1.3,
    );
  }

  static TextStyle sectionTitle(double viewportWidth) {
    final size = viewportWidth >= 1024.0
        ? 52.0
        : viewportWidth >= 600.0
        ? 40.0
        : 32.0;
    return display(
      size: size,
      weight: FontWeight.w700,
      height: 1.08,
      letterSpacing: viewportWidth >= 1024.0 ? -1.8 : -1.0,
    );
  }
}

/// Strictly Light-Mode [ThemeData] for the Dawatos Landing Page.
abstract final class LandingTheme {
  static ThemeData light() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: LandingColors.background,
      colorScheme: const ColorScheme.light(
        primary: LandingColors.green,
        onPrimary: LandingColors.white,
        secondary: LandingColors.orange,
        onSecondary: LandingColors.white,
        surface: LandingColors.background,
        onSurface: LandingColors.text,
        surfaceContainerHighest: LandingColors.tile,
      ),
      fontFamily: LandingTypography.textFontFamily,
      fontFamilyFallback: LandingTypography.fontFallback,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: LandingColors.green,
        selectionColor: LandingColors.green.withValues(alpha: 0.16),
      ),
    );
  }
}
