import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import '../models/models.dart';

/// Encrypted local SQLite storage in WAL mode backed by Drift + SQLCipher 4.
///
/// Stores offline-cached restaurant collections (`local_cache`), persistent
/// held counter drafts (`held_bills`), offline GST sequence counters
/// (`offline_counters` generating `OFF-YYYYMMDD-NNNN`), FIFO cloud mutations
/// (`sync_outbox`), and thermal auto-print deduplication keys (`printed_jobs`).
class LocalSqliteDb extends GeneratedDatabase {
  LocalSqliteDb._(super.executor);

  String _cipherVersion = '';
  String _journalMode = '';

  String get cipherVersion => _cipherVersion;
  String get journalMode => _journalMode;
  bool get isEncrypted => _cipherVersion.isNotEmpty;

  @override
  int get schemaVersion => 1;

  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await customStatement('''
        CREATE TABLE IF NOT EXISTS local_cache (
          key TEXT PRIMARY KEY,
          value_json TEXT NOT NULL,
          updated_at TEXT NOT NULL
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS held_bills (
          id TEXT PRIMARY KEY,
          created_at TEXT NOT NULL,
          channel TEXT NOT NULL,
          items_json TEXT NOT NULL,
          customer_name TEXT NOT NULL DEFAULT '',
          customer_phone TEXT NOT NULL DEFAULT '',
          discount_type TEXT NOT NULL DEFAULT 'none',
          discount_value REAL NOT NULL DEFAULT 0,
          gst_enabled INTEGER NOT NULL DEFAULT 1,
          notes TEXT NOT NULL DEFAULT ''
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS offline_counters (
          day_key TEXT PRIMARY KEY,
          last_seq INTEGER NOT NULL
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS sync_outbox (
          seq INTEGER PRIMARY KEY AUTOINCREMENT,
          idempotency_key TEXT NOT NULL UNIQUE,
          entity TEXT NOT NULL,
          op TEXT NOT NULL,
          payload_json TEXT NOT NULL,
          status TEXT NOT NULL DEFAULT 'pending',
          attempts INTEGER NOT NULL DEFAULT 0,
          last_error TEXT,
          created_at TEXT NOT NULL,
          synced_at TEXT
        )
      ''');
      await customStatement('''
        CREATE INDEX IF NOT EXISTS idx_sync_outbox_status_seq
        ON sync_outbox (status, seq)
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS printed_jobs (
          job_key TEXT PRIMARY KEY,
          job_type TEXT NOT NULL,
          printed_at TEXT NOT NULL
        )
      ''');
    },
  );

  /// Opens [dbFile] in WAL mode with SQLCipher [encryptionKeyHex] when
  /// supported by the bundled `sqlcipher4` native asset.
  static Future<LocalSqliteDb> open({
    required File dbFile,
    required String encryptionKeyHex,
  }) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await dbFile.parent.create(recursive: true);
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(encryptionKeyHex)) {
      throw ArgumentError.value(
        encryptionKeyHex.length,
        'encryptionKeyHex',
        'Must be a 64-character hexadecimal 256-bit key',
      );
    }

    String detectedCipher = '';
    final executor = NativeDatabase(
      dbFile,
      setup: (rawDb) {
        final cipherRows = rawDb.select('PRAGMA cipher_version;');
        detectedCipher = cipherRows.isNotEmpty
            ? (cipherRows.first.values.first?.toString() ?? '').trim()
            : '';
        if (detectedCipher.isNotEmpty) {
          rawDb.execute("PRAGMA key = \"x'$encryptionKeyHex'\";");
        }
        rawDb.execute('PRAGMA journal_mode = WAL;');
        rawDb.execute('PRAGMA synchronous = NORMAL;');
        rawDb.execute('PRAGMA busy_timeout = 5000;');
        rawDb.execute('PRAGMA foreign_keys = ON;');
      },
    );

    final db = LocalSqliteDb._(executor);
    final modeRows = await db.customSelect('PRAGMA journal_mode;').get();
    db._cipherVersion = detectedCipher;
    db._journalMode = modeRows.isNotEmpty
        ? (modeRows.first.data.values.first?.toString() ?? '').trim()
        : '';
    return db;
  }

  Future<String?> getCache(String key) async {
    final rows = await customSelect(
      'SELECT value_json FROM local_cache WHERE key = ? LIMIT 1',
      variables: [Variable.withString(key)],
    ).get();
    if (rows.isEmpty) return null;
    return rows.first.read<String>('value_json');
  }

  Future<void> setCache(String key, String valueJson) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await customStatement(
      '''
      INSERT INTO local_cache (key, value_json, updated_at)
      VALUES (?, ?, ?)
      ON CONFLICT(key) DO UPDATE SET
        value_json = excluded.value_json,
        updated_at = excluded.updated_at
      ''',
      [key, valueJson, now],
    );
  }

  Future<void> setCacheBatch(Map<String, String> entries) async {
    if (entries.isEmpty) return;
    final now = DateTime.now().toUtc().toIso8601String();
    await transaction(() async {
      for (final entry in entries.entries) {
        await customStatement(
          '''
          INSERT INTO local_cache (key, value_json, updated_at)
          VALUES (?, ?, ?)
          ON CONFLICT(key) DO UPDATE SET
            value_json = excluded.value_json,
            updated_at = excluded.updated_at
          ''',
          [entry.key, entry.value, now],
        );
      }
    });
  }

  Future<void> deleteCache(String key) async {
    await customStatement('DELETE FROM local_cache WHERE key = ?', [key]);
  }

  Future<List<HeldDirectBill>> loadHeldBills() async {
    final rows = await customSelect(
      'SELECT * FROM held_bills ORDER BY created_at DESC',
    ).get();
    final result = <HeldDirectBill>[];
    for (final row in rows) {
      final rawItems = jsonDecode(row.read<String>('items_json'));
      result.add(
        HeldDirectBill(
          id: row.read<String>('id'),
          createdAt:
              DateTime.tryParse(row.read<String>('created_at')) ??
              DateTime.now().toUtc(),
          channel: DirectBillOrderChannel.fromWire(row.read<String>('channel')),
          items: rawItems is List
              ? rawItems
                    .whereType<Map>()
                    .map(
                      (m) =>
                          OrderLineItem.fromJson(Map<String, dynamic>.from(m)),
                    )
                    .toList()
              : const [],
          customerName: row.read<String>('customer_name'),
          customerPhone: row.read<String>('customer_phone'),
          discountType: DiscountType.fromWire(row.read<String>('discount_type')),
          discountValue: row.read<double>('discount_value'),
          gstEnabled: row.read<int>('gst_enabled') != 0,
          notes: row.read<String>('notes'),
        ),
      );
    }
    return result;
  }

  Future<void> upsertHeldBill(HeldDirectBill bill) async {
    await customStatement(
      '''
      INSERT INTO held_bills (
        id, created_at, channel, items_json, customer_name,
        customer_phone, discount_type, discount_value, gst_enabled, notes
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        created_at = excluded.created_at,
        channel = excluded.channel,
        items_json = excluded.items_json,
        customer_name = excluded.customer_name,
        customer_phone = excluded.customer_phone,
        discount_type = excluded.discount_type,
        discount_value = excluded.discount_value,
        gst_enabled = excluded.gst_enabled,
        notes = excluded.notes
      ''',
      [
        bill.id,
        bill.createdAt.toUtc().toIso8601String(),
        bill.channel.name,
        jsonEncode(bill.items.map((i) => i.toJson()).toList()),
        bill.customerName,
        bill.customerPhone,
        bill.discountType.wireValue,
        bill.discountValue,
        bill.gstEnabled ? 1 : 0,
        bill.notes,
      ],
    );
  }

  Future<void> deleteHeldBill(String id) async {
    await customStatement('DELETE FROM held_bills WHERE id = ?', [id]);
  }

  Future<void> clearHeldBills() async {
    await customStatement('DELETE FROM held_bills');
  }

  /// Atomically allocates the next GST-compliant offline bill number
  /// formatted as `OFF-YYYYMMDD-NNNN`.
  Future<String> allocateNextOfflineBillNumber({DateTime? date}) async {
    final d = (date ?? DateTime.now()).toLocal();
    final dayKey =
        '${d.year.toString().padLeft(4, '0')}'
        '${d.month.toString().padLeft(2, '0')}'
        '${d.day.toString().padLeft(2, '0')}';

    final seq = await transaction(() async {
      await customStatement(
        '''
        INSERT INTO offline_counters (day_key, last_seq)
        VALUES (?, 1)
        ON CONFLICT(day_key) DO UPDATE SET
          last_seq = offline_counters.last_seq + 1
        ''',
        [dayKey],
      );
      final rows = await customSelect(
        'SELECT last_seq FROM offline_counters WHERE day_key = ? LIMIT 1',
        variables: [Variable.withString(dayKey)],
      ).get();
      return rows.first.read<int>('last_seq');
    });

    return 'OFF-$dayKey-${seq.toString().padLeft(4, '0')}';
  }

  Future<void> enqueueOutbox({
    required String idempotencyKey,
    required String entity,
    required String op,
    required Map<String, dynamic> payload,
  }) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await customStatement(
      '''
      INSERT OR IGNORE INTO sync_outbox (
        idempotency_key, entity, op, payload_json, status, attempts, created_at
      ) VALUES (?, ?, ?, ?, 'pending', 0, ?)
      ''',
      [idempotencyKey, entity, op, jsonEncode(payload), now],
    );
  }

  Future<List<OutboxEntry>> listPendingOutbox({int limit = 20}) async {
    final rows = await customSelect(
      '''
      SELECT * FROM sync_outbox
      WHERE status = 'pending'
      ORDER BY seq ASC
      LIMIT ?
      ''',
      variables: [Variable.withInt(limit)],
    ).get();
    return rows.map(_rowToOutboxEntry).toList(growable: false);
  }

  Future<int> countPendingOutbox() async {
    final rows = await customSelect(
      "SELECT COUNT(*) AS cnt FROM sync_outbox WHERE status = 'pending'",
    ).get();
    if (rows.isEmpty) return 0;
    return rows.first.read<int>('cnt');
  }

  Future<List<SyncConflictItem>> listConflicts() async {
    final rows = await customSelect(
      '''
      SELECT * FROM sync_outbox
      WHERE status = 'conflict'
      ORDER BY seq DESC
      ''',
    ).get();
    return rows
        .map((row) {
          final entry = _rowToOutboxEntry(row);
          return SyncConflictItem(
            id: entry.seq.toString(),
            idempotencyKey: entry.idempotencyKey,
            entity: entry.entity,
            billNumber:
                (entry.payload['bill_number'] ?? entry.payload['billNumber'])
                    ?.toString(),
            tableCode:
                (entry.payload['table_code'] ?? entry.payload['tableCode'])
                    ?.toString(),
            reason: entry.lastError ?? 'Offline-to-cloud reconciliation conflict',
            detectedAt: entry.createdAt,
          );
        })
        .toList(growable: false);
  }

  Future<void> markOutboxSynced(String idempotencyKey) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await customStatement(
      '''
      UPDATE sync_outbox
      SET status = 'synced', synced_at = ?, last_error = NULL
      WHERE idempotency_key = ?
      ''',
      [now, idempotencyKey],
    );
  }

  Future<void> markOutboxConflict(String idempotencyKey, String reason) async {
    await customStatement(
      '''
      UPDATE sync_outbox
      SET status = 'conflict', attempts = attempts + 1, last_error = ?
      WHERE idempotency_key = ?
      ''',
      [reason, idempotencyKey],
    );
  }

  Future<void> markOutboxError(String idempotencyKey, String error) async {
    await customStatement(
      '''
      UPDATE sync_outbox
      SET attempts = attempts + 1, last_error = ?
      WHERE idempotency_key = ?
      ''',
      [error, idempotencyKey],
    );
  }

  Future<void> resolveConflict(String idempotencyKey) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await customStatement(
      '''
      UPDATE sync_outbox
      SET status = 'resolved', synced_at = COALESCE(synced_at, ?)
      WHERE idempotency_key = ?
      ''',
      [now, idempotencyKey],
    );
  }

  Future<bool> hasPrintedJob(String jobKey) async {
    final rows = await customSelect(
      'SELECT 1 FROM printed_jobs WHERE job_key = ? LIMIT 1',
      variables: [Variable.withString(jobKey)],
    ).get();
    return rows.isNotEmpty;
  }

  Future<void> markPrintedJob(String jobKey, String jobType) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await customStatement(
      '''
      INSERT OR IGNORE INTO printed_jobs (job_key, job_type, printed_at)
      VALUES (?, ?, ?)
      ''',
      [jobKey, jobType, now],
    );
  }

  OutboxEntry _rowToOutboxEntry(QueryRow row) {
    final rawPayload = jsonDecode(row.read<String>('payload_json'));
    final syncedRaw = row.readNullable<String>('synced_at');
    return OutboxEntry(
      seq: row.read<int>('seq'),
      idempotencyKey: row.read<String>('idempotency_key'),
      entity: row.read<String>('entity'),
      op: row.read<String>('op'),
      payload: rawPayload is Map
          ? Map<String, dynamic>.from(rawPayload)
          : const {},
      status: row.read<String>('status'),
      attempts: row.read<int>('attempts'),
      lastError: row.readNullable<String>('last_error'),
      createdAt:
          DateTime.tryParse(row.read<String>('created_at')) ??
          DateTime.now().toUtc(),
      syncedAt: syncedRaw != null ? DateTime.tryParse(syncedRaw) : null,
    );
  }
}
