import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../models/models.dart';
import '../utils/utils.dart';
import 'json_database_seed.dart';
import 'local_sqlite_db.dart';
import 'secure_vault.dart';

/// Collection names persisted inside encrypted SQLite `local_cache` (and backups).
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
  static const String stock = 'stock';

  /// Core 9 collections required in every schema v1 backup bundle (backward-compatible).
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

  /// All collections including optional inventory/stock module.
  static const List<String> allWithStock = [...all, stock];
}

/// Re-entrancy safe async mutex keyed by Dart [Zone].
class _ReentrantMutex {
  final Object _zoneToken = Object();
  bool _locked = false;
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();

  Future<T> synchronized<T>(Future<T> Function() action) {
    if (Zone.current[_zoneToken] == true) {
      return action();
    }
    final completer = Completer<T>();

    Future<void> runTask() async {
      if (_locked) {
        final gate = Completer<void>();
        _waiters.addLast(gate);
        await gate.future;
      } else {
        _locked = true;
      }
      try {
        final result = await runZoned(
          action,
          zoneValues: {_zoneToken: true},
        );
        completer.complete(result);
      } catch (e, st) {
        completer.completeError(e, st);
      } finally {
        if (_waiters.isNotEmpty) {
          final next = _waiters.removeFirst();
          next.complete();
        } else {
          _locked = false;
        }
      }
    }

    // Schedule critical sections on Zone.root so callers in FakeAsync widget
    // tests or short-lived setUp zones cannot strand waiting tasks.
    if (Zone.current == Zone.root) {
      runTask();
    } else {
      Zone.root.run(runTask);
    }

    return completer.future;
  }
}

/// Exception thrown when a backup bundle fails validation or checksum checks.
class BackupValidationException implements Exception {
  const BackupValidationException(this.message);
  final String message;

  @override
  String toString() => 'BackupValidationException: $message';
}

/// Encrypted SQLite (SQLCipher 4 + WAL) persistence & offline cache engine.
///
/// Stores restaurant collections, persistent held counter drafts (`held_bills`),
/// atomic offline `OFF-` invoice sequences (`offline_counters`), FIFO cloud
/// mutations (`sync_outbox`), and thermal print deduplication (`printed_jobs`)
/// inside `<dataDirectory>/plategrid.db` keyed via OS secure storage.
class JsonDatabase {
  JsonDatabase({required Directory rootDirectory, SecureVault? secureVault})
    : _rootDirectory = rootDirectory,
      _backupsDirectory = Directory(_join(rootDirectory.path, 'backups')),
      _vault = secureVault ?? SecureVault();

  static const int currentSchemaVersion = 1;
  static const int defaultMaxSnapshots = 14;
  static const int maxBackupSizeBytes = 25 * 1024 * 1024;
  static const Uuid _uuid = Uuid();

  final Directory _rootDirectory;
  final Directory _backupsDirectory;
  final SecureVault _vault;
  final _ReentrantMutex _mutex = _ReentrantMutex();

  LocalSqliteDb? _sqlite;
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
  List<StockItem> _stockItems = const [];
  List<StockMovement> _stockMovements = const [];

  Directory get dataDirectory => _rootDirectory;
  Directory get backupsDirectory => _backupsDirectory;
  bool get isInitialized => _initialized;
  bool get isEncryptedSqlite => _sqlite?.isEncrypted ?? false;
  String get sqliteJournalMode => _sqlite?.journalMode ?? '';
  String get sqliteCipherVersion => _sqlite?.cipherVersion ?? '';
  File get sqliteDatabaseFile => File(_join(_rootDirectory.path, 'plategrid.db'));

  File _uiPrefsFile() => File(_join(_rootDirectory.path, 'ui_prefs.json'));

  /// Reads persisted UI theme mode (`light`, `dark`, `system`) from `ui_prefs.json`.
  String? loadUiThemeModeSync() {
    try {
      final f = _uiPrefsFile();
      if (!f.existsSync()) return null;
      final decoded = CsvJsonUtils.tryDecodeMap(f.readAsStringSync());
      final mode = decoded?['themeMode']?.toString().trim();
      if (mode == 'light' || mode == 'dark' || mode == 'system') {
        return mode;
      }
    } catch (_) {}
    return null;
  }

  /// Persists the staff UI theme mode (`light`, `dark`, `system`) outside the
  /// 9 backup/sync collections so backup checksums and schemas stay untouched.
  Future<void> saveUiThemeMode(String mode) => _mutex.synchronized(() async {
    try {
      await _writeJsonAtomicUnlocked(_uiPrefsFile(), {'themeMode': mode});
    } catch (_) {}
  });

  // Read-only snapshots of in-memory state.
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
  List<StockItem> get stockItems => List.unmodifiable(_stockItems);
  List<StockMovement> get stockMovements => List.unmodifiable(_stockMovements);

