/// Audit log module category.
enum AuditCategory {
  auth('auth', 'Auth'),
  ordersKot('ordersKot', 'Orders & KOT'),
  billing('billing', 'Billing'),
  sessions('sessions', 'Sessions'),
  menu('menu', 'Menu'),
  accounts('accounts', 'Accounts'),
  lanServer('lanServer', 'LAN Server'),
  backups('backups', 'Backups'),
  tables('tables', 'Tables');

  const AuditCategory(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static AuditCategory fromWire(String? value) {
    return AuditCategory.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => AuditCategory.lanServer,
    );
  }
}

/// Audit log severity level.
enum AuditSeverity {
  info('info', 'Info'),
  warning('warning', 'Warning'),
  critical('critical', 'Critical');

  const AuditSeverity(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static AuditSeverity fromWire(String? value) {
    return AuditSeverity.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => AuditSeverity.info,
    );
  }
}

/// Immutable audit log entry stored in `logs.json`.
class AuditLog {
  const AuditLog({
    required this.id,
    required this.timestamp,
    required this.category,
    this.severity = AuditSeverity.info,
    required this.action,
    required this.message,
    this.userId = 'system',
    this.userName = 'System',
    this.userRole = 'system',
    this.deviceId = 'host',
    this.metadata = const {},
  });

  final String id;
  final DateTime timestamp;
  final AuditCategory category;
  final AuditSeverity severity;
  final String action;
  final String message;
  final String userId;
  final String userName;
  final String userRole;
  final String deviceId;
  final Map<String, dynamic> metadata;

  Map<String, dynamic> toJson() => {
    'id': id,
    'timestamp': timestamp.toIso8601String(),
    'category': category.wireValue,
    'severity': severity.wireValue,
    'action': action,
    'message': message,
    'userId': userId,
    'userName': userName,
    'userRole': userRole,
    'deviceId': deviceId,
    'metadata': metadata,
  };

