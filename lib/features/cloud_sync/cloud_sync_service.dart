import 'dart:async';
import 'dart:collection';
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
  bool _isUploadingToCloud = false;
  DateTime? _suppressAutoPrintUntil;
  final Queue<String> _wsQueue = Queue<String>();
  bool _drainingWsQueue = false;
  final List<DateTime> _recentAutoPrintTimes = <DateTime>[];
  Future<void> _autoPrintTail = Future<void>.value();
  int _pendingAutoPrintCount = 0;
  bool _disposed = false;
  bool _isLoggingOut = false;
  bool _revokedStop = false;
  int _reconnectAttempt = 0;

  static const Duration _autoPrintMaxRecordAge = Duration(minutes: 15);
  static const Duration _autoPrintBurstWindow = Duration(seconds: 15);
  static const int _autoPrintMaxPerWindow = 4;
  static const int _wsFloodCoalesceThreshold = 25;

  bool get _isAutoPrintSuppressed {
    if (_isUploadingToCloud || _drainingOutbox || _disposed) return true;
    final until = _suppressAutoPrintUntil;
    if (until != null && DateTime.now().toUtc().isBefore(until)) return true;
    return false;
  }

  void _suppressAutoPrintFor(Duration duration) {
    final target = DateTime.now().toUtc().add(duration);
    final current = _suppressAutoPrintUntil;
    if (current == null || target.isAfter(current)) {
      _suppressAutoPrintUntil = target;
    }
  }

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
    await BillPrinterService.printBill(bill, config, isAutoPrint: true);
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
      isAutoPrint: true,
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

    // Clear any legacy local-restore pause flag from earlier versions so Cloud Live stays active.
    if ((await _db.getMetaValue('local_restore_hold')) == '1') {
      await _db.setMetaValue('local_restore_hold', '0');
    }

    if (!_disposed &&
        !_revokedStop &&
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
      final resp = await _authenticatedRequestWithTimeout(
        method: 'GET',
        path: '/api/v1/sync/bootstrap',
        timeout: const Duration(seconds: 75),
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

  /// Uploads the complete local/restored POS dataset (config, menu, tables,
  /// sessions, KOTs, bills, expenses, and stock inventory) directly to Cloud.
  ///
  /// Uses the chunked bulk `/api/v1/sync/restore-upload` endpoint when supported,
  /// and automatically falls back to standard REST/outbox endpoints against older
  /// deployed cloud servers so restored data is always uploaded cleanly.
  @override
  Future<CloudUploadResult> uploadLocalDataToCloud({
    void Function(CloudUploadProgress progress)? onProgress,
    bool replaceRemote = false,
  }) async {
    if (_isUploadingToCloud) {
      throw const SyncMutationException(
        'A Cloud upload is already in progress. Please wait for it to finish.',
        statusCode: 409,
      );
    }
    if (!isPaired || _pairing == null) {
      throw const SyncMutationException(
        'Pair this terminal with Dawatos Cloud before uploading data.',
        statusCode: 503,
      );
    }
    final validToken = await _ensureValidAccessToken(forceRefresh: true);
    if (!validToken || _accessToken == null) {
      throw const SyncMutationException(
        'Sign in with an active Cloud session before uploading data.',
        statusCode: 401,
      );
    }

    _isUploadingToCloud = true;
    // Pause live WebSocket & suppress all background auto-print popups during
    // and right after bulk upload so echoed BILL_CREATED/KOT_CREATED events
    // can never trigger print popup storms or SQLite write-thrash crashes.
    _suppressAutoPrintFor(const Duration(minutes: 10));
    _reconnectTimer?.cancel();
    _wsQueue.clear();
    await _closeWebSocketOnly();

    try {
      return await _performUploadLocalDataToCloud(
        onProgress: onProgress,
        replaceRemote: replaceRemote,
      );
    } finally {
      _isUploadingToCloud = false;
      _suppressAutoPrintFor(const Duration(seconds: 25));
      if (!_disposed && !_revokedStop && isPaired && _accessToken != null) {
        unawaited(_connectWebSocket());
      }
    }
  }

  Future<CloudUploadResult> _performUploadLocalDataToCloud({
    void Function(CloudUploadProgress progress)? onProgress,
    bool replaceRemote = false,
  }) async {
    final snap = _repository.snapshot;
    final counts = <String, int>{};
    final skipped = <String, int>{};
    const sessionBatchSize = 400;
    const kotBatchSize = 350;
    const billBatchSize = 300;
    const expenseBatchSize = 400;

    final totalBulkSteps =
        2 +
        (snap.sessions.length / sessionBatchSize).ceil() +
        (snap.kots.length / kotBatchSize).ceil() +
        (snap.bills.length / billBatchSize).ceil() +
        (snap.expenses.length / expenseBatchSize).ceil();
    var step = 0;

    void emit(String stage, String detail, {int? overrideTotal}) {
      onProgress?.call(
        CloudUploadProgress(
          stage: stage,
          completedSteps: step,
          totalSteps: overrideTotal ?? totalBulkSteps,
          detail: detail,
        ),
      );
    }

    emit(
      'Uploading restaurant catalog & stock...',
      '${snap.menuItems.length} dishes · ${snap.tables.length} tables · ${snap.stockItems.length} stock SKUs',
    );

    final catalogResp = await _safeUploadRequest(
      method: 'POST',
      path: '/api/v1/sync/restore-upload',
      timeout: const Duration(seconds: 90),
      body: {
        'phase': 'catalog',
        'replace_remote': replaceRemote,
        'config': snap.config.toJson(),
        'menu': {
          'categories': snap.menuCategories.map((c) => c.toJson()).toList(),
          'items': snap.menuItems.map((i) => i.toJson()).toList(),
        },
        'tables': snap.tables.map((t) => t.toJson()).toList(),
        'stock': {
          'items': snap.stockItems.map((s) => s.toJson()).toList(),
          'movements': snap.stockMovements.map((m) => m.toJson()).toList(),
        },
      },
    );

    if (catalogResp != null &&
        (catalogResp.statusCode == 200 || catalogResp.statusCode == 201)) {
      step++;
      final decodedCat = _tryDecodeBody(catalogResp.body);
      _mergeCounts(counts, decodedCat?['counts']);

      Future<void> uploadChunks<T>(
        String phase,
        String label,
        List<T> list,
        int chunkSize,
        Map<String, dynamic> Function(T) toJson,
      ) async {
        for (var i = 0; i < list.length; i += chunkSize) {
          if (_disposed) return;
          final end = (i + chunkSize < list.length)
              ? i + chunkSize
              : list.length;
          emit(
            'Uploading $label...',
            '$end / ${list.length} records',
          );
          final resp = await _safeUploadRequest(
            method: 'POST',
            path: '/api/v1/sync/restore-upload',
            timeout: const Duration(seconds: 90),
            body: {
              'phase': phase,
              phase: list.sublist(i, end).map(toJson).toList(),
            },
          );
          if (resp == null || resp.statusCode < 200 || resp.statusCode >= 300) {
            final err = _tryDecodeBody(resp?.body ?? '')?['detail']?.toString();
            throw SyncMutationException(
              err ??
                  'Cloud upload failed while uploading $label (HTTP ${resp?.statusCode ?? 0}).',
              statusCode: resp?.statusCode,
            );
          }
          _mergeCounts(counts, _tryDecodeBody(resp.body)?['counts']);
          step++;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      }

      await uploadChunks(
        'sessions',
        'table sessions',
        snap.sessions,
        sessionBatchSize,
        (s) => s.toJson(),
      );
      await uploadChunks(
        'kots',
        'kitchen KOTs',
        snap.kots,
        kotBatchSize,
        (k) => k.toJson(),
      );
      await uploadChunks(
        'bills',
        'bills & invoices',
        snap.bills,
        billBatchSize,
        (b) => b.toJson(),
      );
      await uploadChunks(
        'expenses',
        'expenses',
        snap.expenses,
        expenseBatchSize,
        (e) => e.toJson(),
      );

      emit('Finalizing cloud sync...', 'Updating counters & notifying terminals');
      await _safeUploadRequest(
        method: 'POST',
        path: '/api/v1/sync/restore-upload',
        timeout: const Duration(seconds: 60),
        body: {
          'phase': 'finalize',
          'next_kot_seq': snap.config.nextKotSeq,
          'next_bill_seq': snap.config.nextBillSeq,
        },
      );
      step = totalBulkSteps;
      emit('Upload complete', 'All records synced to Cloud.');

      await _db.setMetaValue('local_restore_hold', '0');
      _publishStatus(
        mode: AppMode.cloudOnline,
        isOnline: true,
        lastSyncAt: DateTime.now().toUtc(),
        clearError: true,
      );
      await refreshBootstrap();

      return CloudUploadResult(
        usedBulkEndpoint: true,
        uploadedCounts: counts,
        skippedCounts: skipped,
        message:
            'Uploaded ${counts['bills'] ?? snap.bills.length} bills, '
            '${counts['menuItems'] ?? snap.menuItems.length} dishes, '
            '${counts['tables'] ?? snap.tables.length} tables, '
            '${counts['expenses'] ?? snap.expenses.length} expenses & '
            '${counts['stockItems'] ?? snap.stockItems.length} stock SKUs to Cloud.',
      );
    }

    // If server explicitly rejected with 401/403/422/400, surface it directly.
    if (catalogResp != null &&
        catalogResp.statusCode != 404 &&
        catalogResp.statusCode != 405 &&
        catalogResp.statusCode != 501) {
      final detail = _tryDecodeBody(catalogResp.body)?['detail']?.toString();
      throw SyncMutationException(
        detail ?? 'Cloud upload failed (HTTP ${catalogResp.statusCode}).',
        statusCode: catalogResp.statusCode,
      );
    }
    if (catalogResp == null) {
      throw const SyncMutationException(
        'Unable to reach Cloud server. Check your internet connection and retry.',
        statusCode: 503,
      );
    }

    // Fallback for older deployed backends without /api/v1/sync/restore-upload:
    // Upload via standard REST & /api/v1/sync/outbox batch endpoints!
    final fallbackSteps =
        1 +
        snap.menuCategories.length +
        snap.menuItems.length +
        snap.tables.length +
        (snap.expenses.length / 20).ceil() +
        (snap.bills.length / 20).ceil();
    step = 0;

    // 1. Restaurant Config
    emit(
      'Uploading restaurant settings...',
      snap.config.name,
      overrideTotal: fallbackSteps,
    );
    final cfgResp = await _safeUploadRequest(
      method: 'PUT',
      path: '/api/v1/config',
      timeout: const Duration(seconds: 45),
      body: {
        'name': snap.config.name,
        'tagline': snap.config.tagline,
        'owner_name': snap.config.ownerName,
        'email': snap.config.email,
        'website': snap.config.website,
        'address': snap.config.address,
        'phone': snap.config.phone,
        'gstin': snap.config.gstin,
        'currency_symbol': snap.config.currencySymbol,
        'gst_enabled_default': snap.config.gstEnabledByDefault,
        'default_gst_percent': snap.config.defaultGstPercent,
        'printer_paper_size': snap.config.printerPaperSize.wireValue,
        'wifi_ssid': snap.config.wifiSsid,
        'bill_footer_note': snap.config.billFooterNote,
      },
    );
    if (cfgResp != null && cfgResp.statusCode >= 200 && cfgResp.statusCode < 300) {
      counts['config'] = 1;
    }
    step++;

    // 2. Menu Categories
    final catIdMap = <String, String>{};
    var catUploaded = 0;
    for (final cat in snap.menuCategories) {
      if (_disposed) break;
      emit(
        'Uploading menu categories...',
        '${catUploaded + 1} / ${snap.menuCategories.length}',
        overrideTotal: fallbackSteps,
      );
      final validId = _isUuid(cat.id) ? cat.id : null;
      final r = await _safeUploadRequest(
        method: 'POST',
        path: '/api/v1/menu/categories',
        timeout: const Duration(seconds: 45),
        body: {
          if (validId != null) 'id': validId,
          'name': cat.name,
          'sort_order': cat.sortOrder,
          'is_active': cat.isActive,
        },
      );
      final d = r != null ? _tryDecodeBody(r.body) : null;
      final serverId = d?['id']?.toString() ?? '';
      if (r != null &&
          r.statusCode >= 200 &&
          r.statusCode < 300 &&
          serverId.isNotEmpty) {
        catIdMap[cat.id] = serverId;
        catUploaded++;
      } else {
        skipped['categories'] = (skipped['categories'] ?? 0) + 1;
      }
      step++;
    }
    counts['categories'] = catUploaded;

    // 3. Menu Items
    final itemIdMap = <String, String>{};
    var itemUploaded = 0;
    for (final item in snap.menuItems) {
      if (_disposed) break;
      emit(
        'Uploading menu items...',
        '${itemUploaded + 1} / ${snap.menuItems.length}',
        overrideTotal: fallbackSteps,
      );
      final mappedCatId = catIdMap[item.categoryId] ?? item.categoryId;
      if (!_isUuid(mappedCatId)) {
        skipped['menuItems'] = (skipped['menuItems'] ?? 0) + 1;
        step++;
        continue;
      }
      final validId = _isUuid(item.id) ? item.id : null;
      final r = await _safeUploadRequest(
        method: 'POST',
        path: '/api/v1/menu/items',
        timeout: const Duration(seconds: 45),
        body: {
          if (validId != null) 'id': validId,
          'category_id': mappedCatId,
          'name': item.name,
          'description': item.description,
          'price': item.price,
          'gst_percent': item.gstPercent,
          'dietary_type': item.dietaryType.wireValue,
          'variants': item.variants.map((v) => v.toJson()).toList(),
          'add_ons': item.addOns.map((a) => a.toJson()).toList(),
          'is_available': item.isAvailable,
          'sku': item.sku,
          'prep_time_minutes': item.prepTimeMinutes,
          'sort_order': item.sortOrder,
          'is_best_seller': item.isBestSeller,
        },
      );
      final d = r != null ? _tryDecodeBody(r.body) : null;
      final serverId = d?['id']?.toString() ?? '';
      if (r != null &&
          r.statusCode >= 200 &&
          r.statusCode < 300 &&
          serverId.isNotEmpty) {
        itemIdMap[item.id] = serverId;
        itemUploaded++;
      } else {
        skipped['menuItems'] = (skipped['menuItems'] ?? 0) + 1;
      }
      step++;
    }
    counts['menuItems'] = itemUploaded;

    // 4. Tables
    var tablesUploaded = 0;
    for (final tbl in snap.tables) {
      if (_disposed) break;
      emit(
        'Uploading floor tables...',
        '${tablesUploaded + 1} / ${snap.tables.length}',
        overrideTotal: fallbackSteps,
      );
      final validId = _isUuid(tbl.id) ? tbl.id : null;
      final r = await _safeUploadRequest(
        method: 'POST',
        path: '/api/v1/tables',
        timeout: const Duration(seconds: 45),
        body: {
          if (validId != null) 'id': validId,
          'code': tbl.code,
          'name': tbl.name,
          'zone': tbl.zone,
          'capacity': tbl.capacity,
          if (tbl.shape != null) 'shape': tbl.shape!.wireValue,
          if (tbl.layoutX != null) 'layout_x': tbl.layoutX,
          if (tbl.layoutY != null) 'layout_y': tbl.layoutY,
          'layout_rotation_deg': tbl.layoutRotationDeg,
          'qr_headline': tbl.qrHeadline,
          'qr_accent_color_hex': tbl.qrAccentColorHex,
        },
      );
      if (r != null && r.statusCode >= 200 && r.statusCode < 300) {
        tablesUploaded++;
      } else {
        skipped['tables'] = (skipped['tables'] ?? 0) + 1;
      }
      step++;
    }
    counts['tables'] = tablesUploaded;

    // 5. Expenses via outbox batches of 20 (deterministic UUIDv5 idempotency)
    var expUploaded = 0;
    for (var i = 0; i < snap.expenses.length; i += 20) {
      if (_disposed) break;
      final end = (i + 20 < snap.expenses.length) ? i + 20 : snap.expenses.length;
      emit(
        'Uploading expenses...',
        '$end / ${snap.expenses.length}',
        overrideTotal: fallbackSteps,
      );
      final batch = snap.expenses.sublist(i, end);
      final r = await _safeUploadRequest(
        method: 'POST',
        path: '/api/v1/sync/outbox',
        timeout: const Duration(seconds: 60),
        body: {
          'items': [
            for (final exp in batch)
              {
                'idempotency_key': _isUuid(exp.idempotencyKey ?? '')
                    ? exp.idempotencyKey
                    : (_isUuid(exp.id)
                          ? exp.id
                          : _uuid.v5(
                              Namespace.url.value,
                              'dawatos:upload:expense:${exp.id}',
                            )),
                'entity': 'expense',
                'op': 'create',
                'payload': {
                  'title': exp.title,
                  'category': exp.category,
                  'amount': exp.amount,
                  'payment_mode': exp.paymentMode.wireValue,
                  'notes': exp.notes,
                  'expense_date': exp.date.toUtc().toIso8601String(),
                },
              },
          ],
        },
      );
      if (r != null && r.statusCode == 200) {
        final results = _tryDecodeBody(r.body)?['results'];
        if (results is List) {
          for (final res in results.whereType<Map>()) {
            final st = (res['status'] ?? '').toString();
            if (st == 'synced' || st == 'duplicate') expUploaded++;
          }
        }
      }
      step++;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    counts['expenses'] = expUploaded;

    // 6. Bills via outbox batches of 20 (deterministic UUIDv5 idempotency)
    var billsUploaded = 0;
    var billSeq = 1;
    for (var i = 0; i < snap.bills.length; i += 20) {
      if (_disposed) break;
      final end = (i + 20 < snap.bills.length) ? i + 20 : snap.bills.length;
      emit(
        'Uploading bills...',
        '$end / ${snap.bills.length}',
        overrideTotal: fallbackSteps,
      );
      final batch = snap.bills.sublist(i, end);
      final outboxItems = <Map<String, dynamic>>[];
      for (final b in batch) {
        final dt = b.createdAt.toUtc();
        final dayTag =
            '${dt.year.toString().padLeft(4, '0')}${dt.month.toString().padLeft(2, '0')}${dt.day.toString().padLeft(2, '0')}';
        final rawNum = b.billNumber.trim();
        final offNum = rawNum.startsWith('OFF-')
            ? rawNum
            : 'OFF-$dayTag-${(billSeq++).toString().padLeft(4, '0')}';
        final mappedLines = [
          for (final line in b.items)
            {
              'menu_item_id':
                  itemIdMap[line.menuItemId] ??
                  (_isUuid(line.menuItemId)
                      ? line.menuItemId
                      : 'custom-${line.menuItemId}'),
              'name': line.name,
              'unit_price': line.unitPrice,
              'gst_percent': line.gstPercent,
              'dietary_type': line.dietaryType.wireValue,
              if (line.variantName != null) 'variant_name': line.variantName,
              'add_ons': line.addOns.map((a) => a.toJson()).toList(),
              'qty': line.qty,
              'notes': line.notes,
            },
        ];
        outboxItems.add({
          'idempotency_key': _isUuid(b.idempotencyKey ?? '')
              ? b.idempotencyKey
              : (_isUuid(b.id)
                    ? b.id
                    : _uuid.v5(
                        Namespace.url.value,
                        'dawatos:upload:bill:${b.id}',
                      )),
          'entity': 'bill',
          'op': 'create',
          'payload': {
            'bill_number': offNum,
            'order_type': b.orderType.wireValue,
            'items': mappedLines,
            'gst_enabled': b.gstEnabled,
            'discount_type': b.discountType.wireValue,
            'discount_value': b.discountValue,
            'payment_mode': b.paymentMode.wireValue,
            'cash_received': b.cashReceived > 0 ? b.cashReceived : b.grandTotal,
            'split_cash': b.paymentBreakdown['cash'] ?? 0,
            'split_upi': b.paymentBreakdown['upi'] ?? 0,
            'split_card': b.paymentBreakdown['card'] ?? 0,
            'customer_name': b.customerName,
            'customer_phone': b.customerPhone,
            'notes': b.notes,
            'created_at': b.createdAt.toUtc().toIso8601String(),
          },
        });
      }
      final r = await _safeUploadRequest(
        method: 'POST',
        path: '/api/v1/sync/outbox',
        timeout: const Duration(seconds: 60),
        body: {'items': outboxItems},
      );
      if (r != null && r.statusCode == 200) {
        final results = _tryDecodeBody(r.body)?['results'];
        if (results is List) {
          for (final res in results.whereType<Map>()) {
            final st = (res['status'] ?? '').toString();
            if (st == 'synced' || st == 'duplicate') {
              billsUploaded++;
            } else {
              skipped['bills'] = (skipped['bills'] ?? 0) + 1;
            }
          }
        }
      }
      step++;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    counts['bills'] = billsUploaded;

    // Fast-forward event cursor before reconnecting WebSocket so the server
    // does NOT replay all uploaded outbox events back into this terminal.
    emit(
      'Finalizing cloud sync...',
      'Advancing event cursor & refreshing cloud state',
      overrideTotal: fallbackSteps,
    );
    await _advanceEventCursorSilently();
    await _db.setMetaValue('local_restore_hold', '0');
    _publishStatus(
      mode: AppMode.cloudOnline,
      isOnline: true,
      lastSyncAt: DateTime.now().toUtc(),
      clearError: true,
    );

    return CloudUploadResult(
      usedBulkEndpoint: false,
      uploadedCounts: counts,
      skippedCounts: skipped,
      message:
          'Uploaded $catUploaded categories, $itemUploaded dishes, '
          '$tablesUploaded tables, $expUploaded expenses & $billsUploaded bills to Cloud.',
    );
  }

  Future<http.Response?> _safeUploadRequest({
    required String method,
    required String path,
    Map<String, dynamic>? body,
    required Duration timeout,
  }) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final resp = await _authenticatedRequestWithTimeout(
          method: method,
          path: path,
          body: body,
          timeout: timeout,
        );
        if (resp != null && resp.statusCode < 500) return resp;
        if (attempt == 1) return resp;
      } catch (_) {
        if (attempt == 1) return null;
      }
      await Future<void>.delayed(const Duration(milliseconds: 600));
    }
    return null;
  }

  /// Fast-forwards `last_event_seq` to the server's current head after bulk
  /// upload so WebSocket reconnection never replays hundreds of uploaded records.
  Future<void> _advanceEventCursorSilently() async {
    try {
      await refreshBootstrap();
      return;
    } catch (_) {}
    try {
      final resp = await _authenticatedRequestWithTimeout(
        method: 'GET',
        path: '/api/v1/sync/events?since=0',
        timeout: const Duration(seconds: 30),
      );
      if (resp != null && resp.statusCode == 200) {
        final latest = _tryDecodeBody(resp.body)?['latest_event_seq'];
        if (latest is num) {
          await _db.setMetaValue('last_event_seq', latest.toInt().toString());
          _publishStatus(lastEventSeq: latest.toInt());
        }
      }
    } catch (_) {}
  }

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  bool _isUuid(String value) => _uuidPattern.hasMatch(value.trim());

  void _mergeCounts(Map<String, int> target, Object? raw) {
    if (raw is! Map) return;
    for (final entry in raw.entries) {
      final k = entry.key.toString();
      final v = (entry.value as num?)?.toInt() ?? 0;
      target[k] = (target[k] ?? 0) + v;
    }
  }

  Future<http.Response?> _authenticatedRequestWithTimeout({
    required String method,
    required String path,
    Map<String, dynamic>? body,
    required Duration timeout,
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
        'POST' => _http
            .post(uri, headers: headers, body: encodedBody)
            .timeout(timeout),
        'PUT' => _http
            .put(uri, headers: headers, body: encodedBody)
            .timeout(timeout),
        _ => _http.get(uri, headers: headers).timeout(timeout),
      };
    }

    var resp = await sendOnce(_accessToken!);
    if (resp.statusCode == 401) {
      final refreshed = await _ensureValidAccessToken(forceRefresh: true);
      if (refreshed && _accessToken != null) {
        resp = await sendOnce(_accessToken!);
      }
    }
    return resp;
  }

  /// Manually triggers delta/outbox sync or full bootstrap if online.
  Future<void> syncNow() async {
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
        _enqueueWsMessage,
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

  /// Enqueues raw WebSocket messages for strict sequential processing and
  /// coalesces burst/replay floods (>25 queued frames) into one clean bootstrap
  /// so bulk syncs can never thrash SQLite or spawn print popup storms.
  void _enqueueWsMessage(dynamic raw) {
    if (_disposed || _isUploadingToCloud || raw is! String) return;
    _wsQueue.addLast(raw);
    if (!_drainingWsQueue) {
      unawaited(_drainWsQueue());
    }
  }

  Future<void> _drainWsQueue() async {
    if (_drainingWsQueue) return;
    _drainingWsQueue = true;
    try {
      while (_wsQueue.isNotEmpty && !_disposed && !_isUploadingToCloud) {
        if (_wsQueue.length > _wsFloodCoalesceThreshold) {
          _wsQueue.clear();
          _suppressAutoPrintFor(const Duration(seconds: 20));
          await refreshBootstrap();
          break;
        }
        final next = _wsQueue.removeFirst();
        try {
          await _onWsMessage(next);
        } catch (_) {
          // Malformed or transient WS frame must never crash live sync.
        }
      }
    } finally {
      _drainingWsQueue = false;
      if (_wsQueue.isNotEmpty && !_disposed && !_isUploadingToCloud) {
        unawaited(_drainWsQueue());
      }
    }
  }

  /// Handles raw WebSocket messages, including empty `FULL_RELOAD` and Auto-Print.
  Future<void> _onWsMessage(dynamic raw) async {
    if (_disposed || _isUploadingToCloud || raw is! String) return;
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
      _suppressAutoPrintFor(const Duration(seconds: 10));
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
    if (_isAutoPrintSuppressed) return;
    final status = _repository.snapshot.cloudStatus;
    if (!status.autoPrintKots && !status.autoPrintBills) return;
    if (event.payload['is_backfill'] == true ||
        event.payload['isBackfill'] == true) {
      return;
    }

    final nowUtc = DateTime.now().toUtc();
    _recentAutoPrintTimes.removeWhere(
      (t) => nowUtc.difference(t) > _autoPrintBurstWindow,
    );
    if (_recentAutoPrintTimes.length >= _autoPrintMaxPerWindow ||
        _pendingAutoPrintCount >= 3) {
      // Circuit breaker: a rapid burst of bills/KOTs (e.g. server replay)
      // must never trigger a print popup storm.
      _suppressAutoPrintFor(const Duration(seconds: 20));
      return;
    }

    final config = _repository.snapshot.config;
    if (status.autoPrintKots && event.type == WsEventType.kotCreated) {
      final kot = KotOrder.fromJson(event.payload);
      if (kot.id.isEmpty) return;
      final origin = (event.payload['origin_mode'] ?? '').toString();
      if (origin == 'restore_upload' || origin == 'offline_outbox') return;
      if (nowUtc.difference(kot.createdAt.toUtc()).abs() >
          _autoPrintMaxRecordAge) {
        return;
      }
      final jobKey = 'kot:${kot.id}';
      if (await _db.hasPrintedJob(jobKey)) return;
      await _db.markPrintedJob(jobKey, 'kot');
      _recentAutoPrintTimes.add(nowUtc);
      final matchedTable = kot.tableId == null
          ? null
          : _repository.snapshot.tables
                .where((t) => t.id == kot.tableId)
                .firstOrNull;
      await _runSerializedAutoPrint(
        () => _autoPrintKotHandler(kot, matchedTable, config),
      );
    } else if (status.autoPrintBills &&
        event.type == WsEventType.billCreated) {
      final bill = BillModel.fromJson(event.payload);
      if (bill.id.isEmpty) return;
      if (bill.isOfflineSeries ||
          bill.originMode == 'offline_outbox' ||
          bill.originMode == 'restore_upload') {
        return;
      }
      if (nowUtc.difference(bill.createdAt.toUtc()).abs() >
          _autoPrintMaxRecordAge) {
        return;
      }
      final jobKey = 'bill:${bill.id}';
      if (await _db.hasPrintedJob(jobKey)) return;
      await _db.markPrintedJob(jobKey, 'bill');
      _recentAutoPrintTimes.add(nowUtc);
      await _runSerializedAutoPrint(() => _autoPrintBillHandler(bill, config));
    }
  }

  Future<void> _runSerializedAutoPrint(Future<void> Function() task) {
    _pendingAutoPrintCount++;
    final next = _autoPrintTail.then((_) async {
      try {
        if (!_disposed && !_isUploadingToCloud) {
          await task();
        }
      } catch (_) {
        // Auto-print hardware failures must never crash live sync.
      } finally {
        _pendingAutoPrintCount = (_pendingAutoPrintCount - 1).clamp(0, 999);
      }
    });
    _autoPrintTail = next;
    return next;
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
