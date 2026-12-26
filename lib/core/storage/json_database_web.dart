import 'dart:async';
import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../models/models.dart';
import '../utils/utils.dart';
import 'json_database_seed.dart';
import 'local_sqlite_db_web.dart';

/// Collection names matching native `<app_data_dir>/plategrid_data/*.json`.
abstract final class DbCollections {
  static const String config = 'config';
  static const String accounts = 'accounts';
  static const String menu = 'menu';
  static const String tables = 'tables';
  static const String sessions = 'sessions';
  static const String kots = 'kots';
  static const String bills = 'bills';
  static const String expenses = 'expenses';
  static const String logs = 'logs';

  static const List<String> all = [
    config,
    accounts,
    menu,
    tables,
    sessions,
    kots,
    bills,
    expenses,
    logs,
  ];
}

/// Exception thrown when a backup bundle fails validation or checksum checks.
class BackupValidationException implements Exception {
  const BackupValidationException(this.message);
  final String message;

  @override
  String toString() => 'BackupValidationException: $message';
}

/// Web-compatible in-memory [JsonDatabase] mirror for Chrome preview runs.
///
/// Native desktop/mobile builds always use `json_database_io.dart` with atomic
/// temp-then-rename files under `<app_data_dir>/plategrid_data/`.
class JsonDatabase {
  JsonDatabase({Object? rootDirectory});

  static const int currentSchemaVersion = 1;
  static const int defaultMaxSnapshots = 14;
  static const int maxBackupSizeBytes = 25 * 1024 * 1024;
  static const Uuid _uuid = Uuid();

  bool _initialized = false;

  late RestaurantConfig _config;
  List<UserAccount> _accounts = const [];
  List<MenuCategory> _categories = const [];
  List<MenuItem> _menuItems = const [];
  List<TableModel> _tables = const [];
  List<TableSession> _sessions = const [];
  List<KotOrder> _kots = const [];
  List<BillModel> _bills = const [];
  List<ExpenseItem> _expenses = const [];
  List<AuditLog> _logs = const [];
  final List<BackupSnapshot> _snapshots = [];
  final Map<String, String> _meta = <String, String>{};
  LocalSqliteDb? _sqlite;
  String? _uiThemeMode;

  bool get isInitialized => _initialized;
  bool get isEncryptedSqlite => _sqlite?.isEncrypted ?? false;
  String get sqliteJournalMode => _sqlite?.journalMode ?? 'memory';
  String get sqliteCipherVersion => _sqlite?.cipherVersion ?? 'web-memory';

  String? loadUiThemeModeSync() => _uiThemeMode;

  Future<void> saveUiThemeMode(String mode) async {
    _uiThemeMode = mode;
  }

  RestaurantConfig get config => _config;
  List<UserAccount> get accounts => List.unmodifiable(_accounts);
  List<MenuCategory> get menuCategories => List.unmodifiable(_categories);
  List<MenuItem> get menuItems => List.unmodifiable(_menuItems);
  List<TableModel> get tables => List.unmodifiable(_tables);
  List<TableSession> get sessions => List.unmodifiable(_sessions);
  List<KotOrder> get kots => List.unmodifiable(_kots);
  List<BillModel> get bills => List.unmodifiable(_bills);
  List<ExpenseItem> get expenses => List.unmodifiable(_expenses);
  List<AuditLog> get logs => List.unmodifiable(_logs);

  static Future<JsonDatabase> openDefault() async {
    final db = JsonDatabase();
    await db.init();
    return db;
  }

  Future<void> init() async {
    if (_initialized) return;
    _sqlite = await LocalSqliteDb.open(dbFile: 'memory', encryptionKeyHex: '');
    final now = DateTime.now().toUtc();
    _config = JsonDatabaseSeed.buildConfig(now);
    _accounts = JsonDatabaseSeed.buildAccounts(now);
    _categories = JsonDatabaseSeed.buildCategories();
    _menuItems = JsonDatabaseSeed.buildMenuItems();
    _tables = JsonDatabaseSeed.buildTables(now);
    _sessions = const [];
    _kots = const [];
    _bills = const [];
    _expenses = const [];
    _logs = [
      AuditLog(
        id: _uuid.v4(),
        timestamp: now,
        category: AuditCategory.lanServer,
        severity: AuditSeverity.info,
        action: 'SYSTEM_SEEDED',
        message:
            'Initialized Dawat OS web preview database with 5 staff accounts, 8 tables, and 16 menu items.',
        metadata: const {
          'schemaVersion': currentSchemaVersion,
          'storage': 'web-memory',
        },
      ),
    ];
    _initialized = true;
  }

