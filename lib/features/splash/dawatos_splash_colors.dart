import 'package:flutter/material.dart';

/// Official DAWATOS desktop splash palette supporting Light and Dark modes.
///
/// Anchored in the official DAWATOS primary, semantic, deep navy/indigo,
/// white, subtle blue-gray surface, and restrained orange hospitality accents.
@immutable
class DawatosSplashColors {
  const DawatosSplashColors({
    required this.isDark,
    required this.canvas,
    required this.canvasTint,
    required this.stageSurface,
    required this.stageElevated,
    required this.surfaceBlueGray,
    required this.border,
    required this.borderStrong,
    required this.navyDeep,
    required this.navyMid,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.primary,
    required this.primaryDark,
    required this.primarySoft,
    required this.success,
    required this.warning,
    required this.info,
    required this.danger,
    required this.orangeAccent,
    required this.logoPlinth,
    required this.gridLine,
    required this.shadowColor,
  });

  // Official DAWATOS brand constants
  static const Color brandPrimary = Color(0xFF0071E3);
  static const Color brandPrimaryDark = Color(0xFF005BBE);
  static const Color brandPrimarySoft = Color(0xFFE5F1FF);
  static const Color brandSuccess = Color(0xFF248A3D);
  static const Color brandWarning = Color(0xFFC96A00);
  static const Color brandInfo = Color(0xFF5856D6);
  static const Color brandDanger = Color(0xFFD70015);
  static const Color brandNavyDeep = Color(0xFF0B1B3A);
  static const Color brandNavyMid = Color(0xFF162C56);
  static const Color brandOrangeAccent = Color(0xFFE87A14);
  static const Color brandLogoSurface = Color(0xFFFEFEFE);

  final bool isDark;
  final Color canvas;
  final Color canvasTint;
  final Color stageSurface;
  final Color stageElevated;
  final Color surfaceBlueGray;
  final Color border;
  final Color borderStrong;
  final Color navyDeep;
  final Color navyMid;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color primary;
  final Color primaryDark;
  final Color primarySoft;
  final Color success;
  final Color warning;
  final Color info;
  final Color danger;
  final Color orangeAccent;
  final Color logoPlinth;
  final Color gridLine;
  final Color shadowColor;

  static const DawatosSplashColors light = DawatosSplashColors(
    isDark: false,
    canvas: Color(0xFFF3F6FA),
    canvasTint: Color(0xFFEBF2FC),
    stageSurface: Color(0xFFFFFFFF),
    stageElevated: Color(0xFFF8FAFD),
    surfaceBlueGray: Color(0xFFEAF0F7),
    border: Color(0xFFD8E2EE),
    borderStrong: Color(0xFFBDCAD9),
    navyDeep: brandNavyDeep,
    navyMid: brandNavyMid,
    textPrimary: brandNavyDeep,
    textSecondary: Color(0xFF475875),
    textMuted: Color(0xFF6D7F9C),
    primary: brandPrimary,
    primaryDark: brandPrimaryDark,
    primarySoft: brandPrimarySoft,
    success: brandSuccess,
    warning: brandWarning,
    info: brandInfo,
    danger: brandDanger,
    orangeAccent: brandOrangeAccent,
    logoPlinth: brandLogoSurface,
    gridLine: Color(0xFFDCE6F2),
    shadowColor: Color(0x140B1B3A),
  );

  static const DawatosSplashColors dark = DawatosSplashColors(
    isDark: true,
    canvas: Color(0xFF070E1D),
    canvasTint: Color(0xFF0D1930),
    stageSurface: Color(0xFF0E1A31),
    stageElevated: Color(0xFF152544),
    surfaceBlueGray: Color(0xFF1A2D50),
    border: Color(0xFF20355B),
    borderStrong: Color(0xFF2F4A7B),
    navyDeep: Color(0xFF0A162D),
    navyMid: Color(0xFF1A315B),
    textPrimary: Color(0xFFF4F7FC),
    textSecondary: Color(0xFFA2B3D1),
    textMuted: Color(0xFF6F84AA),
    primary: brandPrimary,
    primaryDark: brandPrimaryDark,
    primarySoft: Color(0xFF122C52),
    success: brandSuccess,
    warning: brandWarning,
    info: brandInfo,
    danger: brandDanger,
    orangeAccent: brandOrangeAccent,
    logoPlinth: brandLogoSurface,
    gridLine: Color(0xFF1B2E52),
    shadowColor: Color(0x4D02060E),
  );

  factory DawatosSplashColors.of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }
}
