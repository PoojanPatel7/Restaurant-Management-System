/// Supported thermal & sheet printer paper widths.
enum PrinterPaperSize {
  mm58('58mm', '58mm Thermal'),
  mm80('80mm', '80mm Thermal'),
  a4('a4', 'A4 Sheet');

  const PrinterPaperSize(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static PrinterPaperSize fromWire(String? value) {
    return PrinterPaperSize.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => PrinterPaperSize.mm80,
    );
  }
}

/// Default live Firebase Hosting & Firestore configuration for Dawatos Web Menu.
abstract final class DefaultCloudMenuConfig {
  static const String hostedMenuUrl = 'https://plategrid-live-menu-2026.web.app';
  static const String firebaseProjectId = 'plategrid-live-menu-2026';
  static const String cloudSyncKey = 'pg-sync-7f4e9c2a8b1d6e3f5a9c4b2d8e1f6a3c';
}

/// Restaurant profile, branding logo, GST, Live Hosted Web Menu sync, printer, and backup configuration.
class RestaurantConfig {
  const RestaurantConfig({
    required this.name,
    required this.address,
    required this.phone,
    this.tagline = '',
    this.ownerName = '',
    this.email = '',
    this.website = '',
    this.logoBase64,
    this.gstin = '',
    this.gstEnabledByDefault = true,
    this.defaultGstPercent = 5.0,
    this.autoBackupIntervalMinutes = 30,
    this.printerPaperSize = PrinterPaperSize.mm80,
    this.currencySymbol = '₹',
    this.billFooterNote = 'Thank you for dining with us!',
    this.terminalName = 'Dawatos Counter PC',
    this.nextKotSeq = 1,
    this.nextBillSeq = 1,
    this.backupSigningSecret = '',
    this.hostedMenuUrl = DefaultCloudMenuConfig.hostedMenuUrl,
    this.firebaseProjectId = DefaultCloudMenuConfig.firebaseProjectId,
    this.cloudSyncKey = DefaultCloudMenuConfig.cloudSyncKey,
    this.hideUnavailableOnWebMenu = false,
    this.liveMenuVersion = 0,
    this.lastMenuPushAt,
    this.pendingMenuChanges = const [],
    required this.updatedAt,
  });

  final String name;
  final String address;
  final String phone;
  final String tagline;
  final String ownerName;
  final String email;
  final String website;
  final String? logoBase64;
  final String gstin;
  final bool gstEnabledByDefault;
  final double defaultGstPercent;
  final int autoBackupIntervalMinutes;
  final PrinterPaperSize printerPaperSize;
  final String currencySymbol;
  final String billFooterNote;
  final String terminalName;
  final int nextKotSeq;
  final int nextBillSeq;
  final String backupSigningSecret;
  final String hostedMenuUrl;
  final String firebaseProjectId;
  final String cloudSyncKey;
  final bool hideUnavailableOnWebMenu;
  final int liveMenuVersion;
  final DateTime? lastMenuPushAt;
  final List<String> pendingMenuChanges;
  final DateTime updatedAt;

  bool get hasLogo => logoBase64 != null && logoBase64!.trim().isNotEmpty;

  bool get hasPendingMenuChanges => pendingMenuChanges.isNotEmpty;

  bool get isWebMenuConfigured =>
      hostedMenuUrl.trim().isNotEmpty &&
      firebaseProjectId.trim().isNotEmpty &&
      cloudSyncKey.trim().isNotEmpty;

  /// Normalized public menu base URL without trailing slash.
  String get normalizedHostedMenuUrl {
    final trimmed = hostedMenuUrl.trim();
    if (trimmed.isEmpty) return DefaultCloudMenuConfig.hostedMenuUrl;
    return trimmed.replaceAll(RegExp(r'/+$'), '');
  }

