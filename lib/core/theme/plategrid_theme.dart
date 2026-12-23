import 'package:flutter/material.dart';

export 'pg_motion.dart';

/// PlateGrid Local Theme 04 — "Neon Apricot & Carbon Ink" color palette.
///
/// Dark-first cyber-hospitality tokens with WCAG AA+ contrast pairs.
/// Legacy token names (`burntSaffron`, `deepTeal`, `warmIvory`, etc.) are mapped
/// to the new Theme 04 palette so existing imports migrate cleanly without any
/// legacy orange or cream canvas leaking into the UI.
abstract final class AppColors {
  // Core Canvas & Tonal Elevation Ladder (Dark-First)
  static const Color carbonInk = Color(0xFF0A0F18);
  static const Color surfaceLowest = Color(0xFF070B12);
  static const Color surfaceLow = Color(0xFF0F1623);
  static const Color surfaceDefault = Color(0xFF151D2C);
  static const Color surfaceHigh = Color(0xFF1C2638);
  static const Color surfaceHighest = Color(0xFF243147);
  static const Color hairlineBorder = Color(0xFF243044);
  static const Color focusBorder = Color(0xFF3B4D6B);

  // Brand & Semantic Accents
  static const Color electricApricot = Color(0xFFFF5E25);
  static const Color electricApricotPressed = Color(0xFFD9410C);
  static const Color electricApricotSoft = Color(0xFF2A1817);

  static const Color neonCyan = Color(0xFF00D8B4);
  static const Color neonCyanPressed = Color(0xFF00A88C);
  static const Color neonCyanSoft = Color(0xFF0D282C);

  static const Color cyberViolet = Color(0xFF7D38FF);
  static const Color cyberVioletPressed = Color(0xFF6222DC);
  static const Color cyberVioletSoft = Color(0xFF1E1638);

  static const Color dangerRed = Color(0xFFFF3B5C);
  static const Color dangerRedSoft = Color(0xFF2E1421);

  static const Color amberWarn = Color(0xFFFFB020);
  static const Color amberWarnSoft = Color(0xFF2C2214);

  // Typography & High-Contrast Surfaces
  static const Color lightAsh = Color(0xFFEBEFF4);
  static const Color mutedAsh = Color(0xFF94A3B8);
  static const Color subtleAsh = Color(0xFF64748B);
  static const Color toastSurface = Color(0xFFF1F5F9);
  static const Color toastOnSurface = Color(0xFF0A0F18);
  static const Color toastSubtleInk = Color(0xFF475569);

  // Clean Eye-Friendly Off-White Matte Counterpart Tokens
  static const Color lightCanvas = Color(0xFFE4E8EE);
  static const Color lightSurface = Color(0xFFF0F3F7);
  static const Color lightSurfaceAlt = Color(0xFFE3E8F0);
  static const Color lightInkPrimary = Color(0xFF131A24);
  static const Color lightInkSecondary = Color(0xFF435166);
  static const Color lightInkMuted = Color(0xFF607087);
  static const Color lightHairline = Color(0xFFC8D1DE);

  // Unified Semantic Aliases (maintains symbol compatibility while purging orange/cream)
  static const Color obsidianSlate = carbonInk;
  static const Color elevatedObsidian = surfaceDefault;
  static const Color warmIvory = carbonInk;
  static const Color pureSurface = lightSurface;

  static const Color burntSaffron = electricApricot;
  static const Color burntSaffronPressed = electricApricotPressed;
  static const Color burntSaffronSoft = electricApricotSoft;

  static const Color deepTeal = neonCyan;
  static const Color deepTealSoft = neonCyanSoft;

  static const Color warmAmber = amberWarn;
  static const Color warmAmberSoft = amberWarnSoft;

  static const Color crimson = dangerRed;
  static const Color crimsonSoft = dangerRedSoft;

  static const Color textLightPrimary = lightAsh;
  static const Color textLightSecondary = mutedAsh;
  static const Color textLightMuted = subtleAsh;

  static const Color textDarkPrimary = lightAsh;
  static const Color textDarkSecondary = mutedAsh;

  static const Color borderLight = hairlineBorder;
  static const Color borderDark = hairlineBorder;

  static const Color subtleLightFill = surfaceHigh;
  static const Color subtleDarkFill = surfaceHigh;
}

