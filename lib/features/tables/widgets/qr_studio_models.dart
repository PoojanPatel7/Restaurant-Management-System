import 'package:flutter/material.dart';

/// Print layout formats supported by QR Studio and [QrPdfService].
enum QrPrintFormat {
  tableTent('tableTent', 'Table Tent'),
  sticker('sticker', 'Sticker'),
  a4Standee('a4Standee', 'A4 Standee');

  const QrPrintFormat(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static QrPrintFormat fromWire(String? value) {
    return QrPrintFormat.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => QrPrintFormat.tableTent,
    );
  }
}

/// Intentional print-safe card surfaces independent of POS Light/Dark mode.
enum QrCardSurface {
  printWhite('printWhite', 'Print White'),
  darkSlate('darkSlate', 'Dark Slate');

  const QrCardSurface(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static QrCardSurface fromWire(String? value) {
    return QrCardSurface.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => QrCardSurface.printWhite,
    );
  }
}

/// Curated dual-mode-safe print accent presets (Agave Teal, Antique Brass, Classic Ink).
enum QrAccentPreset {
  agaveTeal('agaveTeal', 'Agave Teal', '#008771', Color(0xFF008771)),
  antiqueBrass('antiqueBrass', 'Antique Brass', '#B68524', Color(0xFFB68524)),
  classicInk('classicInk', 'Classic Ink', '#14221A', Color(0xFF14221A));

  const QrAccentPreset(this.wireValue, this.label, this.hex, this.color);

  final String wireValue;
  final String label;
  final String hex;
  final Color color;

  static QrAccentPreset fromWire(String? value) {
    final normalized = (value ?? '').trim().toLowerCase();
    for (final preset in QrAccentPreset.values) {
      if (preset.wireValue.toLowerCase() == normalized ||
          preset.hex.toLowerCase() == normalized) {
        return preset;
      }
    }
    return QrAccentPreset.agaveTeal;
  }
}

/// Immutable WYSIWYG design config shared between preview canvas and PDF export.
@immutable
class QrCardDesignConfig {
  const QrCardDesignConfig({
    this.format = QrPrintFormat.tableTent,
    this.surface = QrCardSurface.printWhite,
    this.accent = QrAccentPreset.agaveTeal,
    this.showGuestWifi = false,
    this.guestWifiSsid = '',
    this.showTableBadge = true,
  });

  final QrPrintFormat format;
  final QrCardSurface surface;
  final QrAccentPreset accent;
  final bool showGuestWifi;
  final String guestWifiSsid;
  final bool showTableBadge;

  /// Print-safe card background color (independent of app theme).
  Color get cardBackgroundColor => surface == QrCardSurface.printWhite
      ? const Color(0xFFFFFFFF)
      : const Color(0xFF0F1714);

  /// Print-safe primary ink color.
  Color get cardInkColor => surface == QrCardSurface.printWhite
      ? const Color(0xFF14221A)
      : const Color(0xFFEDF5F0);

  /// Print-safe secondary ink color.
  Color get cardMutedInkColor => surface == QrCardSurface.printWhite
      ? const Color(0xFF4B6356)
      : const Color(0xFF95ADA0);

  /// Print-safe hairline divider color.
  Color get cardBorderColor => surface == QrCardSurface.printWhite
      ? const Color(0xFFD8E2DC)
      : const Color(0xFF23352C);

  /// Effective badge text color ensuring high contrast on accent pill.
  Color get badgeTextColor => const Color(0xFFFFFFFF);

  QrCardDesignConfig copyWith({
    QrPrintFormat? format,
    QrCardSurface? surface,
    QrAccentPreset? accent,
    bool? showGuestWifi,
    String? guestWifiSsid,
    bool? showTableBadge,
  }) {
    return QrCardDesignConfig(
      format: format ?? this.format,
      surface: surface ?? this.surface,
      accent: accent ?? this.accent,
      showGuestWifi: showGuestWifi ?? this.showGuestWifi,
      guestWifiSsid: guestWifiSsid ?? this.guestWifiSsid,
      showTableBadge: showTableBadge ?? this.showTableBadge,
    );
  }
}
