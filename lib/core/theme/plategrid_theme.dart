import 'package:flutter/material.dart';

export 'pg_motion.dart';

/// PlateGrid Local brand & semantic color palette (non-negotiable contract).
abstract final class AppColors {
  // Core Canvas & Surfaces
  static const Color obsidianSlate = Color(0xFF14171F);
  static const Color elevatedObsidian = Color(0xFF1C202B);
  static const Color warmIvory = Color(0xFFF7F5F0);
  static const Color pureSurface = Color(0xFFFFFFFF);

  // Brand & Semantic Accents
  static const Color burntSaffron = Color(0xFFC2511E);
  static const Color burntSaffronPressed = Color(0xFF9F3F14);
  static const Color burntSaffronSoft = Color(0xFFFCEEE7);

  static const Color deepTeal = Color(0xFF0F766E);
  static const Color deepTealSoft = Color(0xFFE6F4F1);

  static const Color warmAmber = Color(0xFFD97706);
  static const Color warmAmberSoft = Color(0xFFFEF3C7);

  static const Color crimson = Color(0xFFDC2626);
  static const Color crimsonSoft = Color(0xFFFEE2E2);

  // Text Colors — Light Canvas
  static const Color textLightPrimary = Color(0xFF14171F);
  static const Color textLightSecondary = Color(0xFF475569);
  static const Color textLightMuted = Color(0xFF64748B);

  // Text Colors — Dark Canvas
  static const Color textDarkPrimary = Color(0xFFF8FAFC);
  static const Color textDarkSecondary = Color(0xFF94A3B8);

  // Borders
  static const Color borderLight = Color(0xFFE5E7EB);
  static const Color borderDark = Color(0xFF2A3040);

