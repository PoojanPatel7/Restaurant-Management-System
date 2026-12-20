import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/utils/utils.dart';
import 'lan_utils.dart';

/// Structured authentication result returned by [LanClientService].
class LanAuthResult {
  const LanAuthResult({
    this.user,
    this.token,
    this.expiresAt,
    required this.statusCode,
    this.errorMessage,
    this.retryAfterSeconds,
  });

  final UserAccount? user;
  final String? token;
  final DateTime? expiresAt;
  final int statusCode;
  final String? errorMessage;
  final int? retryAfterSeconds;

  bool get isSuccess => user != null && token != null && token!.isNotEmpty;
  bool get isRateLimited => statusCode == 429;
}

/// Structured mutation result returned by [LanClientService.sendAuthorizedRequest].
class LanMutationResult {
  const LanMutationResult({
    required this.ok,
    required this.statusCode,
    this.data,
    this.errorMessage,
    this.retryAfterSeconds,
  });

  final bool ok;
  final int statusCode;
  final Map<String, dynamic>? data;
  final String? errorMessage;
  final int? retryAfterSeconds;
}

/// Client-mode authenticated REST + WebSocket sync engine for connected staff terminals.
///
/// Enforces strict local-network URL validation (RFC1918 / loopback / `.local` only),
/// attaches signed Bearer tokens to every protected REST call & WebSocket `REGISTER`,
/// handles HTTP 429 brute-force cooldowns cleanly, and reconnects with backoff.
class LanClientService implements LanSyncDelegate {
  LanClientService({
    required this._repository,
    required this.deviceId,
    this.deviceName = 'Staff Terminal',
    this.deviceRole = 'waiter',
    http.Client? httpClient,
    this.initialBackoff = const Duration(seconds: 1),
    this.maxBackoff = const Duration(seconds: 15),
    this.heartbeatInterval = const Duration(seconds: 15),
    this.requestTimeout = const Duration(seconds: 8),
  }) : _http = httpClient ?? http.Client(),
       _ownsHttpClient = httpClient == null;

  final AppDataRepository _repository;
  final String deviceId;
  String deviceName;
  String deviceRole;
  final http.Client _http;
  final bool _ownsHttpClient;
  final Duration initialBackoff;
  final Duration maxBackoff;
  final Duration heartbeatInterval;
  final Duration requestTimeout;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _wsSub;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;

  String? _hostIp;
  int? _hostPort;
  String _hostAlias = '';
  String? _authToken;
  DateTime? _authTokenExpiresAt;
  DateTime? _connectedAt;
  DateTime? _lastSyncAt;
  LanStatus _status = const LanStatus(mode: AppMode.client);
  bool _isConnected = false;
  bool _isHostReachable = false;
  bool _isConnecting = false;
  bool _manualDisconnect = true;
  bool _disposed = false;
  int _reconnectAttempt = 0;

  int? _lastRetryAfterSeconds;
  String? _lastAuthError;
  int? _lastMutationStatusCode;
  Map<String, dynamic>? _lastMutationResponseBody;
  String? _lastMutationError;
  List<Map<String, dynamic>> _loginStaffDirectory = const [];

  bool get isConnected => _isConnected;
  bool get isHostReachable => _isHostReachable;
  bool get isConnecting => _isConnecting;
  String? get hostIp => _hostIp;
  int? get hostPort => _hostPort;
  String get hostAlias => _hostAlias;
  String? get authToken => _authToken;
  DateTime? get authTokenExpiresAt => _authTokenExpiresAt;
  bool get hasAuthToken => _authToken != null && _authToken!.isNotEmpty;
  DateTime? get connectedAt => _connectedAt;
  int? get lastRetryAfterSeconds => _lastRetryAfterSeconds;
  String? get lastAuthError => _lastAuthError;
  int? get lastMutationStatusCode => _lastMutationStatusCode;
  Map<String, dynamic>? get lastMutationResponseBody =>
      _lastMutationResponseBody;
  String? get lastMutationError => _lastMutationError;
  List<Map<String, dynamic>> get loginStaffDirectory =>
      List.unmodifiable(_loginStaffDirectory);

  String get baseUrl =>
      (_hostIp != null && _hostPort != null) ? 'http://$_hostIp:$_hostPort' : '';
  String get wsUrl =>
      (_hostIp != null && _hostPort != null) ? 'ws://$_hostIp:$_hostPort/ws' : '';

