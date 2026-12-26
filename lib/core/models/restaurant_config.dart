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

/// Restaurant profile, GST, LAN server, security, printer, and backup configuration.
/// Restaurant identity, GST defaults, cloud endpoints, and QR branding settings.
class RestaurantConfig {
  const RestaurantConfig({
    this.restaurantId = '',
    this.slug = '',
    this.pairingCode = '',
    this.cloudApiBaseUrl = '',
    this.publicOrderBaseUrl = 'https://order.plategrid.in',
    required this.name,
    required this.address,
    required this.phone,
    this.gstin = '',
    this.gstEnabledByDefault = true,
    this.defaultGstPercent = 5.0,
    this.autoBackupIntervalMinutes = 30,
    this.printerPaperSize = PrinterPaperSize.mm80,
    this.wifiSsid = '',
    this.currencySymbol = '₹',
    this.billFooterNote = 'Thank you for dining with us!',
    this.hostDeviceName = 'Counter Master PC',
    this.enableCustomerSelfOrder = true,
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
    this.hideMenuWhenClosed = false,
    this.subscriptionStatus = 'active',
    required this.updatedAt,
  });

  final String restaurantId;
  final String slug;
  final String pairingCode;
  final String cloudApiBaseUrl;
  final String publicOrderBaseUrl;
  final String name;
  final String address;
  final String phone;
  final String gstin;
  final bool gstEnabledByDefault;
  final double defaultGstPercent;
  final int autoBackupIntervalMinutes;
  final PrinterPaperSize printerPaperSize;
  final String wifiSsid;
  final String currencySymbol;
  final String billFooterNote;
  final String hostDeviceName;
  final bool enableCustomerSelfOrder;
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
  final bool hideMenuWhenClosed;
  final String subscriptionStatus;
  final DateTime updatedAt;

  RestaurantConfig copyWith({
    String? restaurantId,
    String? slug,
    String? pairingCode,
    String? cloudApiBaseUrl,
    String? publicOrderBaseUrl,
    String? name,
    String? address,
    String? phone,
    String? gstin,
    bool? gstEnabledByDefault,
    double? defaultGstPercent,
    int? autoBackupIntervalMinutes,
    PrinterPaperSize? printerPaperSize,
    String? wifiSsid,
    String? currencySymbol,
    String? billFooterNote,
    String? hostDeviceName,
    bool? enableCustomerSelfOrder,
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
    bool? hideMenuWhenClosed,
    String? subscriptionStatus,
    DateTime? updatedAt,
  }) {
    return RestaurantConfig(
      restaurantId: restaurantId ?? this.restaurantId,
      slug: slug ?? this.slug,
      pairingCode: pairingCode ?? this.pairingCode,
      cloudApiBaseUrl: cloudApiBaseUrl ?? this.cloudApiBaseUrl,
      publicOrderBaseUrl: publicOrderBaseUrl ?? this.publicOrderBaseUrl,
      name: name ?? this.name,
      address: address ?? this.address,
      phone: phone ?? this.phone,
      gstin: gstin ?? this.gstin,
      gstEnabledByDefault: gstEnabledByDefault ?? this.gstEnabledByDefault,
      defaultGstPercent: defaultGstPercent ?? this.defaultGstPercent,
      autoBackupIntervalMinutes:
          autoBackupIntervalMinutes ?? this.autoBackupIntervalMinutes,
      printerPaperSize: printerPaperSize ?? this.printerPaperSize,
      wifiSsid: wifiSsid ?? this.wifiSsid,
      currencySymbol: currencySymbol ?? this.currencySymbol,
      billFooterNote: billFooterNote ?? this.billFooterNote,
      hostDeviceName: hostDeviceName ?? this.hostDeviceName,
      enableCustomerSelfOrder:
          enableCustomerSelfOrder ?? this.enableCustomerSelfOrder,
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
      hideMenuWhenClosed: hideMenuWhenClosed ?? this.hideMenuWhenClosed,
      subscriptionStatus: subscriptionStatus ?? this.subscriptionStatus,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Returns a sanitized projection safe for broadcasts and non-admin views.
  ///
  /// Always strips [qrSigningSecret], and strips [pairingCode] unless
  /// [includeAdminFields] is `true`.
  Map<String, dynamic> toPublicJson({bool includeAdminFields = false}) => {
    if (restaurantId.isNotEmpty) 'restaurantId': restaurantId,
    if (slug.isNotEmpty) 'slug': slug,
    if (includeAdminFields && pairingCode.isNotEmpty) 'pairingCode': pairingCode,
    if (cloudApiBaseUrl.isNotEmpty) 'cloudApiBaseUrl': cloudApiBaseUrl,
    'publicOrderBaseUrl': publicOrderBaseUrl,
    'name': name,
    'address': address,
    'phone': phone,
    'gstin': gstin,
    'gstEnabledByDefault': gstEnabledByDefault,
    'defaultGstPercent': defaultGstPercent,
    'autoBackupIntervalMinutes': autoBackupIntervalMinutes,
    'printerPaperSize': printerPaperSize.wireValue,
    'wifiSsid': wifiSsid,
    'currencySymbol': currencySymbol,
    'billFooterNote': billFooterNote,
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
    'updatedAt': updatedAt.toIso8601String(),
  };

  Map<String, dynamic> toJson() => {
    'restaurantId': restaurantId,
    'slug': slug,
    'pairingCode': pairingCode,
    'cloudApiBaseUrl': cloudApiBaseUrl,
    'publicOrderBaseUrl': publicOrderBaseUrl,
    'name': name,
    'address': address,
    'phone': phone,
    'gstin': gstin,
    'gstEnabledByDefault': gstEnabledByDefault,
    'defaultGstPercent': defaultGstPercent,
    'autoBackupIntervalMinutes': autoBackupIntervalMinutes,
    'printerPaperSize': printerPaperSize.wireValue,
    'wifiSsid': wifiSsid,
    'currencySymbol': currencySymbol,
    'billFooterNote': billFooterNote,
    'hostDeviceName': hostDeviceName,
    'enableCustomerSelfOrder': enableCustomerSelfOrder,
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
    'hideMenuWhenClosed': hideMenuWhenClosed,
    'subscriptionStatus': subscriptionStatus,
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory RestaurantConfig.fromJson(Map<String, dynamic> json) {
    final rawPublicBase =
        (json['publicOrderBaseUrl'] ?? json['public_order_base_url'] ?? '')
            .toString()
            .trim();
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
      name: (json['name'] ?? 'Dawat OS Bistro & Cafe').toString(),
      address: (json['address'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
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
      hostDeviceName:
          (json['hostDeviceName'] ??
                  json['host_device_name'] ??
                  'Counter Master PC')
              .toString(),
      enableCustomerSelfOrder:
          (json['enableCustomerSelfOrder'] ??
                  json['enable_customer_self_order'])
              as bool? ??
          true,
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
      hideMenuWhenClosed:
          (json['hideMenuWhenClosed'] ?? json['hide_menu_when_closed'])
              as bool? ??
          false,
      subscriptionStatus:
          (json['subscriptionStatus'] ??
                  json['subscription_status'] ??
                  'active')
              .toString(),
      updatedAt:
          DateTime.tryParse(
            (json['updatedAt'] ?? json['updated_at'] ?? '').toString(),
          ) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}
