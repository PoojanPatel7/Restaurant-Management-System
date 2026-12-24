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
class RestaurantConfig {
  const RestaurantConfig({
    required this.name,
    required this.address,
    required this.phone,
    this.gstin = '',
    this.gstEnabledByDefault = true,
    this.defaultGstPercent = 5.0,
    this.lanPort = 8080,
    this.autoBackupIntervalMinutes = 30,
    this.printerPaperSize = PrinterPaperSize.mm80,
    this.wifiSsid = '',
    this.wifiPassword = '',
    this.currencySymbol = '₹',
    this.billFooterNote = 'Thank you for dining with us!',
    this.hostDeviceName = 'PlateGrid Counter PC',
    this.enableCustomerSelfOrder = true,
    this.nextKotSeq = 1,
    this.nextBillSeq = 1,
    this.qrSigningSecret = '',
    this.qrKeyVersion = 1,
    this.enableSubnetLock = true,
    this.requireSignedQrUrls = true,
    this.bindSessionToClientIp = true,
    this.maskHostIpInUi = true,
    this.hostAlias = '',
    this.bannedIps = const [],
    this.guestWifiSsid,
    this.qrCardTheme,
    this.qrAccentPreset,
    this.qrShowWifi,
    this.qrShowTableBadge,
    this.requireWaiterQrApproval = true,
    required this.updatedAt,
  });

  final String name;
  final String address;
  final String phone;
  final String gstin;
  final bool gstEnabledByDefault;
  final double defaultGstPercent;
  final int lanPort;
  final int autoBackupIntervalMinutes;
  final PrinterPaperSize printerPaperSize;
  final String wifiSsid;
  final String wifiPassword;
  final String currencySymbol;
  final String billFooterNote;
  final String hostDeviceName;
  final bool enableCustomerSelfOrder;
  final int nextKotSeq;
  final int nextBillSeq;
  final String qrSigningSecret;
  final int qrKeyVersion;
  final bool enableSubnetLock;
  final bool requireSignedQrUrls;
  final bool bindSessionToClientIp;
  final bool maskHostIpInUi;
  final String hostAlias;
  final List<String> bannedIps;
  final String? guestWifiSsid;
  final String? qrCardTheme;
  final String? qrAccentPreset;
  final bool? qrShowWifi;
  final bool? qrShowTableBadge;
  final bool requireWaiterQrApproval;
  final DateTime updatedAt;

