/// Audit log module category.
enum AuditCategory {
  auth('auth', 'Auth'),
  ordersKot('ordersKot', 'Orders & KOT'),
  billing('billing', 'Billing'),
  sessions('sessions', 'Sessions'),
  menu('menu', 'Menu'),
  accounts('accounts', 'Accounts'),
  webMenu('webMenu', 'Web Menu'),
  backups('backups', 'Backups'),
  tables('tables', 'Tables');

  const AuditCategory(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static AuditCategory fromWire(String? value) {
    if (value == 'lanServer') return AuditCategory.webMenu;
    return AuditCategory.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => AuditCategory.webMenu,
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
    this.deviceId = 'terminal',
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
      deviceId: (json['deviceId'] ?? 'terminal').toString(),
      metadata: metaRaw is Map
          ? Map<String, dynamic>.from(metaRaw)
          : const {},
    );
  }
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
