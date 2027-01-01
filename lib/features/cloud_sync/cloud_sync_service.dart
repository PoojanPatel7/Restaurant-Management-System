import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/storage/json_database.dart';
import '../../core/storage/secure_vault.dart';
import '../../core/utils/utils.dart';
import '../billing/bill_printer_service.dart';
import 'ws_connector.dart';

/// Parsed staff directory entry returned before login after terminal pairing.
class StaffDirectoryEntry {
  const StaffDirectoryEntry({
    required this.id,
    required this.username,
    required this.displayName,
    required this.role,
  });

  final String id;
  final String username;
  final String displayName;
  final UserRole role;

  Map<String, dynamic> toJson() => {
    'id': id,
    'username': username,
    'display_name': displayName,
    'role': role.wireValue,
  };

  factory StaffDirectoryEntry.fromJson(Map<String, dynamic> json) =>
      StaffDirectoryEntry(
        id: (json['id'] ?? '').toString(),
        username: (json['username'] ?? '').toString(),
        displayName:
            (json['display_name'] ?? json['displayName'] ?? '').toString(),
        role: UserRole.fromWire(json['role']?.toString()),
      );
}

/// Persisted pairing metadata stored in OS keychain/keystore via [SecureVault].
class TerminalPairingInfo {
  const TerminalPairingInfo({
    required this.cloudApiBaseUrl,
    required this.restaurantId,
    required this.restaurantSlug,
    required this.restaurantName,
    required this.deviceId,
    required this.deviceName,
    this.autoPrintBills = false,
    this.autoPrintKots = false,
    this.staffDirectory = const [],
  });

  final String cloudApiBaseUrl;
  final String restaurantId;
  final String restaurantSlug;
  final String restaurantName;
  final String deviceId;
  final String deviceName;
  final bool autoPrintBills;
  final bool autoPrintKots;
  final List<StaffDirectoryEntry> staffDirectory;

  TerminalPairingInfo copyWith({
    String? cloudApiBaseUrl,
    String? restaurantId,
    String? restaurantSlug,
    String? restaurantName,
    String? deviceId,
    String? deviceName,
    bool? autoPrintBills,
    bool? autoPrintKots,
    List<StaffDirectoryEntry>? staffDirectory,
  }) {
    return TerminalPairingInfo(
      cloudApiBaseUrl: cloudApiBaseUrl ?? this.cloudApiBaseUrl,
      restaurantId: restaurantId ?? this.restaurantId,
      restaurantSlug: restaurantSlug ?? this.restaurantSlug,
      restaurantName: restaurantName ?? this.restaurantName,
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      autoPrintBills: autoPrintBills ?? this.autoPrintBills,
      autoPrintKots: autoPrintKots ?? this.autoPrintKots,
      staffDirectory: staffDirectory ?? this.staffDirectory,
    );
  }

  Map<String, dynamic> toJson() => {
    'cloudApiBaseUrl': cloudApiBaseUrl,
    'restaurantId': restaurantId,
    'restaurantSlug': restaurantSlug,
    'restaurantName': restaurantName,
    'deviceId': deviceId,
    'deviceName': deviceName,
    'autoPrintBills': autoPrintBills,
    'autoPrintKots': autoPrintKots,
    'staffDirectory': staffDirectory.map((s) => s.toJson()).toList(),
  };

  factory TerminalPairingInfo.fromJson(Map<String, dynamic> json) {
    final rawDir = json['staffDirectory'];
    return TerminalPairingInfo(
      cloudApiBaseUrl: (json['cloudApiBaseUrl'] ?? '').toString(),
      restaurantId: (json['restaurantId'] ?? '').toString(),
      restaurantSlug: (json['restaurantSlug'] ?? '').toString(),
      restaurantName: (json['restaurantName'] ?? '').toString(),
      deviceId: (json['deviceId'] ?? '').toString(),
      deviceName: (json['deviceName'] ?? 'Counter PC').toString(),
      autoPrintBills: json['autoPrintBills'] as bool? ?? false,
      autoPrintKots: json['autoPrintKots'] as bool? ?? false,
      staffDirectory: rawDir is List
          ? rawDir
                .whereType<Map>()
                .map(
                  (m) =>
                      StaffDirectoryEntry.fromJson(Map<String, dynamic>.from(m)),
                )
                .toList()
          : const [],
    );
  }
}

/// Result returned when scanning or pasting a terminal pairing QR/link payload.
class ParsedPairingQr {
  const ParsedPairingQr({
    required this.cloudApiBaseUrl,
    required this.pairingCode,
  });

  final String cloudApiBaseUrl;
  final String pairingCode;
}

typedef WsChannelFactory =
    Future<WebSocketChannel> Function(Uri uri, {required String accessToken});

typedef AutoPrintBillHandler =
    Future<void> Function(BillModel bill, RestaurantConfig config);

typedef AutoPrintKotHandler =
    Future<void> Function(KotOrder kot, TableModel? table, RestaurantConfig config);

/// Production Cloud-First Hybrid client managing:
/// 1. One-time terminal pairing (`POST /api/v1/pair`) stored in [SecureVault]
/// 2. Short-lived JWT access + rotating refresh tokens with a single-flight mutex
/// 3. Role-scoped `/ws?since=<seq>` live sync, clean `4001`/`4003` handling,
///    and empty `FULL_RELOAD` signal triggering `/api/v1/sync/bootstrap`
/// 4. FIFO `sync_outbox` drain (`POST /api/v1/sync/outbox`) + reconciliation conflicts
/// 5. Counter PC thermal auto-print hook deduplicated by SQLite `printed_jobs`
class CloudSyncService implements SyncDelegate {
  CloudSyncService({
    required AppDataRepository repository,
    SecureVault? secureVault,
    http.Client? httpClient,
    WsChannelFactory? wsConnector,
    AutoPrintBillHandler? autoPrintBillHandler,
    AutoPrintKotHandler? autoPrintKotHandler,
  }) : _repository = repository,
       _vault = secureVault ?? SecureVault(),
       _http = httpClient ?? http.Client(),
       _ownsHttpClient = httpClient == null,
       _wsConnector = wsConnector ?? connectAuthenticatedWs,
       _autoPrintBillHandler = autoPrintBillHandler ?? _defaultPrintBill,
       _autoPrintKotHandler = autoPrintKotHandler ?? _defaultPrintKot;

