/// Supported thermal & sheet printer paper widths.
enum PrinterPaperSize {
  mm58('58mm', '58mm Thermal'),
  mm80('80mm', '80mm Thermal'),
  a4('a4', 'A4 Sheet');

  const PrinterPaperSize(this.wireValue, this.label);

  final String wireValue;
  final String label;

  /// Canonical backend/PostgreSQL enum identifier (`mm58`, `mm80`, `a4`).
  String get cloudWireValue => name;

  static PrinterPaperSize fromWire(String? value) {
    return PrinterPaperSize.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => PrinterPaperSize.mm80,
    );
  }
}

/// Visual layout template for printed thermal & A4 customer bills.
enum ReceiptPrintStyle {
  classic('classic', 'Classic Thermal', 'Traditional centered POS layout'),
  modern('modern', 'Modern Minimal', 'Clean Apple-inspired typography & spacing'),
  compact('compact', 'Compact Saver', 'Tight spacing · saves ~30% paper roll'),
  detailedGst('detailedGst', 'Detailed GST', 'Tax invoice with HSN/GST split box');

  const ReceiptPrintStyle(this.wireValue, this.label, this.subtitle);

  final String wireValue;
  final String label;
  final String subtitle;

  static ReceiptPrintStyle fromWire(String? value) {
    return ReceiptPrintStyle.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => ReceiptPrintStyle.modern,
    );
  }
}

/// Text scale applied to thermal customer bills.
enum ReceiptFontSize {
  small('small', 'Compact'),
  medium('medium', 'Normal'),
  large('large', 'Large');

  const ReceiptFontSize(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static ReceiptFontSize fromWire(String? value) {
    return ReceiptFontSize.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => ReceiptFontSize.medium,
    );
  }
}

/// Rule/separator style between receipt sections.
enum ReceiptDividerStyle {
  dashed('dashed', 'Dashed'),
  solid('solid', 'Solid'),
  dotted('dotted', 'Dotted'),
  minimal('minimal', 'Minimal');

  const ReceiptDividerStyle(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static ReceiptDividerStyle fromWire(String? value) {
    return ReceiptDividerStyle.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => ReceiptDividerStyle.dashed,
    );
  }
}

/// Content source encoded into the custom QR code printed at the bottom of bills.
enum ReceiptQrMode {
  upiPayment('upiPayment', 'UPI Pay'),
  webMenu('webMenu', 'Web Menu'),
  feedbackUrl('feedbackUrl', 'Feedback'),
  customText('customText', 'Custom');

  const ReceiptQrMode(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static ReceiptQrMode fromWire(String? value) {
    return ReceiptQrMode.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => ReceiptQrMode.upiPayment,
    );
  }
}

/// Legacy web menu defaults (empty in Cloud Hybrid mode; legacy backups still parse cleanly).
abstract final class DefaultCloudMenuConfig {
  static const String hostedMenuUrl = '';
  static const String firebaseProjectId = '';
  static const String cloudSyncKey = '';
}

