import 'package:flutter/material.dart';

export 'pg_motion.dart';

/// PlateGrid Local Dual-Mode 60-30-10 Palette — "Agave Teal & Antique Brass".
///
/// Strictly eliminates all oranges and purples across Light (Alabaster White)
/// and Dark (Deep Ink) modes while maintaining WCAG AA/AAA contrast pairs.
abstract final class AppColors {
  // --- LIGHT MODE (60% Alabaster / 30% Crisp White & Forest Slate / 10% Agave & Brass) ---
  static const Color lightCanvas = Color(0xFFF6F9F6);
  static const Color lightSurfaceLowest = Color(0xFFECF2EC);
  static const Color lightSurfaceLow = Color(0xFFF1F6F2);
  static const Color lightSurfaceCard = Color(0xFFFFFFFF);
  static const Color lightSurfaceElevated = Color(0xFFF0F5F1);
  static const Color lightSurfaceHover = Color(0xFFE4ECE6);
  static const Color lightBorder = Color(0xFFD8E2DC);
  static const Color lightBorderStrong = Color(0xFFB7C8BE);
  static const Color lightTextPrimary = Color(0xFF14221A);
  static const Color lightTextSecondary = Color(0xFF4B6356);
  static const Color lightTextMuted = Color(0xFF6E8578);

  static const Color lightPrimary = Color(0xFF008771);
  static const Color lightPrimaryPressed = Color(0xFF006D5B);
  static const Color lightOnPrimary = Color(0xFFFFFFFF);
  static const Color lightPrimaryContainer = Color(0xFFDDF3EE);
  static const Color lightOnPrimaryContainer = Color(0xFF004F42);

  static const Color lightSecondary = Color(0xFFB68524);
  static const Color lightSecondaryPressed = Color(0xFF966D1B);
  static const Color lightOnSecondary = Color(0xFFFFFFFF);
  static const Color lightSecondaryContainer = Color(0xFFF7EEDB);
  static const Color lightOnSecondaryContainer = Color(0xFF684A0C);

  static const Color lightInfo = Color(0xFF1B6B93);
  static const Color lightOnInfo = Color(0xFFFFFFFF);
  static const Color lightInfoContainer = Color(0xFFDFEFF6);
  static const Color lightOnInfoContainer = Color(0xFF0F445F);

  static const Color lightDanger = Color(0xFFC81E3A);
  static const Color lightDangerPressed = Color(0xFFA3162D);
  static const Color lightOnDanger = Color(0xFFFFFFFF);
  static const Color lightDangerContainer = Color(0xFFFCE6EA);
  static const Color lightOnDangerContainer = Color(0xFF881125);

  static const Color lightToastSurface = Color(0xFF14221A);
  static const Color lightToastOnSurface = Color(0xFFF6F9F6);
  static const Color lightToastSubtleInk = Color(0xFF95ADA0);

  // --- DARK MODE (60% Deep Ink / 30% Forest Slate Surfaces / 10% Bright Agave & Brass) ---
  static const Color darkCanvas = Color(0xFF0A120E);
  static const Color darkSurfaceLowest = Color(0xFF070D0A);
  static const Color darkSurfaceLow = Color(0xFF0F1813);
  static const Color darkSurfaceCard = Color(0xFF131E19);
  static const Color darkSurfaceElevated = Color(0xFF1A2922);
  static const Color darkSurfaceHover = Color(0xFF22352C);
  static const Color darkBorder = Color(0xFF23352C);
  static const Color darkBorderStrong = Color(0xFF344E41);
  static const Color darkTextPrimary = Color(0xFFEDF5F0);
  static const Color darkTextSecondary = Color(0xFF95ADA0);
  static const Color darkTextMuted = Color(0xFF6B8275);

  static const Color darkPrimary = Color(0xFF00D6B4);
  static const Color darkPrimaryPressed = Color(0xFF00B396);
  static const Color darkOnPrimary = Color(0xFF061A15);
  static const Color darkPrimaryContainer = Color(0xFF0A2E27);
  static const Color darkOnPrimaryContainer = Color(0xFF00D6B4);

  static const Color darkSecondary = Color(0xFFDCA52E);
  static const Color darkSecondaryPressed = Color(0xFFB9881E);
  static const Color darkOnSecondary = Color(0xFF1A1405);
  static const Color darkSecondaryContainer = Color(0xFF2B220B);
  static const Color darkOnSecondaryContainer = Color(0xFFDCA52E);

