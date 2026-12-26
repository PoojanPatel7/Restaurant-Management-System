import '../models/models.dart';

/// Web-compatible in-memory mirror of [LocalSqliteDb] for Chrome preview runs.
class LocalSqliteDb {
  LocalSqliteDb._();

  final Map<String, String> _cache = <String, String>{};
  final Map<String, HeldDirectBill> _heldBills = <String, HeldDirectBill>{};
  final Map<String, int> _offlineCounters = <String, int>{};
  final List<OutboxEntry> _outbox = <OutboxEntry>[];
  final Set<String> _printedJobs = <String>{};
  int _nextSeq = 1;

  String get cipherVersion => 'web-memory';
  String get journalMode => 'memory';
  bool get isEncrypted => false;

  static Future<LocalSqliteDb> open({
    required Object dbFile,
    required String encryptionKeyHex,
  }) async {
    return LocalSqliteDb._();
  }

  Future<String?> getCache(String key) async => _cache[key];

  Future<void> setCache(String key, String valueJson) async {
    _cache[key] = valueJson;
  }

  Future<void> setCacheBatch(Map<String, String> entries) async {
    _cache.addAll(entries);
  }

  Future<void> deleteCache(String key) async {
    _cache.remove(key);
  }

  Future<List<HeldDirectBill>> loadHeldBills() async {
    final list = _heldBills.values.toList(growable: false)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  Future<void> upsertHeldBill(HeldDirectBill bill) async {
    _heldBills[bill.id] = bill;
  }

  Future<void> deleteHeldBill(String id) async {
    _heldBills.remove(id);
  }

  Future<void> clearHeldBills() async {
    _heldBills.clear();
  }

  Future<String> allocateNextOfflineBillNumber({DateTime? date}) async {
    final d = (date ?? DateTime.now()).toLocal();
    final dayKey =
        '${d.year.toString().padLeft(4, '0')}'
        '${d.month.toString().padLeft(2, '0')}'
        '${d.day.toString().padLeft(2, '0')}';
    final next = (_offlineCounters[dayKey] ?? 0) + 1;
    _offlineCounters[dayKey] = next;
    return 'OFF-$dayKey-${next.toString().padLeft(4, '0')}';
  }

  Future<void> enqueueOutbox({
    required String idempotencyKey,
    required String entity,
    required String op,
    required Map<String, dynamic> payload,
  }) async {
    if (_outbox.any((e) => e.idempotencyKey == idempotencyKey)) return;
    _outbox.add(
      OutboxEntry(
        seq: _nextSeq++,
        idempotencyKey: idempotencyKey,
        entity: entity,
        op: op,
        payload: Map<String, dynamic>.from(payload),
        createdAt: DateTime.now().toUtc(),
      ),
    );
  }

  Future<List<OutboxEntry>> listPendingOutbox({int limit = 20}) async {
    return _outbox
        .where((e) => e.status == 'pending')
        .take(limit)
        .toList(growable: false);
  }

  Future<int> countPendingOutbox() async {
    return _outbox.where((e) => e.status == 'pending').length;
  }

  Future<List<SyncConflictItem>> listConflicts() async {
    return _outbox
        .where((e) => e.status == 'conflict')
        .map(
          (entry) => SyncConflictItem(
            id: entry.seq.toString(),
            idempotencyKey: entry.idempotencyKey,
            entity: entry.entity,
            billNumber:
                (entry.payload['bill_number'] ?? entry.payload['billNumber'])
                    ?.toString(),
            tableCode:
                (entry.payload['table_code'] ?? entry.payload['tableCode'])
                    ?.toString(),
            reason:
                entry.lastError ?? 'Offline-to-cloud reconciliation conflict',
            detectedAt: entry.createdAt,
          ),
        )
        .toList(growable: false);
  }

  Future<void> markOutboxSynced(String idempotencyKey) async {
    final idx = _outbox.indexWhere((e) => e.idempotencyKey == idempotencyKey);
    if (idx >= 0) {
      final prev = _outbox[idx];
      _outbox[idx] = OutboxEntry(
        seq: prev.seq,
        idempotencyKey: prev.idempotencyKey,
        entity: prev.entity,
        op: prev.op,
        payload: prev.payload,
        status: 'synced',
        attempts: prev.attempts,
        lastError: null,
        createdAt: prev.createdAt,
        syncedAt: DateTime.now().toUtc(),
      );
    }
  }

  Future<void> markOutboxConflict(String idempotencyKey, String reason) async {
    final idx = _outbox.indexWhere((e) => e.idempotencyKey == idempotencyKey);
    if (idx >= 0) {
      final prev = _outbox[idx];
      _outbox[idx] = OutboxEntry(
        seq: prev.seq,
        idempotencyKey: prev.idempotencyKey,
        entity: prev.entity,
        op: prev.op,
        payload: prev.payload,
        status: 'conflict',
        attempts: prev.attempts + 1,
        lastError: reason,
        createdAt: prev.createdAt,
        syncedAt: prev.syncedAt,
      );
    }
  }

  Future<void> markOutboxError(String idempotencyKey, String error) async {
    final idx = _outbox.indexWhere((e) => e.idempotencyKey == idempotencyKey);
    if (idx >= 0) {
      final prev = _outbox[idx];
      _outbox[idx] = OutboxEntry(
        seq: prev.seq,
        idempotencyKey: prev.idempotencyKey,
        entity: prev.entity,
        op: prev.op,
        payload: prev.payload,
        status: prev.status,
        attempts: prev.attempts + 1,
        lastError: error,
        createdAt: prev.createdAt,
        syncedAt: prev.syncedAt,
      );
    }
  }

  Future<void> resolveConflict(String idempotencyKey) async {
    final idx = _outbox.indexWhere((e) => e.idempotencyKey == idempotencyKey);
    if (idx >= 0) {
      final prev = _outbox[idx];
      _outbox[idx] = OutboxEntry(
        seq: prev.seq,
        idempotencyKey: prev.idempotencyKey,
        entity: prev.entity,
        op: prev.op,
        payload: prev.payload,
        status: 'resolved',
        attempts: prev.attempts,
        lastError: prev.lastError,
        createdAt: prev.createdAt,
        syncedAt: prev.syncedAt ?? DateTime.now().toUtc(),
      );
    }
  }

  Future<bool> hasPrintedJob(String jobKey) async =>
      _printedJobs.contains(jobKey);

  Future<void> markPrintedJob(String jobKey, String jobType) async {
    _printedJobs.add(jobKey);
  }

  Future<void> close() async {}
}
