import 'order_models.dart';

/// Architectural furniture silhouette for top-down floor plan rendering.
enum PgTableShape {
  rectangle('rectangle', 'Banquet Rect'),
  round('round', 'Round'),
  diamond('diamond', 'Diamond'),
  booth('booth', 'Booth'),
  bar('bar', 'Bar Counter');

  const PgTableShape(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static PgTableShape? tryFromWire(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final clean = value.trim();
    for (final s in PgTableShape.values) {
      if (s.wireValue == clean || s.name == clean) return s;
    }
    return null;
  }

  /// Infers a realistic default silhouette when legacy JSON lacks `shape`.
  static PgTableShape infer({
    required int capacity,
    String name = '',
    String zone = '',
  }) {
    final hint = '$name $zone'.toLowerCase();
    if (hint.contains('bar') || hint.contains('counter')) {
      return PgTableShape.bar;
    }
    if (hint.contains('booth') || hint.contains('lounge')) {
      return PgTableShape.booth;
    }
    if (capacity >= 3 && capacity <= 5) {
      return PgTableShape.round;
    }
    return PgTableShape.rectangle;
  }
}

/// Floor-plan status for a dining table.
enum TableStatus {
  free('free', 'Free'),
  preBooked('preBooked', 'Pre-Booked'),
  draftCart('draftCart', 'Draft Cart Waiting'),
  activeSession('activeSession', 'Active Session'),
  billPrinted('billPrinted', 'Bill Printed');

  const TableStatus(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static TableStatus fromWire(String? value) {
    final normalized = (value ?? '').trim().toLowerCase();
    if (normalized == 'reserved' || normalized == 'prebooked' || normalized == 'pre_booked') {
      return TableStatus.preBooked;
    }
    return TableStatus.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => TableStatus.free,
    );
  }
}

/// Restaurant dining table metadata, pre-booking state, and QR customization attributes.
class TableModel {
  const TableModel({
    required this.id,
    required this.code,
    required this.name,
    required this.zone,
    this.capacity = 4,
    this.status = TableStatus.free,
    this.currentSessionId,
    this.preBookedGuestName = '',
    this.preBookedTime = '',
    this.preBookedNote = '',
    this.preBookedBy = '',
    this.preBookedAt,
    this.qrHeadline = 'Scan to Order',
    this.qrAccentColorHex = '#C2511E',
    this.qrUrl,
    this.qrSig,
    this.qrWifiNote = '',
    this.customLogoBase64,
    this.shape,
    this.layoutX,
    this.layoutY,
    this.layoutRotationDeg = 0.0,
    required this.updatedAt,
  });

  final String id;
  final String code;
  final String name;
  final String zone;
  final int capacity;
  final TableStatus status;
  final String? currentSessionId;
  final String preBookedGuestName;
  final String preBookedTime;
  final String preBookedNote;
  final String preBookedBy;
  final DateTime? preBookedAt;
  final String qrHeadline;
  final String qrAccentColorHex;
  final String? qrUrl;
  final String? qrSig;
  final String qrWifiNote;
  final String? customLogoBase64;
  final PgTableShape? shape;
  final double? layoutX;
  final double? layoutY;
  final double layoutRotationDeg;
  final DateTime updatedAt;

  bool get isPreBooked => status == TableStatus.preBooked;

  PgTableShape get effectiveShape =>
      shape ?? PgTableShape.infer(capacity: capacity, name: name, zone: zone);

  bool get hasExplicitLayout => layoutX != null && layoutY != null;