  RestaurantConfig copyWith({
    String? name,
    String? address,
    String? phone,
    String? gstin,
    bool? gstEnabledByDefault,
    double? defaultGstPercent,
    int? lanPort,
    int? autoBackupIntervalMinutes,
    PrinterPaperSize? printerPaperSize,
    String? wifiSsid,
    String? wifiPassword,
    String? currencySymbol,
    String? billFooterNote,
    String? hostDeviceName,
    bool? enableCustomerSelfOrder,
    int? nextKotSeq,
    int? nextBillSeq,
    String? qrSigningSecret,
    int? qrKeyVersion,
    bool? enableSubnetLock,
    bool? requireSignedQrUrls,
    bool? bindSessionToClientIp,
    bool? maskHostIpInUi,
    String? hostAlias,
    List<String>? bannedIps,
    String? guestWifiSsid,
    String? qrCardTheme,
    String? qrAccentPreset,
    bool? qrShowWifi,
    bool? qrShowTableBadge,
    bool? requireWaiterQrApproval,
    DateTime? updatedAt,
  }) {
    return RestaurantConfig(
      name: name ?? this.name,
      address: address ?? this.address,
      phone: phone ?? this.phone,
      gstin: gstin ?? this.gstin,
      gstEnabledByDefault: gstEnabledByDefault ?? this.gstEnabledByDefault,
      defaultGstPercent: defaultGstPercent ?? this.defaultGstPercent,
      lanPort: lanPort ?? this.lanPort,
      autoBackupIntervalMinutes:
          autoBackupIntervalMinutes ?? this.autoBackupIntervalMinutes,
      printerPaperSize: printerPaperSize ?? this.printerPaperSize,
      wifiSsid: wifiSsid ?? this.wifiSsid,
      wifiPassword: wifiPassword ?? this.wifiPassword,
      currencySymbol: currencySymbol ?? this.currencySymbol,
      billFooterNote: billFooterNote ?? this.billFooterNote,
      hostDeviceName: hostDeviceName ?? this.hostDeviceName,
      enableCustomerSelfOrder:
          enableCustomerSelfOrder ?? this.enableCustomerSelfOrder,
      nextKotSeq: nextKotSeq ?? this.nextKotSeq,
      nextBillSeq: nextBillSeq ?? this.nextBillSeq,
      qrSigningSecret: qrSigningSecret ?? this.qrSigningSecret,
      qrKeyVersion: qrKeyVersion ?? this.qrKeyVersion,
      enableSubnetLock: enableSubnetLock ?? this.enableSubnetLock,
      requireSignedQrUrls: requireSignedQrUrls ?? this.requireSignedQrUrls,
      bindSessionToClientIp:
          bindSessionToClientIp ?? this.bindSessionToClientIp,
      maskHostIpInUi: maskHostIpInUi ?? this.maskHostIpInUi,
      hostAlias: hostAlias ?? this.hostAlias,
      bannedIps: bannedIps ?? this.bannedIps,
      guestWifiSsid: guestWifiSsid ?? this.guestWifiSsid,
      qrCardTheme: qrCardTheme ?? this.qrCardTheme,
      qrAccentPreset: qrAccentPreset ?? this.qrAccentPreset,
      qrShowWifi: qrShowWifi ?? this.qrShowWifi,
      qrShowTableBadge: qrShowTableBadge ?? this.qrShowTableBadge,
      requireWaiterQrApproval:
          requireWaiterQrApproval ?? this.requireWaiterQrApproval,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Returns a sanitized projection safe for LAN APIs and WebSocket broadcasts.
  ///
  /// Always strips [qrSigningSecret]. Strips [wifiPassword] and [bannedIps]
  /// unless [includeAdminFields] is `true`.
  Map<String, dynamic> toPublicJson({bool includeAdminFields = false}) => {
    'name': name,
    'address': address,
    'phone': phone,
    'gstin': gstin,
    'gstEnabledByDefault': gstEnabledByDefault,
    'defaultGstPercent': defaultGstPercent,
    'lanPort': lanPort,
    'autoBackupIntervalMinutes': autoBackupIntervalMinutes,
    'printerPaperSize': printerPaperSize.wireValue,
    'wifiSsid': wifiSsid,
    if (includeAdminFields) 'wifiPassword': wifiPassword,
    'currencySymbol': currencySymbol,
    'billFooterNote': billFooterNote,
    'hostDeviceName': hostDeviceName,
    'enableCustomerSelfOrder': enableCustomerSelfOrder,
    'nextKotSeq': nextKotSeq,
    'nextBillSeq': nextBillSeq,
    'qrKeyVersion': qrKeyVersion,
    'enableSubnetLock': enableSubnetLock,
    'requireSignedQrUrls': requireSignedQrUrls,
    'bindSessionToClientIp': bindSessionToClientIp,
    'maskHostIpInUi': maskHostIpInUi,
    'hostAlias': hostAlias,
    if (includeAdminFields) 'bannedIps': bannedIps,
    if (guestWifiSsid != null) 'guestWifiSsid': guestWifiSsid,
    if (qrCardTheme != null) 'qrCardTheme': qrCardTheme,
    if (qrAccentPreset != null) 'qrAccentPreset': qrAccentPreset,
    if (qrShowWifi != null) 'qrShowWifi': qrShowWifi,
    if (qrShowTableBadge != null) 'qrShowTableBadge': qrShowTableBadge,
    'requireWaiterQrApproval': requireWaiterQrApproval,
    'updatedAt': updatedAt.toIso8601String(),
  };

  Map<String, dynamic> toJson() => {
    'name': name,
    'address': address,
    'phone': phone,
    'gstin': gstin,
    'gstEnabledByDefault': gstEnabledByDefault,
    'defaultGstPercent': defaultGstPercent,
    'lanPort': lanPort,
    'autoBackupIntervalMinutes': autoBackupIntervalMinutes,
    'printerPaperSize': printerPaperSize.wireValue,
    'wifiSsid': wifiSsid,
    'wifiPassword': wifiPassword,
    'currencySymbol': currencySymbol,
    'billFooterNote': billFooterNote,
    'hostDeviceName': hostDeviceName,
    'enableCustomerSelfOrder': enableCustomerSelfOrder,
    'nextKotSeq': nextKotSeq,
    'nextBillSeq': nextBillSeq,
    'qrSigningSecret': qrSigningSecret,
    'qrKeyVersion': qrKeyVersion,
    'enableSubnetLock': enableSubnetLock,
    'requireSignedQrUrls': requireSignedQrUrls,
    'bindSessionToClientIp': bindSessionToClientIp,
    'maskHostIpInUi': maskHostIpInUi,
    'hostAlias': hostAlias,
    'bannedIps': bannedIps,
    if (guestWifiSsid != null) 'guestWifiSsid': guestWifiSsid,
    if (qrCardTheme != null) 'qrCardTheme': qrCardTheme,
    if (qrAccentPreset != null) 'qrAccentPreset': qrAccentPreset,
    if (qrShowWifi != null) 'qrShowWifi': qrShowWifi,
    if (qrShowTableBadge != null) 'qrShowTableBadge': qrShowTableBadge,
    'requireWaiterQrApproval': requireWaiterQrApproval,
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory RestaurantConfig.fromJson(Map<String, dynamic> json) {
    final bannedRaw = json['bannedIps'];
    final banned = bannedRaw is List
        ? bannedRaw
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList()
        : const <String>[];
    return RestaurantConfig(
      name: (json['name'] ?? 'PlateGrid Bistro & Cafe').toString(),
      address: (json['address'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      gstin: (json['gstin'] ?? '').toString(),
      gstEnabledByDefault: json['gstEnabledByDefault'] as bool? ?? true,
      defaultGstPercent: (json['defaultGstPercent'] as num?)?.toDouble() ?? 5.0,
      lanPort: (json['lanPort'] as num?)?.toInt() ?? 8080,
      autoBackupIntervalMinutes:
          (json['autoBackupIntervalMinutes'] as num?)?.toInt() ?? 30,
      printerPaperSize: PrinterPaperSize.fromWire(
        json['printerPaperSize']?.toString(),
      ),
      wifiSsid: (json['wifiSsid'] ?? '').toString(),
      wifiPassword: (json['wifiPassword'] ?? '').toString(),
      currencySymbol: (json['currencySymbol'] ?? '₹').toString(),
      billFooterNote:
          (json['billFooterNote'] ?? 'Thank you for dining with us!')
              .toString(),
      hostDeviceName:
          (json['hostDeviceName'] ?? 'PlateGrid Counter PC').toString(),
      enableCustomerSelfOrder:
          json['enableCustomerSelfOrder'] as bool? ?? true,
      nextKotSeq: (json['nextKotSeq'] as num?)?.toInt() ?? 1,
      nextBillSeq: (json['nextBillSeq'] as num?)?.toInt() ?? 1,
      qrSigningSecret:
          (json['qrSigningSecret'] ?? json['lanSecuritySecret'] ?? '')
              .toString(),
      qrKeyVersion: ((json['qrKeyVersion'] as num?)?.toInt() ?? 1).clamp(
        1,
        1000000,
      ),
      enableSubnetLock: json['enableSubnetLock'] as bool? ?? true,
      requireSignedQrUrls:
          (json['requireSignedQrUrls'] ?? json['requireSignedTableQr'])
              as bool? ??
          true,
      bindSessionToClientIp: json['bindSessionToClientIp'] as bool? ?? true,
      maskHostIpInUi: json['maskHostIpInUi'] as bool? ?? true,
      hostAlias: (json['hostAlias'] ?? '').toString().trim(),
      bannedIps: banned,
      guestWifiSsid: json['guestWifiSsid']?.toString(),
      qrCardTheme: json['qrCardTheme']?.toString(),
      qrAccentPreset: json['qrAccentPreset']?.toString(),
      qrShowWifi: json['qrShowWifi'] as bool?,
      qrShowTableBadge: json['qrShowTableBadge'] as bool?,
      requireWaiterQrApproval:
          json['requireWaiterQrApproval'] as bool? ?? true,
      updatedAt:
          DateTime.tryParse((json['updatedAt'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}