  factory AuditLog.fromJson(Map<String, dynamic> json) {
    final metaRaw = json['metadata'];
    return AuditLog(
      id: (json['id'] ?? '').toString(),
      timestamp:
          DateTime.tryParse((json['timestamp'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      category: AuditCategory.fromWire(json['category']?.toString()),
      severity: AuditSeverity.fromWire(json['severity']?.toString()),
      action: (json['action'] ?? '').toString(),
      message: (json['message'] ?? '').toString(),
      userId: (json['userId'] ?? 'system').toString(),
      userName: (json['userName'] ?? 'System').toString(),
      userRole: (json['userRole'] ?? 'system').toString(),
      deviceId: (json['deviceId'] ?? 'host').toString(),
      metadata: metaRaw is Map
          ? Map<String, dynamic>.from(metaRaw)
          : const {},
    );
  }
}

/// Active LAN terminal connected via WebSocket to the Host Hub.
class LanDevice {
  const LanDevice({
    required this.deviceId,
    required this.name,
    required this.role,
    required this.ip,
    required this.connectedAt,
    required this.lastHeartbeat,
    this.isHost = false,
  });

  final String deviceId;
  final String name;
  final String role;
  final String ip;
  final DateTime connectedAt;
  final DateTime lastHeartbeat;
  final bool isHost;

  LanDevice copyWith({
    String? deviceId,
    String? name,
    String? role,
    String? ip,
    DateTime? connectedAt,
    DateTime? lastHeartbeat,
    bool? isHost,
  }) {
    return LanDevice(
      deviceId: deviceId ?? this.deviceId,
      name: name ?? this.name,
      role: role ?? this.role,
      ip: ip ?? this.ip,
      connectedAt: connectedAt ?? this.connectedAt,
      lastHeartbeat: lastHeartbeat ?? this.lastHeartbeat,
      isHost: isHost ?? this.isHost,
    );
  }

  Map<String, dynamic> toJson() => {
    'deviceId': deviceId,
    'name': name,
    'role': role,
    'ip': ip,
    'connectedAt': connectedAt.toIso8601String(),
    'lastHeartbeat': lastHeartbeat.toIso8601String(),
    'isHost': isHost,
  };

  factory LanDevice.fromJson(Map<String, dynamic> json) => LanDevice(
    deviceId: (json['deviceId'] ?? '').toString(),
    name: (json['name'] ?? '').toString(),
    role: (json['role'] ?? 'staff').toString(),
    ip: (json['ip'] ?? '').toString(),
    connectedAt:
        DateTime.tryParse((json['connectedAt'] ?? '').toString()) ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    lastHeartbeat:
        DateTime.tryParse((json['lastHeartbeat'] ?? '').toString()) ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    isHost: json['isHost'] as bool? ?? false,
  );
}

/// Metadata describing a local backup snapshot under `plategrid_data/backups/`.
class BackupSnapshot {
  const BackupSnapshot({
    required this.id,
    required this.filename,
    required this.path,
    required this.createdAt,
    required this.sizeBytes,
    this.schemaVersion = 1,
    required this.checksumSha256,
    this.counts = const {},
    this.reason = 'manual',
  });

  final String id;
  final String filename;
  final String path;
  final DateTime createdAt;
  final int sizeBytes;
  final int schemaVersion;
  final String checksumSha256;
  final Map<String, int> counts;
  final String reason;

  Map<String, dynamic> toJson() => {
    'id': id,
    'filename': filename,
    'path': path,
    'createdAt': createdAt.toIso8601String(),
    'sizeBytes': sizeBytes,
    'schemaVersion': schemaVersion,
    'checksumSha256': checksumSha256,
    'counts': counts,
    'reason': reason,
  };

  factory BackupSnapshot.fromJson(Map<String, dynamic> json) {
    final countsRaw = json['counts'];
    final counts = <String, int>{};
    if (countsRaw is Map) {
      for (final entry in countsRaw.entries) {
        counts[entry.key.toString()] = (entry.value as num?)?.toInt() ?? 0;
      }
    }
    return BackupSnapshot(
      id: (json['id'] ?? '').toString(),
      filename: (json['filename'] ?? '').toString(),
      path: (json['path'] ?? '').toString(),
      createdAt:
          DateTime.tryParse((json['createdAt'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      checksumSha256: (json['checksumSha256'] ?? '').toString(),
      counts: counts,
      reason: (json['reason'] ?? 'manual').toString(),
    );
  }
}

/// Operating mode of this terminal on the local Wi-Fi network.
enum AppMode {
  host('host', 'Host Server'),
  client('client', 'LAN Client'),
  offline('offline', 'Offline Standalone');

  const AppMode(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static AppMode fromWire(String? value) {
    return AppMode.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => AppMode.host,
    );
  }
}

/// Live LAN connection & server telemetry shown in the shell and LAN Center.
class LanStatus {
  const LanStatus({
    this.mode = AppMode.offline,
    this.isOnline = false,
    this.hostIp = '127.0.0.1',
    this.port = 8080,
    this.ssid = '',
    this.hostAlias = '',
    this.maskHostIp = true,
    this.startedAt,
    this.connectedClientCount = 0,
    this.lastSyncAt,
    this.errorMessage,
  });

  final AppMode mode;
  final bool isOnline;
  final String hostIp;
  final int port;
  final String ssid;
  final String hostAlias;
  final bool maskHostIp;
  final DateTime? startedAt;
  final int connectedClientCount;
  final DateTime? lastSyncAt;
  final String? errorMessage;

  String get effectiveHost =>
      hostAlias.trim().isNotEmpty ? hostAlias.trim() : hostIp;

  String get baseUrl => 'http://$hostIp:$port';
  String get publicBaseUrl => 'http://$effectiveHost:$port';
  String get wsUrl => 'ws://$hostIp:$port/ws';

  /// Formats the LAN endpoint respecting [hostAlias] and [maskHostIp] for non-admins.
  String displayEndpoint({required bool isAdminOrManager}) {
    final alias = hostAlias.trim();
    if (alias.isNotEmpty) {
      return '$alias:$port';
    }
    if (isAdminOrManager || !maskHostIp) {
      return '$hostIp:$port';
    }
    return '${_maskIp(hostIp)}:$port';
  }

  static String _maskIp(String ip) {
    var clean = ip.trim();
    if (clean.toLowerCase().startsWith('::ffff:')) {
      clean = clean.substring(7);
    }
    if (clean.isEmpty ||
        clean == '127.0.0.1' ||
        clean == '::1' ||
        clean.toLowerCase() == 'localhost') {
      return 'local-host';
    }
    final parts = clean.split('.');
    if (parts.length == 4 && parts.every((p) => int.tryParse(p) != null)) {
      return '•••.•••.•••.${parts[3]}';
    }
    return 'local-hub';
  }

  Duration get uptime =>
      startedAt == null ? Duration.zero : DateTime.now().difference(startedAt!);

  LanStatus copyWith({
    AppMode? mode,
    bool? isOnline,
    String? hostIp,
    int? port,
    String? ssid,
    String? hostAlias,
    bool? maskHostIp,
    DateTime? startedAt,
    bool clearStartedAt = false,
    int? connectedClientCount,
    DateTime? lastSyncAt,
    String? errorMessage,
    bool clearError = false,
  }) {
    return LanStatus(
      mode: mode ?? this.mode,
      isOnline: isOnline ?? this.isOnline,
      hostIp: hostIp ?? this.hostIp,
      port: port ?? this.port,
      ssid: ssid ?? this.ssid,
      hostAlias: hostAlias ?? this.hostAlias,
      maskHostIp: maskHostIp ?? this.maskHostIp,
      startedAt: clearStartedAt ? null : (startedAt ?? this.startedAt),
      connectedClientCount: connectedClientCount ?? this.connectedClientCount,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Canonical WebSocket broadcast event type strings.
abstract final class WsEventType {
  static const String kotCreated = 'KOT_CREATED';
  static const String kotUpdated = 'KOT_UPDATED';
  static const String sessionDraftReady = 'SESSION_DRAFT_READY';
  static const String sessionVerified = 'SESSION_VERIFIED';
  static const String sessionClosed = 'SESSION_CLOSED';
  static const String billCreated = 'BILL_CREATED';
  static const String billUpdated = 'BILL_UPDATED';
  static const String billDeleted = 'BILL_DELETED';
  static const String tableUpdated = 'TABLE_UPDATED';
  static const String menuUpdated = 'MENU_UPDATED';
  static const String deviceListUpdated = 'DEVICE_LIST_UPDATED';
  static const String logAdded = 'LOG_ADDED';
  static const String accountUpdated = 'ACCOUNT_UPDATED';
  static const String expenseUpdated = 'EXPENSE_UPDATED';
  static const String configUpdated = 'CONFIG_UPDATED';
  static const String fullReload = 'FULL_RELOAD';
}

/// Envelope broadcast over `ws://<host>:<port>/ws`.
class WsEvent {
  const WsEvent({
    required this.type,
    required this.payload,
    required this.timestamp,
    this.originDeviceId = 'host',
  });

  final String type;
  final Map<String, dynamic> payload;
  final DateTime timestamp;
  final String originDeviceId;

  Map<String, dynamic> toJson() => {
    'type': type,
    'payload': payload,
    'timestamp': timestamp.toIso8601String(),
    'originDeviceId': originDeviceId,
  };

  factory WsEvent.fromJson(Map<String, dynamic> json) {
    final payloadRaw = json['payload'];
    return WsEvent(
      type: (json['type'] ?? '').toString(),
      payload: payloadRaw is Map
          ? Map<String, dynamic>.from(payloadRaw)
          : const {},
      timestamp:
          DateTime.tryParse((json['timestamp'] ?? '').toString()) ??
          DateTime.now().toUtc(),
      originDeviceId: (json['originDeviceId'] ?? 'host').toString(),
    );
  }
}