  /// Opens the default `<app_data_dir>/plategrid_data/` database directory.
  static Future<JsonDatabase> openDefault() async {
    final supportDir = await getApplicationSupportDirectory();
    final dataDir = Directory(_join(supportDir.path, 'plategrid_data'));
    final db = JsonDatabase(rootDirectory: dataDir);
    await db.init();
    return db;
  }

  /// Opens encrypted SQLite WAL storage, migrates legacy `.json` collections if
  /// present, seeds demo data on first launch, and loads all collections.
  Future<void> init() => _mutex.synchronized(() async {
    if (_initialized && _sqlite != null) return;
    await _rootDirectory.create(recursive: true);
    await _backupsDirectory.create(recursive: true);

    final scope = SecurityUtils.sha256Hex(_rootDirectory.path).substring(0, 16);
    final keyHex = await _vault.getOrCreateDatabaseKeyHex(scope: scope);
    _sqlite = await LocalSqliteDb.open(
      dbFile: sqliteDatabaseFile,
      encryptionKeyHex: keyHex,
    );

    final existingConfigRaw = await _sqlite!.getCache(DbCollections.config);
    final existingAccountsRaw = await _sqlite!.getCache(DbCollections.accounts);
    if (existingConfigRaw == null || existingAccountsRaw == null) {
      final legacyConfig = _collectionFile(DbCollections.config);
      final legacyAccounts = _collectionFile(DbCollections.accounts);
      if (await legacyConfig.exists() && await legacyAccounts.exists()) {
        await _migrateLegacyJsonToSqliteUnlocked();
      } else {
        await _seedDefaultsUnlocked();
      }
    } else {
      await _ensureMissingFilesUnlocked();
      await _loadAllUnlocked();
    }
    _initialized = true;
  });

  /// Closes the underlying SQLite connection (releasing file locks on Windows).
  Future<void> close() => _mutex.synchronized(() async {
    final db = _sqlite;
    _sqlite = null;
    _initialized = false;
    if (db != null) {
      await db.close();
    }
  });

  /// Reloads all 9 collections from encrypted SQLite into memory.
  Future<void> reload() => _mutex.synchronized(_loadAllUnlocked);

  // --- Held Bills, Offline Series, Outbox & Auto-Print Deduplication ---

  Future<List<HeldDirectBill>> loadHeldBills() => _mutex.synchronized(() async {
    final db = _sqlite;
    if (db == null) return const [];
    return db.loadHeldBills();
  });

  Future<void> upsertHeldBill(HeldDirectBill bill) =>
      _mutex.synchronized(() async {
        await _sqlite?.upsertHeldBill(bill);
      });

  Future<void> deleteHeldBill(String id) => _mutex.synchronized(() async {
    await _sqlite?.deleteHeldBill(id);
  });

  Future<void> clearHeldBills() => _mutex.synchronized(() async {
    await _sqlite?.clearHeldBills();
  });

  Future<String> allocateNextOfflineBillNumber({DateTime? date}) =>
      _mutex.synchronized(() async {
        final db = _sqlite;
        if (db == null) {
          throw StateError('LocalSqliteDb is not initialized');
        }
        return db.allocateNextOfflineBillNumber(date: date);
      });

  Future<void> enqueueOutbox({
    required String idempotencyKey,
    required String entity,
    required String op,
    required Map<String, dynamic> payload,
  }) => _mutex.synchronized(() async {
    await _sqlite?.enqueueOutbox(
      idempotencyKey: idempotencyKey,
      entity: entity,
      op: op,
      payload: payload,
    );
  });

  Future<List<OutboxEntry>> listPendingOutbox({int limit = 20}) =>
      _mutex.synchronized(() async {
        final db = _sqlite;
        if (db == null) return const [];
        return db.listPendingOutbox(limit: limit);
      });

  Future<int> countPendingOutbox() => _mutex.synchronized(() async {
    final db = _sqlite;
    if (db == null) return 0;
    return db.countPendingOutbox();
  });

  Future<List<SyncConflictItem>> listConflicts() =>
      _mutex.synchronized(() async {
        final db = _sqlite;
        if (db == null) return const [];
        return db.listConflicts();
      });

  Future<void> markOutboxSynced(String idempotencyKey) =>
      _mutex.synchronized(() async {
        await _sqlite?.markOutboxSynced(idempotencyKey);
      });

  Future<void> markOutboxConflict(String idempotencyKey, String reason) =>
      _mutex.synchronized(() async {
        await _sqlite?.markOutboxConflict(idempotencyKey, reason);
      });

  Future<void> markOutboxError(String idempotencyKey, String error) =>
      _mutex.synchronized(() async {
        await _sqlite?.markOutboxError(idempotencyKey, error);
      });

  Future<void> resolveConflict(String idempotencyKey) =>
      _mutex.synchronized(() async {
        await _sqlite?.resolveConflict(idempotencyKey);
      });