/// Strongly typed design tokens attached as a Material [ThemeExtension].
@immutable
class PgDesignTokens extends ThemeExtension<PgDesignTokens> {
  const PgDesignTokens({
    required this.canvas,
    required this.surfaceLowest,
    required this.surfaceLow,
    required this.surfaceDefault,
    required this.surfaceHigh,
    required this.surfaceHighest,
    required this.hairlineBorder,
    required this.focusBorder,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.electricApricot,
    required this.neonCyan,
    required this.cyberViolet,
    required this.amberWarn,
    required this.dangerRed,
    required this.statusVacantBg,
    required this.statusVacantBorder,
    required this.statusLiveBg,
    required this.statusLiveInk,
    required this.statusLiveGlow,
    required this.statusDiningBg,
    required this.statusDiningInk,
    required this.statusDiningGlow,
    required this.statusRushBg,
    required this.statusRushInk,
    required this.statusRushGlow,
    required this.lanSyncColor,
    required this.toastSurface,
    required this.toastOnSurface,
    required this.toastSubtleInk,
    required this.chartRevenue,
    required this.chartOrders,
    required this.chartCategory,
    required this.isDark,
  });

  final Color canvas;
  final Color surfaceLowest;
  final Color surfaceLow;
  final Color surfaceDefault;
  final Color surfaceHigh;
  final Color surfaceHighest;
  final Color hairlineBorder;
  final Color focusBorder;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color electricApricot;
  final Color neonCyan;
  final Color cyberViolet;
  final Color amberWarn;
  final Color dangerRed;
  final Color statusVacantBg;
  final Color statusVacantBorder;
  final Color statusLiveBg;
  final Color statusLiveInk;
  final Color statusLiveGlow;
  final Color statusDiningBg;
  final Color statusDiningInk;
  final Color statusDiningGlow;
  final Color statusRushBg;
  final Color statusRushInk;
  final Color statusRushGlow;
  final Color lanSyncColor;
  final Color toastSurface;
  final Color toastOnSurface;
  final Color toastSubtleInk;
  final Color chartRevenue;
  final Color chartOrders;
  final Color chartCategory;
  final bool isDark;

  static const PgDesignTokens dark = PgDesignTokens(
    canvas: AppColors.carbonInk,
    surfaceLowest: AppColors.surfaceLowest,
    surfaceLow: AppColors.surfaceLow,
    surfaceDefault: AppColors.surfaceDefault,
    surfaceHigh: AppColors.surfaceHigh,
    surfaceHighest: AppColors.surfaceHighest,
    hairlineBorder: AppColors.hairlineBorder,
    focusBorder: AppColors.focusBorder,
    textPrimary: AppColors.lightAsh,
    textSecondary: AppColors.mutedAsh,
    textMuted: AppColors.subtleAsh,
    electricApricot: AppColors.electricApricot,
    neonCyan: AppColors.neonCyan,
    cyberViolet: AppColors.cyberViolet,
    amberWarn: AppColors.amberWarn,
    dangerRed: AppColors.dangerRed,
    statusVacantBg: AppColors.surfaceDefault,
    statusVacantBorder: Color(0xFF2A374E),
    statusLiveBg: AppColors.electricApricot,
    statusLiveInk: AppColors.carbonInk,
    statusLiveGlow: AppColors.electricApricot,
    statusDiningBg: AppColors.neonCyan,
    statusDiningInk: AppColors.carbonInk,
    statusDiningGlow: AppColors.neonCyan,
    statusRushBg: AppColors.cyberViolet,
    statusRushInk: Color(0xFFFFFFFF),
    statusRushGlow: AppColors.cyberViolet,
    lanSyncColor: AppColors.neonCyan,
    toastSurface: AppColors.toastSurface,
    toastOnSurface: AppColors.toastOnSurface,
    toastSubtleInk: AppColors.toastSubtleInk,
    chartRevenue: AppColors.neonCyan,
    chartOrders: AppColors.electricApricot,
    chartCategory: AppColors.cyberViolet,
    isDark: true,
  );

