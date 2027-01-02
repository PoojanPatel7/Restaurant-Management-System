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
  tables('tables', 'Tables'),
  stock('stock', 'Stock');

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
    this.deviceId = 'cloud',
    this.metadata = const {},
    this.prevHash,
    this.entryHash,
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
  final String? prevHash;
  final String? entryHash;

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
    if (prevHash != null) 'prevHash': prevHash,
    if (entryHash != null) 'entryHash': entryHash,
  };

  factory AuditLog.fromJson(Map<String, dynamic> json) {
    final metaRaw = json['metadata'] ?? json['metadata_json'];
    return AuditLog(
      id: (json['id'] ?? '').toString(),
      timestamp:
          DateTime.tryParse((json['timestamp'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      category: AuditCategory.fromWire(json['category']?.toString()),
      severity: AuditSeverity.fromWire(json['severity']?.toString()),
      action: (json['action'] ?? '').toString(),
      message: (json['message'] ?? '').toString(),
      userId: (json['userId'] ?? json['user_id'] ?? 'system').toString(),
      userName:
          (json['userName'] ?? json['user_name'] ?? 'System').toString(),
      userRole:
          (json['userRole'] ?? json['user_role'] ?? 'system').toString(),
      deviceId:
          (json['deviceId'] ?? json['device_id'] ?? 'cloud').toString(),
      metadata: metaRaw is Map
          ? Map<String, dynamic>.from(metaRaw)
          : const {},
      prevHash: (json['prevHash'] ?? json['prev_hash'])?.toString(),
      entryHash: (json['entryHash'] ?? json['entry_hash'])?.toString(),
    );
  }
}

/// Terminal device paired with the cloud restaurant backend.
class PairedDevice {
  const PairedDevice({
    required this.id,
    required this.deviceId,
    required this.name,
    this.platform = 'unknown',
    this.isPrintHost = false,
    this.autoPrintBills = false,
    this.autoPrintKots = false,
    required this.lastSeenAt,
    this.revokedAt,
    required this.createdAt,
  });

  final String id;
  final String deviceId;
  final String name;
  final String platform;
  final bool isPrintHost;
  final bool autoPrintBills;
  final bool autoPrintKots;
  final DateTime lastSeenAt;
  final DateTime? revokedAt;
  final DateTime createdAt;

  bool get isRevoked => revokedAt != null;

  PairedDevice copyWith({
    String? id,
    String? deviceId,
    String? name,
    String? platform,
    bool? isPrintHost,
    bool? autoPrintBills,
    bool? autoPrintKots,
    DateTime? lastSeenAt,
    DateTime? revokedAt,
    bool clearRevokedAt = false,
    DateTime? createdAt,
  }) {
    return PairedDevice(
      id: id ?? this.id,
      deviceId: deviceId ?? this.deviceId,
      name: name ?? this.name,
      platform: platform ?? this.platform,
      isPrintHost: isPrintHost ?? this.isPrintHost,
      autoPrintBills: autoPrintBills ?? this.autoPrintBills,
      autoPrintKots: autoPrintKots ?? this.autoPrintKots,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      revokedAt: clearRevokedAt ? null : (revokedAt ?? this.revokedAt),
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'deviceId': deviceId,
    'name': name,
    'platform': platform,
    'isPrintHost': isPrintHost,
    'autoPrintBills': autoPrintBills,
    'autoPrintKots': autoPrintKots,
    'lastSeenAt': lastSeenAt.toIso8601String(),
    if (revokedAt != null) 'revokedAt': revokedAt!.toIso8601String(),
    'createdAt': createdAt.toIso8601String(),
  };

  factory PairedDevice.fromJson(Map<String, dynamic> json) {
    final lastSeenRaw = json['lastSeenAt'] ?? json['last_seen_at'];
    final revokedRaw = json['revokedAt'] ?? json['revoked_at'];
    final createdRaw = json['createdAt'] ?? json['created_at'];
    return PairedDevice(
      id: (json['id'] ?? json['deviceId'] ?? json['device_id'] ?? '')
          .toString(),
      deviceId: (json['deviceId'] ?? json['device_id'] ?? '').toString(),
      name: (json['name'] ?? 'POS Terminal').toString(),
      platform: (json['platform'] ?? 'unknown').toString(),
      isPrintHost:
          (json['isPrintHost'] ?? json['is_print_host']) as bool? ?? false,
      autoPrintBills:
          (json['autoPrintBills'] ?? json['auto_print_bills']) as bool? ??
          false,
      autoPrintKots:
          (json['autoPrintKots'] ?? json['auto_print_kots']) as bool? ?? false,
      lastSeenAt:
          DateTime.tryParse((lastSeenRaw ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      revokedAt: revokedRaw != null
          ? DateTime.tryParse(revokedRaw.toString())
          : null,
      createdAt:
          DateTime.tryParse((createdRaw ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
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

/// Operating sync mode for a PlateGrid cloud terminal.
enum AppMode {
  cloudOnline('cloudOnline', 'Cloud Live'),
  offlineCounter('offlineCounter', 'Offline Outbox'),
  unpaired('unpaired', 'Terminal Unpaired');

  const AppMode(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static AppMode fromWire(String? value) {
    final normalized = (value ?? '').trim();
    if (normalized == 'host' || normalized == 'client') {
      return AppMode.cloudOnline;
    }
    if (normalized == 'offline') {
      return AppMode.offlineCounter;
    }
    return AppMode.values.firstWhere(
      (e) => e.wireValue == normalized || e.name == normalized,
      orElse: () => AppMode.cloudOnline,
    );
  }
}

/// Offline-to-cloud reconciliation conflict requiring cashier/admin review.
class SyncConflictItem {
  const SyncConflictItem({
    required this.id,
    required this.idempotencyKey,
    required this.entity,
    required this.reason,
    required this.detectedAt,
    this.billNumber,
    this.tableCode,
  });

  final String id;
  final String idempotencyKey;
  final String entity;
  final String reason;
  final DateTime detectedAt;
  final String? billNumber;
  final String? tableCode;

  Map<String, dynamic> toJson() => {
    'id': id,
    'idempotencyKey': idempotencyKey,
    'entity': entity,
    'reason': reason,
    'detectedAt': detectedAt.toIso8601String(),
    if (billNumber != null) 'billNumber': billNumber,
    if (tableCode != null) 'tableCode': tableCode,
  };

  factory SyncConflictItem.fromJson(Map<String, dynamic> json) =>
      SyncConflictItem(
        id: (json['id'] ?? '').toString(),
        idempotencyKey:
            (json['idempotencyKey'] ?? json['idempotency_key'] ?? '')
                .toString(),
        entity: (json['entity'] ?? 'bill').toString(),
        reason: (json['reason'] ?? 'Cloud reconciliation conflict').toString(),
        detectedAt:
            DateTime.tryParse(
              (json['detectedAt'] ?? json['detected_at'] ?? '').toString(),
            ) ??
            DateTime.now().toUtc(),
        billNumber:
            (json['billNumber'] ?? json['bill_number'])?.toString(),
        tableCode: (json['tableCode'] ?? json['table_code'])?.toString(),
      );
}

/// Live cloud synchronization telemetry shown in the shell and Cloud Hub.
class CloudSyncStatus {
  const CloudSyncStatus({
    this.mode = AppMode.offlineCounter,
    this.isOnline = false,
    this.isPaired = false,
    this.cloudApiBaseUrl = '',
    this.publicOrderBaseUrl = 'https://order.plategrid.in',
    this.restaurantId = '',
    this.restaurantSlug = '',
    this.restaurantName = '',
    this.deviceId = '',
    this.deviceName = 'Counter PC',
    this.connectedDeviceCount = 0,
    this.lastSyncAt,
    this.lastEventSeq = 0,
    this.pendingOutboxCount = 0,
    this.conflictCount = 0,
    this.autoPrintBills = false,
    this.autoPrintKots = false,
    this.errorMessage,
  });

  final AppMode mode;
  final bool isOnline;
  final bool isPaired;
  final String cloudApiBaseUrl;
  final String publicOrderBaseUrl;
  final String restaurantId;
  final String restaurantSlug;
  final String restaurantName;
  final String deviceId;
  final String deviceName;
  final int connectedDeviceCount;
  final DateTime? lastSyncAt;
  final int lastEventSeq;
  final int pendingOutboxCount;
  final int conflictCount;
  final bool autoPrintBills;
  final bool autoPrintKots;
  final String? errorMessage;

  String get displayEndpoint {
    final uri = Uri.tryParse(cloudApiBaseUrl.trim());
    if (uri != null && uri.host.isNotEmpty) {
      return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
    }
    return isPaired ? 'Cloud Paired' : 'Not Paired';
  }

  CloudSyncStatus copyWith({
    AppMode? mode,
    bool? isOnline,
    bool? isPaired,
    String? cloudApiBaseUrl,
    String? publicOrderBaseUrl,
    String? restaurantId,
    String? restaurantSlug,
    String? restaurantName,
    String? deviceId,
    String? deviceName,
    int? connectedDeviceCount,
    DateTime? lastSyncAt,
    int? lastEventSeq,
    int? pendingOutboxCount,
    int? conflictCount,
    bool? autoPrintBills,
    bool? autoPrintKots,
    String? errorMessage,
    bool clearError = false,
  }) {
    return CloudSyncStatus(
      mode: mode ?? this.mode,
      isOnline: isOnline ?? this.isOnline,
      isPaired: isPaired ?? this.isPaired,
      cloudApiBaseUrl: cloudApiBaseUrl ?? this.cloudApiBaseUrl,
      publicOrderBaseUrl: publicOrderBaseUrl ?? this.publicOrderBaseUrl,
      restaurantId: restaurantId ?? this.restaurantId,
      restaurantSlug: restaurantSlug ?? this.restaurantSlug,
      restaurantName: restaurantName ?? this.restaurantName,
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      connectedDeviceCount: connectedDeviceCount ?? this.connectedDeviceCount,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      lastEventSeq: lastEventSeq ?? this.lastEventSeq,
      pendingOutboxCount: pendingOutboxCount ?? this.pendingOutboxCount,
      conflictCount: conflictCount ?? this.conflictCount,
      autoPrintBills: autoPrintBills ?? this.autoPrintBills,
      autoPrintKots: autoPrintKots ?? this.autoPrintKots,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Canonical WebSocket broadcast event type strings.
abstract final class WsEventType {
  static const String kotCreated = 'KOT_CREATED';
  static const String kotUpdated = 'KOT_UPDATED';
  static const String sessionOpened = 'SESSION_OPENED';
  static const String sessionUpdated = 'SESSION_UPDATED';
  static const String sessionDraftReady = 'SESSION_DRAFT_READY';
  static const String sessionVerified = 'SESSION_VERIFIED';
  static const String sessionClosed = 'SESSION_CLOSED';
  static const String pinRotated = 'PIN_ROTATED';
  static const String pinAutoRotated = 'PIN_AUTO_ROTATED';
  static const String pendingQrOrderCreated = 'PENDING_QR_ORDER_CREATED';
  static const String pendingQrOrderUpdated = 'PENDING_QR_ORDER_UPDATED';
  static const String billCreated = 'BILL_CREATED';
  static const String billUpdated = 'BILL_UPDATED';
  static const String billDeleted = 'BILL_DELETED';
  static const String tableUpdated = 'TABLE_UPDATED';
  static const String tableQrScanned = 'TABLE_QR_SCANNED';
  static const String waiterCalled = 'WAITER_CALLED';
  static const String menuUpdated = 'MENU_UPDATED';
  static const String deviceListUpdated = 'DEVICE_LIST_UPDATED';
  static const String logAdded = 'LOG_ADDED';
  static const String accountUpdated = 'ACCOUNT_UPDATED';
  static const String expenseUpdated = 'EXPENSE_UPDATED';
  static const String stockUpdated = 'STOCK_UPDATED';
  static const String configUpdated = 'CONFIG_UPDATED';
  static const String fullReload = 'FULL_RELOAD';
}

/// Envelope broadcast over `wss://<api>/ws`.
class WsEvent {
  const WsEvent({
    required this.type,
    required this.payload,
    required this.timestamp,
    this.eventSeq,
    this.originDeviceId = 'cloud',
  });

  final String type;
  final Map<String, dynamic> payload;
  final DateTime timestamp;
  final int? eventSeq;
  final String originDeviceId;

  Map<String, dynamic> toJson() => {
    'type': type,
    'payload': payload,
    'timestamp': timestamp.toIso8601String(),
    if (eventSeq != null) 'eventSeq': eventSeq,
    'originDeviceId': originDeviceId,
  };

  factory WsEvent.fromJson(Map<String, dynamic> json) {
    final payloadRaw = json['payload'];
    final seqRaw = json['event_seq'] ?? json['eventSeq'];
    return WsEvent(
      type: (json['type'] ?? '').toString(),
      payload: payloadRaw is Map
          ? Map<String, dynamic>.from(payloadRaw)
          : const {},
      timestamp:
          DateTime.tryParse((json['timestamp'] ?? '').toString()) ??
          DateTime.now().toUtc(),
      eventSeq: (seqRaw as num?)?.toInt(),
      originDeviceId:
          (json['originDeviceId'] ?? json['origin_device_id'] ?? 'cloud')
              .toString(),
    );
  }
}

/// Real-time staff alert emitted when a guest scans a vacant table QR URL.
class TableQrScanAlert {
  const TableQrScanAlert({
    required this.id,
    required this.tableId,
    required this.tableCode,
    this.tableName = '',
    this.zone = '',
    this.tableState = 'free',
    required this.scannedAt,
  });

  final String id;
  final String tableId;
  final String tableCode;
  final String tableName;
  final String zone;
  final String tableState;
  final DateTime scannedAt;

  factory TableQrScanAlert.fromJson(
    Map<String, dynamic> json, {
    DateTime? fallbackTimestamp,
  }) {
    final tableId = (json['table_id'] ?? json['tableId'] ?? '').toString().trim();
    final tableCode =
        (json['table_code'] ?? json['tableCode'] ?? '').toString().trim();
    final scannedAt =
        DateTime.tryParse(
          (json['scanned_at'] ?? json['scannedAt'] ?? '').toString(),
        )?.toUtc() ??
        fallbackTimestamp?.toUtc() ??
        DateTime.now().toUtc();
    return TableQrScanAlert(
      id: '$tableId:${scannedAt.microsecondsSinceEpoch}',
      tableId: tableId,
      tableCode: tableCode,
      tableName: (json['table_name'] ?? json['tableName'] ?? '').toString(),
      zone: (json['zone'] ?? '').toString(),
      tableState: (json['table_state'] ?? json['tableState'] ?? 'free')
          .toString(),
      scannedAt: scannedAt,
    );
  }
}

/// Real-time staff alert emitted when a guest generates an Order QR and calls a waiter
/// (or requests seating assistance at a pre-booked table).
class WaiterCallAlert {
  const WaiterCallAlert({
    required this.id,
    required this.tableId,
    required this.tableCode,
    this.tableName = '',
    this.zone = '',
    this.tableState = 'free',
    this.orderRef = '',
    this.itemCount = 0,
    this.estimatedTotal = 0.0,
    this.reason = 'order_qr_ready',
    this.note = '',
    required this.calledAt,
  });

  final String id;
  final String tableId;
  final String tableCode;
  final String tableName;
  final String zone;
  final String tableState;
  final String orderRef;
  final int itemCount;
  final double estimatedTotal;
  final String reason;
  final String note;
  final DateTime calledAt;

  bool get isPreBookedHelp => reason == 'prebooked_help';

  factory WaiterCallAlert.fromJson(
    Map<String, dynamic> json, {
    DateTime? fallbackTimestamp,
  }) {
    final tableId = (json['table_id'] ?? json['tableId'] ?? '').toString().trim();
    final tableCode =
        (json['table_code'] ?? json['tableCode'] ?? '').toString().trim();
    final calledAt =
        DateTime.tryParse(
          (json['called_at'] ?? json['calledAt'] ?? '').toString(),
        )?.toUtc() ??
        fallbackTimestamp?.toUtc() ??
        DateTime.now().toUtc();
    return WaiterCallAlert(
      id: '$tableId:${calledAt.microsecondsSinceEpoch}',
      tableId: tableId,
      tableCode: tableCode,
      tableName: (json['table_name'] ?? json['tableName'] ?? '').toString(),
      zone: (json['zone'] ?? '').toString(),
      tableState: (json['table_state'] ?? json['tableState'] ?? 'free')
          .toString(),
      orderRef: (json['order_ref'] ?? json['orderRef'] ?? '').toString().trim(),
      itemCount: (json['item_count'] ?? json['itemCount'] as num?)?.toInt() ?? 0,
      estimatedTotal:
          ((json['estimated_total'] ?? json['estimatedTotal']) as num?)
              ?.toDouble() ??
          0.0,
      reason: (json['reason'] ?? 'order_qr_ready').toString().trim(),
      note: (json['note'] ?? '').toString().trim(),
      calledAt: calledAt,
    );
  }
}

/// Persistent FIFO outbox mutation waiting to drain to cloud `/api/v1/sync/outbox`.
class OutboxEntry {
  const OutboxEntry({
    required this.seq,
    required this.idempotencyKey,
    required this.entity,
    required this.op,
    required this.payload,
    this.status = 'pending',
    this.attempts = 0,
    this.lastError,
    required this.createdAt,
    this.syncedAt,
  });

  final int seq;
  final String idempotencyKey;
  final String entity;
  final String op;
  final Map<String, dynamic> payload;
  final String status;
  final int attempts;
  final String? lastError;
  final DateTime createdAt;
  final DateTime? syncedAt;

  Map<String, dynamic> toApiItem() => {
    'idempotency_key': idempotencyKey,
    'entity': entity,
    'op': op,
    'payload': payload,
  };
}

/// Real-time progress snapshot emitted while uploading local/restored POS data to Cloud.
class CloudUploadProgress {
  const CloudUploadProgress({
    required this.stage,
    this.completedSteps = 0,
    this.totalSteps = 1,
    this.detail = '',
  });

  final String stage;
  final int completedSteps;
  final int totalSteps;
  final String detail;

  double get fraction =>
      totalSteps > 0 ? (completedSteps / totalSteps).clamp(0.0, 1.0) : 0.0;
}

/// Summary returned after uploading local/restored POS dataset to Cloud.
class CloudUploadResult {
  const CloudUploadResult({
    required this.usedBulkEndpoint,
    this.uploadedCounts = const {},
    this.skippedCounts = const {},
    this.message = 'All local data uploaded to Cloud.',
  });

  final bool usedBulkEndpoint;
  final Map<String, int> uploadedCounts;
  final Map<String, int> skippedCounts;
  final String message;

  int get totalUploaded =>
      uploadedCounts.values.fold<int>(0, (sum, v) => sum + v);
}