  static const Color darkInfo = Color(0xFF4EA8DE);
  static const Color darkOnInfo = Color(0xFF061926);
  static const Color darkInfoContainer = Color(0xFF102837);
  static const Color darkOnInfoContainer = Color(0xFF4EA8DE);

  static const Color darkDanger = Color(0xFFF43F5E);
  static const Color darkDangerPressed = Color(0xFFD62445);
  static const Color darkOnDanger = Color(0xFFFFFFFF);
  static const Color darkDangerContainer = Color(0xFF32111B);
  static const Color darkOnDangerContainer = Color(0xFFF43F5E);

  static const Color darkToastSurface = Color(0xFFEDF5F0);
  static const Color darkToastOnSurface = Color(0xFF0A120E);
  static const Color darkToastSubtleInk = Color(0xFF4B6356);
}

/// Strongly typed dual-mode 60-30-10 design tokens exposed via [ThemeExtension].
@immutable
class PgDesignTokens extends ThemeExtension<PgDesignTokens> {
  const PgDesignTokens({
    required this.canvas,
    required this.surfaceLowest,
    required this.surfaceLow,
    required this.surfaceCard,
    required this.surfaceElevated,
    required this.surfaceHover,
    required this.border,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.primary,
    required this.onPrimary,
    required this.primaryPressed,
    required this.primaryTint,
    required this.secondary,
    required this.onSecondary,
    required this.secondaryPressed,
    required this.secondaryTint,
    required this.info,
    required this.onInfo,
    required this.danger,
    required this.dangerPressed,
    required this.onDanger,
    required this.toastSurface,
    required this.toastOnSurface,
    required this.toastSubtleInk,
    required this.tableFreeBg,
    required this.tableFreeBorder,
    required this.tableSeatedColor,
    required this.tableDiningColor,
    required this.tableBillingColor,
    required this.tableOverdueColor,
    required this.lanOnlineColor,
    required this.lanWarningColor,
    required this.lanOfflineColor,
    required this.chartPrimary,
    required this.chartSecondary,
    required this.chartTertiary,
    required this.chartDanger,
    required this.isDark,
  });

  final Color canvas;
  final Color surfaceLowest;
  final Color surfaceLow;
  final Color surfaceCard;
  final Color surfaceElevated;
  final Color surfaceHover;
  final Color border;
  final Color borderStrong;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;

  final Color primary;
  final Color onPrimary;
  final Color primaryPressed;
  final Color primaryTint;

  final Color secondary;
  final Color onSecondary;
  final Color secondaryPressed;
  final Color secondaryTint;

  final Color info;
  final Color onInfo;

  final Color danger;
  final Color dangerPressed;
  final Color onDanger;

  final Color toastSurface;
  final Color toastOnSurface;
  final Color toastSubtleInk;

  // Semantic POS Floor, LAN, and Analytics Roles
  final Color tableFreeBg;
  final Color tableFreeBorder;
  final Color tableSeatedColor;
  final Color tableDiningColor;
  final Color tableBillingColor;
  final Color tableOverdueColor;

  final Color lanOnlineColor;
  final Color lanWarningColor;
  final Color lanOfflineColor;

  final Color chartPrimary;
  final Color chartSecondary;
  final Color chartTertiary;
  final Color chartDanger;

  final bool isDark;

  // Surface elevation aliases
  Color get surfaceDefault => surfaceCard;
  Color get surfaceHigh => surfaceElevated;
  Color get surfaceHighest => surfaceHover;
  Color get hairlineBorder => border;
  Color get focusBorder => borderStrong;

