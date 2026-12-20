import 'dart:async';
import 'dart:convert';

import 'package:network_info_plus/network_info_plus.dart';

import '../../core/models/models.dart';
import '../../core/storage/json_database.dart';
import '../../core/utils/utils.dart';
import 'lan_ip_probe.dart';

/// Detected local network interface details for LAN hosting.
class LanNetworkInfo {
  const LanNetworkInfo({
    required this.ip,
    this.ssid = '',
    this.allIpv4s = const [],
  });

  final String ip;
  final String ssid;
  final List<String> allIpv4s;
}

/// Parsed endpoint extracted from a `PLATEGRID_LAN` QR code or URL.
class LanEndpoint {
  const LanEndpoint({required this.host, required this.port, this.alias = ''});

  final String host;
  final int port;
  final String alias;
}

/// Active authenticated staff Bearer session tracked by the Host server.
class StaffTokenSessionInfo {
  const StaffTokenSessionInfo({
    required this.jti,
    required this.userId,
    required this.username,
    required this.displayName,
    required this.role,
    required this.ip,
    required this.deviceId,
    required this.issuedAt,
    required this.expiresAt,
  });

  final String jti;
  final String userId;
  final String username;
  final String displayName;
  final String role;
  final String ip;
  final String deviceId;
  final DateTime issuedAt;
  final DateTime expiresAt;

  Map<String, dynamic> toJson() => {
    'jti': jti,
    'userId': userId,
    'username': username,
    'displayName': displayName,
    'role': role,
    'ip': ip,
    'deviceId': deviceId,
    'issuedAt': issuedAt.toIso8601String(),
    'expiresAt': expiresAt.toIso8601String(),
  };

