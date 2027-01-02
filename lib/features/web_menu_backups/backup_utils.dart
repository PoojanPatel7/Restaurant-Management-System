import 'dart:async';
import 'dart:convert';

import '../../core/models/models.dart';
import '../../core/storage/json_database.dart';
import '../../core/utils/utils.dart';

/// Validation & collection-count summary for a backup JSON bundle.
class BackupPreviewSummary {
  const BackupPreviewSummary({
    required this.isValid,
    this.schemaVersion = 0,
    this.exportedAt,
    this.reason = '',
    this.checksumSha256 = '',
    this.counts = const {},
    this.errorMessage,
    this.requiresPassphrase = false,
    this.hasIntegrityHmac = false,
    this.hmacKind = '',
  });

  final bool isValid;
  final int schemaVersion;
  final DateTime? exportedAt;
  final String reason;
  final String checksumSha256;
  final Map<String, int> counts;
  final String? errorMessage;
  final bool requiresPassphrase;
  final bool hasIntegrityHmac;
  final String hmacKind;
}

/// Backup bundle validation, formatting, and web URL helpers.
abstract final class BackupUtils {
  /// Validates backup size, schema, required collections, canonical SHA-256 checksum,
  /// and optional HMAC integrity metadata.
  static BackupPreviewSummary validateAndPreviewBackup(
    String jsonContent, {
    String? passphrase,
  }) {
    if (utf8.encode(jsonContent).length > JsonDatabase.maxBackupSizeBytes) {
      return const BackupPreviewSummary(
        isValid: false,
        errorMessage: 'Backup file exceeds the 25 MB safety limit.',
      );
    }

    final decoded = CsvJsonUtils.tryDecodeMap(jsonContent);
    if (decoded == null) {
      return const BackupPreviewSummary(
        isValid: false,
        errorMessage: 'Selected file is not valid JSON.',
      );
    }

    final schemaVersion = decoded['schemaVersion'];
    if (schemaVersion is! int ||
        schemaVersion != JsonDatabase.currentSchemaVersion) {
      return BackupPreviewSummary(
        isValid: false,
        errorMessage:
            'Unsupported schemaVersion ($schemaVersion). Expected ${JsonDatabase.currentSchemaVersion}.',
      );
    }

    final providedChecksum = decoded['checksumSha256']?.toString().trim() ?? '';
    if (providedChecksum.isEmpty) {
      return const BackupPreviewSummary(
        isValid: false,
        errorMessage: 'Backup is missing checksumSha256 integrity hash.',
      );
    }

    final collectionsRaw = decoded['collections'];
    if (collectionsRaw is! Map) {
      return const BackupPreviewSummary(
        isValid: false,
        errorMessage: 'Backup is missing collections object.',
      );
    }
    final collections = Map<String, dynamic>.from(collectionsRaw);

    for (final name in DbCollections.all) {
      if (!collections.containsKey(name)) {
        return BackupPreviewSummary(
          isValid: false,
          errorMessage: 'Backup is missing required collection "$name".',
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
      return BackupPreviewSummary(
        isValid: false,
        checksumSha256: providedChecksum,
        errorMessage:
            'Checksum mismatch. File may be corrupted or modified externally.',
      );
    }

    final hmacKind = decoded['hmacKind']?.toString().trim() ?? '';
    final providedHmac =
        decoded['integrityHmacSha256']?.toString().trim() ?? '';
    final requiresPassphrase = hmacKind == 'passphrase';
    if (requiresPassphrase &&
        passphrase != null &&
        passphrase.trim().isNotEmpty) {
      final expectedHmac = SecurityUtils.computeBackupHmac(
        key: passphrase.trim(),
        checksumSha256: expectedChecksum,
        schemaVersion: schemaVersion,
      );
      if (providedHmac.isEmpty ||
          !SecurityUtils.constantTimeEquals(
            expectedHmac.toLowerCase(),
            providedHmac.toLowerCase(),
          )) {
        return BackupPreviewSummary(
          isValid: false,
          schemaVersion: schemaVersion,
          checksumSha256: expectedChecksum,
          requiresPassphrase: true,
          hasIntegrityHmac: providedHmac.isNotEmpty,
          hmacKind: hmacKind,
          errorMessage: 'Passphrase integrity check failed.',
        );
      }
    }

    final menuMap = collections[DbCollections.menu] is Map
        ? Map<String, dynamic>.from(collections[DbCollections.menu] as Map)
        : const <String, dynamic>{};
    final stockMap = collections[DbCollections.stock] is Map
        ? Map<String, dynamic>.from(collections[DbCollections.stock] as Map)
        : const <String, dynamic>{};

    int listLen(Object? value) => value is List ? value.length : 0;

    final counts = <String, int>{
      'accounts': listLen(collections[DbCollections.accounts]),
      'categories': listLen(menuMap['categories']),
      'menuItems': listLen(menuMap['items']),
      'tables': listLen(collections[DbCollections.tables]),
      'sessions': listLen(collections[DbCollections.sessions]),
      'kots': listLen(collections[DbCollections.kots]),
      'bills': listLen(collections[DbCollections.bills]),
      'expenses': listLen(collections[DbCollections.expenses]),
      'logs': listLen(collections[DbCollections.logs]),
      'stockItems': listLen(stockMap['items']),
      'stockMovements': listLen(stockMap['movements']),
    };

    return BackupPreviewSummary(
      isValid: true,
      schemaVersion: schemaVersion,
      exportedAt: DateTime.tryParse((decoded['exportedAt'] ?? '').toString()),
      reason: (decoded['reason'] ?? 'manual').toString(),
      checksumSha256: expectedChecksum,
      counts: counts,
      requiresPassphrase: requiresPassphrase,
      hasIntegrityHmac: providedHmac.isNotEmpty,
      hmacKind: hmacKind,
    );
  }

  /// Formats bytes cleanly (`842 B`, `14.2 KB`, `2.1 MB`).
  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
}

/// Periodic local JSON backup scheduler keeping rolling snapshots.
class AutoBackupScheduler {
  AutoBackupScheduler({
    required JsonDatabase database,
    this.maxKeep = JsonDatabase.defaultMaxSnapshots,
    this.onSnapshotCreated,
  }) : _db = database;

  static const List<int> supportedIntervalsMinutes = <int>[0, 30, 120, 1440];

  final JsonDatabase _db;
  final int maxKeep;
  final Future<void> Function(BackupSnapshot snapshot)? onSnapshotCreated;

  Timer? _timer;
  int _intervalMinutes = 0;

  int get intervalMinutes => _intervalMinutes;
  bool get isActive => _timer != null;

  /// Configures or restarts the auto-backup timer (`0` disables scheduling).
  void configure(int intervalMinutes) {
    stop();
    if (intervalMinutes <= 0) {
      _intervalMinutes = 0;
      return;
    }
    _intervalMinutes = intervalMinutes;
    _timer = Timer.periodic(
      Duration(minutes: intervalMinutes),
      (_) => unawaited(runOnce(reason: 'auto_${intervalMinutes}m')),
    );
  }

  /// Runs one immediate snapshot + pruning pass.
  Future<BackupSnapshot> runOnce({String reason = 'auto'}) async {
    final snapshot = await _db.saveSnapshot(reason: reason, maxKeep: maxKeep);
    await _db.pruneSnapshots(maxKeep: maxKeep);
    final callback = onSnapshotCreated;
    if (callback != null) {
      await callback(snapshot);
    }
    return snapshot;
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() => stop();

  static String labelForInterval(int minutes) {
    return switch (minutes) {
      0 => 'Off',
      30 => '30 min',
      120 => '2 hr',
      1440 => 'Daily',
      _ => '${minutes}m',
    };
  }
}