  static final PgDesignTokens light = PgDesignTokens(
    canvas: AppColors.lightCanvas,
    surfaceLowest: AppColors.lightSurfaceLowest,
    surfaceLow: AppColors.lightSurfaceLow,
    surfaceCard: AppColors.lightSurfaceCard,
    surfaceElevated: AppColors.lightSurfaceElevated,
    surfaceHover: AppColors.lightSurfaceHover,
    border: AppColors.lightBorder,
    borderStrong: AppColors.lightBorderStrong,
    textPrimary: AppColors.lightTextPrimary,
    textSecondary: AppColors.lightTextSecondary,
    textMuted: AppColors.lightTextMuted,
    primary: AppColors.lightPrimary,
    onPrimary: AppColors.lightOnPrimary,
    primaryPressed: AppColors.lightPrimaryPressed,
    primaryTint: AppColors.lightPrimary.withValues(alpha: 0.10),
    secondary: AppColors.lightSecondary,
    onSecondary: AppColors.lightOnSecondary,
    secondaryPressed: AppColors.lightSecondaryPressed,
    secondaryTint: AppColors.lightSecondary.withValues(alpha: 0.12),
    info: AppColors.lightInfo,
    onInfo: AppColors.lightOnInfo,
    danger: AppColors.lightDanger,
    dangerPressed: AppColors.lightDangerPressed,
    onDanger: AppColors.lightOnDanger,
    toastSurface: AppColors.lightToastSurface,
    toastOnSurface: AppColors.lightToastOnSurface,
    toastSubtleInk: AppColors.lightToastSubtleInk,
    tableFreeBg: AppColors.lightSurfaceCard,
    tableFreeBorder: AppColors.lightBorder,
    tableSeatedColor: AppColors.lightSecondary,
    tableDiningColor: AppColors.lightPrimary,
    tableBillingColor: AppColors.lightInfo,
    tableOverdueColor: AppColors.lightDanger,
    lanOnlineColor: AppColors.lightPrimary,
    lanWarningColor: AppColors.lightSecondary,
    lanOfflineColor: AppColors.lightDanger,
    chartPrimary: AppColors.lightPrimary,
    chartSecondary: AppColors.lightSecondary,
    chartTertiary: AppColors.lightInfo,
    chartDanger: AppColors.lightDanger,
    isDark: false,
  );

  static final PgDesignTokens dark = PgDesignTokens(
    canvas: AppColors.darkCanvas,
    surfaceLowest: AppColors.darkSurfaceLowest,
    surfaceLow: AppColors.darkSurfaceLow,
    surfaceCard: AppColors.darkSurfaceCard,
    surfaceElevated: AppColors.darkSurfaceElevated,
    surfaceHover: AppColors.darkSurfaceHover,
    border: AppColors.darkBorder,
    borderStrong: AppColors.darkBorderStrong,
    textPrimary: AppColors.darkTextPrimary,
    textSecondary: AppColors.darkTextSecondary,
    textMuted: AppColors.darkTextMuted,
    primary: AppColors.darkPrimary,
    onPrimary: AppColors.darkOnPrimary,
    primaryPressed: AppColors.darkPrimaryPressed,
    primaryTint: AppColors.darkPrimary.withValues(alpha: 0.13),
    secondary: AppColors.darkSecondary,
    onSecondary: AppColors.darkOnSecondary,
    secondaryPressed: AppColors.darkSecondaryPressed,
    secondaryTint: AppColors.darkSecondary.withValues(alpha: 0.14),
    info: AppColors.darkInfo,
    onInfo: AppColors.darkOnInfo,
    danger: AppColors.darkDanger,
    dangerPressed: AppColors.darkDangerPressed,
    onDanger: AppColors.darkOnDanger,
    toastSurface: AppColors.darkToastSurface,
    toastOnSurface: AppColors.darkToastOnSurface,
    toastSubtleInk: AppColors.darkToastSubtleInk,
    tableFreeBg: AppColors.darkSurfaceCard,
    tableFreeBorder: AppColors.darkBorder,
    tableSeatedColor: AppColors.darkSecondary,
    tableDiningColor: AppColors.darkPrimary,
    tableBillingColor: AppColors.darkInfo,
    tableOverdueColor: AppColors.darkDanger,
    lanOnlineColor: AppColors.darkPrimary,
    lanWarningColor: AppColors.darkSecondary,
    lanOfflineColor: AppColors.darkDanger,
    chartPrimary: AppColors.darkPrimary,
    chartSecondary: AppColors.darkSecondary,
    chartTertiary: AppColors.darkInfo,
    chartDanger: AppColors.darkDanger,
    isDark: true,
  );