  // Neutral Hover/Overlay Surfaces (derived from palette)
  static const Color subtleLightFill = Color(0xFFF1EFE9);
  static const Color subtleDarkFill = Color(0xFF242936);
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
  static const double control = 10;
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
    letterSpacing: 0.4,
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

/// PlateGrid Material 3 theme builders for Light POS and Dark KDS surfaces.
abstract final class PlateGridTheme {
  static ThemeData light() {
    const colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.burntSaffron,
      onPrimary: AppColors.pureSurface,
      primaryContainer: AppColors.burntSaffronSoft,
      onPrimaryContainer: AppColors.burntSaffronPressed,
      secondary: AppColors.deepTeal,
      onSecondary: AppColors.pureSurface,
      secondaryContainer: AppColors.deepTealSoft,
      onSecondaryContainer: AppColors.deepTeal,
      tertiary: AppColors.warmAmber,
      onTertiary: AppColors.pureSurface,
      tertiaryContainer: AppColors.warmAmberSoft,
      onTertiaryContainer: AppColors.obsidianSlate,
      error: AppColors.crimson,
      onError: AppColors.pureSurface,
      errorContainer: AppColors.crimsonSoft,
      onErrorContainer: AppColors.crimson,
      surface: AppColors.warmIvory,
      onSurface: AppColors.textLightPrimary,
      onSurfaceVariant: AppColors.textLightSecondary,
      outline: AppColors.borderLight,
      outlineVariant: AppColors.borderLight,
      surfaceContainerLowest: AppColors.pureSurface,
      surfaceContainerLow: AppColors.pureSurface,
      surfaceContainer: AppColors.subtleLightFill,
      surfaceContainerHigh: AppColors.subtleLightFill,
      surfaceContainerHighest: AppColors.borderLight,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.warmIvory,
      fontFamily: AppTextStyles.uiFontFamily,
      fontFamilyFallback: AppTextStyles.uiFallback,
      textTheme: _buildTextTheme(
        AppColors.textLightPrimary,
        AppColors.textLightSecondary,
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.borderLight,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.pureSurface,
        foregroundColor: AppColors.textLightPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: AppTextStyles.uiFontFamily,
          fontFamilyFallback: AppTextStyles.uiFallback,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: AppColors.textLightPrimary,
        ),
        shape: Border(bottom: BorderSide(color: AppColors.borderLight)),
      ),
      cardTheme: const CardThemeData(
        color: AppColors.pureSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardBorder,
          side: BorderSide(color: AppColors.borderLight),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.pureSurface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
        hintStyle: AppTextStyles.body.copyWith(
          color: AppColors.textLightMuted,
        ),
        labelStyle: AppTextStyles.bodyMedium.copyWith(
          color: AppColors.textLightSecondary,
        ),
        border: const OutlineInputBorder(
          borderRadius: AppRadius.controlBorder,
          borderSide: BorderSide(color: AppColors.borderLight),
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: AppRadius.controlBorder,
          borderSide: BorderSide(color: AppColors.borderLight),
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: AppRadius.controlBorder,
          borderSide: BorderSide(color: AppColors.burntSaffron, width: 1.5),
        ),
        errorBorder: const OutlineInputBorder(
          borderRadius: AppRadius.controlBorder,
          borderSide: BorderSide(color: AppColors.crimson),
        ),
        focusedErrorBorder: const OutlineInputBorder(
          borderRadius: AppRadius.controlBorder,
          borderSide: BorderSide(color: AppColors.crimson, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(
            Size(0, AppSpacing.minTouchTarget),
          ),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return AppColors.borderLight;
            }
            if (states.contains(WidgetState.pressed)) {
              return AppColors.burntSaffronPressed;
            }
            return AppColors.burntSaffron;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return AppColors.textLightMuted;
            }
            return AppColors.pureSurface;
          }),
          elevation: const WidgetStatePropertyAll(0),
          shape: const WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: AppRadius.controlBorder),
          ),
          textStyle: WidgetStatePropertyAll(
            AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, AppSpacing.minTouchTarget),
          foregroundColor: AppColors.textLightPrimary,
          side: const BorderSide(color: AppColors.borderLight),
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
          foregroundColor: AppColors.burntSaffron,
          shape: const RoundedRectangleBorder(
            borderRadius: AppRadius.controlBorder,
          ),
          textStyle: AppTextStyles.bodyMedium.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.subtleLightFill,
        selectedColor: AppColors.burntSaffronSoft,
        disabledColor: AppColors.subtleLightFill,
        side: const BorderSide(color: AppColors.borderLight),
        shape: const RoundedRectangleBorder(
          borderRadius: AppRadius.pillBorder,
        ),
        labelStyle: AppTextStyles.caption.copyWith(
          color: AppColors.textLightPrimary,
          fontWeight: FontWeight.w600,
        ),
        secondaryLabelStyle: AppTextStyles.caption.copyWith(
          color: AppColors.burntSaffronPressed,
          fontWeight: FontWeight.w600,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.pureSurface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: AppColors.burntSaffronSoft,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return AppTextStyles.label.copyWith(
            color: selected
                ? AppColors.burntSaffron
                : AppColors.textLightSecondary,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 20,
            color: selected
                ? AppColors.burntSaffron
                : AppColors.textLightSecondary,
          );
        }),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(AppColors.pureSurface),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return AppColors.deepTeal;
          }
          return AppColors.borderLight;
        }),
      ),
      datePickerTheme: const DatePickerThemeData(
        backgroundColor: AppColors.pureSurface,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: AppColors.obsidianSlate,
        headerForegroundColor: AppColors.textDarkPrimary,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardBorder,
          side: BorderSide(color: AppColors.borderLight),
        ),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: AppColors.pureSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardBorder,
          side: BorderSide(color: AppColors.borderLight),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.obsidianSlate,
        contentTextStyle: AppTextStyles.body.copyWith(
          color: AppColors.textDarkPrimary,
        ),
        shape: const RoundedRectangleBorder(
          borderRadius: AppRadius.controlBorder,
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// High-contrast Obsidian dark theme used for Kitchen Display System (KDS).
  static ThemeData darkKds() {
    const colorScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: AppColors.burntSaffron,
      onPrimary: AppColors.textDarkPrimary,
      primaryContainer: AppColors.burntSaffronPressed,
      onPrimaryContainer: AppColors.textDarkPrimary,
      secondary: AppColors.deepTeal,
      onSecondary: AppColors.textDarkPrimary,
      secondaryContainer: AppColors.deepTeal,
      onSecondaryContainer: AppColors.textDarkPrimary,
      tertiary: AppColors.warmAmber,
      onTertiary: AppColors.obsidianSlate,
      tertiaryContainer: AppColors.warmAmber,
      onTertiaryContainer: AppColors.obsidianSlate,
      error: AppColors.crimson,
      onError: AppColors.textDarkPrimary,
      errorContainer: AppColors.crimson,
      onErrorContainer: AppColors.textDarkPrimary,
      surface: AppColors.obsidianSlate,
      onSurface: AppColors.textDarkPrimary,
      onSurfaceVariant: AppColors.textDarkSecondary,
      outline: AppColors.borderDark,
      outlineVariant: AppColors.borderDark,
      surfaceContainerLowest: AppColors.obsidianSlate,
      surfaceContainerLow: AppColors.elevatedObsidian,
      surfaceContainer: AppColors.elevatedObsidian,
      surfaceContainerHigh: AppColors.subtleDarkFill,
      surfaceContainerHighest: AppColors.borderDark,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.obsidianSlate,
      fontFamily: AppTextStyles.uiFontFamily,
      fontFamilyFallback: AppTextStyles.uiFallback,
      textTheme: _buildTextTheme(
        AppColors.textDarkPrimary,
        AppColors.textDarkSecondary,
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.borderDark,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.elevatedObsidian,
        foregroundColor: AppColors.textDarkPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: AppTextStyles.uiFontFamily,
          fontFamilyFallback: AppTextStyles.uiFallback,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: AppColors.textDarkPrimary,
        ),
        shape: Border(bottom: BorderSide(color: AppColors.borderDark)),
      ),
      cardTheme: const CardThemeData(
        color: AppColors.elevatedObsidian,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardBorder,
          side: BorderSide(color: AppColors.borderDark),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.elevatedObsidian,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
        hintStyle: AppTextStyles.body.copyWith(
          color: AppColors.textDarkSecondary,
        ),
        border: const OutlineInputBorder(
          borderRadius: AppRadius.controlBorder,
          borderSide: BorderSide(color: AppColors.borderDark),
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: AppRadius.controlBorder,
          borderSide: BorderSide(color: AppColors.borderDark),
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: AppRadius.controlBorder,
          borderSide: BorderSide(color: AppColors.burntSaffron, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(
            Size(0, AppSpacing.minTouchTarget),
          ),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return AppColors.borderDark;
            }
            if (states.contains(WidgetState.pressed)) {
              return AppColors.burntSaffronPressed;
            }
            return AppColors.burntSaffron;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return AppColors.textDarkSecondary;
            }
            return AppColors.textDarkPrimary;
          }),
          elevation: const WidgetStatePropertyAll(0),
          shape: const WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: AppRadius.controlBorder),
          ),
          textStyle: WidgetStatePropertyAll(
            AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, AppSpacing.minTouchTarget),
          foregroundColor: AppColors.textDarkPrimary,
          side: const BorderSide(color: AppColors.borderDark),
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
          foregroundColor: AppColors.textDarkPrimary,
          shape: const RoundedRectangleBorder(
            borderRadius: AppRadius.controlBorder,
          ),
          textStyle: AppTextStyles.bodyMedium.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.subtleDarkFill,
        selectedColor: AppColors.burntSaffron,
        side: const BorderSide(color: AppColors.borderDark),
        shape: const RoundedRectangleBorder(
          borderRadius: AppRadius.pillBorder,
        ),
        labelStyle: AppTextStyles.caption.copyWith(
          color: AppColors.textDarkPrimary,
          fontWeight: FontWeight.w600,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: AppColors.elevatedObsidian,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardBorder,
          side: BorderSide(color: AppColors.borderDark),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.elevatedObsidian,
        contentTextStyle: AppTextStyles.body.copyWith(
          color: AppColors.textDarkPrimary,
        ),
        shape: const RoundedRectangleBorder(
          borderRadius: AppRadius.controlBorder,
          side: BorderSide(color: AppColors.borderDark),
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
