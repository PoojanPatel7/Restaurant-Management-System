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
    'qrWifiNote': qrWifiNote,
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
    currentSessionId: json['currentSessionId']?.toString(),
    preBookedGuestName: (json['preBookedGuestName'] ?? '').toString(),
    preBookedTime: (json['preBookedTime'] ?? '').toString(),
    preBookedNote: (json['preBookedNote'] ?? '').toString(),
    preBookedBy: (json['preBookedBy'] ?? '').toString(),
    preBookedAt: json['preBookedAt'] != null
        ? DateTime.tryParse(json['preBookedAt'].toString())
        : null,
    qrHeadline: (json['qrHeadline'] ?? 'Scan to Order').toString(),
    qrAccentColorHex: (json['qrAccentColorHex'] ?? '#C2511E').toString(),
    qrWifiNote: (json['qrWifiNote'] ?? '').toString(),
    customLogoBase64: json['customLogoBase64']?.toString(),
    shape: PgTableShape.tryFromWire(json['shape']?.toString()),
    layoutX: (json['layoutX'] as num?)?.toDouble(),
    layoutY: (json['layoutY'] as num?)?.toDouble(),
    layoutRotationDeg: (json['layoutRotationDeg'] as num?)?.toDouble() ?? 0.0,
    updatedAt:
        DateTime.tryParse((json['updatedAt'] ?? '').toString()) ??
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
    return SessionStatus.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => SessionStatus.draftQr,
    );
  }
}

/// Dine-in session binding a table, customer QR draft cart, and KOTs.
class TableSession {
  const TableSession({
    required this.sessionId,
    required this.tableId,
    required this.tableCode,
    this.status = SessionStatus.draftQr,
    required this.token,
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

  /// Sanitized projection stripping internal client IP, device fingerprint,
  /// rotation tokens, and (by default) the raw customer session token.
  Map<String, dynamic> toPublicJson({bool includeToken = false}) => {
    'sessionId': sessionId,
    'tableId': tableId,
    'tableCode': tableCode,
    'status': status.wireValue,
    if (includeToken) 'token': token,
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
    final draftRaw = json['draftItems'];
    final kotsRaw = json['kotIds'];
    return TableSession(
      sessionId: (json['sessionId'] ?? '').toString(),
      tableId: (json['tableId'] ?? '').toString(),
      tableCode: (json['tableCode'] ?? '').toString(),
      status: SessionStatus.fromWire(json['status']?.toString()),
      token: (json['token'] ?? '').toString(),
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
      verifiedByWaiterId: json['verifiedByWaiterId']?.toString(),
      verifiedByWaiterName: json['verifiedByWaiterName']?.toString(),
      createdAt:
          DateTime.tryParse((json['createdAt'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      verifiedAt: json['verifiedAt'] != null
          ? DateTime.tryParse(json['verifiedAt'].toString())
          : null,
      closedAt: json['closedAt'] != null
          ? DateTime.tryParse(json['closedAt'].toString())
          : null,
      customerNote: (json['customerNote'] ?? '').toString(),
      guestCount: (json['guestCount'] as num?)?.toInt() ?? 2,
      boundClientIp: json['boundClientIp']?.toString(),
      boundDeviceFingerprint: json['boundDeviceFingerprint']?.toString(),
      previousToken: json['previousToken']?.toString(),
    );
  }
}