  static const String defaultCloudApiBaseUrl = String.fromEnvironment(
    'CLOUD_API_BASE_URL',
    defaultValue: 'https://api.plategrid.in',
  );
  static const Duration _requestTimeout = Duration(seconds: 35);
  static const Duration _authTimeout = Duration(seconds: 40);
  static const Uuid _uuid = Uuid();

  final AppDataRepository _repository;
  final SecureVault _vault;
  final http.Client _http;
  final bool _ownsHttpClient;
  final WsChannelFactory _wsConnector;
  final AutoPrintBillHandler _autoPrintBillHandler;
  final AutoPrintKotHandler _autoPrintKotHandler;

  TerminalPairingInfo? _pairing;
  String? _accessToken;
  String? _refreshToken;
  DateTime? _accessExpiresAt;

  WebSocketChannel? _wsChannel;
  StreamSubscription<dynamic>? _wsSubscription;
  Timer? _reconnectTimer;
  Timer? _heartbeatTimer;

  Completer<bool>? _refreshInFlight;
  bool _drainingOutbox = false;
  bool _disposed = false;
  bool _isLoggingOut = false;
  bool _revokedStop = false;
  int _reconnectAttempt = 0;

  int? _lastMutationStatusCode;
  Map<String, dynamic>? _lastMutationResponseBody;
  String? _lastMutationError;

  @override
  int? get lastMutationStatusCode => _lastMutationStatusCode;

  @override
  Map<String, dynamic>? get lastMutationResponseBody =>
      _lastMutationResponseBody;

  @override
  String? get lastMutationError => _lastMutationError;

  TerminalPairingInfo? get pairingInfo => _pairing;
  bool get isPaired => _pairing != null && _pairing!.restaurantId.isNotEmpty;
  String? get authToken => _accessToken;
  List<StaffDirectoryEntry> get loginStaffDirectory =>
      _pairing?.staffDirectory ?? const [];

  JsonDatabase get _db => _repository.database;

  static Future<void> _defaultPrintBill(
    BillModel bill,
    RestaurantConfig config,
  ) async {
    await BillPrinterService.printBill(bill, config);
  }

  static Future<void> _defaultPrintKot(
    KotOrder kot,
    TableModel? table,
    RestaurantConfig config,
  ) async {
    final fallbackTable =
        table ??
        TableModel(
          id: kot.tableId ?? 'counter',
          code: kot.tableCode ?? 'COUNTER',
          name: kot.tableCode ?? 'Counter',
          zone: 'Counter',
          updatedAt: kot.createdAt,
        );
    await BillPrinterService.printKotTickets(
      kots: [kot],
      table: fallbackTable,
      config: config,
    );
  }