/// Restaurant profile, branding logo, GST defaults, cloud endpoints,
/// Live Hosted Web Menu sync, QR customization, and backup configuration.
class RestaurantConfig {
  const RestaurantConfig({
    this.restaurantId = '',
    this.slug = '',
    this.pairingCode = '',
    this.cloudApiBaseUrl = '',
    this.publicOrderBaseUrl = 'https://order.plategrid.in',
    this.customMenuUrl,
    this.menuUrlMode = 'platform_default',
    this.city = 'Ahmedabad',
    this.stateCode = '24',
    this.ownerEmail,
    this.onboardingStep = 'registered',
    this.planTier = 'trial',
    required this.name,
    required this.address,
    required this.phone,
    this.tagline = '',
    this.ownerName = '',
    this.email = '',
    this.website = '',
    this.logoBase64,
    this.gstin = '',
    this.fssaiNumber = '',
    this.billPrefix = 'INV',
    this.roundOffBillTotal = true,
    this.gstEnabledByDefault = true,
    this.defaultGstPercent = 5.0,
    this.autoBackupIntervalMinutes = 30,
    this.printerPaperSize = PrinterPaperSize.mm80,
    this.preferredPrinterName = '',
    this.kitchenPrinterName = '',
    this.barPrinterName = '',
    this.dessertPrinterName = '',
    this.directSilentPrint = false,
    this.autoRouteKotToKitchen = true,
    this.categoryPrinterRoutes = const {},
    this.kotPrintCopies = 1,
    this.billPrintCopies = 1,
    this.printLogoOnReceipt = true,
    this.printGstBreakdown = true,
    this.printQrOnReceipt = true,
    this.receiptStyle = ReceiptPrintStyle.modern,
    this.receiptFontSize = ReceiptFontSize.medium,
    this.receiptDividerStyle = ReceiptDividerStyle.dashed,
    this.receiptHeaderText = '',
    this.receiptPromoText = '',
    this.receiptQrMode = ReceiptQrMode.upiPayment,
    this.customReceiptQrData = '',
    this.customReceiptQrLabel = 'Scan to Pay or Review',
    this.showItemNotesOnBill = true,
    this.showTableAndStaffOnBill = true,
    this.showOrderTimeOnBill = true,
    this.boldGrandTotalOnBill = true,
    this.wifiSsid = '',
    this.currencySymbol = '₹',
    this.billFooterNote = 'Thank you for dining with us!',
    this.terminalName = 'Dawatos Counter PC',
    this.nextKotSeq = 1,
    this.nextBillSeq = 1,
    this.qrSigningSecret = '',
    this.qrKeyVersion = 1,
    this.requireSignedQrUrls = true,
    this.qrCardTheme,
    this.qrAccentPreset,
    this.qrShowTableBadge,
    this.requireWaiterQrApproval = false,
    this.highTicketVerifyThreshold = 1500.0,
    this.enableCustomerSelfOrder = true,
    this.hideMenuWhenClosed = false,
    this.subscriptionStatus = 'active',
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

  final String restaurantId;
  final String slug;
  final String pairingCode;
  final String cloudApiBaseUrl;
  final String publicOrderBaseUrl;
  final String? customMenuUrl;
  final String menuUrlMode;
  final String city;
  final String stateCode;
  final String? ownerEmail;
  final String onboardingStep;
  final String planTier;
  final String name;
  final String address;
  final String phone;
  final String tagline;
  final String ownerName;
  final String email;
  final String website;
  final String? logoBase64;
  final String gstin;
  final String fssaiNumber;
  final String billPrefix;
  final bool roundOffBillTotal;
  final bool gstEnabledByDefault;
  final double defaultGstPercent;
  final int autoBackupIntervalMinutes;
  final PrinterPaperSize printerPaperSize;
  final String preferredPrinterName;
  final String kitchenPrinterName;
  final String barPrinterName;
  final String dessertPrinterName;
  final bool directSilentPrint;
  final bool autoRouteKotToKitchen;
  final Map<String, String> categoryPrinterRoutes;
  final int kotPrintCopies;
  final int billPrintCopies;
  final bool printLogoOnReceipt;
  final bool printGstBreakdown;
  final bool printQrOnReceipt;
  final ReceiptPrintStyle receiptStyle;
  final ReceiptFontSize receiptFontSize;
  final ReceiptDividerStyle receiptDividerStyle;
  final String receiptHeaderText;
  final String receiptPromoText;
  final ReceiptQrMode receiptQrMode;
  final String customReceiptQrData;
  final String customReceiptQrLabel;
  final bool showItemNotesOnBill;
  final bool showTableAndStaffOnBill;
  final bool showOrderTimeOnBill;
  final bool boldGrandTotalOnBill;
  final String wifiSsid;
  final String currencySymbol;
  final String billFooterNote;
  final String terminalName;
  final int nextKotSeq;
  final int nextBillSeq;
  final String qrSigningSecret;
  final int qrKeyVersion;
  final bool requireSignedQrUrls;
  final String? qrCardTheme;
  final String? qrAccentPreset;
  final bool? qrShowTableBadge;
  final bool requireWaiterQrApproval;
  final double highTicketVerifyThreshold;
  final bool enableCustomerSelfOrder;
  final bool hideMenuWhenClosed;
  final String subscriptionStatus;
  final String backupSigningSecret;
  final String hostedMenuUrl;
  final String firebaseProjectId;
  final String cloudSyncKey;
  final bool hideUnavailableOnWebMenu;
  final int liveMenuVersion;
  final DateTime? lastMenuPushAt;
  final List<String> pendingMenuChanges;
  final DateTime updatedAt;

  String get hostDeviceName => terminalName;

  bool get hasLogo => logoBase64 != null && logoBase64!.trim().isNotEmpty;

  bool get hasPendingMenuChanges => pendingMenuChanges.isNotEmpty;

  bool get isWebMenuConfigured =>
      hostedMenuUrl.trim().isNotEmpty &&
      firebaseProjectId.trim().isNotEmpty &&
      cloudSyncKey.trim().isNotEmpty;

  /// Normalized public menu base URL without trailing slash.
  String get normalizedHostedMenuUrl {
    final trimmed = hostedMenuUrl.trim();
    if (trimmed.isNotEmpty) return trimmed.replaceAll(RegExp(r'/+$'), '');
    final custom = (customMenuUrl ?? '').trim();
    if (custom.isNotEmpty) return custom.replaceAll(RegExp(r'/+$'), '');
    final pub = publicOrderBaseUrl.trim();
    if (pub.isNotEmpty) return pub.replaceAll(RegExp(r'/+$'), '');
    return 'https://order.plategrid.in';
  }

  /// Resolves the payload string encoded into the custom QR code printed on bills.
  String resolvedReceiptQrPayload({double? billAmount, String? billNumber}) {
    final raw = customReceiptQrData.trim();
    switch (receiptQrMode) {
      case ReceiptQrMode.upiPayment:
        if (raw.isEmpty) {
          return normalizedHostedMenuUrl;
        }
        if (raw.toLowerCase().startsWith('upi://')) return raw;
        if (raw.contains('@')) {
          final params = <String, String>{
            'pa': raw,
            'pn': name.trim().isEmpty ? 'Dawatos' : name.trim(),
            'cu': 'INR',
            if (billAmount != null && billAmount > 0)
              'am': billAmount.toStringAsFixed(2),
            if (billNumber != null && billNumber.trim().isNotEmpty)
              'tn': 'Bill ${billNumber.trim()}',
          };
          return Uri(scheme: 'upi', host: 'pay', queryParameters: params)
              .toString();
        }
        return raw;
      case ReceiptQrMode.webMenu:
        return raw.isNotEmpty ? raw : normalizedHostedMenuUrl;
      case ReceiptQrMode.feedbackUrl:
        if (raw.isNotEmpty) return raw;
        if (website.trim().isNotEmpty) return website.trim();
        return normalizedHostedMenuUrl;
      case ReceiptQrMode.customText:
        return raw.isNotEmpty ? raw : (name.trim().isNotEmpty ? name.trim() : 'Dawatos');
    }
  }

  /// Resolves which OS printer name should receive a KOT for [stationKey] (`kitchen`, `bar`, `dessert`, `counter`).
  String resolvedPrinterForStation(String stationKey) {
    final clean = stationKey.trim().toLowerCase();
    if (clean == 'bar' && barPrinterName.trim().isNotEmpty) {
      return barPrinterName.trim();
    }
    if (clean == 'dessert' && dessertPrinterName.trim().isNotEmpty) {
      return dessertPrinterName.trim();
    }
    if (clean == 'counter' && preferredPrinterName.trim().isNotEmpty) {
      return preferredPrinterName.trim();
    }
    if (kitchenPrinterName.trim().isNotEmpty) {
      return kitchenPrinterName.trim();
    }
    return preferredPrinterName.trim();
  }

  RestaurantConfig copyWith({
    String? restaurantId,
    String? slug,
    String? pairingCode,
    String? cloudApiBaseUrl,
    String? publicOrderBaseUrl,
    String? customMenuUrl,
    bool clearCustomMenuUrl = false,
    String? menuUrlMode,
    String? city,
    String? stateCode,
    String? ownerEmail,
    String? onboardingStep,
    String? planTier,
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
    String? fssaiNumber,
    String? billPrefix,
    bool? roundOffBillTotal,
    bool? gstEnabledByDefault,
    double? defaultGstPercent,
    int? autoBackupIntervalMinutes,
    PrinterPaperSize? printerPaperSize,
    String? preferredPrinterName,
    String? kitchenPrinterName,
    String? barPrinterName,
    String? dessertPrinterName,
    bool? directSilentPrint,
    bool? autoRouteKotToKitchen,
    Map<String, String>? categoryPrinterRoutes,
    int? kotPrintCopies,
    int? billPrintCopies,
    bool? printLogoOnReceipt,
    bool? printGstBreakdown,
    bool? printQrOnReceipt,
    ReceiptPrintStyle? receiptStyle,
    ReceiptFontSize? receiptFontSize,
    ReceiptDividerStyle? receiptDividerStyle,
    String? receiptHeaderText,
    String? receiptPromoText,
    ReceiptQrMode? receiptQrMode,
    String? customReceiptQrData,
    String? customReceiptQrLabel,
    bool? showItemNotesOnBill,
    bool? showTableAndStaffOnBill,
    bool? showOrderTimeOnBill,
    bool? boldGrandTotalOnBill,
    String? wifiSsid,
    String? currencySymbol,
    String? billFooterNote,
    String? terminalName,
    int? nextKotSeq,
    int? nextBillSeq,
    String? qrSigningSecret,
    int? qrKeyVersion,
    bool? requireSignedQrUrls,
    String? qrCardTheme,
    String? qrAccentPreset,
    bool? qrShowTableBadge,
    bool? requireWaiterQrApproval,
    double? highTicketVerifyThreshold,
    bool? enableCustomerSelfOrder,
    bool? hideMenuWhenClosed,
    String? subscriptionStatus,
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
      restaurantId: restaurantId ?? this.restaurantId,
      slug: slug ?? this.slug,
      pairingCode: pairingCode ?? this.pairingCode,
      cloudApiBaseUrl: cloudApiBaseUrl ?? this.cloudApiBaseUrl,
      publicOrderBaseUrl: publicOrderBaseUrl ?? this.publicOrderBaseUrl,
      customMenuUrl: clearCustomMenuUrl
          ? null
          : (customMenuUrl ?? this.customMenuUrl),
      menuUrlMode: menuUrlMode ?? this.menuUrlMode,
      city: city ?? this.city,
      stateCode: stateCode ?? this.stateCode,
      ownerEmail: ownerEmail ?? this.ownerEmail,
      onboardingStep: onboardingStep ?? this.onboardingStep,
      planTier: planTier ?? this.planTier,
      name: name ?? this.name,
      address: address ?? this.address,
      phone: phone ?? this.phone,
      tagline: tagline ?? this.tagline,
      ownerName: ownerName ?? this.ownerName,
      email: email ?? this.email,
      website: website ?? this.website,
      logoBase64: clearLogoBase64 ? null : (logoBase64 ?? this.logoBase64),
      gstin: gstin ?? this.gstin,
      fssaiNumber: fssaiNumber ?? this.fssaiNumber,
      billPrefix: billPrefix ?? this.billPrefix,
      roundOffBillTotal: roundOffBillTotal ?? this.roundOffBillTotal,
      gstEnabledByDefault: gstEnabledByDefault ?? this.gstEnabledByDefault,
      defaultGstPercent: defaultGstPercent ?? this.defaultGstPercent,
      autoBackupIntervalMinutes:
          autoBackupIntervalMinutes ?? this.autoBackupIntervalMinutes,
      printerPaperSize: printerPaperSize ?? this.printerPaperSize,
      preferredPrinterName: preferredPrinterName ?? this.preferredPrinterName,
      kitchenPrinterName: kitchenPrinterName ?? this.kitchenPrinterName,
      barPrinterName: barPrinterName ?? this.barPrinterName,
      dessertPrinterName: dessertPrinterName ?? this.dessertPrinterName,
      directSilentPrint: directSilentPrint ?? this.directSilentPrint,
      autoRouteKotToKitchen:
          autoRouteKotToKitchen ?? this.autoRouteKotToKitchen,
      categoryPrinterRoutes:
          categoryPrinterRoutes ?? this.categoryPrinterRoutes,
      kotPrintCopies: (kotPrintCopies ?? this.kotPrintCopies).clamp(1, 5),
      billPrintCopies: (billPrintCopies ?? this.billPrintCopies).clamp(1, 5),
      printLogoOnReceipt: printLogoOnReceipt ?? this.printLogoOnReceipt,
      printGstBreakdown: printGstBreakdown ?? this.printGstBreakdown,
      printQrOnReceipt: printQrOnReceipt ?? this.printQrOnReceipt,
      receiptStyle: receiptStyle ?? this.receiptStyle,
      receiptFontSize: receiptFontSize ?? this.receiptFontSize,
      receiptDividerStyle: receiptDividerStyle ?? this.receiptDividerStyle,
      receiptHeaderText: receiptHeaderText ?? this.receiptHeaderText,
      receiptPromoText: receiptPromoText ?? this.receiptPromoText,
      receiptQrMode: receiptQrMode ?? this.receiptQrMode,
      customReceiptQrData: customReceiptQrData ?? this.customReceiptQrData,
      customReceiptQrLabel: customReceiptQrLabel ?? this.customReceiptQrLabel,
      showItemNotesOnBill: showItemNotesOnBill ?? this.showItemNotesOnBill,
      showTableAndStaffOnBill:
          showTableAndStaffOnBill ?? this.showTableAndStaffOnBill,
      showOrderTimeOnBill: showOrderTimeOnBill ?? this.showOrderTimeOnBill,
      boldGrandTotalOnBill: boldGrandTotalOnBill ?? this.boldGrandTotalOnBill,
      wifiSsid: wifiSsid ?? this.wifiSsid,
      currencySymbol: currencySymbol ?? this.currencySymbol,
      billFooterNote: billFooterNote ?? this.billFooterNote,
      terminalName: terminalName ?? this.terminalName,
      nextKotSeq: nextKotSeq ?? this.nextKotSeq,
      nextBillSeq: nextBillSeq ?? this.nextBillSeq,
      qrSigningSecret: qrSigningSecret ?? this.qrSigningSecret,
      qrKeyVersion: qrKeyVersion ?? this.qrKeyVersion,
      requireSignedQrUrls: requireSignedQrUrls ?? this.requireSignedQrUrls,
      qrCardTheme: qrCardTheme ?? this.qrCardTheme,
      qrAccentPreset: qrAccentPreset ?? this.qrAccentPreset,
      qrShowTableBadge: qrShowTableBadge ?? this.qrShowTableBadge,
      requireWaiterQrApproval:
          requireWaiterQrApproval ?? this.requireWaiterQrApproval,
      highTicketVerifyThreshold:
          highTicketVerifyThreshold ?? this.highTicketVerifyThreshold,
      enableCustomerSelfOrder:
          enableCustomerSelfOrder ?? this.enableCustomerSelfOrder,
      hideMenuWhenClosed: hideMenuWhenClosed ?? this.hideMenuWhenClosed,
      subscriptionStatus: subscriptionStatus ?? this.subscriptionStatus,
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

  /// Returns a sanitized projection safe for customer-facing web menus and broadcasts.
  ///
  /// Always strips signing/sync secrets, and strips [pairingCode] unless
  /// [includeAdminFields] is `true`.
  Map<String, dynamic> toPublicJson({bool includeAdminFields = false}) => {
    if (restaurantId.isNotEmpty) 'restaurantId': restaurantId,
    if (slug.isNotEmpty) 'slug': slug,
    if (includeAdminFields && pairingCode.isNotEmpty) 'pairingCode': pairingCode,
    if (cloudApiBaseUrl.isNotEmpty) 'cloudApiBaseUrl': cloudApiBaseUrl,
    'publicOrderBaseUrl': publicOrderBaseUrl,
    if (customMenuUrl != null && customMenuUrl!.trim().isNotEmpty)
      'customMenuUrl': customMenuUrl,
    'menuUrlMode': menuUrlMode,
    'city': city,
    'stateCode': stateCode,
    'onboardingStep': onboardingStep,
    'planTier': planTier,
    'name': name,
    'tagline': tagline,
    'address': address,
    'phone': phone,
    'email': email,
    'website': website,
    if (logoBase64 != null && logoBase64!.trim().isNotEmpty)
      'logoBase64': logoBase64,
    'gstin': gstin,
    'fssaiNumber': fssaiNumber,
    'billPrefix': billPrefix,
    'roundOffBillTotal': roundOffBillTotal,
    'gstEnabledByDefault': gstEnabledByDefault,
    'defaultGstPercent': defaultGstPercent,
    'autoBackupIntervalMinutes': autoBackupIntervalMinutes,
    'printerPaperSize': printerPaperSize.wireValue,
    'preferredPrinterName': preferredPrinterName,
    'kitchenPrinterName': kitchenPrinterName,
    'barPrinterName': barPrinterName,
    'dessertPrinterName': dessertPrinterName,
    'directSilentPrint': directSilentPrint,
    'autoRouteKotToKitchen': autoRouteKotToKitchen,
    if (categoryPrinterRoutes.isNotEmpty)
      'categoryPrinterRoutes': categoryPrinterRoutes,
    'kotPrintCopies': kotPrintCopies,
    'billPrintCopies': billPrintCopies,
    'printLogoOnReceipt': printLogoOnReceipt,
    'printGstBreakdown': printGstBreakdown,
    'printQrOnReceipt': printQrOnReceipt,
    'receiptStyle': receiptStyle.wireValue,
    'receiptFontSize': receiptFontSize.wireValue,
    'receiptDividerStyle': receiptDividerStyle.wireValue,
    'receiptHeaderText': receiptHeaderText,
    'receiptPromoText': receiptPromoText,
    'receiptQrMode': receiptQrMode.wireValue,
    'customReceiptQrData': customReceiptQrData,
    'customReceiptQrLabel': customReceiptQrLabel,
    'showItemNotesOnBill': showItemNotesOnBill,
    'showTableAndStaffOnBill': showTableAndStaffOnBill,
    'showOrderTimeOnBill': showOrderTimeOnBill,
    'boldGrandTotalOnBill': boldGrandTotalOnBill,
    'wifiSsid': wifiSsid,
    'currencySymbol': currencySymbol,
    'billFooterNote': billFooterNote,
    'terminalName': terminalName,
    'hostDeviceName': hostDeviceName,
    'enableCustomerSelfOrder': enableCustomerSelfOrder,
    'nextKotSeq': nextKotSeq,
    'nextBillSeq': nextBillSeq,
    'qrKeyVersion': qrKeyVersion,
    'requireSignedQrUrls': requireSignedQrUrls,
    if (qrCardTheme != null) 'qrCardTheme': qrCardTheme,
    if (qrAccentPreset != null) 'qrAccentPreset': qrAccentPreset,
    if (qrShowTableBadge != null) 'qrShowTableBadge': qrShowTableBadge,
    'requireWaiterQrApproval': requireWaiterQrApproval,
    'highTicketVerifyThreshold': highTicketVerifyThreshold,
    'hideMenuWhenClosed': hideMenuWhenClosed,
    'subscriptionStatus': subscriptionStatus,
    'hideUnavailableOnWebMenu': hideUnavailableOnWebMenu,
    'liveMenuVersion': liveMenuVersion,
    'updatedAt': updatedAt.toIso8601String(),
  };

  Map<String, dynamic> toJson() => {
    'restaurantId': restaurantId,
    'slug': slug,
    'pairingCode': pairingCode,
    'cloudApiBaseUrl': cloudApiBaseUrl,
    'publicOrderBaseUrl': publicOrderBaseUrl,
    'customMenuUrl': customMenuUrl,
    'menuUrlMode': menuUrlMode,
    'city': city,
    'stateCode': stateCode,
    'ownerEmail': ownerEmail,
    'onboardingStep': onboardingStep,
    'planTier': planTier,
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
    'fssaiNumber': fssaiNumber,
    'billPrefix': billPrefix,
    'roundOffBillTotal': roundOffBillTotal,
    'gstEnabledByDefault': gstEnabledByDefault,
    'defaultGstPercent': defaultGstPercent,
    'autoBackupIntervalMinutes': autoBackupIntervalMinutes,
    'printerPaperSize': printerPaperSize.wireValue,
    'preferredPrinterName': preferredPrinterName,
    'kitchenPrinterName': kitchenPrinterName,
    'barPrinterName': barPrinterName,
    'dessertPrinterName': dessertPrinterName,
    'directSilentPrint': directSilentPrint,
    'autoRouteKotToKitchen': autoRouteKotToKitchen,
    if (categoryPrinterRoutes.isNotEmpty)
      'categoryPrinterRoutes': categoryPrinterRoutes,
    'kotPrintCopies': kotPrintCopies,
    'billPrintCopies': billPrintCopies,
    'printLogoOnReceipt': printLogoOnReceipt,
    'printGstBreakdown': printGstBreakdown,
    'printQrOnReceipt': printQrOnReceipt,
    'receiptStyle': receiptStyle.wireValue,
    'receiptFontSize': receiptFontSize.wireValue,
    'receiptDividerStyle': receiptDividerStyle.wireValue,
    'receiptHeaderText': receiptHeaderText,
    'receiptPromoText': receiptPromoText,
    'receiptQrMode': receiptQrMode.wireValue,
    'customReceiptQrData': customReceiptQrData,
    'customReceiptQrLabel': customReceiptQrLabel,
    'showItemNotesOnBill': showItemNotesOnBill,
    'showTableAndStaffOnBill': showTableAndStaffOnBill,
    'showOrderTimeOnBill': showOrderTimeOnBill,
    'boldGrandTotalOnBill': boldGrandTotalOnBill,
    'wifiSsid': wifiSsid,
    'currencySymbol': currencySymbol,
    'billFooterNote': billFooterNote,
    'terminalName': terminalName,
    'nextKotSeq': nextKotSeq,
    'nextBillSeq': nextBillSeq,
    'qrSigningSecret': qrSigningSecret,
    'qrKeyVersion': qrKeyVersion,
    'requireSignedQrUrls': requireSignedQrUrls,
    if (qrCardTheme != null) 'qrCardTheme': qrCardTheme,
    if (qrAccentPreset != null) 'qrAccentPreset': qrAccentPreset,
    if (qrShowTableBadge != null) 'qrShowTableBadge': qrShowTableBadge,
    'requireWaiterQrApproval': requireWaiterQrApproval,
    'highTicketVerifyThreshold': highTicketVerifyThreshold,
    'enableCustomerSelfOrder': enableCustomerSelfOrder,
    'hideMenuWhenClosed': hideMenuWhenClosed,
    'subscriptionStatus': subscriptionStatus,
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
    final rawPublicBase =
        (json['publicOrderBaseUrl'] ?? json['public_order_base_url'] ?? '')
            .toString()
            .trim();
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
    final rawLogo =
        (json['logoBase64'] ?? json['logo_base64'])?.toString().trim();

    final rawCustomMenu =
        (json['customMenuUrl'] ?? json['custom_menu_url'])?.toString().trim();
    final rawMenuMode =
        (json['menuUrlMode'] ?? json['menu_url_mode'] ?? 'platform_default')
            .toString()
            .trim();
    final rawCity = (json['city'] ?? 'Ahmedabad').toString().trim();
    final rawStateCode =
        (json['stateCode'] ?? json['state_code'] ?? '24').toString().trim();
    final rawOwnerEmail =
        (json['ownerEmail'] ?? json['owner_email'])?.toString().trim();
    final rawOnboardingStep =
        (json['onboardingStep'] ?? json['onboarding_step'] ?? 'registered')
            .toString()
            .trim();
    final rawPlanTier =
        (json['planTier'] ?? json['plan_tier'] ?? 'trial').toString().trim();

    return RestaurantConfig(
      restaurantId:
          (json['restaurantId'] ?? json['restaurant_id'] ?? json['id'] ?? '')
              .toString(),
      slug: (json['slug'] ?? '').toString(),
      pairingCode:
          (json['pairingCode'] ?? json['pairing_code'] ?? '').toString(),
      cloudApiBaseUrl:
          (json['cloudApiBaseUrl'] ?? json['cloud_api_base_url'] ?? '')
              .toString()
              .trim(),
      publicOrderBaseUrl: rawPublicBase.isNotEmpty
          ? rawPublicBase
          : 'https://order.plategrid.in',
      customMenuUrl: rawCustomMenu != null && rawCustomMenu.isNotEmpty
          ? rawCustomMenu
          : null,
      menuUrlMode: rawMenuMode.isNotEmpty ? rawMenuMode : 'platform_default',
      city: rawCity.isNotEmpty ? rawCity : 'Ahmedabad',
      stateCode: rawStateCode.isNotEmpty ? rawStateCode : '24',
      ownerEmail: rawOwnerEmail != null && rawOwnerEmail.isNotEmpty
          ? rawOwnerEmail
          : null,
      onboardingStep: rawOnboardingStep.isNotEmpty
          ? rawOnboardingStep
          : 'registered',
      planTier: rawPlanTier.isNotEmpty ? rawPlanTier : 'trial',
      name: (json['name'] ?? 'Dawatos Bistro & Cafe').toString(),
      tagline: (json['tagline'] ?? '').toString(),
      ownerName: (json['ownerName'] ?? json['owner_name'] ?? '').toString(),
      address: (json['address'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      website: (json['website'] ?? '').toString(),
      logoBase64: rawLogo != null && rawLogo.isNotEmpty ? rawLogo : null,
      gstin: (json['gstin'] ?? '').toString(),
      fssaiNumber:
          (json['fssaiNumber'] ?? json['fssai_number'] ?? '').toString(),
      billPrefix: (json['billPrefix'] ?? json['bill_prefix'] ?? 'INV')
          .toString()
          .trim()
          .isEmpty
          ? 'INV'
          : (json['billPrefix'] ?? json['bill_prefix'] ?? 'INV')
                .toString()
                .trim(),
      roundOffBillTotal:
          (json['roundOffBillTotal'] ?? json['round_off_bill_total'])
              as bool? ??
          true,
      gstEnabledByDefault:
          (json['gstEnabledByDefault'] ?? json['gst_enabled_default'])
              as bool? ??
          true,
      defaultGstPercent:
          ((json['defaultGstPercent'] ?? json['default_gst_percent']) as num?)
              ?.toDouble() ??
          5.0,
      autoBackupIntervalMinutes:
          ((json['autoBackupIntervalMinutes'] ??
                  json['auto_backup_interval_minutes'])
              as num?)
              ?.toInt() ??
          30,
      printerPaperSize: PrinterPaperSize.fromWire(
        (json['printerPaperSize'] ?? json['printer_paper_size'])?.toString(),
      ),
      preferredPrinterName:
          (json['preferredPrinterName'] ?? json['preferred_printer_name'] ?? '')
              .toString(),
      kitchenPrinterName:
          (json['kitchenPrinterName'] ?? json['kitchen_printer_name'] ?? '')
              .toString(),
      barPrinterName:
          (json['barPrinterName'] ?? json['bar_printer_name'] ?? '').toString(),
      dessertPrinterName:
          (json['dessertPrinterName'] ?? json['dessert_printer_name'] ?? '')
              .toString(),
      directSilentPrint:
          (json['directSilentPrint'] ?? json['direct_silent_print']) as bool? ??
          false,
      autoRouteKotToKitchen:
          (json['autoRouteKotToKitchen'] ?? json['auto_route_kot_to_kitchen'])
              as bool? ??
          true,
      categoryPrinterRoutes: (json['categoryPrinterRoutes'] is Map)
          ? (json['categoryPrinterRoutes'] as Map).map(
              (k, v) => MapEntry(k.toString(), v.toString()),
            )
          : const {},
      kotPrintCopies:
          (((json['kotPrintCopies'] ?? json['kot_print_copies']) as num?)
                  ?.toInt() ??
              1)
              .clamp(1, 5),
      billPrintCopies:
          (((json['billPrintCopies'] ?? json['bill_print_copies']) as num?)
                  ?.toInt() ??
              1)
              .clamp(1, 5),
      printLogoOnReceipt:
          (json['printLogoOnReceipt'] ?? json['print_logo_on_receipt'])
              as bool? ??
          true,
      printGstBreakdown:
          (json['printGstBreakdown'] ?? json['print_gst_breakdown']) as bool? ??
          true,
      printQrOnReceipt:
          (json['printQrOnReceipt'] ?? json['print_qr_on_receipt']) as bool? ??
          true,
      receiptStyle: ReceiptPrintStyle.fromWire(
        (json['receiptStyle'] ?? json['receipt_style'])?.toString(),
      ),
      receiptFontSize: ReceiptFontSize.fromWire(
        (json['receiptFontSize'] ?? json['receipt_font_size'])?.toString(),
      ),
      receiptDividerStyle: ReceiptDividerStyle.fromWire(
        (json['receiptDividerStyle'] ?? json['receipt_divider_style'])
            ?.toString(),
      ),
      receiptHeaderText:
          (json['receiptHeaderText'] ?? json['receipt_header_text'] ?? '')
              .toString(),
      receiptPromoText:
          (json['receiptPromoText'] ?? json['receipt_promo_text'] ?? '')
              .toString(),
      receiptQrMode: ReceiptQrMode.fromWire(
        (json['receiptQrMode'] ?? json['receipt_qr_mode'])?.toString(),
      ),
      customReceiptQrData:
          (json['customReceiptQrData'] ?? json['custom_receipt_qr_data'] ?? '')
              .toString(),
      customReceiptQrLabel:
          (json['customReceiptQrLabel'] ??
                  json['custom_receipt_qr_label'] ??
                  'Scan to Pay or Review')
              .toString(),
      showItemNotesOnBill:
          (json['showItemNotesOnBill'] ?? json['show_item_notes_on_bill'])
              as bool? ??
          true,
      showTableAndStaffOnBill:
          (json['showTableAndStaffOnBill'] ??
                  json['show_table_and_staff_on_bill'])
              as bool? ??
          true,
      showOrderTimeOnBill:
          (json['showOrderTimeOnBill'] ?? json['show_order_time_on_bill'])
              as bool? ??
          true,
      boldGrandTotalOnBill:
          (json['boldGrandTotalOnBill'] ?? json['bold_grand_total_on_bill'])
              as bool? ??
          true,
      wifiSsid: (json['wifiSsid'] ?? json['wifi_ssid'] ?? '').toString(),
      currencySymbol:
          (json['currencySymbol'] ?? json['currency_symbol'] ?? '₹')
              .toString(),
      billFooterNote:
          (json['billFooterNote'] ??
                  json['bill_footer_note'] ??
                  'Thank you for dining with us!')
              .toString(),
      terminalName:
          (json['terminalName'] ??
                  json['hostDeviceName'] ??
                  json['host_device_name'] ??
                  'Dawatos Counter PC')
              .toString(),
      nextKotSeq:
          ((json['nextKotSeq'] ?? json['next_kot_seq']) as num?)?.toInt() ?? 1,
      nextBillSeq:
          ((json['nextBillSeq'] ?? json['next_bill_seq']) as num?)?.toInt() ??
          1,
      qrSigningSecret:
          (json['qrSigningSecret'] ??
                  json['qr_signing_secret'] ??
                  json['lanSecuritySecret'] ??
                  '')
              .toString(),
      qrKeyVersion:
          (((json['qrKeyVersion'] ?? json['qr_key_version']) as num?)
                  ?.toInt() ??
              1)
              .clamp(1, 1000000),
      requireSignedQrUrls:
          (json['requireSignedQrUrls'] ??
                  json['require_signed_qr_urls'] ??
                  json['requireSignedTableQr'])
              as bool? ??
          true,
      qrCardTheme: (json['qrCardTheme'] ?? json['qr_card_theme'])?.toString(),
      qrAccentPreset:
          (json['qrAccentPreset'] ?? json['qr_accent_preset'])?.toString(),
      qrShowTableBadge:
          (json['qrShowTableBadge'] ?? json['qr_show_table_badge']) as bool?,
      requireWaiterQrApproval:
          (json['requireWaiterQrApproval'] ??
                  json['require_waiter_qr_approval'])
              as bool? ??
          false,
      highTicketVerifyThreshold:
          ((json['highTicketVerifyThreshold'] ??
                  json['high_ticket_verify_threshold'])
              as num?)
              ?.toDouble() ??
          1500.0,
      enableCustomerSelfOrder:
          (json['enableCustomerSelfOrder'] ??
                  json['enable_customer_self_order'])
              as bool? ??
          true,
      hideMenuWhenClosed:
          (json['hideMenuWhenClosed'] ?? json['hide_menu_when_closed'])
              as bool? ??
          false,
      subscriptionStatus:
          (json['subscriptionStatus'] ??
                  json['subscription_status'] ??
                  'active')
              .toString(),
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
          DateTime.tryParse(
            (json['updatedAt'] ?? json['updated_at'] ?? '').toString(),
          ) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  /// Merges a snake_case server payload onto [base] without allowing stale
  /// camelCase keys on [base] to shadow updated server fields.
  factory RestaurantConfig.mergeServerResponse(
    RestaurantConfig base,
    Map<String, dynamic> server,
  ) {
    final merged = Map<String, dynamic>.from(base.toJson());
    const snakeToCamel = <String, String>{
      'owner_email': 'ownerEmail',
      'owner_name': 'ownerName',
      'logo_base64': 'logoBase64',
      'state_code': 'stateCode',
      'custom_menu_url': 'customMenuUrl',
      'menu_url_mode': 'menuUrlMode',
      'onboarding_step': 'onboardingStep',
      'plan_tier': 'planTier',
      'public_order_base_url': 'publicOrderBaseUrl',
      'cloud_api_base_url': 'cloudApiBaseUrl',
      'currency_symbol': 'currencySymbol',
      'gst_enabled_default': 'gstEnabledByDefault',
      'default_gst_percent': 'defaultGstPercent',
      'printer_paper_size': 'printerPaperSize',
      'wifi_ssid': 'wifiSsid',
      'bill_footer_note': 'billFooterNote',
      'enable_customer_self_order': 'enableCustomerSelfOrder',
      'require_waiter_qr_approval': 'requireWaiterQrApproval',
      'high_ticket_verify_threshold': 'highTicketVerifyThreshold',
      'hide_menu_when_closed': 'hideMenuWhenClosed',
      'qr_card_theme': 'qrCardTheme',
      'qr_accent_preset': 'qrAccentPreset',
      'qr_show_table_badge': 'qrShowTableBadge',
    };
    for (final entry in server.entries) {
      final camel = snakeToCamel[entry.key];
      if (camel != null) {
        merged[camel] = entry.value;
      }
      merged[entry.key] = entry.value;
    }
    return RestaurantConfig.fromJson(merged);
  }
}