  RestaurantConfig copyWith({
    String? name,
    String? address,
    String? phone,
    String? tagline,
    String? ownerName,
    String? email,
    String? website,
    String? logoBase64,
    bool clearLogoBase64 = false,
    String? gstin,
    bool? gstEnabledByDefault,
    double? defaultGstPercent,
    int? autoBackupIntervalMinutes,
    PrinterPaperSize? printerPaperSize,
    String? currencySymbol,
    String? billFooterNote,
    String? terminalName,
    int? nextKotSeq,
    int? nextBillSeq,
    String? backupSigningSecret,
    String? hostedMenuUrl,
    String? firebaseProjectId,
    String? cloudSyncKey,
    bool? hideUnavailableOnWebMenu,
    int? liveMenuVersion,
    DateTime? lastMenuPushAt,
    bool clearLastMenuPushAt = false,
    List<String>? pendingMenuChanges,
    DateTime? updatedAt,
  }) {
    return RestaurantConfig(
      name: name ?? this.name,
      address: address ?? this.address,
      phone: phone ?? this.phone,
      tagline: tagline ?? this.tagline,
      ownerName: ownerName ?? this.ownerName,
      email: email ?? this.email,
      website: website ?? this.website,
      logoBase64: clearLogoBase64 ? null : (logoBase64 ?? this.logoBase64),
      gstin: gstin ?? this.gstin,
      gstEnabledByDefault: gstEnabledByDefault ?? this.gstEnabledByDefault,
      defaultGstPercent: defaultGstPercent ?? this.defaultGstPercent,
      autoBackupIntervalMinutes:
          autoBackupIntervalMinutes ?? this.autoBackupIntervalMinutes,
      printerPaperSize: printerPaperSize ?? this.printerPaperSize,
      currencySymbol: currencySymbol ?? this.currencySymbol,
      billFooterNote: billFooterNote ?? this.billFooterNote,
      terminalName: terminalName ?? this.terminalName,
      nextKotSeq: nextKotSeq ?? this.nextKotSeq,
      nextBillSeq: nextBillSeq ?? this.nextBillSeq,
      backupSigningSecret: backupSigningSecret ?? this.backupSigningSecret,
      hostedMenuUrl: hostedMenuUrl ?? this.hostedMenuUrl,
      firebaseProjectId: firebaseProjectId ?? this.firebaseProjectId,
      cloudSyncKey: cloudSyncKey ?? this.cloudSyncKey,
      hideUnavailableOnWebMenu:
          hideUnavailableOnWebMenu ?? this.hideUnavailableOnWebMenu,
      liveMenuVersion: liveMenuVersion ?? this.liveMenuVersion,
      lastMenuPushAt: clearLastMenuPushAt
          ? null
          : (lastMenuPushAt ?? this.lastMenuPushAt),
      pendingMenuChanges: pendingMenuChanges ?? this.pendingMenuChanges,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Sanitized public projection safe for customer-facing web menus (strips secrets).
  Map<String, dynamic> toPublicJson() => {
    'name': name,
    'tagline': tagline,
    'address': address,
    'phone': phone,
    'email': email,
    'website': website,
    if (logoBase64 != null && logoBase64!.trim().isNotEmpty)
      'logoBase64': logoBase64,
    'gstin': gstin,
    'gstEnabledByDefault': gstEnabledByDefault,
    'defaultGstPercent': defaultGstPercent,
    'currencySymbol': currencySymbol,
    'billFooterNote': billFooterNote,
    'hideUnavailableOnWebMenu': hideUnavailableOnWebMenu,
    'liveMenuVersion': liveMenuVersion,
    'updatedAt': updatedAt.toIso8601String(),
  };

  Map<String, dynamic> toJson() => {
    'name': name,
    'tagline': tagline,
    'ownerName': ownerName,
    'address': address,
    'phone': phone,
    'email': email,
    'website': website,
    if (logoBase64 != null && logoBase64!.trim().isNotEmpty)
      'logoBase64': logoBase64,
    'gstin': gstin,
    'gstEnabledByDefault': gstEnabledByDefault,
    'defaultGstPercent': defaultGstPercent,
    'autoBackupIntervalMinutes': autoBackupIntervalMinutes,
    'printerPaperSize': printerPaperSize.wireValue,
    'currencySymbol': currencySymbol,
    'billFooterNote': billFooterNote,
    'terminalName': terminalName,
    'nextKotSeq': nextKotSeq,
    'nextBillSeq': nextBillSeq,
    'backupSigningSecret': backupSigningSecret,
    'hostedMenuUrl': hostedMenuUrl,
    'firebaseProjectId': firebaseProjectId,
    'cloudSyncKey': cloudSyncKey,
    'hideUnavailableOnWebMenu': hideUnavailableOnWebMenu,
    'liveMenuVersion': liveMenuVersion,
    if (lastMenuPushAt != null)
      'lastMenuPushAt': lastMenuPushAt!.toIso8601String(),
    'pendingMenuChanges': pendingMenuChanges,
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory RestaurantConfig.fromJson(Map<String, dynamic> json) {
    final pendingRaw = json['pendingMenuChanges'];
    final pending = pendingRaw is List
        ? pendingRaw
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList()
        : const <String>[];

    final rawUrl = (json['hostedMenuUrl'] ?? '').toString().trim();
    final rawProject = (json['firebaseProjectId'] ?? '').toString().trim();
    final rawKey = (json['cloudSyncKey'] ?? '').toString().trim();
    final rawLogo = json['logoBase64']?.toString().trim();

    return RestaurantConfig(
      name: (json['name'] ?? 'Dawatos Bistro & Cafe').toString(),
      tagline: (json['tagline'] ?? '').toString(),
      ownerName: (json['ownerName'] ?? '').toString(),
      address: (json['address'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      website: (json['website'] ?? '').toString(),
      logoBase64: rawLogo != null && rawLogo.isNotEmpty ? rawLogo : null,
      gstin: (json['gstin'] ?? '').toString(),
      gstEnabledByDefault: json['gstEnabledByDefault'] as bool? ?? true,
      defaultGstPercent: (json['defaultGstPercent'] as num?)?.toDouble() ?? 5.0,
      autoBackupIntervalMinutes:
          (json['autoBackupIntervalMinutes'] as num?)?.toInt() ?? 30,
      printerPaperSize: PrinterPaperSize.fromWire(
        json['printerPaperSize']?.toString(),
      ),
      currencySymbol: (json['currencySymbol'] ?? '₹').toString(),
      billFooterNote:
          (json['billFooterNote'] ?? 'Thank you for dining with us!')
              .toString(),
      terminalName:
          (json['terminalName'] ??
                  json['hostDeviceName'] ??
                  'Dawatos Counter PC')
              .toString(),
      nextKotSeq: (json['nextKotSeq'] as num?)?.toInt() ?? 1,
      nextBillSeq: (json['nextBillSeq'] as num?)?.toInt() ?? 1,
      backupSigningSecret:
          (json['backupSigningSecret'] ??
                  json['qrSigningSecret'] ??
                  json['lanSecuritySecret'] ??
                  '')
              .toString(),
      hostedMenuUrl: rawUrl.isNotEmpty
          ? rawUrl
          : DefaultCloudMenuConfig.hostedMenuUrl,
      firebaseProjectId: rawProject.isNotEmpty
          ? rawProject
          : DefaultCloudMenuConfig.firebaseProjectId,
      cloudSyncKey: rawKey.isNotEmpty
          ? rawKey
          : DefaultCloudMenuConfig.cloudSyncKey,
      hideUnavailableOnWebMenu:
          json['hideUnavailableOnWebMenu'] as bool? ?? false,
      liveMenuVersion: (json['liveMenuVersion'] as num?)?.toInt() ?? 0,
      lastMenuPushAt: json['lastMenuPushAt'] != null
          ? DateTime.tryParse(json['lastMenuPushAt'].toString())
          : null,
      pendingMenuChanges: pending,
      updatedAt:
          DateTime.tryParse((json['updatedAt'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}