  static const PgDesignTokens light = PgDesignTokens(
    canvas: AppColors.lightCanvas,
    surfaceLowest: Color(0xFFE7ECF2),
    surfaceLow: Color(0xFFEBEEF3),
    surfaceDefault: AppColors.lightSurface,
    surfaceHigh: AppColors.lightSurfaceAlt,
    surfaceHighest: Color(0xFFD5DDE8),
    hairlineBorder: AppColors.lightHairline,
    focusBorder: Color(0xFF8896AA),
    textPrimary: AppColors.lightInkPrimary,
    textSecondary: AppColors.lightInkSecondary,
    textMuted: AppColors.lightInkMuted,
    electricApricot: AppColors.electricApricotPressed,
    neonCyan: AppColors.neonCyanPressed,
    cyberViolet: AppColors.cyberVioletPressed,
    amberWarn: Color(0xFFD97706),
    dangerRed: Color(0xFFE11D48),
    statusVacantBg: AppColors.lightSurface,
    statusVacantBorder: AppColors.lightHairline,
    statusLiveBg: AppColors.electricApricotPressed,
    statusLiveInk: Color(0xFFF8FAFC),
    statusLiveGlow: AppColors.electricApricotPressed,
    statusDiningBg: AppColors.neonCyanPressed,
    statusDiningInk: Color(0xFFF8FAFC),
    statusDiningGlow: AppColors.neonCyanPressed,
    statusRushBg: AppColors.cyberVioletPressed,
    statusRushInk: Color(0xFFF8FAFC),
    statusRushGlow: AppColors.cyberVioletPressed,
    lanSyncColor: AppColors.neonCyanPressed,
    toastSurface: AppColors.surfaceDefault,
    toastOnSurface: AppColors.lightAsh,
    toastSubtleInk: AppColors.mutedAsh,
    chartRevenue: AppColors.neonCyanPressed,
    chartOrders: AppColors.electricApricotPressed,
    chartCategory: AppColors.cyberVioletPressed,
    isDark: false,
  );

  /// Controlled dual-layer semantic glow for live statuses and primary CTA hover.
  ///
  /// Automatically flattens when reduced motion or high contrast is enabled.
  List<BoxShadow> glowShadow(
    Color color, {
    double intensity = 1.0,
    bool reducedMotion = false,
  }) {
    if (reducedMotion || !isDark || intensity <= 0) {
      return const [];
    }
    final clamped = intensity.clamp(0.0, 1.5);
    return [
      BoxShadow(
        color: color.withValues(alpha: (0.20 * clamped).clamp(0.0, 0.45)),
        blurRadius: 6,
        spreadRadius: 0,
      ),
      BoxShadow(
        color: color.withValues(alpha: (0.34 * clamped).clamp(0.0, 0.55)),
        blurRadius: 18,
        spreadRadius: 1,
      ),
    ];
  }