  TableModel copyWith({
    String? id,
    String? code,
    String? name,
    String? zone,
    int? capacity,
    TableStatus? status,
    String? currentSessionId,
    bool clearSessionId = false,
    String? preBookedGuestName,
    String? preBookedTime,
    String? preBookedNote,
    String? preBookedBy,
    DateTime? preBookedAt,
    bool clearPreBooking = false,
    String? qrHeadline,
    String? qrAccentColorHex,
    String? qrUrl,
    String? qrSig,
    String? qrWifiNote,
    String? customLogoBase64,
    bool clearCustomLogo = false,
    PgTableShape? shape,
    bool clearShape = false,
    double? layoutX,
    double? layoutY,
    bool clearLayoutPosition = false,
    double? layoutRotationDeg,
    DateTime? updatedAt,
  }) {
    return TableModel(
      id: id ?? this.id,
      code: code ?? this.code,
      name: name ?? this.name,
      zone: zone ?? this.zone,
      capacity: capacity ?? this.capacity,
      status: status ?? this.status,
      currentSessionId: clearSessionId
          ? null
          : (currentSessionId ?? this.currentSessionId),
      preBookedGuestName: clearPreBooking
          ? ''
          : (preBookedGuestName ?? this.preBookedGuestName),
      preBookedTime: clearPreBooking
          ? ''
          : (preBookedTime ?? this.preBookedTime),
      preBookedNote: clearPreBooking
          ? ''
          : (preBookedNote ?? this.preBookedNote),
      preBookedBy: clearPreBooking ? '' : (preBookedBy ?? this.preBookedBy),
      preBookedAt: clearPreBooking ? null : (preBookedAt ?? this.preBookedAt),
      qrHeadline: qrHeadline ?? this.qrHeadline,
      qrAccentColorHex: qrAccentColorHex ?? this.qrAccentColorHex,
      qrUrl: qrUrl ?? this.qrUrl,
      qrSig: qrSig ?? this.qrSig,
      qrWifiNote: qrWifiNote ?? this.qrWifiNote,
      customLogoBase64: clearCustomLogo
          ? null
          : (customLogoBase64 ?? this.customLogoBase64),
      shape: clearShape ? null : (shape ?? this.shape),
      layoutX: clearLayoutPosition ? null : (layoutX ?? this.layoutX),
      layoutY: clearLayoutPosition ? null : (layoutY ?? this.layoutY),
      layoutRotationDeg: layoutRotationDeg ?? this.layoutRotationDeg,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'code': code,
    'name': name,
    'zone': zone,
    'capacity': capacity,
    'status': status.wireValue,
    'currentSessionId': currentSessionId,
    if (preBookedGuestName.isNotEmpty) 'preBookedGuestName': preBookedGuestName,
    if (preBookedTime.isNotEmpty) 'preBookedTime': preBookedTime,
    if (preBookedNote.isNotEmpty) 'preBookedNote': preBookedNote,
    if (preBookedBy.isNotEmpty) 'preBookedBy': preBookedBy,
    if (preBookedAt != null) 'preBookedAt': preBookedAt!.toIso8601String(),
    'qrHeadline': qrHeadline,
    'qrAccentColorHex': qrAccentColorHex,
    if (qrUrl != null) 'qrUrl': qrUrl,
    if (qrSig != null) 'qrSig': qrSig,
    if (qrWifiNote.isNotEmpty) 'qrWifiNote': qrWifiNote,
    'customLogoBase64': customLogoBase64,
    if (shape != null) 'shape': shape!.wireValue,
    if (layoutX != null) 'layoutX': layoutX,
    if (layoutY != null) 'layoutY': layoutY,
    if (layoutRotationDeg != 0.0) 'layoutRotationDeg': layoutRotationDeg,
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory TableModel.fromJson(Map<String, dynamic> json) => TableModel(
    id: (json['id'] ?? '').toString(),
    code: (json['code'] ?? '').toString(),
    name: (json['name'] ?? '').toString(),
    zone: (json['zone'] ?? 'Main Hall').toString(),
    capacity: (json['capacity'] as num?)?.toInt() ?? 4,
    status: TableStatus.fromWire(json['status']?.toString()),
    currentSessionId:
        (json['currentSessionId'] ?? json['current_session_id'])?.toString(),
    preBookedGuestName:
        (json['preBookedGuestName'] ?? json['pre_booked_guest_name'] ?? '')
            .toString(),
    preBookedTime:
        (json['preBookedTime'] ?? json['pre_booked_time'] ?? '').toString(),
    preBookedNote:
        (json['preBookedNote'] ?? json['pre_booked_note'] ?? '').toString(),
    preBookedBy:
        (json['preBookedBy'] ?? json['pre_booked_by'] ?? '').toString(),
    preBookedAt: (json['preBookedAt'] ?? json['pre_booked_at']) != null
        ? DateTime.tryParse(
            (json['preBookedAt'] ?? json['pre_booked_at']).toString(),
          )
        : null,
    qrHeadline:
        (json['qrHeadline'] ?? json['qr_headline'] ?? 'Scan to Order')
            .toString(),
    qrAccentColorHex:
        (json['qrAccentColorHex'] ??
                json['qr_accent_color_hex'] ??
                '#C2511E')
            .toString(),
    qrUrl: (json['qrUrl'] ?? json['qr_url'])?.toString(),
    qrSig: (json['qrSig'] ?? json['qr_sig'])?.toString(),
    qrWifiNote:
        (json['qrWifiNote'] ?? json['qr_wifi_note'] ?? '').toString(),
    customLogoBase64:
        (json['customLogoBase64'] ?? json['custom_logo_base64'])?.toString(),
    shape: PgTableShape.tryFromWire(json['shape']?.toString()),
    layoutX: ((json['layoutX'] ?? json['layout_x']) as num?)?.toDouble(),
    layoutY: ((json['layoutY'] ?? json['layout_y']) as num?)?.toDouble(),
    layoutRotationDeg:
        ((json['layoutRotationDeg'] ?? json['layout_rotation_deg']) as num?)
            ?.toDouble() ??
        0.0,
    updatedAt:
        DateTime.tryParse(
          (json['updatedAt'] ?? json['updated_at'] ?? '').toString(),
        ) ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
  );
}

/// Lifecycle state for a table dine-in session.
enum SessionStatus {
  draftQr('draftQr', 'Draft QR Cart'),
  waiterVerified('waiterVerified', 'Verified & Active'),
  billing('billing', 'Billing'),
  closed('closed', 'Closed');

  const SessionStatus(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static SessionStatus fromWire(String? value) {
    final normalized = (value ?? '').trim();
    if (normalized == 'open') {
      return SessionStatus.waiterVerified;
    }
    return SessionStatus.values.firstWhere(
      (e) => e.wireValue == normalized || e.name == normalized,
      orElse: () => SessionStatus.draftQr,
    );
  }
}

/// Dine-in session binding a table, rotating 4-digit PIN, draft items, and KOTs.
class TableSession {
  const TableSession({
    required this.sessionId,
    required this.tableId,
    required this.tableCode,
    this.status = SessionStatus.draftQr,
    this.token = '',
    this.tablePin,
    this.pinVersion = 1,
    this.pinFailedAttempts = 0,
    this.pinRotatedAt,
    this.tokenVersion = 1,
    this.draftItems = const [],
    this.kotIds = const [],
    this.verifiedByWaiterId,
    this.verifiedByWaiterName,
    required this.createdAt,
    this.verifiedAt,
    this.closedAt,
    this.customerNote = '',
    this.guestCount = 2,
    this.boundClientIp,
    this.boundDeviceFingerprint,
    this.previousToken,
  });

  final String sessionId;
  final String tableId;
  final String tableCode;
  final SessionStatus status;
  final String token;
  final String? tablePin;
  final int pinVersion;
  final int pinFailedAttempts;
  final DateTime? pinRotatedAt;
  final int tokenVersion;
  final List<OrderLineItem> draftItems;
  final List<String> kotIds;
  final String? verifiedByWaiterId;
  final String? verifiedByWaiterName;
  final DateTime createdAt;
  final DateTime? verifiedAt;
  final DateTime? closedAt;
  final String customerNote;
  final int guestCount;
  final String? boundClientIp;
  final String? boundDeviceFingerprint;
  final String? previousToken;

  bool get isOpen => status != SessionStatus.closed;

  TableSession copyWith({
    String? sessionId,
    String? tableId,
    String? tableCode,
    SessionStatus? status,
    String? token,
    String? tablePin,
    bool clearTablePin = false,
    int? pinVersion,
    int? pinFailedAttempts,
    DateTime? pinRotatedAt,
    int? tokenVersion,
    List<OrderLineItem>? draftItems,
    List<String>? kotIds,
    String? verifiedByWaiterId,
    String? verifiedByWaiterName,
    DateTime? createdAt,
    DateTime? verifiedAt,
    DateTime? closedAt,
    String? customerNote,
    int? guestCount,
    String? boundClientIp,
    String? boundDeviceFingerprint,
    String? previousToken,
    bool clearPreviousToken = false,
    bool clearBoundClient = false,
  }) {
    return TableSession(
      sessionId: sessionId ?? this.sessionId,
      tableId: tableId ?? this.tableId,
      tableCode: tableCode ?? this.tableCode,
      status: status ?? this.status,
      token: token ?? this.token,
      tablePin: clearTablePin ? null : (tablePin ?? this.tablePin),
      pinVersion: pinVersion ?? this.pinVersion,
      pinFailedAttempts: pinFailedAttempts ?? this.pinFailedAttempts,
      pinRotatedAt: pinRotatedAt ?? this.pinRotatedAt,
      tokenVersion: tokenVersion ?? this.tokenVersion,
      draftItems: draftItems ?? this.draftItems,
      kotIds: kotIds ?? this.kotIds,
      verifiedByWaiterId: verifiedByWaiterId ?? this.verifiedByWaiterId,
      verifiedByWaiterName: verifiedByWaiterName ?? this.verifiedByWaiterName,
      createdAt: createdAt ?? this.createdAt,
      verifiedAt: verifiedAt ?? this.verifiedAt,
      closedAt: closedAt ?? this.closedAt,
      customerNote: customerNote ?? this.customerNote,
      guestCount: guestCount ?? this.guestCount,
      boundClientIp: clearBoundClient
          ? null
          : (boundClientIp ?? this.boundClientIp),
      boundDeviceFingerprint: clearBoundClient
          ? null
          : (boundDeviceFingerprint ?? this.boundDeviceFingerprint),
      previousToken: clearPreviousToken
          ? null
          : (previousToken ?? this.previousToken),
    );
  }

  /// Sanitized projection stripping client IP, device fingerprint, PINs, and secrets.
  Map<String, dynamic> toPublicJson({bool includeToken = false}) => {
    'sessionId': sessionId,
    'tableId': tableId,
    'tableCode': tableCode,
    'status': status.wireValue,
    if (includeToken && token.isNotEmpty) 'token': token,
    'pinVersion': pinVersion,
    'tokenVersion': tokenVersion,
    'draftItems': draftItems.map((i) => i.toJson()).toList(),
    'kotIds': kotIds,
    'verifiedByWaiterId': verifiedByWaiterId,
    'verifiedByWaiterName': verifiedByWaiterName,
    'createdAt': createdAt.toIso8601String(),
    'verifiedAt': verifiedAt?.toIso8601String(),
    'closedAt': closedAt?.toIso8601String(),
    'customerNote': customerNote,
    'guestCount': guestCount,
  };

  Map<String, dynamic> toJson() => {
    'sessionId': sessionId,
    'tableId': tableId,
    'tableCode': tableCode,
    'status': status.wireValue,
    'token': token,
    if (tablePin != null) 'tablePin': tablePin,
    'pinVersion': pinVersion,
    'pinFailedAttempts': pinFailedAttempts,
    if (pinRotatedAt != null) 'pinRotatedAt': pinRotatedAt!.toIso8601String(),
    'tokenVersion': tokenVersion,
    'draftItems': draftItems.map((i) => i.toJson()).toList(),
    'kotIds': kotIds,
    'verifiedByWaiterId': verifiedByWaiterId,
    'verifiedByWaiterName': verifiedByWaiterName,
    'createdAt': createdAt.toIso8601String(),
    'verifiedAt': verifiedAt?.toIso8601String(),
    'closedAt': closedAt?.toIso8601String(),
    'customerNote': customerNote,
    'guestCount': guestCount,
    if (boundClientIp != null) 'boundClientIp': boundClientIp,
    if (boundDeviceFingerprint != null)
      'boundDeviceFingerprint': boundDeviceFingerprint,
    if (previousToken != null) 'previousToken': previousToken,
  };

  factory TableSession.fromJson(Map<String, dynamic> json) {
    final draftRaw = json['draftItems'] ?? json['draft_items'];
    final kotsRaw = json['kotIds'] ?? json['kot_ids'];
    final createdRaw = json['createdAt'] ?? json['created_at'];
    final verifiedRaw = json['verifiedAt'] ?? json['verified_at'];
    final closedRaw = json['closedAt'] ?? json['closed_at'];
    final pinRotatedRaw = json['pinRotatedAt'] ?? json['pin_rotated_at'];
    return TableSession(
      sessionId:
          (json['sessionId'] ?? json['session_id'] ?? json['id'] ?? '')
              .toString(),
      tableId: (json['tableId'] ?? json['table_id'] ?? '').toString(),
      tableCode: (json['tableCode'] ?? json['table_code'] ?? '').toString(),
      status: SessionStatus.fromWire(json['status']?.toString()),
      token: (json['token'] ?? '').toString(),
      tablePin: (json['tablePin'] ?? json['table_pin'])?.toString(),
      pinVersion:
          ((json['pinVersion'] ?? json['pin_version']) as num?)?.toInt() ?? 1,
      pinFailedAttempts:
          ((json['pinFailedAttempts'] ?? json['pin_failed_attempts']) as num?)
              ?.toInt() ??
          0,
      pinRotatedAt: pinRotatedRaw != null
          ? DateTime.tryParse(pinRotatedRaw.toString())
          : null,
      tokenVersion:
          ((json['tokenVersion'] ?? json['token_version']) as num?)?.toInt() ??
          1,
      draftItems: draftRaw is List
          ? draftRaw
                .whereType<Map>()
                .map(
                  (m) => OrderLineItem.fromJson(Map<String, dynamic>.from(m)),
                )
                .toList()
          : const [],
      kotIds: kotsRaw is List
          ? kotsRaw.map((e) => e.toString()).toList()
          : const [],
      verifiedByWaiterId:
          (json['verifiedByWaiterId'] ?? json['opened_by_user_id'])
              ?.toString(),
      verifiedByWaiterName:
          (json['verifiedByWaiterName'] ?? json['opened_by_name'])?.toString(),
      createdAt:
          DateTime.tryParse((createdRaw ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      verifiedAt: verifiedRaw != null
          ? DateTime.tryParse(verifiedRaw.toString())
          : null,
      closedAt: closedRaw != null
          ? DateTime.tryParse(closedRaw.toString())
          : null,
      customerNote:
          (json['customerNote'] ?? json['customer_note'] ?? '').toString(),
      guestCount:
          ((json['guestCount'] ?? json['guest_count']) as num?)?.toInt() ?? 2,
      boundClientIp: json['boundClientIp']?.toString(),
      boundDeviceFingerprint: json['boundDeviceFingerprint']?.toString(),
      previousToken: json['previousToken']?.toString(),
    );
  }
}

/// Guest QR order queued for explicit waiter verification when approval or
/// high-ticket verification rules trigger.
class PendingQrOrder {
  const PendingQrOrder({
    required this.id,
    required this.idempotencyKey,
    required this.sessionId,
    required this.tableId,
    required this.tableCode,
    required this.items,
    required this.estimatedTotal,
    this.customerNote = '',
    this.status = 'pending',
    this.kotId,
    required this.expiresAt,
    required this.createdAt,
  });

  final String id;
  final String idempotencyKey;
  final String sessionId;
  final String tableId;
  final String tableCode;
  final List<OrderLineItem> items;
  final double estimatedTotal;
  final String customerNote;
  final String status;
  final String? kotId;
  final DateTime expiresAt;
  final DateTime createdAt;

  bool get isPending => status == 'pending';

  PendingQrOrder copyWith({
    String? id,
    String? idempotencyKey,
    String? sessionId,
    String? tableId,
    String? tableCode,
    List<OrderLineItem>? items,
    double? estimatedTotal,
    String? customerNote,
    String? status,
    String? kotId,
    DateTime? expiresAt,
    DateTime? createdAt,
  }) {
    return PendingQrOrder(
      id: id ?? this.id,
      idempotencyKey: idempotencyKey ?? this.idempotencyKey,
      sessionId: sessionId ?? this.sessionId,
      tableId: tableId ?? this.tableId,
      tableCode: tableCode ?? this.tableCode,
      items: items ?? this.items,
      estimatedTotal: estimatedTotal ?? this.estimatedTotal,
      customerNote: customerNote ?? this.customerNote,
      status: status ?? this.status,
      kotId: kotId ?? this.kotId,
      expiresAt: expiresAt ?? this.expiresAt,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'idempotencyKey': idempotencyKey,
    'sessionId': sessionId,
    'tableId': tableId,
    'tableCode': tableCode,
    'items': items.map((i) => i.toJson()).toList(),
    'estimatedTotal': estimatedTotal,
    'customerNote': customerNote,
    'status': status,
    if (kotId != null) 'kotId': kotId,
    'expiresAt': expiresAt.toIso8601String(),
    'createdAt': createdAt.toIso8601String(),
  };

  factory PendingQrOrder.fromJson(Map<String, dynamic> json) {
    final itemsRaw = json['items'];
    return PendingQrOrder(
      id: (json['id'] ?? '').toString(),
      idempotencyKey:
          (json['idempotencyKey'] ?? json['idempotency_key'] ?? '').toString(),
      sessionId: (json['sessionId'] ?? json['session_id'] ?? '').toString(),
      tableId: (json['tableId'] ?? json['table_id'] ?? '').toString(),
      tableCode: (json['tableCode'] ?? json['table_code'] ?? '').toString(),
      items: itemsRaw is List
          ? itemsRaw
                .whereType<Map>()
                .map(
                  (m) => OrderLineItem.fromJson(Map<String, dynamic>.from(m)),
                )
                .toList()
          : const [],
      estimatedTotal:
          ((json['estimatedTotal'] ?? json['estimated_total']) as num?)
              ?.toDouble() ??
          0,
      customerNote:
          (json['customerNote'] ?? json['customer_note'] ?? '').toString(),
      status: (json['status'] ?? 'pending').toString(),
      kotId: (json['kotId'] ?? json['kot_id'])?.toString(),
      expiresAt:
          DateTime.tryParse(
            (json['expiresAt'] ?? json['expires_at'] ?? '').toString(),
          ) ??
          DateTime.now().toUtc().add(const Duration(minutes: 15)),
      createdAt:
          DateTime.tryParse(
            (json['createdAt'] ?? json['created_at'] ?? '').toString(),
          ) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}