  Future<void> reload() async {}

  Future<void> close() async {
    await _sqlite?.close();
    _sqlite = null;
    _initialized = false;
  }

  Future<List<HeldDirectBill>> loadHeldBills() async =>
      await _sqlite?.loadHeldBills() ?? const [];

  Future<void> upsertHeldBill(HeldDirectBill bill) async {
    await _sqlite?.upsertHeldBill(bill);
  }

  Future<void> deleteHeldBill(String id) async {
    await _sqlite?.deleteHeldBill(id);
  }

  Future<void> clearHeldBills() async {
    await _sqlite?.clearHeldBills();
  }

  Future<String> allocateNextOfflineBillNumber({DateTime? date}) async {
    final db = _sqlite;
    if (db == null) throw StateError('LocalSqliteDb is not initialized');
    return db.allocateNextOfflineBillNumber(date: date);
  }

  Future<void> enqueueOutbox({
    required String idempotencyKey,
    required String entity,
    required String op,
    required Map<String, dynamic> payload,
  }) async {
    await _sqlite?.enqueueOutbox(
      idempotencyKey: idempotencyKey,
      entity: entity,
      op: op,
      payload: payload,
    );
  }

  Future<List<OutboxEntry>> listPendingOutbox({int limit = 20}) async =>
      await _sqlite?.listPendingOutbox(limit: limit) ?? const [];

  Future<int> countPendingOutbox() async =>
      await _sqlite?.countPendingOutbox() ?? 0;

  Future<List<SyncConflictItem>> listConflicts() async =>
      await _sqlite?.listConflicts() ?? const [];

  Future<void> markOutboxSynced(String idempotencyKey) async {
    await _sqlite?.markOutboxSynced(idempotencyKey);
  }

  Future<void> markOutboxConflict(String idempotencyKey, String reason) async {
    await _sqlite?.markOutboxConflict(idempotencyKey, reason);
  }

  Future<void> markOutboxError(String idempotencyKey, String error) async {
    await _sqlite?.markOutboxError(idempotencyKey, error);
  }

  Future<void> resolveConflict(String idempotencyKey) async {
    await _sqlite?.resolveConflict(idempotencyKey);
  }

  Future<bool> hasPrintedJob(String jobKey) async =>
      await _sqlite?.hasPrintedJob(jobKey) ?? false;

  Future<void> markPrintedJob(String jobKey, String jobType) async {
    await _sqlite?.markPrintedJob(jobKey, jobType);
  }

  Future<String?> getMetaValue(String key) async => _meta[key];

  Future<void> setMetaValue(String key, String value) async {
    _meta[key] = value;
  }

  Map<String, dynamic> exportCollectionsMap() => {
    DbCollections.config: _config.toJson(),
    DbCollections.accounts: _accounts.map((e) => e.toJson()).toList(),
    DbCollections.menu: {
      'categories': _categories.map((e) => e.toJson()).toList(),
      'items': _menuItems.map((e) => e.toJson()).toList(),
    },
    DbCollections.tables: _tables.map((e) => e.toJson()).toList(),
    DbCollections.sessions: _sessions.map((e) => e.toJson()).toList(),
    DbCollections.kots: _kots.map((e) => e.toJson()).toList(),
    DbCollections.bills: _bills.map((e) => e.toJson()).toList(),
    DbCollections.expenses: _expenses.map((e) => e.toJson()).toList(),
    DbCollections.logs: _logs.map((e) => e.toJson()).toList(),
  };