  /// Updates the in-memory Bearer token used for Host API & WebSocket authentication.
  void setAuthToken(String? token, {DateTime? expiresAt}) {
    final clean = token?.trim();
    _authToken = (clean == null || clean.isEmpty) ? null : clean;
    _authTokenExpiresAt = _authToken == null ? null : expiresAt;
  }

  /// Builds request headers with Bearer authorization and terminal identifier.
  Map<String, String> buildAuthHeaders({bool includeContentType = true}) {
    final headers = <String, String>{
      if (includeContentType) 'Content-Type': 'application/json',
      'X-Device-Id': deviceId,
      if (_authToken != null && _authToken!.isNotEmpty)
        'Authorization': 'Bearer $_authToken',
    };
    return headers;
  }

  /// Connects to the Host server after strict private-LAN URL validation.
  ///
  /// - Always probes `/api/v1/health` first.
  /// - When an [authToken] is already present, immediately fetches `/api/v1/bootstrap`
  ///   and opens an authenticated WebSocket stream.
  /// - When not yet signed in, fetches `/api/v1/auth/login-info` (non-sensitive
  ///   staff roster) so the Login screen can authenticate and automatically open WS.
  Future<bool> connect({
    required String host,
    required int port,
    String? name,
    String? role,
    String? alias,
    String? authToken,
  }) async {
    if (_disposed) return false;
    final cleanHost = host.trim();
    if (!PgValidators.isAllowedLanHost(cleanHost) || port < 1 || port > 65535) {
      _updateStatus(
        isOnline: false,
        errorMessage:
            'Blocked host address. Only private LAN IPs (192.168.x.x, 10.x.x.x, 172.16–31.x.x), localhost, or *.local aliases are permitted.',
      );
      return false;
    }

    await _teardownSocket();
    _reconnectTimer?.cancel();
    _reconnectTimer = null;

    _hostIp = cleanHost;
    _hostPort = port;
    _hostAlias = (alias != null && PgValidators.isValidLocalHostname(alias))
        ? alias.trim()
        : '';
    if (name != null && name.trim().isNotEmpty) deviceName = name.trim();
    if (role != null && role.trim().isNotEmpty) deviceRole = role.trim();
    if (authToken != null && authToken.trim().isNotEmpty) {
      _authToken = authToken.trim();
    }
    _manualDisconnect = false;
    _reconnectAttempt = 0;
    _isConnecting = true;
    _isHostReachable = false;

    _updateStatus(isOnline: false, clearError: true);

    final healthOk = await _probeHealth();
    if (!healthOk) {
      _isConnecting = false;
      return false;
    }
    _isHostReachable = true;

    if (!hasAuthToken) {
      await fetchLoginStaffDirectory();
      _isConnecting = false;
      _connectedAt = DateTime.now().toUtc();
      _updateStatus(
        isOnline: true,
        startedAt: _connectedAt,
        clearError: true,
      );
      return true;
    }

    final bootstrapped = await fetchBootstrapAndApply();
    if (!bootstrapped) {
      _isConnecting = false;
      return false;
    }

    final wsOk = await _openWebSocket();
    _isConnecting = false;
    if (!wsOk && !_manualDisconnect && hasAuthToken) {
      _scheduleReconnect();
    }
    return wsOk;
  }

  /// Parses a `PLATEGRID_LAN` QR payload or local URL (anti-SSRF validated) and connects.
  Future<bool> connectFromQr(
    String qrData, {
    String? name,
    String? role,
    String? authToken,
  }) async {
    final endpoint = LanNetworkUtils.parseQrConnectPayload(qrData);
    if (endpoint == null) {
      _updateStatus(
        isOnline: false,
        errorMessage:
            'Invalid or non-local PlateGrid LAN QR code. Public or malformed URLs are blocked.',
      );
      return false;
    }
    return connect(
      host: endpoint.host,
      port: endpoint.port,
      alias: endpoint.alias,
      name: name,
      role: role,
      authToken: authToken,
    );
  }