  factory StaffTokenSessionInfo.fromJson(Map<String, dynamic> json) =>
      StaffTokenSessionInfo(
        jti: (json['jti'] ?? '').toString(),
        userId: (json['userId'] ?? '').toString(),
        username: (json['username'] ?? '').toString(),
        displayName: (json['displayName'] ?? '').toString(),
        role: (json['role'] ?? '').toString(),
        ip: (json['ip'] ?? '').toString(),
        deviceId: (json['deviceId'] ?? '').toString(),
        issuedAt:
            DateTime.tryParse((json['issuedAt'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        expiresAt:
            DateTime.tryParse((json['expiresAt'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );
}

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

/// Pure offline LAN networking, QR payload, signed URL, backup preview, and path utilities.
abstract final class LanNetworkUtils {
  static const String qrConnectType = 'PLATEGRID_LAN';
  static const String qrSessionType = 'PLATEGRID_SESSION';
  static const int maxQrPayloadLength = 1024;

  /// Detects active private IPv4 address and Wi-Fi SSID (graceful on desktop/tests).
  static Future<LanNetworkInfo> detectLocalNetwork({
    String fallbackSsid = '',
  }) async {
    String? wifiIp;
    String ssid = fallbackSsid;

    try {
      final info = NetworkInfo();
      wifiIp = await info.getWifiIP();
      final rawSsid = await info.getWifiName();
      if (rawSsid != null && rawSsid.trim().isNotEmpty) {
        ssid = _cleanSsid(rawSsid);
      }
    } catch (_) {
      // Desktop OSes and test environments may not implement network_info_plus.
    }

    final candidates = (await listLocalIpv4Addresses())
        .where(PgValidators.isPrivateLanIpv4)
        .toList();

    if (wifiIp != null &&
        PgValidators.isPrivateLanIpv4(wifiIp.trim()) &&
        !candidates.contains(wifiIp.trim())) {
      candidates.insert(0, wifiIp.trim());
    }

    candidates.sort((a, b) => _ipPriority(a).compareTo(_ipPriority(b)));
    final bestIp = candidates.isNotEmpty ? candidates.first : '127.0.0.1';

    return LanNetworkInfo(
      ip: bestIp,
      ssid: ssid,
      allIpv4s: candidates.isEmpty ? const ['127.0.0.1'] : candidates,
    );
  }

  /// Ranks LAN IPv4 ranges: `192.168.x.x` -> `10.x.x.x` -> `172.16-31.x.x` -> other.
  static int _ipPriority(String ip) {
    if (ip.startsWith('192.168.')) return 0;
    if (ip.startsWith('10.')) return 1;
    final parts = ip.split('.');
    if (parts.length == 4 && parts[0] == '172') {
      final second = int.tryParse(parts[1]) ?? -1;
      if (second >= 16 && second <= 31) return 2;
    }
    return 3;
  }

  static String _cleanSsid(String raw) {
    final trimmed = raw.trim();
    if (trimmed.length >= 2 &&
        trimmed.startsWith('"') &&
        trimmed.endsWith('"')) {
      return trimmed.substring(1, trimmed.length - 1);
    }
    if (trimmed == '<unknown ssid>') return '';
    return trimmed;
  }

  /// Builds the canonical customer ordering URL for a table, including an
  /// HMAC-SHA256 `?sig=` query parameter when `config.requireSignedQrUrls` is enabled.
  ///
  /// Uses `config.hostAlias` (e.g. `plategrid.local`) when configured, otherwise
  /// falls back to the validated private LAN [host].
  static String buildSignedTableOrderUrl({
    required String host,
    required int port,
    required TableModel table,
    required RestaurantConfig config,
  }) {
    final alias = config.hostAlias.trim();
    var rawHost = alias.isNotEmpty && PgValidators.isValidLocalHostname(alias)
        ? alias
        : host.trim();
    rawHost = rawHost.replaceFirst(
      RegExp(r'^https?://', caseSensitive: false),
      '',
    );
    rawHost = rawHost.replaceAll(RegExp(r'/+$'), '');
    if (rawHost.isEmpty || !PgValidators.isAllowedLanHost(rawHost)) {
      rawHost = '127.0.0.1';
    }
    final safePort = (port > 0 && port <= 65535) ? port : config.lanPort;
    final segment = table.code.trim().isNotEmpty ? table.code.trim() : table.id;
    final cleanTable = Uri.encodeComponent(segment);
    final base = 'http://$rawHost:$safePort/order/$cleanTable';
    if (!config.requireSignedQrUrls || config.qrSigningSecret.trim().isEmpty) {
      return base;
    }
    final sig = SecurityUtils.signTableQr(
      secret: config.qrSigningSecret,
      tableId: table.id,
      keyVersion: config.qrKeyVersion,
    );
    return '$base?sig=${Uri.encodeQueryComponent(sig)}';
  }

  /// Encodes a Staff Connect QR payload for LAN client terminals.
  static String buildQrConnectPayload({
    required String host,
    required int port,
    String? restaurantName,
    String? hostAlias,
  }) {
    final alias = hostAlias?.trim() ?? '';
    return jsonEncode({
      'type': qrConnectType,
      'v': 2,
      'host': host.trim(),
      'port': port,
      if (alias.isNotEmpty && PgValidators.isValidLocalHostname(alias))
        'alias': alias,
      if (restaurantName != null && restaurantName.trim().isNotEmpty)
        'name': restaurantName.trim(),
    });
  }

  /// Encodes a Customer QR draft session payload for waiter verification scan.
  static String buildSessionQrPayload({
    required String sessionId,
    required String tableId,
    required String tableCode,
    required String token,
  }) {
    return jsonEncode({
      'type': qrSessionType,
      'sessionId': sessionId,
      'tableId': tableId,
      'tableCode': tableCode,
      'token': token,
    });
  }

  /// Strictly parses a `PLATEGRID_LAN` JSON payload, `http(s)/ws(s)` URL, or `host:port`.
  ///
  /// Enforces anti-SSRF local-network validation: allows ONLY RFC1918 private IPv4,
  /// loopback, or `.local` hostnames; blocks public IPs, `169.254.x.x` metadata IPs,
  /// credentials in URL (`user:pass@host`), non-http(s)/ws(s) schemes, and oversized inputs.
  static LanEndpoint? parseQrConnectPayload(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > maxQrPayloadLength) return null;

    final map = CsvJsonUtils.tryDecodeMap(trimmed);
    if (map != null) {
      final type = map['type']?.toString();
      if (type != null && type != qrConnectType) return null;
      final host = map['host']?.toString().trim() ?? '';
      final alias = map['alias']?.toString().trim() ?? '';
      final portRaw = map['port'];
      final port = portRaw is num
          ? portRaw.toInt()
          : int.tryParse(portRaw?.toString() ?? '');
      if (port == null || port < 1 || port > 65535) return null;
      if (!PgValidators.isAllowedLanHost(host)) return null;
      final safeAlias = PgValidators.isValidLocalHostname(alias) ? alias : '';
      return LanEndpoint(host: host, port: port, alias: safeAlias);
    }

    if (trimmed.contains('://')) {
      final uri = Uri.tryParse(trimmed);
      if (uri == null || !uri.hasScheme || !uri.hasAuthority) return null;
      final scheme = uri.scheme.toLowerCase();
      if (scheme != 'http' &&
          scheme != 'https' &&
          scheme != 'ws' &&
          scheme != 'wss') {
        return null;
      }
      if (uri.userInfo.isNotEmpty) return null;
      if (!PgValidators.isAllowedLanHost(uri.host)) return null;
      final port = uri.hasPort
          ? uri.port
          : (scheme == 'https' || scheme == 'wss' ? 443 : 8080);
      if (port < 1 || port > 65535) return null;
      return LanEndpoint(host: uri.host, port: port);
    }

    final colonIdx = trimmed.lastIndexOf(':');
    if (colonIdx > 0 && colonIdx < trimmed.length - 1) {
      final host = trimmed.substring(0, colonIdx).trim();
      final port = int.tryParse(trimmed.substring(colonIdx + 1).trim());
      if (port != null &&
          port >= 1 &&
          port <= 65535 &&
          PgValidators.isAllowedLanHost(host)) {
        return LanEndpoint(host: host, port: port);
      }
    }

    return null;
  }

  /// Normalizes `AppDataRepository` legacy `/api/...` paths onto canonical `/api/v1/...`.
  static String normalizeApiPath(String path) {
    final cleaned = path.startsWith('/') ? path : '/$path';
    if (cleaned.startsWith('/api/v1/')) return cleaned;
    if (cleaned == '/api/sync/state') return '/api/v1/bootstrap';
    if (cleaned == '/api/menu/items') return '/api/v1/menu';
    if (cleaned.startsWith('/api/menu/items/')) {
      return '/api/v1/menu/${cleaned.substring('/api/menu/items/'.length)}';
    }
    if (cleaned.startsWith('/api/')) {
      return '/api/v1/${cleaned.substring('/api/'.length)}';
    }
    return cleaned;
  }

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

  /// Escapes HTML special characters for offline fallback templates.
  static String escapeHtml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;');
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