  Map<String, dynamic> exportPublicSyncState({
    bool includeAdminFields = false,
    bool includeSessionTokens = false,
    bool includeLogs = true,
    bool includeExpenses = true,
    bool includeBills = true,
  }) => {
    DbCollections.config: _config.toPublicJson(
      includeAdminFields: includeAdminFields,
    ),
    DbCollections.accounts: _accounts.map((e) => e.toPublicJson()).toList(),
    DbCollections.menu: {
      'categories': _categories.map((e) => e.toJson()).toList(),
      'items': _menuItems.map((e) => e.toJson()).toList(),
    },
    DbCollections.tables: _tables.map((e) => e.toJson()).toList(),
    DbCollections.sessions: _sessions
        .map((e) => e.toPublicJson(includeToken: includeSessionTokens))
        .toList(),
    DbCollections.kots: _kots.map((e) => e.toJson()).toList(),
    DbCollections.bills: includeBills
        ? _bills.map((e) => e.toJson()).toList()
        : const <Map<String, dynamic>>[],
    DbCollections.expenses: includeExpenses
        ? _expenses.map((e) => e.toJson()).toList()
        : const <Map<String, dynamic>>[],
    DbCollections.logs: includeLogs
        ? _logs
              .map(
                (e) => {
                  ...e.toJson(),
                  'metadata': SecurityUtils.redactSensitiveMap(e.metadata),
                },
              )
              .toList()
        : const <Map<String, dynamic>>[],
  };

  Map<String, int> currentCounts() => {
    DbCollections.accounts: _accounts.length,
    'categories': _categories.length,
    'menuItems': _menuItems.length,
    DbCollections.tables: _tables.length,
    DbCollections.sessions: _sessions.length,
    DbCollections.kots: _kots.length,
    DbCollections.bills: _bills.length,
    DbCollections.expenses: _expenses.length,
    DbCollections.logs: _logs.length,
  };

  Future<void> saveConfig(RestaurantConfig config) async {
    _config = config;
  }

  Future<void> saveAccounts(List<UserAccount> accounts) async {
    _accounts = List.of(accounts);
  }

  Future<void> saveMenu({
    required List<MenuCategory> categories,
    required List<MenuItem> items,
  }) async {
    _categories = List.of(categories);
    _menuItems = List.of(items);
  }

  Future<void> saveTables(List<TableModel> tables) async {
    _tables = List.of(tables);
  }

  Future<void> saveSessions(List<TableSession> sessions) async {
    _sessions = List.of(sessions);
  }

  Future<void> saveKots(List<KotOrder> kots) async {
    _kots = List.of(kots);
  }

  Future<void> saveBills(List<BillModel> bills) async {
    _bills = List.of(bills);
  }

  Future<void> saveExpenses(List<ExpenseItem> expenses) async {
    _expenses = List.of(expenses);
  }

  Future<void> saveLogs(List<AuditLog> logs) async {
    _logs = List.of(logs);
  }

  Future<AuditLog> appendLog(AuditLog entry) async {
    _logs = [entry, ..._logs];
    return entry;
  }

  Future<T> runExclusive<T>(Future<T> Function() action) => action();

  Future<String> allocateNextKotNumber() async {
    final seq = _config.nextKotSeq;
    _config = _config.copyWith(
      nextKotSeq: seq + 1,
      updatedAt: DateTime.now().toUtc(),
    );
    return PgFormatters.kotNumber(seq);
  }

  Future<String> allocateNextBillNumber() async {
    final seq = _config.nextBillSeq;
    _config = _config.copyWith(
      nextBillSeq: seq + 1,
      updatedAt: DateTime.now().toUtc(),
    );
    return PgFormatters.billNumber(seq);
  }