  @override
  PgDesignTokens copyWith({
    Color? canvas,
    Color? surfaceLowest,
    Color? surfaceLow,
    Color? surfaceDefault,
    Color? surfaceHigh,
    Color? surfaceHighest,
    Color? hairlineBorder,
    Color? focusBorder,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? electricApricot,
    Color? neonCyan,
    Color? cyberViolet,
    Color? amberWarn,
    Color? dangerRed,
    Color? statusVacantBg,
    Color? statusVacantBorder,
    Color? statusLiveBg,
    Color? statusLiveInk,
    Color? statusLiveGlow,
    Color? statusDiningBg,
    Color? statusDiningInk,
    Color? statusDiningGlow,
    Color? statusRushBg,
    Color? statusRushInk,
    Color? statusRushGlow,
    Color? lanSyncColor,
    Color? toastSurface,
    Color? toastOnSurface,
    Color? toastSubtleInk,
    Color? chartRevenue,
    Color? chartOrders,
    Color? chartCategory,
    bool? isDark,
  }) {
    return PgDesignTokens(
      canvas: canvas ?? this.canvas,
      surfaceLowest: surfaceLowest ?? this.surfaceLowest,
      surfaceLow: surfaceLow ?? this.surfaceLow,
      surfaceDefault: surfaceDefault ?? this.surfaceDefault,
      surfaceHigh: surfaceHigh ?? this.surfaceHigh,
      surfaceHighest: surfaceHighest ?? this.surfaceHighest,
      hairlineBorder: hairlineBorder ?? this.hairlineBorder,
      focusBorder: focusBorder ?? this.focusBorder,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      electricApricot: electricApricot ?? this.electricApricot,
      neonCyan: neonCyan ?? this.neonCyan,
      cyberViolet: cyberViolet ?? this.cyberViolet,
      amberWarn: amberWarn ?? this.amberWarn,
      dangerRed: dangerRed ?? this.dangerRed,
      statusVacantBg: statusVacantBg ?? this.statusVacantBg,
      statusVacantBorder: statusVacantBorder ?? this.statusVacantBorder,
      statusLiveBg: statusLiveBg ?? this.statusLiveBg,
      statusLiveInk: statusLiveInk ?? this.statusLiveInk,
      statusLiveGlow: statusLiveGlow ?? this.statusLiveGlow,
      statusDiningBg: statusDiningBg ?? this.statusDiningBg,
      statusDiningInk: statusDiningInk ?? this.statusDiningInk,
      statusDiningGlow: statusDiningGlow ?? this.statusDiningGlow,
      statusRushBg: statusRushBg ?? this.statusRushBg,
      statusRushInk: statusRushInk ?? this.statusRushInk,
      statusRushGlow: statusRushGlow ?? this.statusRushGlow,
      lanSyncColor: lanSyncColor ?? this.lanSyncColor,
      toastSurface: toastSurface ?? this.toastSurface,
      toastOnSurface: toastOnSurface ?? this.toastOnSurface,
      toastSubtleInk: toastSubtleInk ?? this.toastSubtleInk,
      chartRevenue: chartRevenue ?? this.chartRevenue,
      chartOrders: chartOrders ?? this.chartOrders,
      chartCategory: chartCategory ?? this.chartCategory,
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
      surfaceDefault: Color.lerp(surfaceDefault, other.surfaceDefault, t)!,
      surfaceHigh: Color.lerp(surfaceHigh, other.surfaceHigh, t)!,
      surfaceHighest: Color.lerp(surfaceHighest, other.surfaceHighest, t)!,
      hairlineBorder: Color.lerp(hairlineBorder, other.hairlineBorder, t)!,
      focusBorder: Color.lerp(focusBorder, other.focusBorder, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      electricApricot: Color.lerp(electricApricot, other.electricApricot, t)!,
      neonCyan: Color.lerp(neonCyan, other.neonCyan, t)!,
      cyberViolet: Color.lerp(cyberViolet, other.cyberViolet, t)!,
      amberWarn: Color.lerp(amberWarn, other.amberWarn, t)!,
      dangerRed: Color.lerp(dangerRed, other.dangerRed, t)!,
      statusVacantBg: Color.lerp(statusVacantBg, other.statusVacantBg, t)!,
      statusVacantBorder:
          Color.lerp(statusVacantBorder, other.statusVacantBorder, t)!,
      statusLiveBg: Color.lerp(statusLiveBg, other.statusLiveBg, t)!,
      statusLiveInk: Color.lerp(statusLiveInk, other.statusLiveInk, t)!,
      statusLiveGlow: Color.lerp(statusLiveGlow, other.statusLiveGlow, t)!,
      statusDiningBg: Color.lerp(statusDiningBg, other.statusDiningBg, t)!,
      statusDiningInk: Color.lerp(statusDiningInk, other.statusDiningInk, t)!,
      statusDiningGlow:
          Color.lerp(statusDiningGlow, other.statusDiningGlow, t)!,
      statusRushBg: Color.lerp(statusRushBg, other.statusRushBg, t)!,
      statusRushInk: Color.lerp(statusRushInk, other.statusRushInk, t)!,
      statusRushGlow: Color.lerp(statusRushGlow, other.statusRushGlow, t)!,
      lanSyncColor: Color.lerp(lanSyncColor, other.lanSyncColor, t)!,
      toastSurface: Color.lerp(toastSurface, other.toastSurface, t)!,
      toastOnSurface: Color.lerp(toastOnSurface, other.toastOnSurface, t)!,
      toastSubtleInk: Color.lerp(toastSubtleInk, other.toastSubtleInk, t)!,
      chartRevenue: Color.lerp(chartRevenue, other.chartRevenue, t)!,
      chartOrders: Color.lerp(chartOrders, other.chartOrders, t)!,
      chartCategory: Color.lerp(chartCategory, other.chartCategory, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

/// Convenience accessor for [PgDesignTokens] from any [BuildContext].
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

/// PlateGrid Material 3 theme builders for Neon Apricot & Carbon Ink.
abstract final class PlateGridTheme {
  /// Primary dark-first Neon Apricot & Carbon Ink theme across all screens.
  static ThemeData dark() {
    const tokens = PgDesignTokens.dark;
    const colorScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: AppColors.electricApricot,
      onPrimary: AppColors.carbonInk,
      primaryContainer: AppColors.electricApricotSoft,
      onPrimaryContainer: AppColors.electricApricot,
      secondary: AppColors.neonCyan,
      onSecondary: AppColors.carbonInk,
      secondaryContainer: AppColors.neonCyanSoft,
      onSecondaryContainer: AppColors.neonCyan,
      tertiary: AppColors.cyberViolet,
      onTertiary: Color(0xFFFFFFFF),
      tertiaryContainer: AppColors.cyberVioletSoft,
      onTertiaryContainer: Color(0xFFD6C2FF),
      error: AppColors.dangerRed,
      onError: Color(0xFFFFFFFF),
      errorContainer: AppColors.dangerRedSoft,
      onErrorContainer: AppColors.dangerRed,
      surface: AppColors.carbonInk,
      onSurface: AppColors.lightAsh,
      onSurfaceVariant: AppColors.mutedAsh,
      outline: AppColors.focusBorder,
      outlineVariant: AppColors.hairlineBorder,
      surfaceContainerLowest: AppColors.surfaceLowest,
      surfaceContainerLow: AppColors.surfaceLow,
      surfaceContainer: AppColors.surfaceDefault,
      surfaceContainerHigh: AppColors.surfaceHigh,
      surfaceContainerHighest: AppColors.surfaceHighest,
      inverseSurface: AppColors.toastSurface,
      onInverseSurface: AppColors.toastOnSurface,
      inversePrimary: AppColors.electricApricotPressed,
    );

    return _buildTheme(
      colorScheme: colorScheme,
      tokens: tokens,
    );
  }

  /// Unified dark theme for KDS & test harnesses.
  static ThemeData darkKds() => dark();

  /// Clean non-orange light counterpart (for optional light-theme overrides/tests).
  static ThemeData light() {
    const tokens = PgDesignTokens.light;
    const colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.electricApricotPressed,
      onPrimary: Color(0xFFFFFFFF),
      primaryContainer: Color(0xFFFFE9E1),
      onPrimaryContainer: Color(0xFF8C2505),
      secondary: AppColors.neonCyanPressed,
      onSecondary: Color(0xFFFFFFFF),
      secondaryContainer: Color(0xFFD8F7F1),
      onSecondaryContainer: Color(0xFF065F50),
      tertiary: AppColors.cyberVioletPressed,
      onTertiary: Color(0xFFFFFFFF),
      tertiaryContainer: Color(0xFFEDE4FF),
      onTertiaryContainer: Color(0xFF4B16B8),
      error: Color(0xFFE11D48),
      onError: Color(0xFFFFFFFF),
      errorContainer: Color(0xFFFFE4EA),
      onErrorContainer: Color(0xFF9F1239),
      surface: AppColors.lightCanvas,
      onSurface: AppColors.lightInkPrimary,
      onSurfaceVariant: AppColors.lightInkSecondary,
      outline: Color(0xFF94A3B8),
      outlineVariant: AppColors.lightHairline,
      surfaceContainerLowest: AppColors.lightSurface,
      surfaceContainerLow: AppColors.lightSurfaceAlt,
      surfaceContainer: AppColors.lightSurface,
      surfaceContainerHigh: AppColors.lightSurfaceAlt,
      surfaceContainerHighest: Color(0xFFDCE4F0),
      inverseSurface: AppColors.surfaceDefault,
      onInverseSurface: AppColors.lightAsh,
      inversePrimary: AppColors.electricApricot,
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
    final isDark = colorScheme.brightness == Brightness.dark;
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
        color: tokens.hairlineBorder,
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
        shape: Border(bottom: BorderSide(color: tokens.hairlineBorder)),
      ),
      cardTheme: CardThemeData(
        color: tokens.surfaceDefault,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardBorder,
          side: BorderSide(color: tokens.hairlineBorder),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: tokens.surfaceHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          side: BorderSide(color: tokens.hairlineBorder),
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
          borderSide: BorderSide(color: tokens.hairlineBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.controlBorder,
          borderSide: BorderSide(color: tokens.hairlineBorder),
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
              return tokens.surfaceHighest;
            }
            if (states.contains(WidgetState.pressed)) {
              return isDark
                  ? AppColors.electricApricotPressed
                  : colorScheme.primary;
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
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, AppSpacing.minTouchTarget),
          foregroundColor: tokens.textPrimary,
          backgroundColor: tokens.surfaceDefault,
          side: BorderSide(color: tokens.hairlineBorder),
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
        backgroundColor: tokens.surfaceHigh,
        selectedColor: colorScheme.primary.withValues(alpha: 0.18),
        disabledColor: tokens.surfaceLow,
        side: BorderSide(color: tokens.hairlineBorder),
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
        indicatorColor: colorScheme.primary.withValues(alpha: 0.16),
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
            return AppColors.carbonInk;
          }
          return tokens.textSecondary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return tokens.neonCyan;
          }
          return tokens.surfaceHighest;
        }),
        trackOutlineColor: WidgetStatePropertyAll(tokens.hairlineBorder),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: tokens.surfaceHigh,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: tokens.surfaceLow,
        headerForegroundColor: tokens.textPrimary,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardBorder,
          side: BorderSide(color: tokens.hairlineBorder),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: tokens.surfaceHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardBorder,
          side: BorderSide(color: tokens.hairlineBorder),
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