  Future<bool> hasPrintedJob(String jobKey) => _mutex.synchronized(() async {
    final db = _sqlite;
    if (db == null) return false;
    return db.hasPrintedJob(jobKey);
  });

  Future<void> markPrintedJob(String jobKey, String jobType) =>
      _mutex.synchronized(() async {
        await _sqlite?.markPrintedJob(jobKey, jobType);
      });

  Future<String?> getMetaValue(String key) => _mutex.synchronized(() async {
    return _sqlite?.getCache('meta:$key');
  });

  Future<void> setMetaValue(String key, String value) =>
      _mutex.synchronized(() async {
        await _sqlite?.setCache('meta:$key', value);
      });

  /// Returns a serializable snapshot map of all 9 collections for SQLite/cloud sync and backups.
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
    DbCollections.stock: {
      'items': _stockItems.map((e) => e.toJson()).toList(),
      'movements': _stockMovements.map((e) => e.toJson()).toList(),
    },
  };

  Map<String, int> currentCounts() => {
    'accounts': _accounts.length,
    'categories': _categories.length,
    'menuItems': _menuItems.length,
    'tables': _tables.length,
    'sessions': _sessions.length,
    'kots': _kots.length,
    'bills': _bills.length,
    'expenses': _expenses.length,
    'logs': _logs.length,
    'stockItems': _stockItems.length,
    'stockMovements': _stockMovements.length,
  };

  // --- Collection writes ---

  Future<void> _writeCollectionUnlocked(String name, Object? data) async {
    final encoded = jsonEncode(data);
    await _sqlite?.setCache(name, encoded);
  }

  Future<void> saveConfig(RestaurantConfig config) =>
      _mutex.synchronized(() async {
        _config = config;
        await _writeCollectionUnlocked(DbCollections.config, config.toJson());
      });

  Future<void> saveAccounts(List<UserAccount> accounts) =>
      _mutex.synchronized(() async {
        _accounts = List<UserAccount>.from(accounts);
        await _writeCollectionUnlocked(
          DbCollections.accounts,
          _accounts.map((e) => e.toJson()).toList(),
        );
      });

  Future<void> saveMenu({
    required List<MenuCategory> categories,
    required List<MenuItem> items,
  }) => _mutex.synchronized(() async {
    _categories = List<MenuCategory>.from(categories);
    _menuItems = List<MenuItem>.from(items);
    await _writeCollectionUnlocked(DbCollections.menu, {
      'categories': _categories.map((e) => e.toJson()).toList(),
      'items': _menuItems.map((e) => e.toJson()).toList(),
    });
  });

  Future<void> saveTables(List<TableModel> tables) =>
      _mutex.synchronized(() async {
        _tables = List<TableModel>.from(tables);
        await _writeCollectionUnlocked(
          DbCollections.tables,
          _tables.map((e) => e.toJson()).toList(),
        );
      });

  Future<void> saveSessions(List<TableSession> sessions) =>
      _mutex.synchronized(() async {
        _sessions = List<TableSession>.from(sessions);
        await _writeCollectionUnlocked(
          DbCollections.sessions,
          _sessions.map((e) => e.toJson()).toList(),
        );
      });

  Future<void> saveKots(List<KotOrder> kots) => _mutex.synchronized(() async {
    _kots = List<KotOrder>.from(kots);
    await _writeCollectionUnlocked(
      DbCollections.kots,
      _kots.map((e) => e.toJson()).toList(),
    );
  });

  Future<void> saveBills(List<BillModel> bills) =>
      _mutex.synchronized(() async {
        _bills = List<BillModel>.from(bills);
        await _writeCollectionUnlocked(
          DbCollections.bills,
          _bills.map((e) => e.toJson()).toList(),
        );
      });

  Future<void> saveExpenses(List<ExpenseItem> expenses) =>
      _mutex.synchronized(() async {
        _expenses = List<ExpenseItem>.from(expenses);
        await _writeCollectionUnlocked(
          DbCollections.expenses,
          _expenses.map((e) => e.toJson()).toList(),
        );
      });

  Future<void> saveLogs(List<AuditLog> logs) => _mutex.synchronized(() async {
    _logs = List<AuditLog>.from(logs);
    await _writeCollectionUnlocked(
      DbCollections.logs,
      _logs.map((e) => e.toJson()).toList(),
    );
  });

  Future<void> saveStock({
    required List<StockItem> items,
    required List<StockMovement> movements,
  }) => _mutex.synchronized(() async {
    _stockItems = List<StockItem>.from(items);
    _stockMovements = List<StockMovement>.from(movements);
    await _writeCollectionUnlocked(DbCollections.stock, {
      'items': _stockItems.map((e) => e.toJson()).toList(),
      'movements': _stockMovements.map((e) => e.toJson()).toList(),
    });
  });

  /// Atomically appends an [AuditLog] entry and persists in encrypted SQLite.
  Future<AuditLog> appendLog(AuditLog entry) => _mutex.synchronized(() async {
    _logs = [entry, ..._logs];
    await _writeCollectionUnlocked(
      DbCollections.logs,
      _logs.map((e) => e.toJson()).toList(),
    );
    return entry;
  });

  /// Executes a multi-collection mutation inside a single mutex critical section.
  Future<T> runExclusive<T>(Future<T> Function() action) =>
      _mutex.synchronized(action);

  /// Atomically increments and returns the next KOT sequence number.
  Future<String> allocateNextKotNumber() => _mutex.synchronized(() async {
    final seq = _config.nextKotSeq;
    _config = _config.copyWith(
      nextKotSeq: seq + 1,
      updatedAt: DateTime.now().toUtc(),
    );
    await _writeCollectionUnlocked(DbCollections.config, _config.toJson());
    return PgFormatters.kotNumber(seq);
  });

  /// Atomically increments and returns the next GST bill number.
  Future<String> allocateNextBillNumber() => _mutex.synchronized(() async {
    final seq = _config.nextBillSeq;
    final now = DateTime.now();
    _config = _config.copyWith(nextBillSeq: seq + 1, updatedAt: now.toUtc());
    await _writeCollectionUnlocked(DbCollections.config, _config.toJson());
    return PgFormatters.billNumber(seq, date: now);
  });

  // --- Backup & Restore ---

  /// Exports a full checksummed (and HMAC-signed) JSON bundle containing all 9 collections.
  ///
  /// When [passphrase] is non-empty, signs `integrityHmacSha256` with the passphrase
  /// (`hmacKind: 'passphrase'`) so restoring requires the same passphrase. Otherwise
  /// signs with the server's `qrSigningSecret` (`hmacKind: 'server'`).
  Future<String> exportFullBackupJson({
    String reason = 'manual',
    String? passphrase,
  }) => _mutex.synchronized(() async {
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
    } else if (_config.backupSigningSecret.trim().isNotEmpty) {
      hmacKind = 'server';
      serverKeyId = SecurityUtils.keyFingerprint(_config.backupSigningSecret);
      integrityHmac = SecurityUtils.computeBackupHmac(
        key: _config.backupSigningSecret,
        checksumSha256: checksum,
        schemaVersion: currentSchemaVersion,
      );
    }
    final bundle = <String, dynamic>{
      'schemaVersion': currentSchemaVersion,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'reason': reason,
      'counts': currentCounts(),
      'checksumSha256': checksum,
      'hmacKind': ?hmacKind,
      'integrityHmacSha256': ?integrityHmac,
      'serverKeyId': ?serverKeyId,
      'collections': collections,
    };
    return CsvJsonUtils.prettyJson(bundle);
  });

  /// Saves a timestamped snapshot inside `backups/` and prunes to [maxKeep].
  Future<BackupSnapshot> saveSnapshot({
    String reason = 'auto',
    int maxKeep = defaultMaxSnapshots,
  }) => _mutex.synchronized(() async {
    await _backupsDirectory.create(recursive: true);
    final now = DateTime.now().toUtc();
    final jsonContent = await exportFullBackupJson(reason: reason);
    final decoded = jsonDecode(jsonContent) as Map<String, dynamic>;
    final safeReason = reason.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final filename =
        'plategrid_${PgFormatters.fileTimestamp(now)}_$safeReason.json';
    final file = File(_join(_backupsDirectory.path, filename));
    await _writeStringAtomicUnlocked(file, jsonContent);
    final stat = await file.stat();

    final snapshot = BackupSnapshot(
      id: _uuid.v4(),
      filename: filename,
      path: file.path,
      createdAt: now,
      sizeBytes: stat.size,
      schemaVersion: currentSchemaVersion,
      checksumSha256: (decoded['checksumSha256'] ?? '').toString(),
      counts: currentCounts(),
      reason: reason,
    );

    await pruneSnapshots(maxKeep: maxKeep);
    return snapshot;
  });

  /// Lists snapshot files in `backups/`, newest first.
  Future<List<BackupSnapshot>> listSnapshots() => _mutex.synchronized(() async {
    if (!await _backupsDirectory.exists()) return const [];
    final entities = await _backupsDirectory.list().toList();
    final files = entities
        .whereType<File>()
        .where((f) => f.path.toLowerCase().endsWith('.json'))
        .toList();

    final snapshots = <BackupSnapshot>[];
    for (final file in files) {
      try {
        final raw = await file.readAsString();
        final decoded = CsvJsonUtils.tryDecodeMap(raw);
        if (decoded == null) continue;
        final stat = await file.stat();
        final countsRaw = decoded['counts'];
        final counts = <String, int>{};
        if (countsRaw is Map) {
          for (final entry in countsRaw.entries) {
            counts[entry.key.toString()] = (entry.value as num?)?.toInt() ?? 0;
          }
        }
        final createdAt =
            DateTime.tryParse((decoded['exportedAt'] ?? '').toString()) ??
            stat.modified.toUtc();
        final filename = file.uri.pathSegments.isNotEmpty
            ? file.uri.pathSegments.last
            : file.path;
        snapshots.add(
          BackupSnapshot(
            id: filename,
            filename: filename,
            path: file.path,
            createdAt: createdAt,
            sizeBytes: stat.size,
            schemaVersion: (decoded['schemaVersion'] as num?)?.toInt() ?? 1,
            checksumSha256: (decoded['checksumSha256'] ?? '').toString(),
            counts: counts,
            reason: (decoded['reason'] ?? 'snapshot').toString(),
          ),
        );
      } catch (_) {
        // Skip unreadable or partial files cleanly.
      }
    }

    snapshots.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return snapshots;
  });

  /// Reads raw JSON contents of a saved snapshot file, or `null` if unavailable.
  Future<String?> readSnapshotJson(BackupSnapshot snapshot) =>
      _mutex.synchronized(() async {
        final file = File(snapshot.path);
        if (!await file.exists()) return null;
        return file.readAsString();
      });

  /// Deletes the oldest snapshot files so at most [maxKeep] remain.
  Future<int> pruneSnapshots({int maxKeep = defaultMaxSnapshots}) =>
      _mutex.synchronized(() async {
        final snapshots = await listSnapshots();
        if (snapshots.length <= maxKeep) return 0;
        var removed = 0;
        for (final snap in snapshots.skip(maxKeep)) {
          final file = File(snap.path);
          if (await file.exists()) {
            await file.delete();
            removed++;
          }
        }
        return removed;
      });

  /// Validates and restores all 9 collections from a backup JSON bundle.
  ///
  /// Enforces [maxBackupSizeBytes], verifies `schemaVersion`, canonical SHA-256
  /// checksum, optional passphrase/server HMAC integrity, and model schemas before
  /// saving a pre-restore safety snapshot and touching any live file.
  Future<BackupSnapshot> restoreFromBackupJson(
    String jsonContent, {
    String actorUserId = 'system',
    String actorUserName = 'System',
    String actorUserRole = 'admin',
    String? passphrase,
  }) => _mutex.synchronized(() async {
    final byteLen = utf8.encode(jsonContent).length;
    if (byteLen > maxBackupSizeBytes) {
      throw const BackupValidationException(
        'Backup file exceeds the maximum allowed size (25 MB).',
      );
    }

    final decoded = CsvJsonUtils.tryDecodeMap(jsonContent);
    if (decoded == null) {
      throw const BackupValidationException('Invalid JSON backup format.');
    }

    final schemaVersion = decoded['schemaVersion'];
    if (schemaVersion is! int || schemaVersion != currentSchemaVersion) {
      throw BackupValidationException(
        'Unsupported backup schemaVersion: $schemaVersion (expected $currentSchemaVersion).',
      );
    }

    final providedChecksum = decoded['checksumSha256']?.toString().trim() ?? '';
    if (providedChecksum.isEmpty) {
      throw const BackupValidationException(
        'Backup is missing checksumSha256 integrity hash.',
      );
    }

    final collectionsRaw = decoded['collections'];
    if (collectionsRaw is! Map) {
      throw const BackupValidationException(
        'Backup is missing collections object.',
      );
    }
    final collections = Map<String, dynamic>.from(collectionsRaw);

    for (final name in DbCollections.all) {
      if (!collections.containsKey(name)) {
        throw BackupValidationException(
          'Backup is missing required collection "$name".',
        );
      }
    }

    final expectedChecksum = SecurityUtils.computeCanonicalChecksum(
      collections,
    );
    if (!SecurityUtils.constantTimeEquals(
      expectedChecksum.toLowerCase(),
      providedChecksum.toLowerCase(),
    )) {
      throw const BackupValidationException(
        'Backup checksum mismatch. File may be corrupted or tampered with.',
      );
    }

    // Verify keyed HMAC integrity when passphrase-protected or same-host signed.
    final hmacKind = decoded['hmacKind']?.toString().trim() ?? '';
    final providedHmac = decoded['integrityHmacSha256']?.toString().trim() ?? '';
    final cleanPass = passphrase?.trim() ?? '';
    if (hmacKind == 'passphrase') {
      if (cleanPass.isEmpty) {
        throw const BackupValidationException(
          'This backup is protected by an integrity passphrase. Enter the passphrase to restore.',
        );
      }
      final expectedHmac = SecurityUtils.computeBackupHmac(
        key: cleanPass,
        checksumSha256: expectedChecksum,
        schemaVersion: currentSchemaVersion,
      );
      if (providedHmac.isEmpty ||
          !SecurityUtils.constantTimeEquals(
            expectedHmac.toLowerCase(),
            providedHmac.toLowerCase(),
          )) {
        throw const BackupValidationException(
          'Backup passphrase verification failed. File may be tampered or passphrase is incorrect.',
        );
      }
    } else if (cleanPass.isNotEmpty) {
      final expectedHmac = SecurityUtils.computeBackupHmac(
        key: cleanPass,
        checksumSha256: expectedChecksum,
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
    } else if (hmacKind == 'server' && providedHmac.isNotEmpty) {
      final serverKeyId = decoded['serverKeyId']?.toString().trim() ?? '';
      final localKeyId = SecurityUtils.keyFingerprint(_config.backupSigningSecret);
      if (localKeyId.isNotEmpty &&
          (serverKeyId.isEmpty || serverKeyId == localKeyId)) {
        final expectedHmac = SecurityUtils.computeBackupHmac(
          key: _config.backupSigningSecret,
          checksumSha256: expectedChecksum,
          schemaVersion: currentSchemaVersion,
        );
        if (!SecurityUtils.constantTimeEquals(
          expectedHmac.toLowerCase(),
          providedHmac.toLowerCase(),
        )) {
          throw const BackupValidationException(
            'Backup HMAC signature verification failed. File may be tampered with.',
          );
        }
      }
    }

    // Validate shapes and parse every model before touching disk.
    final configMap = _requireMap(collections[DbCollections.config], 'config');
    final menuMap = _requireMap(collections[DbCollections.menu], 'menu');
    final accountsList = _requireList(
      collections[DbCollections.accounts],
      'accounts',
    );
    final categoriesList = _requireList(menuMap['categories'], 'menu.categories');
    final itemsList = _requireList(menuMap['items'], 'menu.items');
    final tablesList = _requireList(collections[DbCollections.tables], 'tables');
    final sessionsList = _requireList(
      collections[DbCollections.sessions],
      'sessions',
    );
    final kotsList = _requireList(collections[DbCollections.kots], 'kots');
    final billsList = _requireList(collections[DbCollections.bills], 'bills');
    final expensesList = _requireList(
      collections[DbCollections.expenses],
      'expenses',
    );
    final logsList = _requireList(collections[DbCollections.logs], 'logs');

    try {
      RestaurantConfig.fromJson(configMap);
      for (final m in accountsList) {
        UserAccount.fromJson(_requireMap(m, 'accounts[]'));
      }
      for (final m in categoriesList) {
        MenuCategory.fromJson(_requireMap(m, 'menu.categories[]'));
      }
      for (final m in itemsList) {
        MenuItem.fromJson(_requireMap(m, 'menu.items[]'));
      }
      for (final m in tablesList) {
        TableModel.fromJson(_requireMap(m, 'tables[]'));
      }
      for (final m in sessionsList) {
        TableSession.fromJson(_requireMap(m, 'sessions[]'));
      }
      for (final m in kotsList) {
        KotOrder.fromJson(_requireMap(m, 'kots[]'));
      }
      for (final m in billsList) {
        BillModel.fromJson(_requireMap(m, 'bills[]'));
      }
      for (final m in expensesList) {
        ExpenseItem.fromJson(_requireMap(m, 'expenses[]'));
      }
      for (final m in logsList) {
        AuditLog.fromJson(_requireMap(m, 'logs[]'));
      }
      if (collections.containsKey(DbCollections.stock)) {
        final stockMap = _requireMap(collections[DbCollections.stock], 'stock');
        final sItems = stockMap['items'];
        final sMovs = stockMap['movements'];
        if (sItems is List) {
          for (final m in sItems) {
            StockItem.fromJson(_requireMap(m, 'stock.items[]'));
          }
        }
        if (sMovs is List) {
          for (final m in sMovs) {
            StockMovement.fromJson(_requireMap(m, 'stock.movements[]'));
          }
        }
      }
    } on BackupValidationException {
      rethrow;
    } catch (_) {
      throw const BackupValidationException(
        'Backup contains invalid record structures and cannot be restored.',
      );
    }

    // Save pre-restore safety snapshot BEFORE overwriting any live collection.
    final safetySnapshot = await saveSnapshot(reason: 'pre_restore_safety');

    await _sqlite?.setCacheBatch({
      for (final name in DbCollections.all) name: jsonEncode(collections[name]),
      if (collections.containsKey(DbCollections.stock))
        DbCollections.stock: jsonEncode(collections[DbCollections.stock]),
    });

    await _loadAllUnlocked();

    await appendLog(
      AuditLog(
        id: _uuid.v4(),
        timestamp: DateTime.now().toUtc(),
        category: AuditCategory.backups,
        severity: AuditSeverity.warning,
        action: 'BACKUP_RESTORED',
        message:
            'Restored database from backup bundle. Safety snapshot: ${safetySnapshot.filename}',
        userId: actorUserId,
        userName: actorUserName,
        userRole: actorUserRole,
        metadata: {
          'safetySnapshot': safetySnapshot.filename,
          'restoredChecksum': expectedChecksum,
          'counts': currentCounts(),
        },
      ),
    );

    return safetySnapshot;
  });

  // --- Internals ---

  File _collectionFile(String name) =>
      File(_join(_rootDirectory.path, '$name.json'));

  Map<String, dynamic> _requireMap(Object? value, String label) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    throw BackupValidationException('Collection "$label" must be an object.');
  }

  List<dynamic> _requireList(Object? value, String label) {
    if (value is List<dynamic>) return value;
    throw BackupValidationException('Collection "$label" must be an array.');
  }

  Future<void> _writeJsonAtomicUnlocked(File target, Object? data) {
    return _writeStringAtomicUnlocked(target, CsvJsonUtils.prettyJson(data));
  }

  Future<void> _writeStringAtomicUnlocked(File target, String content) async {
    await target.parent.create(recursive: true);
    final tempFile = File('${target.path}.${_uuid.v4()}.tmp');
    final bytes = utf8.encode(content);
    await tempFile.writeAsBytes(bytes, flush: true);

    Object? lastError;
    for (var attempt = 0; attempt < 4; attempt++) {
      try {
        await tempFile.rename(target.path);
        return;
      } on FileSystemException catch (e) {
        lastError = e;
        if (attempt < 3) {
          await Future<void>.delayed(Duration(milliseconds: 15 * (attempt + 1)));
        }
      }
    }

    // Fallback cleanup if rename persistently failed.
    if (await tempFile.exists()) {
      await tempFile.delete();
    }
    throw lastError ?? FileSystemException('Atomic rename failed', target.path);
  }

  Future<void> _ensureMissingFilesUnlocked() async {
    final db = _sqlite;
    if (db == null) return;
    Future<void> ensureCollection(String name, Object fallback) async {
      if (await db.getCache(name) == null) {
        await db.setCache(name, jsonEncode(fallback));
      }
    }

    await ensureCollection(DbCollections.menu, {'categories': [], 'items': []});
    await ensureCollection(DbCollections.tables, <dynamic>[]);
    await ensureCollection(DbCollections.sessions, <dynamic>[]);
    await ensureCollection(DbCollections.kots, <dynamic>[]);
    await ensureCollection(DbCollections.bills, <dynamic>[]);
    await ensureCollection(DbCollections.expenses, <dynamic>[]);
    await ensureCollection(DbCollections.logs, <dynamic>[]);
    if (await db.getCache(DbCollections.stock) == null) {
      final now = DateTime.now().toUtc();
      final seededItems = JsonDatabaseSeed.buildStockItems(now);
      final seededMovs = JsonDatabaseSeed.buildStockMovements(now, seededItems);
      await db.setCache(
        DbCollections.stock,
        jsonEncode({
          'items': seededItems.map((e) => e.toJson()).toList(),
          'movements': seededMovs.map((e) => e.toJson()).toList(),
        }),
      );
    }
  }

  Future<void> _migrateLegacyJsonToSqliteUnlocked() async {
    final db = _sqlite;
    if (db == null) return;
    final batch = <String, String>{};
    for (final name in DbCollections.all) {
      final f = _collectionFile(name);
      if (await f.exists()) {
        batch[name] = await f.readAsString();
      }
    }
    await db.setCacheBatch(batch);
    await _ensureMissingFilesUnlocked();
    await _loadAllUnlocked();
  }

  Future<void> _loadAllUnlocked() async {
    final configRaw = await _readJsonObject(DbCollections.config);
    _config = RestaurantConfig.fromJson(configRaw);
    if (_config.backupSigningSecret.trim().isEmpty) {
      _config = _config.copyWith(
        backupSigningSecret: SecurityUtils.generateSecretKey(),
        updatedAt: DateTime.now().toUtc(),
      );
      await _writeCollectionUnlocked(DbCollections.config, _config.toJson());
    }

    final accountsRaw = await _readJsonList(DbCollections.accounts);
    _accounts = accountsRaw
        .whereType<Map>()
        .map((m) => UserAccount.fromJson(Map<String, dynamic>.from(m)))
        .toList();

    final menuRaw = await _readJsonObject(DbCollections.menu);
    final cats = menuRaw['categories'];
    final items = menuRaw['items'];
    _categories = cats is List
        ? cats
              .whereType<Map>()
              .map((m) => MenuCategory.fromJson(Map<String, dynamic>.from(m)))
              .toList()
        : [];
    _menuItems = items is List
        ? items
              .whereType<Map>()
              .map((m) => MenuItem.fromJson(Map<String, dynamic>.from(m)))
              .toList()
        : [];

    final tablesRaw = await _readJsonList(DbCollections.tables);
    _tables = tablesRaw
        .whereType<Map>()
        .map((m) => TableModel.fromJson(Map<String, dynamic>.from(m)))
        .toList();

    final sessionsRaw = await _readJsonList(DbCollections.sessions);
    _sessions = sessionsRaw
        .whereType<Map>()
        .map((m) => TableSession.fromJson(Map<String, dynamic>.from(m)))
        .toList();

    final kotsRaw = await _readJsonList(DbCollections.kots);
    _kots = kotsRaw
        .whereType<Map>()
        .map((m) => KotOrder.fromJson(Map<String, dynamic>.from(m)))
        .toList();

    final billsRaw = await _readJsonList(DbCollections.bills);
    _bills = billsRaw
        .whereType<Map>()
        .map((m) => BillModel.fromJson(Map<String, dynamic>.from(m)))
        .toList();

    final expensesRaw = await _readJsonList(DbCollections.expenses);
    _expenses = expensesRaw
        .whereType<Map>()
        .map((m) => ExpenseItem.fromJson(Map<String, dynamic>.from(m)))
        .toList();

    final logsRaw = await _readJsonList(DbCollections.logs);
    _logs = logsRaw
        .whereType<Map>()
        .map((m) => AuditLog.fromJson(Map<String, dynamic>.from(m)))
        .toList();

    final stockRaw = await _readJsonObject(DbCollections.stock);
    final sItemsRaw = stockRaw['items'];
    final sMovsRaw = stockRaw['movements'];
    _stockItems = sItemsRaw is List
        ? sItemsRaw
              .whereType<Map>()
              .map((m) => StockItem.fromJson(Map<String, dynamic>.from(m)))
              .toList()
        : [];
    _stockMovements = sMovsRaw is List
        ? sMovsRaw
              .whereType<Map>()
              .map((m) => StockMovement.fromJson(Map<String, dynamic>.from(m)))
              .toList()
        : [];
  }

  Future<Map<String, dynamic>> _readJsonObject(String name) async {
    final raw = await _sqlite?.getCache(name);
    if (raw == null) return const {};
    return CsvJsonUtils.tryDecodeMap(raw) ?? const {};
  }

  Future<List<dynamic>> _readJsonList(String name) async {
    final raw = await _sqlite?.getCache(name);
    if (raw == null) return const [];
    return CsvJsonUtils.tryDecodeList(raw) ?? const [];
  }

  Future<void> _seedDefaultsUnlocked() async {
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
    _stockItems = JsonDatabaseSeed.buildStockItems(now);
    _stockMovements = JsonDatabaseSeed.buildStockMovements(now, _stockItems);
    _logs = [
      AuditLog(
        id: _uuid.v4(),
        timestamp: now,
        category: AuditCategory.webMenu,
        severity: AuditSeverity.info,
        action: 'SYSTEM_SEEDED',
        message:
            'Initialized Dawat OS encrypted SQLite database with 5 staff accounts, 8 tables, and 16 menu items.',
        metadata: {
          'schemaVersion': currentSchemaVersion,
          'storage': _sqlite?.isEncrypted == true
              ? 'sqlcipher-wal'
              : 'sqlite-wal',
        },
      ),
    ];

    await _sqlite?.setCacheBatch({
      DbCollections.config: jsonEncode(_config.toJson()),
      DbCollections.accounts: jsonEncode(
        _accounts.map((e) => e.toJson()).toList(),
      ),
      DbCollections.menu: jsonEncode({
        'categories': _categories.map((e) => e.toJson()).toList(),
        'items': _menuItems.map((e) => e.toJson()).toList(),
      }),
      DbCollections.tables: jsonEncode(_tables.map((e) => e.toJson()).toList()),
      DbCollections.sessions: jsonEncode(const <dynamic>[]),
      DbCollections.kots: jsonEncode(const <dynamic>[]),
      DbCollections.bills: jsonEncode(const <dynamic>[]),
      DbCollections.expenses: jsonEncode(const <dynamic>[]),
      DbCollections.logs: jsonEncode(_logs.map((e) => e.toJson()).toList()),
      DbCollections.stock: jsonEncode({
        'items': _stockItems.map((e) => e.toJson()).toList(),
        'movements': _stockMovements.map((e) => e.toJson()).toList(),
      }),
    });
  }

  /// Returns a sanitized sync snapshot with secrets, credential hashes, and
  /// internal session client metadata redacted according to caller privileges.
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
    DbCollections.stock: {
      'items': _stockItems.map((e) => e.toJson()).toList(),
      'movements': _stockMovements.map((e) => e.toJson()).toList(),
    },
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

  static String _join(String a, String b) {
    final sep = Platform.pathSeparator;
    if (a.endsWith(sep) || a.endsWith('/') || a.endsWith('\\')) {
      return '$a$b';
    }
    return '$a$sep$b';
  }
}