  Future<String> exportFullBackupJson({
    String reason = 'manual',
    String? passphrase,
  }) async {
    final collections = exportCollectionsMap();
    final checksum = SecurityUtils.computeCanonicalChecksum(collections);
    final cleanPass = passphrase?.trim() ?? '';
    String? hmacKind;
    String? integrityHmac;
    String? serverKeyId;
    if (cleanPass.isNotEmpty) {
      hmacKind = 'passphrase';
      integrityHmac = SecurityUtils.computeBackupHmac(
        key: cleanPass,
        checksumSha256: checksum,
        schemaVersion: currentSchemaVersion,
      );
    } else if (_config.qrSigningSecret.trim().isNotEmpty) {
      hmacKind = 'server';
      serverKeyId = SecurityUtils.keyFingerprint(_config.qrSigningSecret);
      integrityHmac = SecurityUtils.computeBackupHmac(
        key: _config.qrSigningSecret,
        checksumSha256: checksum,
        schemaVersion: currentSchemaVersion,
      );
    }
    final bundle = <String, dynamic>{
      'schemaVersion': currentSchemaVersion,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'reason': reason,
      'checksumSha256': checksum,
      'hmacKind': ?hmacKind,
      'integrityHmacSha256': ?integrityHmac,
      'serverKeyId': ?serverKeyId,
      'counts': currentCounts(),
      'collections': collections,
    };
    return const JsonEncoder.withIndent('  ').convert(bundle);
  }

  Future<BackupSnapshot> saveSnapshot({
    String reason = 'auto',
    int maxKeep = defaultMaxSnapshots,
  }) async {
    final now = DateTime.now().toUtc();
    final jsonContent = await exportFullBackupJson(reason: reason);
    final decoded = jsonDecode(jsonContent) as Map<String, dynamic>;
    final filename =
        'plategrid_${reason}_${PgFormatters.fileTimestamp(now)}.json';
    final snapshot = BackupSnapshot(
      id: _uuid.v4(),
      filename: filename,
      path: 'memory://$filename',
      createdAt: now,
      sizeBytes: utf8.encode(jsonContent).length,
      schemaVersion: currentSchemaVersion,
      checksumSha256: decoded['checksumSha256'] as String? ?? '',
      counts: currentCounts(),
      reason: reason,
    );
    _snapshots.insert(0, snapshot);
    await pruneSnapshots(maxKeep: maxKeep);
    return snapshot;
  }

  Future<List<BackupSnapshot>> listSnapshots() async =>
      List.unmodifiable(_snapshots);

  Future<int> pruneSnapshots({int maxKeep = defaultMaxSnapshots}) async {
    if (_snapshots.length <= maxKeep) return 0;
    final removed = _snapshots.length - maxKeep;
    _snapshots.removeRange(maxKeep, _snapshots.length);
    return removed;
  }

