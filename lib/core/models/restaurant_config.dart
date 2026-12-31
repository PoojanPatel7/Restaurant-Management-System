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
    this.gstEnabledByDefault = true,
    this.defaultGstPercent = 5.0,
    this.autoBackupIntervalMinutes = 30,
    this.printerPaperSize = PrinterPaperSize.mm80,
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
  final bool gstEnabledByDefault;
  final double defaultGstPercent;
  final int autoBackupIntervalMinutes;
  final PrinterPaperSize printerPaperSize;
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
    bool? gstEnabledByDefault,
    double? defaultGstPercent,
    int? autoBackupIntervalMinutes,
    PrinterPaperSize? printerPaperSize,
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
      gstEnabledByDefault: gstEnabledByDefault ?? this.gstEnabledByDefault,
      defaultGstPercent: defaultGstPercent ?? this.defaultGstPercent,
      autoBackupIntervalMinutes:
          autoBackupIntervalMinutes ?? this.autoBackupIntervalMinutes,
      printerPaperSize: printerPaperSize ?? this.printerPaperSize,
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
    'gstEnabledByDefault': gstEnabledByDefault,
    'defaultGstPercent': defaultGstPercent,
    'autoBackupIntervalMinutes': autoBackupIntervalMinutes,
    'printerPaperSize': printerPaperSize.wireValue,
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
    'gstEnabledByDefault': gstEnabledByDefault,
    'defaultGstPercent': defaultGstPercent,
    'autoBackupIntervalMinutes': autoBackupIntervalMinutes,
    'printerPaperSize': printerPaperSize.wireValue,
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