  /// Parses `"PLATEGRID_PAIR"` JSON QR or `plategrid://pair?url=...&code=...`.
  static ParsedPairingQr? parsePairingQr(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('{')) {
      final decoded = CsvJsonUtils.tryDecodeMap(trimmed);
      if (decoded == null) return null;
      final type = (decoded['type'] ?? '').toString().toUpperCase();
      if (type.isNotEmpty && type != 'PLATEGRID_PAIR') return null;
      final url = (decoded['api_url'] ?? decoded['cloud_api_url'] ?? decoded['url'] ?? '')
          .toString()
          .trim();
      final code = (decoded['pairing_code'] ?? decoded['code'] ?? '')
          .toString()
          .trim();
      if (!PgValidators.isValidCloudBaseUrl(url) ||
          PgValidators.pairingCode(code) != null) {
        return null;
      }
      return ParsedPairingQr(cloudApiBaseUrl: url, pairingCode: code);
    }
    final uri = Uri.tryParse(trimmed);
    if (uri != null &&
        uri.scheme.toLowerCase() == 'plategrid' &&
        uri.host.toLowerCase() == 'pair') {
      final url = (uri.queryParameters['url'] ?? uri.queryParameters['api_url'] ?? '')
          .trim();
      final code = (uri.queryParameters['code'] ?? uri.queryParameters['pairing_code'] ?? '')
          .trim();
      if (PgValidators.isValidCloudBaseUrl(url) &&
          PgValidators.pairingCode(code) == null) {
        return ParsedPairingQr(cloudApiBaseUrl: url, pairingCode: code);
      }
    }
    return null;
  }

  /// Restores terminal pairing metadata, auth session tokens, and SQLite
  /// outbox/event counters on startup. If a valid/refreshable session exists,
  /// silently refreshes the access token and resumes WebSocket + outbox drain.
  Future<void> initialize() async {
    if (_disposed) return;
    _repository.registerSyncDelegate(this);
    _repository.registerLogoutHook(logout);
    _repository.registerLocalRestoreHooks(
      onPauseCloudForRestore: pauseForLocalRestore,
      onResumeCloudSync: resumeFromLocalRestore,
    );

    final pairingRaw = await _vault.readPairingJson();
    if (pairingRaw != null && pairingRaw.trim().isNotEmpty) {
      final map = CsvJsonUtils.tryDecodeMap(pairingRaw);
      if (map != null) {
        final parsed = TerminalPairingInfo.fromJson(map);
        if (parsed.restaurantId.isNotEmpty &&
            PgValidators.isValidCloudBaseUrl(parsed.cloudApiBaseUrl)) {
          _pairing = parsed;
        }
      }
    }

    if (_pairing != null) {
      final authRaw = await _vault.readAuthSessionJson();
      if (authRaw != null && authRaw.trim().isNotEmpty) {
        final authMap = CsvJsonUtils.tryDecodeMap(authRaw);
        if (authMap != null) {
          final savedAccess =
              (authMap['accessToken'] ?? authMap['access_token'] ?? '')
                  .toString()
                  .trim();
          final savedRefresh =
              (authMap['refreshToken'] ?? authMap['refresh_token'] ?? '')
                  .toString()
                  .trim();
          final savedExp = DateTime.tryParse(
            (authMap['expiresAt'] ?? authMap['expires_at'] ?? '').toString(),
          );
          if (savedRefresh.isNotEmpty) {
            _accessToken = savedAccess.isNotEmpty ? savedAccess : null;
            _refreshToken = savedRefresh;
            _accessExpiresAt = savedExp;
          }
        }
      }
    }

    final seqStr = await _db.getMetaValue('last_event_seq');
    final lastSeq = int.tryParse(seqStr ?? '') ?? 0;
    final pendingOutbox = await _db.countPendingOutbox();
    final conflicts = await _db.listConflicts();

    _publishStatus(
      mode: _pairing != null ? AppMode.offlineCounter : AppMode.unpaired,
      isOnline: false,
      lastEventSeq: lastSeq,
      pendingOutboxCount: pendingOutbox,
      conflictCount: conflicts.length,
      clearError: true,
    );
    await _repository.refreshOutboxAndConflicts();

    final localRestoreHold =
        (await _db.getMetaValue('local_restore_hold')) == '1';
    if (localRestoreHold) {
      _repository.setLocalRestoreMode(true);
    }

    if (!_disposed &&
        !_revokedStop &&
        !localRestoreHold &&
        _pairing != null &&
        (_refreshToken?.isNotEmpty ?? false)) {
      final refreshed = await _ensureValidAccessToken(forceRefresh: true);
      if (refreshed && !_disposed && !_revokedStop) {
        _publishStatus(
          mode: AppMode.cloudOnline,
          isOnline: true,
          clearError: true,
        );
        try {
          await refreshBootstrap();
          await drainOutbox();
          await _connectWebSocket();
        } catch (_) {}
      }
    }
  }

  String _platformLabel() {
    if (kIsWeb) return 'web';
    if (Platform.isWindows) return 'windows';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isLinux) return 'linux';
    return 'unknown';
  }

  Uri _apiUri(String baseUrl, String path) {
    final cleanBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final cleanPath = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$cleanBase$cleanPath');
  }

  Uri _buildWsUri(String baseUrl, int sinceSeq) {
    final apiUri = Uri.parse(baseUrl.trim());
    final wsScheme = apiUri.scheme.toLowerCase() == 'https' ? 'wss' : 'ws';
    final basePath = apiUri.path.replaceAll(RegExp(r'/+$'), '');
    return Uri(
      scheme: wsScheme,
      host: apiUri.host,
      port: apiUri.hasPort ? apiUri.port : null,
      path: '$basePath/ws',
      queryParameters: {'since': sinceSeq.toString()},
    );
  }

  /// Performs one-time terminal pairing using [cloudApiBaseUrl] and [pairingCode].
  Future<TerminalPairingInfo> pairTerminal({
    required String cloudApiBaseUrl,
    required String pairingCode,
    String? deviceName,
  }) async {
    if (!PgValidators.isValidCloudBaseUrl(cloudApiBaseUrl)) {
      throw const SyncMutationException(
        'Cloud API URL must use HTTPS (or localhost for local development).',
      );
    }
    final codeErr = PgValidators.pairingCode(pairingCode);
    if (codeErr != null) {
      throw SyncMutationException(codeErr);
    }

    final cleanUrl = cloudApiBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final effectiveDeviceId = (_pairing?.deviceId.isNotEmpty ?? false)
        ? _pairing!.deviceId
        : 'dev-${_uuid.v4()}';
    final effectiveName =
        (deviceName ?? _pairing?.deviceName ?? _repository.snapshot.config.hostDeviceName)
            .trim();

    final resp = await _http
        .post(
          _apiUri(cleanUrl, '/api/v1/pair'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'pairing_code': pairingCode.trim().toUpperCase(),
            'device_id': effectiveDeviceId,
            'device_name': effectiveName.isEmpty ? 'POS Terminal' : effectiveName,
            'platform': _platformLabel(),
          }),
        )
        .timeout(_authTimeout);

    final decoded = _tryDecodeBody(resp.body);
    if (resp.statusCode != 200 || decoded == null) {
      final msg =
          decoded?['detail']?.toString() ??
          'Terminal pairing failed (HTTP ${resp.statusCode}).';
      _publishStatus(errorMessage: msg);
      throw SyncMutationException(msg, statusCode: resp.statusCode);
    }

    final restMap = decoded['restaurant'] is Map
        ? Map<String, dynamic>.from(decoded['restaurant'] as Map)
        : const <String, dynamic>{};
    final dirRaw = decoded['staff_directory'];
    final staffDir = dirRaw is List
        ? dirRaw
              .whereType<Map>()
              .map(
                (m) => StaffDirectoryEntry.fromJson(Map<String, dynamic>.from(m)),
              )
              .toList(growable: false)
        : const <StaffDirectoryEntry>[];

    final info = TerminalPairingInfo(
      cloudApiBaseUrl: cleanUrl,
      restaurantId: (decoded['restaurant_id'] ?? '').toString(),
      restaurantSlug: (decoded['slug'] ?? '').toString(),
      restaurantName: (decoded['name'] ?? '').toString(),
      deviceId: (decoded['device_id'] ?? effectiveDeviceId).toString(),
      deviceName: effectiveName.isEmpty ? 'POS Terminal' : effectiveName,
      autoPrintBills: _pairing?.autoPrintBills ?? false,
      autoPrintKots: _pairing?.autoPrintKots ?? false,
      staffDirectory: staffDir,
    );

    _pairing = info;
    await _vault.writePairingJson(jsonEncode(info.toJson()));
    await _db.setMetaValue('local_restore_hold', '0');
    _repository.setLocalRestoreMode(false);

    final updatedConfig = RestaurantConfig.fromJson({
      ..._repository.snapshot.config.toJson(),
      ...restMap,
      'restaurantId': info.restaurantId,
      'slug': info.restaurantSlug,
      'cloudApiBaseUrl': cleanUrl,
      'hostDeviceName': info.deviceName,
    });
    await _db.saveConfig(updatedConfig);
    _repository.registerSyncDelegate(this);
    _publishStatus(
      mode: AppMode.offlineCounter,
      isOnline: false,
      clearError: true,
    );
    await _repository.applyFullSyncState({
      DbCollections.config: updatedConfig.toJson(),
    });
    return info;
  }

  /// Refreshes the public pre-login staff directory for an already paired terminal.
  Future<List<StaffDirectoryEntry>> refreshLoginDirectory() async {
    final pairing = _pairing;
    if (pairing == null) return const [];
    try {
      final resp = await _http
          .get(
            _apiUri(
              pairing.cloudApiBaseUrl,
              '/api/v1/auth/login-info?restaurant_id=${Uri.encodeQueryComponent(pairing.restaurantId)}',
            ),
          )
          .timeout(_requestTimeout);
      if (resp.statusCode == 200) {
        final decoded = _tryDecodeBody(resp.body);
        final rawStaff = decoded?['staff'];
        if (rawStaff is List) {
          final entries = rawStaff
              .whereType<Map>()
              .map(
                (m) =>
                    StaffDirectoryEntry.fromJson(Map<String, dynamic>.from(m)),
              )
              .toList(growable: false);
          _pairing = pairing.copyWith(staffDirectory: entries);
          await _vault.writePairingJson(jsonEncode(_pairing!.toJson()));
          return entries;
        }
      }
    } catch (_) {}
    return pairing.staffDirectory;
  }

  /// Unpairs this terminal and clears stored pairing + JWT credentials.
  Future<void> unpairTerminal() async {
    await logout();
    _pairing = null;
    await _vault.clearPairing();
    await _vault.clearAuthSession();
    _publishStatus(
      mode: AppMode.unpaired,
      isOnline: false,
      clearError: true,
    );
  }

  /// Signs in against cloud API via PIN (quick PIN when [username] is omitted)
  /// or password, then bootstraps data, drains outbox, and connects WSS.
  Future<UserAccount?> signIn({
    String? username,
    String? pin,
    String? password,
  }) async {
    final pairing = _pairing;
    if (pairing == null) {
      throw const SyncMutationException(
        'Pair this terminal with a restaurant first.',
      );
    }

    final usePassword = password != null && password.isNotEmpty;
    final endpoint = usePassword ? '/api/v1/auth/login' : '/api/v1/auth/pin';
    final body = usePassword
        ? {
            'restaurant_id': pairing.restaurantId,
            'username': (username ?? '').trim(),
            'password': password,
            'device_id': pairing.deviceId,
          }
        : {
            'restaurant_id': pairing.restaurantId,
            'pin': (pin ?? '').trim(),
            if (username != null && username.trim().isNotEmpty)
              'username': username.trim(),
            'device_id': pairing.deviceId,
          };

    final resp = await _http
        .post(
          _apiUri(pairing.cloudApiBaseUrl, endpoint),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(_authTimeout);

    final decoded = _tryDecodeBody(resp.body);
    if (resp.statusCode == 429) {
      final retryAfter = int.tryParse(resp.headers['retry-after'] ?? '') ?? 60;
      _repository.applyExternalAuthLockout(Duration(seconds: retryAfter));
      final msg =
          decoded?['detail']?.toString() ??
          'Too many failed attempts. Retry in ${retryAfter}s.';
      throw SyncMutationException(
        msg,
        statusCode: 429,
        retryAfterSeconds: retryAfter,
      );
    }
    if (resp.statusCode != 200 || decoded == null) {
      final msg =
          decoded?['detail']?.toString() ??
          'Authentication failed (HTTP ${resp.statusCode}).';
      throw SyncMutationException(msg, statusCode: resp.statusCode);
    }

    final access = (decoded['access_token'] ?? decoded['token'] ?? '').toString();
    final refresh = (decoded['refresh_token'] ?? '').toString();
    final expiresAt = DateTime.tryParse((decoded['expires_at'] ?? '').toString());
    final userRaw = decoded['user'];
    if (access.isEmpty || refresh.isEmpty || userRaw is! Map) {
      throw const SyncMutationException('Malformed login response from server.');
    }

    final user = UserAccount.fromJson(Map<String, dynamic>.from(userRaw));
    await _saveAuthSession(
      accessToken: access,
      refreshToken: refresh,
      expiresAt: expiresAt,
    );
    _revokedStop = false;
    _reconnectAttempt = 0;

    _repository.setCurrentUser(user, authToken: access);
    final localRestoreHold =
        (await _db.getMetaValue('local_restore_hold')) == '1';
    if (localRestoreHold) {
      _repository.setLocalRestoreMode(true);
      _publishStatus(
        mode: AppMode.offlineCounter,
        isOnline: false,
        clearError: true,
      );
      return user;
    }

    _publishStatus(
      mode: AppMode.cloudOnline,
      isOnline: true,
      clearError: true,
    );

    await refreshBootstrap();
    await drainOutbox();
    await _connectWebSocket();
    return user;
  }

  /// Authenticates a restaurant owner directly by email + password, auto-pairing
  /// this PC or mobile device if not already paired.
  Future<UserAccount> ownerLogin({
    required String cloudApiBaseUrl,
    required String email,
    required String password,
    String? deviceName,
  }) async {
    if (!PgValidators.isValidCloudBaseUrl(cloudApiBaseUrl)) {
      throw const SyncMutationException(
        'Cloud API URL must use HTTPS (or localhost for local development).',
      );
    }
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty || !trimmedEmail.contains('@')) {
      throw const SyncMutationException('Enter a valid owner email address.');
    }
    if (password.isEmpty) {
      throw const SyncMutationException('Enter your owner password.');
    }

    final cleanUrl = cloudApiBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final effectiveDeviceId = (_pairing?.deviceId.isNotEmpty ?? false)
        ? _pairing!.deviceId
        : 'dev-${_uuid.v4()}';
    final effectiveName =
        (deviceName ??
                _pairing?.deviceName ??
                _repository.snapshot.config.hostDeviceName)
            .trim();

    final resp = await _http
        .post(
          _apiUri(cleanUrl, '/api/v1/auth/owner-login'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'email': trimmedEmail,
            'password': password,
            'device_id': effectiveDeviceId,
            'device_name': effectiveName.isEmpty ? 'POS Terminal' : effectiveName,
            'platform': _platformLabel(),
          }),
        )
        .timeout(_authTimeout);

    final decoded = _tryDecodeBody(resp.body);
    if (resp.statusCode == 429) {
      final retryAfter = int.tryParse(resp.headers['retry-after'] ?? '') ?? 60;
      _repository.applyExternalAuthLockout(Duration(seconds: retryAfter));
      final msg =
          decoded?['detail']?.toString() ??
          'Too many failed login attempts. Retry in ${retryAfter}s.';
      throw SyncMutationException(
        msg,
        statusCode: 429,
        retryAfterSeconds: retryAfter,
      );
    }
    if (resp.statusCode != 200 || decoded == null) {
      final msg =
          decoded?['detail']?.toString() ??
          'Owner login failed (HTTP ${resp.statusCode}).';
      throw SyncMutationException(msg, statusCode: resp.statusCode);
    }

    final access = (decoded['access_token'] ?? decoded['token'] ?? '').toString();
    final refresh = (decoded['refresh_token'] ?? '').toString();
    final expiresAt = DateTime.tryParse(
      (decoded['expires_at'] ?? '').toString(),
    );
    final userRaw = decoded['user'];
    if (access.isEmpty || refresh.isEmpty || userRaw is! Map) {
      throw const SyncMutationException(
        'Malformed owner login response from server.',
      );
    }

    final restMap = decoded['restaurant'] is Map
        ? Map<String, dynamic>.from(decoded['restaurant'] as Map)
        : <String, dynamic>{};
    final rawDir = decoded['staff_directory'];
    final staffDir = rawDir is List
        ? rawDir
              .whereType<Map>()
              .map(
                (m) => StaffDirectoryEntry.fromJson(
                  Map<String, dynamic>.from(m),
                ),
              )
              .toList(growable: false)
        : const <StaffDirectoryEntry>[];

    final info = TerminalPairingInfo(
      cloudApiBaseUrl: cleanUrl,
      restaurantId: (restMap['id'] ?? restMap['restaurant_id'] ?? '').toString(),
      restaurantSlug: (restMap['slug'] ?? '').toString(),
      restaurantName: (restMap['name'] ?? '').toString(),
      deviceId: (decoded['device_id'] ?? effectiveDeviceId).toString(),
      deviceName: effectiveName.isEmpty ? 'POS Terminal' : effectiveName,
      autoPrintBills: _pairing?.autoPrintBills ?? false,
      autoPrintKots: _pairing?.autoPrintKots ?? false,
      staffDirectory: staffDir,
    );

    _pairing = info;
    await _vault.writePairingJson(jsonEncode(info.toJson()));
    await _db.setMetaValue('local_restore_hold', '0');
    _repository.setLocalRestoreMode(false);

    final updatedConfig = RestaurantConfig.mergeServerResponse(
      _repository.snapshot.config,
      {
        ...restMap,
        if (info.restaurantId.isNotEmpty) 'restaurantId': info.restaurantId,
        if (info.restaurantSlug.isNotEmpty) 'slug': info.restaurantSlug,
        'cloudApiBaseUrl': cleanUrl,
        'hostDeviceName': info.deviceName,
      },
    );
    await _db.saveConfig(updatedConfig);
    _repository.registerSyncDelegate(this);

    final user = UserAccount.fromJson(Map<String, dynamic>.from(userRaw));
    await _saveAuthSession(
      accessToken: access,
      refreshToken: refresh,
      expiresAt: expiresAt,
    );
    _revokedStop = false;
    _reconnectAttempt = 0;

    await _repository.applyFullSyncState({
      DbCollections.config: updatedConfig.toJson(),
    });
    _repository.setCurrentUser(user, authToken: access);
    final localRestoreHold =
        (await _db.getMetaValue('local_restore_hold')) == '1';
    if (localRestoreHold) {
      _repository.setLocalRestoreMode(true);
      _publishStatus(
        mode: AppMode.offlineCounter,
        isOnline: false,
        clearError: true,
      );
      return user;
    }

    _publishStatus(
      mode: AppMode.cloudOnline,
      isOnline: true,
      clearError: true,
    );

    await refreshBootstrap();
    await drainOutbox();
    await _connectWebSocket();
    return user;
  }

  Future<void> _saveAuthSession({
    required String accessToken,
    required String refreshToken,
    DateTime? expiresAt,
  }) async {
    _accessToken = accessToken;
    _refreshToken = refreshToken;
    _accessExpiresAt =
        expiresAt ?? DateTime.now().toUtc().add(const Duration(minutes: 15));
    await _vault.writeAuthSessionJson(
      jsonEncode({
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'expiresAt': _accessExpiresAt!.toIso8601String(),
      }),
    );
  }

  /// Ensures the cached access token is valid, serializing concurrent refreshes
  /// with a single-flight [Completer] mutex so rotating refresh tokens never race.
  Future<bool> _ensureValidAccessToken({bool forceRefresh = false}) async {
    if (_disposed || _revokedStop) return false;
    final token = _accessToken;
    final exp = _accessExpiresAt;
    if (!forceRefresh &&
        token != null &&
        token.isNotEmpty &&
        exp != null &&
        exp.isAfter(DateTime.now().toUtc().add(const Duration(seconds: 45)))) {
      return true;
    }

    if (_refreshInFlight != null) {
      return _refreshInFlight!.future;
    }

    final completer = Completer<bool>();
    _refreshInFlight = completer;
    try {
      final pairing = _pairing;
      final currentRefresh = _refreshToken;
      if (pairing == null || currentRefresh == null || currentRefresh.isEmpty) {
        completer.complete(false);
        return false;
      }

      final resp = await _http
          .post(
            _apiUri(pairing.cloudApiBaseUrl, '/api/v1/auth/refresh'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'refresh_token': currentRefresh,
              'device_id': pairing.deviceId,
            }),
          )
          .timeout(_authTimeout);

      final decoded = _tryDecodeBody(resp.body);
      if (resp.statusCode == 200 && decoded != null) {
        final nextAccess =
            (decoded['access_token'] ?? decoded['token'] ?? '').toString();
        final nextRefresh = (decoded['refresh_token'] ?? '').toString();
        final nextExp = DateTime.tryParse(
          (decoded['expires_at'] ?? '').toString(),
        );
        if (nextAccess.isNotEmpty && nextRefresh.isNotEmpty) {
          await _saveAuthSession(
            accessToken: nextAccess,
            refreshToken: nextRefresh,
            expiresAt: nextExp,
          );
          _repository.setAuthToken(nextAccess);
          completer.complete(true);
          return true;
        }
      }

      if (resp.statusCode == 401 || resp.statusCode == 403) {
        await _handleRevokedSession(
          reason:
              decoded?['detail']?.toString() ??
              'Session expired or revoked by administrator.',
        );
      }
      completer.complete(false);
      return false;
    } catch (_) {
      completer.complete(false);
      return false;
    } finally {
      _refreshInFlight = null;
    }
  }

  Future<http.Response?> _authenticatedRequest({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async {
    final pairing = _pairing;
    if (pairing == null) return null;
    if (!await _ensureValidAccessToken()) return null;

    Future<http.Response> sendOnce(String token) {
      final uri = _apiUri(pairing.cloudApiBaseUrl, path);
      final headers = <String, String>{
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };
      final encodedBody = body != null ? jsonEncode(body) : null;
      return switch (method.toUpperCase()) {
        'GET' => _http.get(uri, headers: headers).timeout(_requestTimeout),
        'POST' => _http
            .post(uri, headers: headers, body: encodedBody)
            .timeout(_requestTimeout),
        'PUT' => _http
            .put(uri, headers: headers, body: encodedBody)
            .timeout(_requestTimeout),
        'PATCH' => _http
            .patch(uri, headers: headers, body: encodedBody)
            .timeout(_requestTimeout),
        'DELETE' => _http
            .delete(uri, headers: headers, body: encodedBody)
            .timeout(_requestTimeout),
        _ => throw ArgumentError('Unsupported HTTP method: $method'),
      };
    }

    var resp = await sendOnce(_accessToken!);
    if (resp.statusCode == 401) {
      final refreshed = await _ensureValidAccessToken(forceRefresh: true);
      if (refreshed && _accessToken != null) {
        resp = await sendOnce(_accessToken!);
      }
    }
    if (resp.statusCode == 401 ||
        (resp.statusCode == 403 &&
            resp.body.toLowerCase().contains('revoked'))) {
      await _handleRevokedSession(
        reason: 'Terminal credentials were revoked. Sign in again.',
      );
    }
    return resp;
  }

  @override
  Future<bool> forwardMutation({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async {
    _lastMutationStatusCode = null;
    _lastMutationResponseBody = null;
    _lastMutationError = null;

    try {
      final resp = await _authenticatedRequest(
        method: method,
        path: path,
        body: body,
      );
      if (resp == null) {
        _lastMutationStatusCode = 503;
        _lastMutationError = 'Cloud session unavailable.';
        return false;
      }
      _lastMutationStatusCode = resp.statusCode;
      final decoded = _tryDecodeBody(resp.body);
      _lastMutationResponseBody = decoded;
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        _publishStatus(
          mode: AppMode.cloudOnline,
          isOnline: true,
          lastSyncAt: DateTime.now().toUtc(),
          clearError: true,
        );
        return true;
      }
      _lastMutationError =
          decoded?['detail']?.toString() ??
          decoded?['error']?.toString() ??
          'Request rejected (HTTP ${resp.statusCode}).';
      return false;
    } on TimeoutException {
      _lastMutationStatusCode = null;
      _lastMutationError = 'Cloud request timed out.';
      _publishStatus(
        mode: AppMode.offlineCounter,
        isOnline: false,
        errorMessage: _lastMutationError,
      );
      return false;
    } catch (e) {
      _lastMutationStatusCode = null;
      _lastMutationError = 'Cloud connection lost.';
      _publishStatus(
        mode: AppMode.offlineCounter,
        isOnline: false,
        errorMessage: _lastMutationError,
      );
      return false;
    }
  }

  /// Fetches full role-scoped state via `GET /api/v1/sync/bootstrap`.
  @override
  Future<void> refreshBootstrap() async {
    final pairing = _pairing;
    if (pairing == null) return;
    try {
      final resp = await _authenticatedRequest(
        method: 'GET',
        path: '/api/v1/sync/bootstrap',
      );
      if (resp == null) return;
      final decoded = _tryDecodeBody(resp.body);
      if (resp.statusCode == 200 && decoded != null) {
        await _repository.applyFullSyncState(decoded);
        _publishStatus(
          mode: AppMode.cloudOnline,
          isOnline: true,
          lastSyncAt: DateTime.now().toUtc(),
          clearError: true,
        );
      }
    } catch (_) {
      _publishStatus(mode: AppMode.offlineCounter, isOnline: false);
    }
  }

  /// Fetches missed incremental events via `GET /api/v1/sync/events?since=<seq>`,
  /// falling back to full bootstrap on HTTP `410`.
  Future<void> fetchDeltaEvents() async {
    final seqStr = await _db.getMetaValue('last_event_seq');
    final since = int.tryParse(seqStr ?? '') ?? _repository.snapshot.cloudStatus.lastEventSeq;
    try {
      final resp = await _authenticatedRequest(
        method: 'GET',
        path: '/api/v1/sync/events?since=$since',
      );
      if (resp == null) return;
      if (resp.statusCode == 410) {
        await refreshBootstrap();
        return;
      }
      final decoded = _tryDecodeBody(resp.body);
      if (resp.statusCode == 200 && decoded != null) {
        final eventsRaw = decoded['events'];
        if (eventsRaw is List) {
          for (final item in eventsRaw.whereType<Map>()) {
            final ev = WsEvent.fromJson(Map<String, dynamic>.from(item));
            await _repository.applyRemoteWsEvent(ev);
          }
        }
        final latestSeq = decoded['latest_event_seq'];
        if (latestSeq is num) {
          await _db.setMetaValue('last_event_seq', latestSeq.toInt().toString());
          _publishStatus(
            lastEventSeq: latestSeq.toInt(),
            lastSyncAt: DateTime.now().toUtc(),
          );
        }
      }
    } catch (_) {}
  }

  /// Drains pending local `sync_outbox` items in strict FIFO batches of 20.
  @override
  Future<void> drainOutbox() async {
    if (_drainingOutbox || _disposed || !isPaired || _accessToken == null) {
      return;
    }
    _drainingOutbox = true;
    try {
      var anySynced = false;
      while (!_disposed) {
        final batch = await _db.listPendingOutbox(limit: 20);
        if (batch.isEmpty) break;
        final resp = await _authenticatedRequest(
          method: 'POST',
          path: '/api/v1/sync/outbox',
          body: {'items': batch.map((e) => e.toApiItem()).toList()},
        );
        if (resp == null || resp.statusCode >= 500 || resp.statusCode == 401) {
          _publishStatus(mode: AppMode.offlineCounter, isOnline: false);
          break;
        }
        final decoded = _tryDecodeBody(resp.body);
        final results = decoded?['results'];
        if (resp.statusCode != 200 || results is! List) {
          break;
        }
        for (final r in results.whereType<Map>()) {
          final key = (r['idempotency_key'] ?? r['idempotencyKey'] ?? '')
              .toString();
          final status = (r['status'] ?? '').toString();
          if (key.isEmpty) continue;
          if (status == 'synced' || status == 'duplicate') {
            await _db.markOutboxSynced(key);
            anySynced = true;
          } else if (status == 'conflict') {
            final reason =
                (r['reason'] ?? 'Offline reconciliation conflict').toString();
            await _db.markOutboxConflict(key, reason);
          } else {
            final reason = (r['reason'] ?? 'Outbox rejection').toString();
            await _db.markOutboxError(key, reason);
          }
        }
      }
      await _repository.refreshOutboxAndConflicts();
      if (anySynced) {
        await refreshBootstrap();
      }
    } catch (_) {
      _publishStatus(mode: AppMode.offlineCounter, isOnline: false);
    } finally {
      _drainingOutbox = false;
    }
  }

  /// Pauses live cloud WebSocket/bootstrap overwrites after restoring a local
  /// JSON backup so the restored dataset remains intact until resumed.
  Future<void> pauseForLocalRestore() async {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _closeWebSocketOnly();
    _publishStatus(
      mode: isPaired ? AppMode.offlineCounter : AppMode.unpaired,
      isOnline: false,
      clearError: true,
    );
  }

  /// Clears local backup hold and reconnects Cloud Live synchronization.
  Future<void> resumeFromLocalRestore() async {
    await _db.setMetaValue('local_restore_hold', '0');
    _repository.setLocalRestoreMode(false);
    if (!isPaired || _disposed) return;
    final refreshed = await _ensureValidAccessToken();
    if (refreshed && !_disposed && !_revokedStop) {
      await refreshBootstrap();
      await drainOutbox();
      await _connectWebSocket();
    }
  }

  /// Manually triggers delta/outbox sync or full bootstrap if online.
  Future<void> syncNow() async {
    final wasHold = (await _db.getMetaValue('local_restore_hold')) == '1';
    if (wasHold) {
      await resumeFromLocalRestore();
      return;
    }
    await drainOutbox();
    await fetchDeltaEvents();
  }

  @override
  Future<bool> updateDeviceSettings({
    String? deviceId,
    bool? isPrintHost,
    bool? autoPrintBills,
    bool? autoPrintKots,
  }) async {
    final targetId = deviceId ?? _pairing?.deviceId ?? '';
    if (targetId.isEmpty) return false;
    final ok = await forwardMutation(
      method: 'PATCH',
      path: '/api/v1/devices/${Uri.encodeComponent(targetId)}',
      body: {
        if (isPrintHost != null) 'is_print_host': isPrintHost,
        if (autoPrintBills != null) 'auto_print_bills': autoPrintBills,
        if (autoPrintKots != null) 'auto_print_kots': autoPrintKots,
      },
    );
    if (ok &&
        _pairing != null &&
        targetId == _pairing!.deviceId &&
        (autoPrintBills != null || autoPrintKots != null)) {
      _pairing = _pairing!.copyWith(
        autoPrintBills: autoPrintBills ?? _pairing!.autoPrintBills,
        autoPrintKots: autoPrintKots ?? _pairing!.autoPrintKots,
      );
      await _vault.writePairingJson(jsonEncode(_pairing!.toJson()));
      _publishStatus(
        autoPrintBills: _pairing!.autoPrintBills,
        autoPrintKots: _pairing!.autoPrintKots,
      );
    }
    if (ok) {
      await refreshBootstrap();
    }
    return ok;
  }

  @override
  Future<void> revokeDevice(String deviceId) async {
    final ok = await forwardMutation(
      method: 'POST',
      path: '/api/v1/devices/${Uri.encodeComponent(deviceId)}/revoke',
    );
    if (!ok) {
      throw SyncMutationException(
        _lastMutationError ?? 'Failed to revoke device.',
        statusCode: _lastMutationStatusCode,
      );
    }
    await refreshBootstrap();
  }

  @override
  Future<void> rotateQrKey() async {
    final ok = await forwardMutation(
      method: 'POST',
      path: '/api/v1/security/rotate-qr-key',
    );
    if (!ok) {
      throw SyncMutationException(
        _lastMutationError ?? 'Failed to rotate QR signing key.',
        statusCode: _lastMutationStatusCode,
      );
    }
    await refreshBootstrap();
  }

  @override
  Future<void> revokeAllStaffTokens() async {
    final ok = await forwardMutation(
      method: 'POST',
      path: '/api/v1/security/revoke-all-tokens',
    );
    if (!ok) {
      throw SyncMutationException(
        _lastMutationError ?? 'Failed to revoke staff sessions.',
        statusCode: _lastMutationStatusCode,
      );
    }
  }

  /// Connects to `/ws?since=<seq>` and handles live events, close codes, and pings.
  Future<void> _connectWebSocket() async {
    if (_disposed || _revokedStop || _pairing == null || _accessToken == null) {
      return;
    }
    await _closeWebSocketOnly();

    final validToken = await _ensureValidAccessToken();
    if (!validToken || _accessToken == null || _pairing == null) return;

    final seqStr = await _db.getMetaValue('last_event_seq');
    final sinceSeq = int.tryParse(seqStr ?? '') ??
        _repository.snapshot.cloudStatus.lastEventSeq;
    final wsUri = _buildWsUri(_pairing!.cloudApiBaseUrl, sinceSeq);

    try {
      final channel = await _wsConnector(wsUri, accessToken: _accessToken!);
      _wsChannel = channel;
      _wsSubscription = channel.stream.listen(
        _onWsMessage,
        onError: (_) => _onWsClosed(null),
        onDone: () => _onWsClosed(channel.closeCode),
        cancelOnError: true,
      );
      _heartbeatTimer?.cancel();
      _heartbeatTimer = Timer.periodic(const Duration(seconds: 25), (_) {
        try {
          _wsChannel?.sink.add(jsonEncode({'type': 'PING'}));
        } catch (_) {}
      });
    } catch (_) {
      _onWsClosed(null);
    }
  }

  /// Handles raw WebSocket messages, including empty `FULL_RELOAD` and Auto-Print.
  Future<void> _onWsMessage(dynamic raw) async {
    if (_disposed || raw is! String) return;
    final decoded = CsvJsonUtils.tryDecodeMap(raw);
    if (decoded == null) return;
    final type = (decoded['type'] ?? '').toString();
    if (type == 'PONG' || type == 'PING') return;

    if (type == 'REGISTERED') {
      _reconnectAttempt = 0;
      _publishStatus(
        mode: AppMode.cloudOnline,
        isOnline: true,
        lastSyncAt: DateTime.now().toUtc(),
        clearError: true,
      );
      unawaited(drainOutbox());
      return;
    }

    if (type == 'AUTH_ERROR') {
      return;
    }

    final event = WsEvent.fromJson(decoded);
    if (event.type == WsEventType.fullReload) {
      await refreshBootstrap();
      return;
    }

    await _repository.applyRemoteWsEvent(event);
    await _maybeAutoPrint(event);
  }

  /// Visible for unit testing WebSocket close codes (`4001` / `4003` / network drops).
  @visibleForTesting
  Future<void> handleWsCloseCodeForTest(int? closeCode) =>
      _onWsClosed(closeCode);

  /// Visible for unit testing incoming WebSocket JSON frames (`FULL_RELOAD`, auto-print).
  @visibleForTesting
  Future<void> handleWsMessageForTest(String rawJson) => _onWsMessage(rawJson);

  Future<void> _onWsClosed(int? closeCode) async {
    await _closeWebSocketOnly();
    if (_disposed || _isLoggingOut) return;

    if (closeCode == 4003) {
      _revokedStop = true;
      await _handleRevokedSession(
        reason: 'Your terminal session or device access was revoked.',
      );
      return;
    }

    if (closeCode == 4001) {
      final refreshed = await _ensureValidAccessToken(forceRefresh: true);
      if (refreshed && !_disposed && !_revokedStop) {
        await _connectWebSocket();
      }
      return;
    }

    _publishStatus(
      mode: AppMode.offlineCounter,
      isOnline: false,
    );
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_disposed || _revokedStop || !isPaired || _accessToken == null) return;
    _reconnectTimer?.cancel();
    const backoffSeconds = <int>[2, 4, 8, 15, 30];
    final delaySec =
        backoffSeconds[_reconnectAttempt.clamp(0, backoffSeconds.length - 1)];
    _reconnectAttempt++;
    _reconnectTimer = Timer(Duration(seconds: delaySec), () async {
      if (_disposed || _revokedStop || _accessToken == null) return;
      await _connectWebSocket();
      await drainOutbox();
    });
  }

  Future<void> _handleRevokedSession({required String reason}) async {
    _revokedStop = true;
    _reconnectTimer?.cancel();
    await _closeWebSocketOnly();
    _accessToken = null;
    _refreshToken = null;
    _accessExpiresAt = null;
    await _vault.clearAuthSession();
    if (!_isLoggingOut) {
      _isLoggingOut = true;
      try {
        await _repository.lockSession(reason: 'revoked');
      } finally {
        _isLoggingOut = false;
      }
    }
    _publishStatus(
      mode: AppMode.offlineCounter,
      isOnline: false,
      errorMessage: reason,
    );
  }

  Future<void> _maybeAutoPrint(WsEvent event) async {
    final status = _repository.snapshot.cloudStatus;
    final config = _repository.snapshot.config;
    try {
      if (status.autoPrintKots && event.type == WsEventType.kotCreated) {
        final kot = KotOrder.fromJson(event.payload);
        if (kot.id.isEmpty) return;
        final jobKey = 'kot:${kot.id}';
        if (await _db.hasPrintedJob(jobKey)) return;
        await _db.markPrintedJob(jobKey, 'kot');
        final matchedTable = kot.tableId == null
            ? null
            : _repository.snapshot.tables
                  .where((t) => t.id == kot.tableId)
                  .firstOrNull;
        await _autoPrintKotHandler(kot, matchedTable, config);
      } else if (status.autoPrintBills &&
          event.type == WsEventType.billCreated) {
        final bill = BillModel.fromJson(event.payload);
        if (bill.id.isEmpty) return;
        final jobKey = 'bill:${bill.id}';
        if (await _db.hasPrintedJob(jobKey)) return;
        await _db.markPrintedJob(jobKey, 'bill');
        await _autoPrintBillHandler(bill, config);
      }
    } catch (_) {
      // Auto-print hardware failures must never crash live sync.
    }
  }

  @override
  Future<void> logout() async {
    if (_isLoggingOut) return;
    _isLoggingOut = true;
    try {
      _reconnectTimer?.cancel();
      await _closeWebSocketOnly();
      final pairing = _pairing;
      final token = _accessToken;
      final refresh = _refreshToken;
      _accessToken = null;
      _refreshToken = null;
      _accessExpiresAt = null;
      await _vault.clearAuthSession();

      if (pairing != null && token != null) {
        try {
          await _http
              .post(
                _apiUri(pairing.cloudApiBaseUrl, '/api/v1/auth/logout'),
                headers: {
                  'Authorization': 'Bearer $token',
                  'Content-Type': 'application/json',
                },
                body: jsonEncode({
                  if (refresh != null) 'refresh_token': refresh,
                }),
              )
              .timeout(const Duration(seconds: 4));
        } catch (_) {}
      }

      _publishStatus(
        mode: isPaired ? AppMode.offlineCounter : AppMode.unpaired,
        isOnline: false,
      );
    } finally {
      _isLoggingOut = false;
    }
  }

  Future<void> _closeWebSocketOnly() async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    await _wsSubscription?.cancel();
    _wsSubscription = null;
    try {
      await _wsChannel?.sink.close();
    } catch (_) {}
    _wsChannel = null;
  }

  void _publishStatus({
    AppMode? mode,
    bool? isOnline,
    DateTime? lastSyncAt,
    int? lastEventSeq,
    int? pendingOutboxCount,
    int? conflictCount,
    bool? autoPrintBills,
    bool? autoPrintKots,
    String? errorMessage,
    bool clearError = false,
  }) {
    final pairing = _pairing;
    final current = _repository.snapshot.cloudStatus;
    _repository.setCloudStatus(
      current.copyWith(
        mode: mode ?? (isPaired ? current.mode : AppMode.unpaired),
        isOnline: isOnline,
        isPaired: pairing != null && pairing.restaurantId.isNotEmpty,
        cloudApiBaseUrl: pairing?.cloudApiBaseUrl ?? current.cloudApiBaseUrl,
        restaurantId: pairing?.restaurantId ?? current.restaurantId,
        restaurantSlug: pairing?.restaurantSlug ?? current.restaurantSlug,
        restaurantName: pairing?.restaurantName ?? current.restaurantName,
        deviceId: pairing?.deviceId ?? current.deviceId,
        deviceName: pairing?.deviceName ?? current.deviceName,
        lastSyncAt: lastSyncAt,
        lastEventSeq: lastEventSeq,
        pendingOutboxCount: pendingOutboxCount,
        conflictCount: conflictCount,
        autoPrintBills: autoPrintBills ?? pairing?.autoPrintBills,
        autoPrintKots: autoPrintKots ?? pairing?.autoPrintKots,
        errorMessage: errorMessage,
        clearError: clearError,
      ),
    );
  }

  Map<String, dynamic>? _tryDecodeBody(String raw) {
    if (raw.trim().isEmpty) return null;
    return CsvJsonUtils.tryDecodeMap(raw);
  }

  Future<void> dispose() async {
    _disposed = true;
    _reconnectTimer?.cancel();
    await _closeWebSocketOnly();
    if (_ownsHttpClient) {
      _http.close();
    }
  }
}