  Future<BackupSnapshot> restoreFromBackupJson(
    String jsonContent, {
    String actorUserId = 'system',
    String actorUserName = 'System',
    String actorUserRole = 'admin',
    String? passphrase,
  }) async {
    if (utf8.encode(jsonContent).length > maxBackupSizeBytes) {
      throw const BackupValidationException(
        'Backup file exceeds the maximum allowed size (25 MB).',
      );
    }

    final bundle = CsvJsonUtils.tryDecodeMap(jsonContent);
    if (bundle == null) {
      throw const BackupValidationException('Backup file is not valid JSON.');
    }

    final schemaVersion = bundle['schemaVersion'];
    if (schemaVersion is! int || schemaVersion != currentSchemaVersion) {
      throw BackupValidationException(
        'Unsupported backup schemaVersion: $schemaVersion.',
      );
    }

    final collectionsRaw = bundle['collections'];
    if (collectionsRaw is! Map) {
      throw const BackupValidationException('Backup collections missing.');
    }
    final collections = Map<String, dynamic>.from(collectionsRaw);
    for (final name in DbCollections.all) {
      if (!collections.containsKey(name)) {
        throw BackupValidationException(
          'Backup is missing required collection "$name".',
        );
      }
    }

    final expectedChecksum = (bundle['checksumSha256'] as String?)?.trim();
    final actualChecksum = SecurityUtils.computeCanonicalChecksum(collections);
    if (expectedChecksum == null ||
        expectedChecksum.isEmpty ||
        !SecurityUtils.constantTimeEquals(
          expectedChecksum.toLowerCase(),
          actualChecksum.toLowerCase(),
        )) {
      throw const BackupValidationException(
        'Backup checksum mismatch. File may be corrupted or tampered with.',
      );
    }

    final hmacKind = bundle['hmacKind']?.toString().trim() ?? '';
    final providedHmac = bundle['integrityHmacSha256']?.toString().trim() ?? '';
    final cleanPass = passphrase?.trim() ?? '';
    if (hmacKind == 'passphrase') {
      if (cleanPass.isEmpty) {
        throw const BackupValidationException(
          'This backup is protected by an integrity passphrase.',
        );
      }
      final expectedHmac = SecurityUtils.computeBackupHmac(
        key: cleanPass,
        checksumSha256: actualChecksum,
        schemaVersion: currentSchemaVersion,
      );
      if (providedHmac.isEmpty ||
          !SecurityUtils.constantTimeEquals(
            expectedHmac.toLowerCase(),
            providedHmac.toLowerCase(),
          )) {
        throw const BackupValidationException(
          'Backup passphrase verification failed.',
        );
      }
    } else if (cleanPass.isNotEmpty) {
      final expectedHmac = SecurityUtils.computeBackupHmac(
        key: cleanPass,
        checksumSha256: actualChecksum,
        schemaVersion: currentSchemaVersion,
      );
      if (providedHmac.isEmpty ||
          !SecurityUtils.constantTimeEquals(
            expectedHmac.toLowerCase(),
            providedHmac.toLowerCase(),
          )) {
        throw const BackupValidationException(
          'Provided passphrase does not match this backup signature.',
        );
      }
    }

    late final RestaurantConfig nextConfig;
    late final List<UserAccount> nextAccounts;
    late final List<MenuCategory> nextCategories;
    late final List<MenuItem> nextMenuItems;
    late final List<TableModel> nextTables;
    late final List<TableSession> nextSessions;
    late final List<KotOrder> nextKots;
    late final List<BillModel> nextBills;
    late final List<ExpenseItem> nextExpenses;
    late final List<AuditLog> nextLogs;

    try {
      nextConfig = RestaurantConfig.fromJson(
        Map<String, dynamic>.from(collections[DbCollections.config] as Map),
      );
      nextAccounts = (collections[DbCollections.accounts] as List)
          .map((e) => UserAccount.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      final menuMap = Map<String, dynamic>.from(
        collections[DbCollections.menu] as Map,
      );
      nextCategories = (menuMap['categories'] as List)
          .map((e) => MenuCategory.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      nextMenuItems = (menuMap['items'] as List)
          .map((e) => MenuItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      nextTables = (collections[DbCollections.tables] as List)
          .map((e) => TableModel.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      nextSessions = (collections[DbCollections.sessions] as List)
          .map(
            (e) => TableSession.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList();
      nextKots = (collections[DbCollections.kots] as List)
          .map((e) => KotOrder.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      nextBills = (collections[DbCollections.bills] as List)
          .map((e) => BillModel.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      nextExpenses = (collections[DbCollections.expenses] as List)
          .map((e) => ExpenseItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      nextLogs = (collections[DbCollections.logs] as List)
          .map((e) => AuditLog.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      throw const BackupValidationException(
        'Backup contains invalid collection structure.',
      );
    }

    final safety = await saveSnapshot(reason: 'pre_restore_safety');
    _config = nextConfig.qrSigningSecret.trim().isEmpty
        ? nextConfig.copyWith(qrSigningSecret: SecurityUtils.generateSecretKey())
        : nextConfig;
    _accounts = nextAccounts;
    _categories = nextCategories;
    _menuItems = nextMenuItems;
    _tables = nextTables;
    _sessions = nextSessions;
    _kots = nextKots;
    _bills = nextBills;
    _expenses = nextExpenses;
    _logs = nextLogs;

    await appendLog(
      AuditLog(
        id: _uuid.v4(),
        timestamp: DateTime.now().toUtc(),
        category: AuditCategory.backups,
        severity: AuditSeverity.warning,
        action: 'BACKUP_RESTORED',
        message: 'Restored backup bundle in web preview session.',
        userId: actorUserId,
        userName: actorUserName,
        userRole: actorUserRole,
      ),
    );
    return safety;
  }
}