  /// Clean soft glow in Dark Mode and crisp tinted elevation shadow in Light Mode.
  ///
  /// Automatically flattens when reduced motion is enabled.
  List<BoxShadow> subtleGlow(
    Color color, {
    double intensity = 1.0,
    bool reducedMotion = false,
  }) {
    if (reducedMotion || intensity <= 0) {
      return const [];
    }
    final clamped = intensity.clamp(0.0, 1.5);
    if (!isDark) {
      return [
        BoxShadow(
          color: color.withValues(alpha: (0.14 * clamped).clamp(0.0, 0.24)),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
        BoxShadow(
          color: AppColors.lightTextPrimary.withValues(
            alpha: (0.05 * clamped).clamp(0.0, 0.10),
          ),
          blurRadius: 6,
          offset: const Offset(0, 2),
        ),
      ];
    }
    return [
      BoxShadow(
        color: color.withValues(alpha: (0.18 * clamped).clamp(0.0, 0.36)),
        blurRadius: 8,
        spreadRadius: 0,
      ),
      BoxShadow(
        color: color.withValues(alpha: (0.28 * clamped).clamp(0.0, 0.48)),
        blurRadius: 18,
        spreadRadius: 1,
      ),
    ];
  }

  /// Alias for [subtleGlow].
  List<BoxShadow> glowShadow(
    Color color, {
    double intensity = 1.0,
    bool reducedMotion = false,
  }) => subtleGlow(color, intensity: intensity, reducedMotion: reducedMotion);

  @override
  PgDesignTokens copyWith({
    Color? canvas,
    Color? surfaceLowest,
    Color? surfaceLow,
    Color? surfaceCard,
    Color? surfaceElevated,
    Color? surfaceHover,
    Color? border,
    Color? borderStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? primary,
    Color? onPrimary,
    Color? primaryPressed,
    Color? primaryTint,
    Color? secondary,
    Color? onSecondary,
    Color? secondaryPressed,
    Color? secondaryTint,
    Color? info,
    Color? onInfo,
    Color? danger,
    Color? dangerPressed,
    Color? onDanger,
    Color? toastSurface,
    Color? toastOnSurface,
    Color? toastSubtleInk,
    Color? tableFreeBg,
    Color? tableFreeBorder,
    Color? tableSeatedColor,
    Color? tableDiningColor,
    Color? tableBillingColor,
    Color? tableOverdueColor,
    Color? lanOnlineColor,
    Color? lanWarningColor,
    Color? lanOfflineColor,
    Color? chartPrimary,
    Color? chartSecondary,
    Color? chartTertiary,
    Color? chartDanger,
    bool? isDark,
  }) {
    return PgDesignTokens(
      canvas: canvas ?? this.canvas,
      surfaceLowest: surfaceLowest ?? this.surfaceLowest,
      surfaceLow: surfaceLow ?? this.surfaceLow,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      surfaceHover: surfaceHover ?? this.surfaceHover,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      primaryPressed: primaryPressed ?? this.primaryPressed,
      primaryTint: primaryTint ?? this.primaryTint,
      secondary: secondary ?? this.secondary,
      onSecondary: onSecondary ?? this.onSecondary,
      secondaryPressed: secondaryPressed ?? this.secondaryPressed,
      secondaryTint: secondaryTint ?? this.secondaryTint,
      info: info ?? this.info,
      onInfo: onInfo ?? this.onInfo,
      danger: danger ?? this.danger,
      dangerPressed: dangerPressed ?? this.dangerPressed,
      onDanger: onDanger ?? this.onDanger,
      toastSurface: toastSurface ?? this.toastSurface,
      toastOnSurface: toastOnSurface ?? this.toastOnSurface,
      toastSubtleInk: toastSubtleInk ?? this.toastSubtleInk,
      tableFreeBg: tableFreeBg ?? this.tableFreeBg,
      tableFreeBorder: tableFreeBorder ?? this.tableFreeBorder,
      tableSeatedColor: tableSeatedColor ?? this.tableSeatedColor,
      tableDiningColor: tableDiningColor ?? this.tableDiningColor,
      tableBillingColor: tableBillingColor ?? this.tableBillingColor,
      tableOverdueColor: tableOverdueColor ?? this.tableOverdueColor,
      lanOnlineColor: lanOnlineColor ?? this.lanOnlineColor,
      lanWarningColor: lanWarningColor ?? this.lanWarningColor,
      lanOfflineColor: lanOfflineColor ?? this.lanOfflineColor,
      chartPrimary: chartPrimary ?? this.chartPrimary,
      chartSecondary: chartSecondary ?? this.chartSecondary,
      chartTertiary: chartTertiary ?? this.chartTertiary,
      chartDanger: chartDanger ?? this.chartDanger,
      isDark: isDark ?? this.isDark,
    );
  }

  @override
  PgDesignTokens lerp(covariant ThemeExtension<PgDesignTokens>? other, double t) {
    if (other is! PgDesignTokens) return this;
    return PgDesignTokens(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surfaceLowest: Color.lerp(surfaceLowest, other.surfaceLowest, t)!,
      surfaceLow: Color.lerp(surfaceLow, other.surfaceLow, t)!,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      surfaceHover: Color.lerp(surfaceHover, other.surfaceHover, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      primaryPressed: Color.lerp(primaryPressed, other.primaryPressed, t)!,
      primaryTint: Color.lerp(primaryTint, other.primaryTint, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      onSecondary: Color.lerp(onSecondary, other.onSecondary, t)!,
      secondaryPressed: Color.lerp(
        secondaryPressed,
        other.secondaryPressed,
        t,
      )!,
      secondaryTint: Color.lerp(secondaryTint, other.secondaryTint, t)!,
      info: Color.lerp(info, other.info, t)!,
      onInfo: Color.lerp(onInfo, other.onInfo, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerPressed: Color.lerp(dangerPressed, other.dangerPressed, t)!,
      onDanger: Color.lerp(onDanger, other.onDanger, t)!,
      toastSurface: Color.lerp(toastSurface, other.toastSurface, t)!,
      toastOnSurface: Color.lerp(toastOnSurface, other.toastOnSurface, t)!,
      toastSubtleInk: Color.lerp(toastSubtleInk, other.toastSubtleInk, t)!,
      tableFreeBg: Color.lerp(tableFreeBg, other.tableFreeBg, t)!,
      tableFreeBorder: Color.lerp(tableFreeBorder, other.tableFreeBorder, t)!,
      tableSeatedColor: Color.lerp(
        tableSeatedColor,
        other.tableSeatedColor,
        t,
      )!,
      tableDiningColor: Color.lerp(
        tableDiningColor,
        other.tableDiningColor,
        t,
      )!,
      tableBillingColor: Color.lerp(
        tableBillingColor,
        other.tableBillingColor,
        t,
      )!,
      tableOverdueColor: Color.lerp(
        tableOverdueColor,
        other.tableOverdueColor,
        t,
      )!,
      lanOnlineColor: Color.lerp(lanOnlineColor, other.lanOnlineColor, t)!,
      lanWarningColor: Color.lerp(lanWarningColor, other.lanWarningColor, t)!,
      lanOfflineColor: Color.lerp(lanOfflineColor, other.lanOfflineColor, t)!,
      chartPrimary: Color.lerp(chartPrimary, other.chartPrimary, t)!,
      chartSecondary: Color.lerp(chartSecondary, other.chartSecondary, t)!,
      chartTertiary: Color.lerp(chartTertiary, other.chartTertiary, t)!,
      chartDanger: Color.lerp(chartDanger, other.chartDanger, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

/// Convenience accessor for [PgDesignTokens] and [ColorScheme] from any [BuildContext].
extension PgThemeContextX on BuildContext {
  PgDesignTokens get pgTokens =>
      Theme.of(this).extension<PgDesignTokens>() ?? PgDesignTokens.dark;

  ColorScheme get pgColors => Theme.of(this).colorScheme;
}

/// PlateGrid 4/8/12/16/24/32px spacing grid & touch target constants.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;

  static const double minTouchTarget = 48;
  static const double sidebarWidth = 240;
  static const double railWidth = 72;
}

/// PlateGrid geometry radii.
abstract final class AppRadius {
  static const double card = 14;
  static const double control = 12;
  static const double pill = 999;

  static const BorderRadius cardBorder = BorderRadius.all(Radius.circular(card));
  static const BorderRadius controlBorder = BorderRadius.all(
    Radius.circular(control),
  );
  static const BorderRadius pillBorder = BorderRadius.all(Radius.circular(pill));
}

/// Offline-safe PlateGrid typography hierarchy.
///
/// Uses `Plus Jakarta Sans` for UI/headings and `JetBrains Mono` with tabular
/// figures for prices, timers, bill numbers, IPs, ports, and session IDs.
abstract final class AppTextStyles {
  static const String uiFontFamily = 'Plus Jakarta Sans';
  static const String monoFontFamily = 'JetBrains Mono';

  static const List<String> uiFallback = <String>[
    'Segoe UI',
    'Roboto',
    'Helvetica Neue',
    'Arial',
    'sans-serif',
  ];

  static const List<String> monoFallback = <String>[
    'Cascadia Mono',
    'Consolas',
    'Menlo',
    'Courier New',
    'monospace',
  ];

  static const List<FontFeature> tabular = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  static const TextStyle display = TextStyle(
    fontFamily: uiFontFamily,
    fontFamilyFallback: uiFallback,
    fontSize: 28,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.5,
    height: 1.2,
  );

  static const TextStyle h1 = TextStyle(
    fontFamily: uiFontFamily,
    fontFamilyFallback: uiFallback,
    fontSize: 22,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    height: 1.25,
  );

  static const TextStyle h2 = TextStyle(
    fontFamily: uiFontFamily,
    fontFamilyFallback: uiFallback,
    fontSize: 18,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
    height: 1.3,
  );

  static const TextStyle h3 = TextStyle(
    fontFamily: uiFontFamily,
    fontFamilyFallback: uiFallback,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 1.35,
  );

  static const TextStyle body = TextStyle(
    fontFamily: uiFontFamily,
    fontFamilyFallback: uiFallback,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.45,
  );

  static const TextStyle bodyMedium = TextStyle(
    fontFamily: uiFontFamily,
    fontFamilyFallback: uiFallback,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.45,
  );

  static const TextStyle caption = TextStyle(
    fontFamily: uiFontFamily,
    fontFamilyFallback: uiFallback,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.35,
  );

  static const TextStyle label = TextStyle(
    fontFamily: uiFontFamily,
    fontFamilyFallback: uiFallback,
    fontSize: 11,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.8,
    height: 1.2,
  );

  static const TextStyle monoLarge = TextStyle(
    fontFamily: monoFontFamily,
    fontFamilyFallback: monoFallback,
    fontSize: 24,
    fontWeight: FontWeight.w700,
    fontFeatures: tabular,
    height: 1.2,
  );

  static const TextStyle monoMedium = TextStyle(
    fontFamily: monoFontFamily,
    fontFamilyFallback: monoFallback,
    fontSize: 16,
    fontWeight: FontWeight.w600,
    fontFeatures: tabular,
    height: 1.3,
  );

  static const TextStyle mono = TextStyle(
    fontFamily: monoFontFamily,
    fontFamilyFallback: monoFallback,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    fontFeatures: tabular,
    height: 1.35,
  );

  static const TextStyle monoSmall = TextStyle(
    fontFamily: monoFontFamily,
    fontFamilyFallback: monoFallback,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    fontFeatures: tabular,
    height: 1.3,
  );
}

/// PlateGrid Material 3 theme builders for Dual-Mode "Agave Teal & Antique Brass".
abstract final class PlateGridTheme {
  /// Dark Mode (Deep Ink Theme — Evening Dining & KDS).
  static ThemeData dark() {
    final tokens = PgDesignTokens.dark;
    const colorScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: AppColors.darkPrimary,
      onPrimary: AppColors.darkOnPrimary,
      primaryContainer: AppColors.darkPrimaryContainer,
      onPrimaryContainer: AppColors.darkOnPrimaryContainer,
      secondary: AppColors.darkSecondary,
      onSecondary: AppColors.darkOnSecondary,
      secondaryContainer: AppColors.darkSecondaryContainer,
      onSecondaryContainer: AppColors.darkOnSecondaryContainer,
      tertiary: AppColors.darkInfo,
      onTertiary: AppColors.darkOnInfo,
      tertiaryContainer: AppColors.darkInfoContainer,
      onTertiaryContainer: AppColors.darkOnInfoContainer,
      error: AppColors.darkDanger,
      onError: AppColors.darkOnDanger,
      errorContainer: AppColors.darkDangerContainer,
      onErrorContainer: AppColors.darkOnDangerContainer,
      surface: AppColors.darkCanvas,
      onSurface: AppColors.darkTextPrimary,
      onSurfaceVariant: AppColors.darkTextSecondary,
      outline: AppColors.darkBorderStrong,
      outlineVariant: AppColors.darkBorder,
      surfaceContainerLowest: AppColors.darkSurfaceLowest,
      surfaceContainerLow: AppColors.darkSurfaceLow,
      surfaceContainer: AppColors.darkSurfaceCard,
      surfaceContainerHigh: AppColors.darkSurfaceElevated,
      surfaceContainerHighest: AppColors.darkSurfaceHover,
      inverseSurface: AppColors.darkToastSurface,
      onInverseSurface: AppColors.darkToastOnSurface,
      inversePrimary: AppColors.lightPrimary,
    );

    return _buildTheme(
      colorScheme: colorScheme,
      tokens: tokens,
    );
  }

  /// Unified dark theme for KDS & test harnesses.
  static ThemeData darkKds() => dark();

  /// Light Mode (Alabaster White Theme — Daytime Counters & Sunlit Cafes).
  static ThemeData light() {
    final tokens = PgDesignTokens.light;
    const colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.lightPrimary,
      onPrimary: AppColors.lightOnPrimary,
      primaryContainer: AppColors.lightPrimaryContainer,
      onPrimaryContainer: AppColors.lightOnPrimaryContainer,
      secondary: AppColors.lightSecondary,
      onSecondary: AppColors.lightOnSecondary,
      secondaryContainer: AppColors.lightSecondaryContainer,
      onSecondaryContainer: AppColors.lightOnSecondaryContainer,
      tertiary: AppColors.lightInfo,
      onTertiary: AppColors.lightOnInfo,
      tertiaryContainer: AppColors.lightInfoContainer,
      onTertiaryContainer: AppColors.lightOnInfoContainer,
      error: AppColors.lightDanger,
      onError: AppColors.lightOnDanger,
      errorContainer: AppColors.lightDangerContainer,
      onErrorContainer: AppColors.lightOnDangerContainer,
      surface: AppColors.lightCanvas,
      onSurface: AppColors.lightTextPrimary,
      onSurfaceVariant: AppColors.lightTextSecondary,
      outline: AppColors.lightBorderStrong,
      outlineVariant: AppColors.lightBorder,
      surfaceContainerLowest: AppColors.lightSurfaceLowest,
      surfaceContainerLow: AppColors.lightSurfaceLow,
      surfaceContainer: AppColors.lightSurfaceCard,
      surfaceContainerHigh: AppColors.lightSurfaceElevated,
      surfaceContainerHighest: AppColors.lightSurfaceHover,
      inverseSurface: AppColors.lightToastSurface,
      onInverseSurface: AppColors.lightToastOnSurface,
      inversePrimary: AppColors.darkPrimary,
    );

    return _buildTheme(
      colorScheme: colorScheme,
      tokens: tokens,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme colorScheme,
    required PgDesignTokens tokens,
  }) {
    return ThemeData(
      useMaterial3: true,
      brightness: colorScheme.brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: tokens.canvas,
      canvasColor: tokens.canvas,
      fontFamily: AppTextStyles.uiFontFamily,
      fontFamilyFallback: AppTextStyles.uiFallback,
      extensions: <ThemeExtension<dynamic>>[tokens],
      textTheme: _buildTextTheme(tokens.textPrimary, tokens.textSecondary),
      dividerTheme: DividerThemeData(
        color: tokens.border,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: tokens.surfaceLow,
        foregroundColor: tokens.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: AppTextStyles.uiFontFamily,
          fontFamilyFallback: AppTextStyles.uiFallback,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: tokens.textPrimary,
        ),
        shape: Border(bottom: BorderSide(color: tokens.border)),
      ),
      cardTheme: CardThemeData(
        color: tokens.surfaceCard,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardBorder,
          side: BorderSide(color: tokens.border),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: tokens.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          side: BorderSide(color: tokens.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.surfaceLowest,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
        hintStyle: AppTextStyles.body.copyWith(color: tokens.textMuted),
        labelStyle: AppTextStyles.bodyMedium.copyWith(
          color: tokens.textSecondary,
        ),
        border: OutlineInputBorder(
          borderRadius: AppRadius.controlBorder,
          borderSide: BorderSide(color: tokens.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.controlBorder,
          borderSide: BorderSide(color: tokens.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.controlBorder,
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AppRadius.controlBorder,
          borderSide: BorderSide(color: colorScheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: AppRadius.controlBorder,
          borderSide: BorderSide(color: colorScheme.error, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(
            Size(0, AppSpacing.minTouchTarget),
          ),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return tokens.surfaceHover;
            }
            if (states.contains(WidgetState.pressed)) {
              return tokens.primaryPressed;
            }
            return colorScheme.primary;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return tokens.textMuted;
            }
            return colorScheme.onPrimary;
          }),
          elevation: const WidgetStatePropertyAll(0),
          shape: const WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: AppRadius.controlBorder),
          ),
          textStyle: WidgetStatePropertyAll(
            AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, AppSpacing.minTouchTarget),
          backgroundColor: colorScheme.primary,
          foregroundColor: colorScheme.onPrimary,
          shape: const RoundedRectangleBorder(
            borderRadius: AppRadius.controlBorder,
          ),
          textStyle: AppTextStyles.bodyMedium.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, AppSpacing.minTouchTarget),
          foregroundColor: tokens.textPrimary,
          backgroundColor: tokens.surfaceCard,
          side: BorderSide(color: tokens.border),
          shape: const RoundedRectangleBorder(
            borderRadius: AppRadius.controlBorder,
          ),
          textStyle: AppTextStyles.bodyMedium.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, AppSpacing.minTouchTarget),
          foregroundColor: colorScheme.primary,
          shape: const RoundedRectangleBorder(
            borderRadius: AppRadius.controlBorder,
          ),
          textStyle: AppTextStyles.bodyMedium.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: tokens.surfaceElevated,
        selectedColor: tokens.primaryTint,
        disabledColor: tokens.surfaceLow,
        side: BorderSide(color: tokens.border),
        shape: const RoundedRectangleBorder(
          borderRadius: AppRadius.pillBorder,
        ),
        labelStyle: AppTextStyles.caption.copyWith(
          color: tokens.textPrimary,
          fontWeight: FontWeight.w600,
        ),
        secondaryLabelStyle: AppTextStyles.caption.copyWith(
          color: colorScheme.primary,
          fontWeight: FontWeight.w700,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: tokens.surfaceLow,
        surfaceTintColor: Colors.transparent,
        indicatorColor: tokens.primaryTint,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return AppTextStyles.label.copyWith(
            letterSpacing: 0.2,
            color: selected ? colorScheme.primary : tokens.textSecondary,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 20,
            color: selected ? colorScheme.primary : tokens.textSecondary,
          );
        }),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return tokens.onPrimary;
          }
          return tokens.textSecondary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return tokens.primary;
          }
          return tokens.surfaceHover;
        }),
        trackOutlineColor: WidgetStatePropertyAll(tokens.border),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return tokens.primary;
          }
          return Colors.transparent;
        }),
        checkColor: WidgetStatePropertyAll(tokens.onPrimary),
        side: BorderSide(color: tokens.borderStrong, width: 1.5),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: tokens.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.controlBorder,
          side: BorderSide(color: tokens.border),
        ),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: tokens.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: tokens.surfaceLow,
        headerForegroundColor: tokens.textPrimary,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardBorder,
          side: BorderSide(color: tokens.border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: tokens.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardBorder,
          side: BorderSide(color: tokens.border),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: tokens.toastSurface,
        contentTextStyle: AppTextStyles.body.copyWith(
          color: tokens.toastOnSurface,
          fontWeight: FontWeight.w600,
        ),
        shape: const RoundedRectangleBorder(
          borderRadius: AppRadius.controlBorder,
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  static TextTheme _buildTextTheme(Color primary, Color secondary) {
    return TextTheme(
      displayLarge: AppTextStyles.display.copyWith(color: primary),
      headlineLarge: AppTextStyles.h1.copyWith(color: primary),
      headlineMedium: AppTextStyles.h2.copyWith(color: primary),
      titleMedium: AppTextStyles.h3.copyWith(color: primary),
      bodyLarge: AppTextStyles.bodyMedium.copyWith(color: primary),
      bodyMedium: AppTextStyles.body.copyWith(color: primary),
      bodySmall: AppTextStyles.caption.copyWith(color: secondary),
      labelLarge: AppTextStyles.bodyMedium.copyWith(
        color: primary,
        fontWeight: FontWeight.w600,
      ),
      labelMedium: AppTextStyles.caption.copyWith(color: secondary),
      labelSmall: AppTextStyles.label.copyWith(color: secondary),
    );
  }
}