  /// Fetches non-sensitive staff login info (`/api/v1/auth/login-info`) pre-login.
  Future<List<Map<String, dynamic>>> fetchLoginStaffDirectory() async {
    if (baseUrl.isEmpty) return const [];
    try {
      final response = await _http
          .get(
            Uri.parse('$baseUrl/api/v1/auth/login-info'),
            headers: buildAuthHeaders(includeContentType: false),
          )
          .timeout(requestTimeout);
      if (response.statusCode != 200) return const [];
      final map = CsvJsonUtils.tryDecodeMap(response.body);
      final staffRaw = map?['staff'];
      if (staffRaw is! List) return const [];
      _loginStaffDirectory = staffRaw
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      return loginStaffDirectory;
    } catch (_) {
      return const [];
    }
  }

  /// Fetches `/api/v1/bootstrap` (Bearer-authenticated) and applies snapshot to [AppDataRepository].
  Future<bool> fetchBootstrapAndApply() async {
    if (baseUrl.isEmpty) return false;
    if (!hasAuthToken) {
      _updateStatus(
        isOnline: _isHostReachable,
        errorMessage: 'Staff sign-in is required before syncing restaurant data.',
      );
      return false;
    }
    try {
      final response = await _http
          .get(
            Uri.parse('$baseUrl/api/v1/bootstrap'),
            headers: buildAuthHeaders(includeContentType: false),
          )
          .timeout(requestTimeout);
      if (response.statusCode == 401) {
        _handleUnauthorized();
        return false;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        _updateStatus(
          isOnline: false,
          errorMessage: 'Host sync failed (HTTP ${response.statusCode}).',
        );
        return false;
      }
      final map = CsvJsonUtils.tryDecodeMap(response.body);
      if (map == null) {
        _updateStatus(
          isOnline: false,
          errorMessage: 'Host returned an invalid bootstrap payload.',
        );
        return false;
      }
      await _repository.applyFullSyncState(map);
      _lastSyncAt = DateTime.now().toUtc();
      return true;
    } catch (_) {
      _updateStatus(
        isOnline: false,
        errorMessage: 'Unable to reach LAN Host. Check local Wi-Fi connection.',
      );
      return false;
    }
  }

  /// Authenticates via `/api/v1/auth/pin`, returning full status, token, and 429 cooldown.
  Future<LanAuthResult> authenticatePinDetailed({
    String? username,
    required String pin,
  }) {
    return _authenticateInternal(
      path: '/api/v1/auth/pin',
      body: {
        if (username != null && username.trim().isNotEmpty)
          'username': username.trim(),
        'pin': pin.trim(),
      },
    );
  }

  /// Authenticates via `/api/v1/auth/login`, returning full status, token, and 429 cooldown.
  Future<LanAuthResult> authenticatePasswordDetailed({
    required String username,
    required String password,
  }) {
    return _authenticateInternal(
      path: '/api/v1/auth/login',
      body: {'username': username.trim(), 'password': password},
    );
  }

  /// Authenticates against the Host via `/api/v1/auth/pin` and opens live WS sync.
  Future<UserAccount?> authenticatePin({
    String? username,
    required String pin,
  }) async {
    final res = await authenticatePinDetailed(username: username, pin: pin);
    return res.user;
  }

  /// Authenticates against the Host via `/api/v1/auth/login` and opens live WS sync.
  Future<UserAccount?> authenticatePassword({
    required String username,
    required String password,
  }) async {
    final res = await authenticatePasswordDetailed(
      username: username,
      password: password,
    );
    return res.user;
  }

  /// Revokes the active Bearer token on the Host, clears local credentials, and closes WS.
  Future<void> logout() async {
    final tokenToRevoke = _authToken;
    _authToken = null;
    _authTokenExpiresAt = null;
    _lastAuthError = null;
    _lastRetryAfterSeconds = null;

    if (tokenToRevoke != null &&
        tokenToRevoke.isNotEmpty &&
        baseUrl.isNotEmpty) {
      try {
        await _http
            .post(
              Uri.parse('$baseUrl/api/v1/auth/logout'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $tokenToRevoke',
                'X-Device-Id': deviceId,
              },
            )
            .timeout(const Duration(seconds: 4));
      } catch (_) {
        // Best-effort revocation when offline.
      }
    }

    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _teardownSocket();
    if (!_disposed) {
      _updateStatus(
        isOnline: _isHostReachable && !_manualDisconnect,
        clearError: true,
      );
    }
  }

  /// Cleanly disconnects from the Host, revokes token if active, and halts reconnection.
  Future<void> disconnect({bool notifyRepository = true}) async {
    _manualDisconnect = true;
    _isConnecting = false;
    _isHostReachable = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    if (hasAuthToken) {
      await logout();
    } else {
      await _teardownSocket();
    }
    _connectedAt = null;
    if (notifyRepository && !_disposed) {
      _updateStatus(isOnline: false, clearStartedAt: true, clearError: true);
      _repository.updateConnectedDevices(const []);
    }
  }

  /// Disposes sockets, timers, and owned HTTP client resources.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await disconnect(notifyRepository: false);
    if (_ownsHttpClient) {
      _http.close();
    }
  }

  @override
  Future<void> broadcastEvent(WsEvent event) async {
    // Clients do not broadcast directly; Host relays mutations to authorized terminals.
  }

  /// Sends an authenticated REST request to the Host and returns parsed response metadata.
  Future<LanMutationResult> sendAuthorizedRequest({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async {
    _lastMutationStatusCode = null;
    _lastMutationResponseBody = null;
    _lastMutationError = null;

    if (baseUrl.isEmpty) {
      const err = 'LAN Host endpoint is not configured.';
      _lastMutationError = err;
      return const LanMutationResult(
        ok: false,
        statusCode: 0,
        errorMessage: err,
      );
    }
    if (!hasAuthToken) {
      const err = 'Authentication required. Please sign in again.';
      _lastMutationStatusCode = 401;
      _lastMutationError = err;
      return const LanMutationResult(
        ok: false,
        statusCode: 401,
        errorMessage: err,
      );
    }

    final normalizedPath = LanNetworkUtils.normalizeApiPath(path);
    final uri = Uri.parse('$baseUrl$normalizedPath');
    final headers = buildAuthHeaders(includeContentType: true);
    final encodedBody = body == null ? null : jsonEncode(body);

    try {
      final http.Response response;
      switch (method.toUpperCase()) {
        case 'POST':
          response = await _http
              .post(uri, headers: headers, body: encodedBody)
              .timeout(requestTimeout);
        case 'PUT':
          response = await _http
              .put(uri, headers: headers, body: encodedBody)
              .timeout(requestTimeout);
        case 'DELETE':
          response = await _http
              .delete(uri, headers: headers, body: encodedBody)
              .timeout(requestTimeout);
        default:
          response = await _http
              .get(uri, headers: headers)
              .timeout(requestTimeout);
      }

      final parsed = CsvJsonUtils.tryDecodeMap(response.body);
      final retryAfter = _extractRetryAfterSeconds(response, parsed);
      _lastMutationStatusCode = response.statusCode;
      _lastMutationResponseBody = parsed;

      if (response.statusCode == 401) {
        _handleUnauthorized();
        const err = 'Session expired or revoked. Please sign in again.';
        _lastMutationError = err;
        return LanMutationResult(
          ok: false,
          statusCode: 401,
          data: parsed,
          errorMessage: err,
        );
      }

      final ok = response.statusCode >= 200 && response.statusCode < 300;
      if (!ok) {
        final err =
            parsed?['error']?.toString() ??
            'Host rejected request (HTTP ${response.statusCode}).';
        _lastMutationError = err;
        _updateStatus(
          isOnline: _isConnected || _isHostReachable,
          errorMessage: err,
        );
        return LanMutationResult(
          ok: false,
          statusCode: response.statusCode,
          data: parsed,
          errorMessage: err,
          retryAfterSeconds: retryAfter,
        );
      }

      return LanMutationResult(
        ok: true,
        statusCode: response.statusCode,
        data: parsed,
      );
    } catch (_) {
      const err = 'Lost connection to LAN Host. Check local Wi-Fi.';
      _lastMutationError = err;
      _updateStatus(isOnline: false, errorMessage: err);
      return const LanMutationResult(
        ok: false,
        statusCode: 0,
        errorMessage: err,
      );
    }
  }

  @override
  Future<bool> forwardMutation({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async {
    final result = await sendAuthorizedRequest(
      method: method,
      path: path,
      body: body,
    );
    return result.ok;
  }

  // --- Auth & Health internals ---

  Future<bool> _probeHealth() async {
    if (baseUrl.isEmpty) return false;
    try {
      final response = await _http
          .get(
            Uri.parse('$baseUrl/api/v1/health'),
            headers: buildAuthHeaders(includeContentType: false),
          )
          .timeout(requestTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final parsed = CsvJsonUtils.tryDecodeMap(response.body);
        _updateStatus(
          isOnline: false,
          errorMessage:
              parsed?['error']?.toString() ??
              'Host rejected connection (HTTP ${response.statusCode}).',
        );
        return false;
      }
      final map = CsvJsonUtils.tryDecodeMap(response.body);
      if (map == null || map['ok'] != true) {
        _updateStatus(
          isOnline: false,
          errorMessage: 'Target endpoint is not a valid PlateGrid Host.',
        );
        return false;
      }
      return true;
    } catch (_) {
      _updateStatus(
        isOnline: false,
        errorMessage: 'Unable to reach LAN Host. Verify IP, port, and Wi-Fi.',
      );
      return false;
    }
  }

  Future<LanAuthResult> _authenticateInternal({
    required String path,
    required Map<String, dynamic> body,
  }) async {
    _lastAuthError = null;
    _lastRetryAfterSeconds = null;

    if (baseUrl.isEmpty) {
      const err = 'Not connected to a LAN Host.';
      _lastAuthError = err;
      return const LanAuthResult(statusCode: 0, errorMessage: err);
    }

    try {
      final response = await _http
          .post(
            Uri.parse('$baseUrl$path'),
            headers: {
              'Content-Type': 'application/json',
              'X-Device-Id': deviceId,
            },
            body: jsonEncode(body),
          )
          .timeout(requestTimeout);
      final map = CsvJsonUtils.tryDecodeMap(response.body);
      final retryAfter = _extractRetryAfterSeconds(response, map);

      if (response.statusCode != 200) {
        final err =
            map?['error']?.toString() ??
            (response.statusCode == 429
                ? 'Too many failed attempts. Please wait before retrying.'
                : 'Authentication failed.');
        _lastAuthError = err;
        _lastRetryAfterSeconds = retryAfter;
        return LanAuthResult(
          statusCode: response.statusCode,
          errorMessage: err,
          retryAfterSeconds: retryAfter,
        );
      }

      final userRaw = map?['user'];
      final token = map?['token']?.toString().trim() ?? '';
      if (userRaw is! Map || token.isEmpty) {
        const err = 'Host returned an incomplete authentication response.';
        _lastAuthError = err;
        return const LanAuthResult(statusCode: 500, errorMessage: err);
      }

      final user = UserAccount.fromJson(Map<String, dynamic>.from(userRaw));
      final expiresAt = DateTime.tryParse(
        (map?['expiresAt'] ?? '').toString(),
      );

      setAuthToken(token, expiresAt: expiresAt);
      _repository.setCurrentUser(user);
      deviceRole = user.role.wireValue;
      deviceName = user.displayName;
      _isHostReachable = true;

      await fetchBootstrapAndApply();
      if (_channel == null) {
        await _openWebSocket();
      } else {
        _sendRegisterFrame();
      }

      return LanAuthResult(
        user: user,
        token: token,
        expiresAt: expiresAt,
        statusCode: 200,
      );
    } catch (_) {
      const err = 'Unable to reach LAN Host for sign-in.';
      _lastAuthError = err;
      return const LanAuthResult(statusCode: 0, errorMessage: err);
    }
  }

  int? _extractRetryAfterSeconds(
    http.Response response,
    Map<String, dynamic>? body,
  ) {
    final fromBody = (body?['retryAfterSeconds'] as num?)?.toInt();
    if (fromBody != null && fromBody > 0) return fromBody;
    final header = response.headers['retry-after']?.trim();
    if (header != null) {
      final parsed = int.tryParse(header);
      if (parsed != null && parsed > 0) return parsed;
    }
    return null;
  }

  void _handleUnauthorized() {
    _authToken = null;
    _authTokenExpiresAt = null;
    unawaited(_teardownSocket());
    _repository.setCurrentUser(null);
    _updateStatus(
      isOnline: _isHostReachable,
      errorMessage: 'Staff session expired or revoked. Please sign in again.',
    );
  }

  // --- WebSocket internals ---

  Future<bool> _openWebSocket() async {
    if (_disposed || _manualDisconnect || wsUrl.isEmpty || !hasAuthToken) {
      return false;
    }
    try {
      final channel = WebSocketChannel.connect(Uri.parse(wsUrl));
      await channel.ready.timeout(requestTimeout);
      if (_disposed || _manualDisconnect || !hasAuthToken) {
        await channel.sink.close();
        return false;
      }

      _channel = channel;
      _isConnected = true;
      _connectedAt = DateTime.now().toUtc();
      _reconnectAttempt = 0;

      _updateStatus(
        isOnline: true,
        startedAt: _connectedAt,
        clearError: true,
      );

      _sendRegisterFrame();
      _startHeartbeat();

      _wsSub = channel.stream.listen(
        (dynamic raw) => unawaited(_handleIncomingFrame(raw)),
        onError: (_) => unawaited(_handleSocketClosed()),
        onDone: () => unawaited(_handleSocketClosed()),
        cancelOnError: true,
      );
      return true;
    } catch (_) {
      _isConnected = false;
      _updateStatus(
        isOnline: false,
        errorMessage: 'Live WebSocket sync unavailable. Retrying...',
      );
      return false;
    }
  }

  void _sendRegisterFrame() {
    final channel = _channel;
    final token = _authToken;
    if (channel == null || token == null || token.isEmpty) return;
    try {
      channel.sink.add(
        jsonEncode({
          'type': 'REGISTER',
          'deviceId': deviceId,
          'name': deviceName,
          'role': deviceRole,
          'token': token,
          'timestamp': DateTime.now().toUtc().toIso8601String(),
        }),
      );
    } catch (_) {}
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(heartbeatInterval, (_) {
      final channel = _channel;
      if (channel == null || !_isConnected) return;
      try {
        channel.sink.add(
          jsonEncode({
            'type': 'HEARTBEAT',
            'deviceId': deviceId,
            'timestamp': DateTime.now().toUtc().toIso8601String(),
          }),
        );
      } catch (_) {
        unawaited(_handleSocketClosed());
      }
    });
  }

  Future<void> _handleIncomingFrame(dynamic raw) async {
    if (raw is! String) return;
    final map = CsvJsonUtils.tryDecodeMap(raw);
    if (map == null) return;
    final type = (map['type'] ?? '').toString();
    if (type == 'REGISTERED' || type == 'PONG') return;
    if (type == 'AUTH_ERROR') {
      _handleUnauthorized();
      return;
    }

    final event = WsEvent.fromJson(map);
    if (event.type == WsEventType.fullReload) {
      if (event.payload.containsKey('config') &&
          event.payload.containsKey('tables')) {
        await _repository.applyFullSyncState(event.payload);
      } else {
        await fetchBootstrapAndApply();
      }
      return;
    }
    if (event.type == WsEventType.menuUpdated) {
      await fetchBootstrapAndApply();
      return;
    }
    await _repository.applyRemoteWsEvent(event);
  }

  Future<void> _handleSocketClosed() async {
    await _teardownSocket();
    if (_disposed || _manualDisconnect || !hasAuthToken) return;
    _updateStatus(
      isOnline: false,
      errorMessage: 'Connection lost. Reconnecting to LAN Host...',
    );
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_disposed ||
        _manualDisconnect ||
        !hasAuthToken ||
        _reconnectTimer != null) {
      return;
    }
    final factor = pow(2, _reconnectAttempt.clamp(0, 6)).toInt();
    final delayMs = min(
      initialBackoff.inMilliseconds * factor,
      maxBackoff.inMilliseconds,
    );
    _reconnectAttempt++;

    _reconnectTimer = Timer(Duration(milliseconds: delayMs), () async {
      _reconnectTimer = null;
      if (_disposed || _manualDisconnect || !hasAuthToken) return;
      final ok = await _openWebSocket();
      if (ok) {
        await fetchBootstrapAndApply();
      } else {
        _scheduleReconnect();
      }
    });
  }

  Future<void> _teardownSocket() async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _isConnected = false;

    final sub = _wsSub;
    _wsSub = null;
    if (sub != null) {
      await sub.cancel();
    }

    final channel = _channel;
    _channel = null;
    if (channel != null) {
      try {
        await channel.sink.close();
      } catch (_) {}
    }
  }

  void _updateStatus({
    required bool isOnline,
    DateTime? startedAt,
    bool clearStartedAt = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    _status = _status.copyWith(
      mode: AppMode.client,
      isOnline: isOnline,
      hostIp: _hostIp ?? _status.hostIp,
      port: _hostPort ?? _status.port,
      hostAlias: _hostAlias,
      maskHostIp: _repository.database.config.maskHostIpInUi,
      startedAt: startedAt,
      clearStartedAt: clearStartedAt,
      lastSyncAt: _lastSyncAt,
      errorMessage: errorMessage,
      clearError: clearError,
    );
    _repository.setLanStatus(_status);
  }
}
