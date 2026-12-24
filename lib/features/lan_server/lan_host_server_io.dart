import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/storage/json_database.dart';
import '../../core/utils/utils.dart';
import 'lan_utils.dart';

class _PayloadTooLargeException implements Exception {
  const _PayloadTooLargeException();
}

class _WsClientConnection {
  _WsClientConnection({
    required this.connectionId,
    required this.channel,
    required this.remoteIp,
    required this.userAgent,
    required this.upgradeCookieTableSig,
    required this.device,
  });

  final String connectionId;
  final WebSocketChannel channel;
  final String remoteIp;
  final String userAgent;
  final String? upgradeCookieTableSig;
  LanDevice device;

  bool isAuthenticated = false;
  bool isCustomer = false;
  String? authJti;
  String? userId;
  UserRole? userRole;
  String? customerTableId;
  String? customerSessionId;
  Timer? handshakeTimer;
}

class _AuthFailureBucket {
  final List<DateTime> failures = [];
  DateTime? lockedUntil;
  int lockoutCount = 0;
}

/// Embedded local-Wi-Fi HTTP REST + WebSocket Host Server for PlateGrid Local.
///
/// Enforces private-LAN / same-subnet IP lock, anti-DNS-rebinding Host validation,
/// strict HTTP security headers, HMAC-signed table QR URLs, IP/device-bound rotating
/// customer sessions, Bearer token authentication with server-side RBAC, brute-force
/// lockout, and role/session-scoped WebSocket broadcasts — 100% offline.
class LanHostServer implements LanSyncDelegate {
  LanHostServer({
    required JsonDatabase database,
    this._repository,
    CustomerWebAppRegistry? customerWebRegistry,
    this.hostDeviceId = 'host',
    this.heartbeatTimeout = const Duration(seconds: 90),
    this.heartbeatCheckInterval = const Duration(seconds: 30),
    this.authMaxFailures = 5,
    this.authFailureWindow = const Duration(minutes: 5),
    this.authLockoutBase = const Duration(seconds: 60),
    this.wsHandshakeTimeout = const Duration(seconds: 10),
    this.tokenTtl = const Duration(hours: 8),
  }) : _db = database,
       _customerWebRegistry = customerWebRegistry ?? CustomerWebAppRegistry() {
    _backupScheduler = AutoBackupScheduler(
      database: _db,
      onSnapshotCreated: _handleAutoBackupCreated,
    );
  }

  static const Uuid _uuid = Uuid();
  static const int _maxPublicBodyBytes = 64 * 1024;
  static const int _maxStaffBodyBytes = 2 * 1024 * 1024;
  static const int _maxTableBodyBytes = 4 * 1024 * 1024;
  static const int _maxWsFrameBytes = 64 * 1024;
  static const int _maxWsTotalConnections = 64;
  static const int _maxWsPerIpConnections = 16;

  final JsonDatabase _db;
  final AppDataRepository? _repository;
  final CustomerWebAppRegistry _customerWebRegistry;
  final String hostDeviceId;
  final Duration heartbeatTimeout;
  final Duration heartbeatCheckInterval;
  final int authMaxFailures;
  final Duration authFailureWindow;
  final Duration authLockoutBase;
  final Duration wsHandshakeTimeout;
  final Duration tokenTtl;

  late final AutoBackupScheduler _backupScheduler;

  HttpServer? _server;
  Timer? _heartbeatTimer;
  DateTime? _startedAt;
  String _lanIp = '127.0.0.1';
  String _ssid = '';
  int _port = 8080;
  Set<String> _localAllowedIpv4s = {'127.0.0.1'};
  String _bearerSigningKey = SecurityUtils.generateSecretKey();

  final Map<String, _WsClientConnection> _allWsConnections = {};
  final Map<String, StaffTokenSessionInfo> _activeStaffTokens = {};
  final Set<String> _revokedJtis = {};
  final Map<String, DateTime> _userRevokedBefore = {};
  DateTime? _globalRevokedBefore;

  final Map<String, _AuthFailureBucket> _authFailures = {};
  final Map<String, List<DateTime>> _rateBuckets = {};
  final Map<String, DateTime> _securityLogThrottle = {};

  bool get isRunning => _server != null;
  int get port => _server?.port ?? _port;
  String get lanIp => _lanIp;
  String get ssid => _ssid;
  DateTime? get startedAt => _startedAt;
  String get baseUrl => 'http://$_lanIp:$port';
  String get wsUrl => 'ws://$_lanIp:$port/ws';
  AutoBackupScheduler get backupScheduler => _backupScheduler;

  /// Active authenticated staff Bearer token sessions.
  List<StaffTokenSessionInfo> get activeStaffSessions {
    _pruneExpiredTokens();
    final list = _activeStaffTokens.values.toList()
      ..sort((a, b) => b.issuedAt.compareTo(a.issuedAt));
    return List.unmodifiable(list);
  }

  /// Persisted banned IP blocklist from `config.json`.
  List<String> get bannedIps => List.unmodifiable(_db.config.bannedIps);

  /// Returns active authenticated staff devices including this Host terminal.
  List<LanDevice> get connectedDevices {
    final now = DateTime.now().toUtc();
    final hostEntry = LanDevice(
      deviceId: hostDeviceId,
      name: _db.config.hostDeviceName,
      role: 'host',
      ip: _lanIp,
      connectedAt: _startedAt ?? now,
      lastHeartbeat: now,
      isHost: true,
    );
    final staffClients = _allWsConnections.values
        .where((c) => c.isAuthenticated && !c.isCustomer)
        .map((c) => c.device);
    return List.unmodifiable([hostEntry, ...staffClients]);
  }

  /// Authenticated non-host staff WebSocket client count.
  int get connectedClientCount => _allWsConnections.values
      .where((c) => c.isAuthenticated && !c.isCustomer)
      .length;

  /// Current telemetry snapshot.
  LanStatus get status => LanStatus(
    mode: AppMode.host,
    isOnline: isRunning,
    hostIp: _lanIp,
    port: port,
    ssid: _ssid,
    hostAlias: _db.config.hostAlias,
    maskHostIp: _db.config.maskHostIpInUi,
    startedAt: _startedAt,
    connectedClientCount: connectedClientCount,
    lastSyncAt: isRunning ? DateTime.now().toUtc() : null,
  );

  /// Builds the signed ordering URL for [table] using active host & security config.
  String signTableUrl(TableModel table) =>
      LanNetworkUtils.buildSignedTableOrderUrl(
        host: _lanIp,
        port: port,
        table: table,
        config: _db.config,
      );

  /// Starts the embedded HTTP + WebSocket server on [bindAddress]:[port].
  Future<LanStatus> start({
    int? port,
    String bindAddress = '0.0.0.0',
    String? advertisedIp,
    String? wifiSsid,
  }) async {
    if (_server != null) return status;

    await _ensureSigningSecretPersisted();
    _bearerSigningKey = SecurityUtils.generateSecretKey();
    _activeStaffTokens.clear();
    _revokedJtis.clear();
    _userRevokedBefore.clear();
    _globalRevokedBefore = null;
    _authFailures.clear();
    _rateBuckets.clear();

    final targetPort = port ?? _db.config.lanPort;
    final netInfo = await LanNetworkUtils.detectLocalNetwork(
      fallbackSsid: _db.config.wifiSsid,
    );
    _lanIp = (advertisedIp != null && advertisedIp.trim().isNotEmpty)
        ? PgValidators.normalizeIp(advertisedIp)
        : netInfo.ip;
    _ssid = (wifiSsid != null) ? wifiSsid.trim() : netInfo.ssid;
    _localAllowedIpv4s = {
      '127.0.0.1',
      _lanIp,
      ...netInfo.allIpv4s.map(PgValidators.normalizeIp),
    };

    final handler = const Pipeline()
        .addMiddleware(_errorMiddleware())
        .addMiddleware(_securityHeadersMiddleware())
        .addMiddleware(_networkGuardMiddleware())
        .addHandler(_buildRouter().call);

    final server = await shelf_io.serve(
      handler,
      bindAddress,
      targetPort,
      poweredByHeader: null,
    );
    server.serverHeader = null;
    server.autoCompress = true;

    _server = server;
    _port = server.port;
    _startedAt = DateTime.now().toUtc();

    _backupScheduler.configure(_db.config.autoBackupIntervalMinutes);
    _startHeartbeatMonitor();

    await _appendLog(
      category: AuditCategory.lanServer,
      action: 'LAN_SERVER_STARTED',
      message:
          'LAN Host started on port $_port (subnet lock: ${_db.config.enableSubnetLock ? 'ON' : 'OFF'}, signed QRs: ${_db.config.requireSignedQrUrls ? 'ON' : 'OFF'}).',
      metadata: {
        'port': _port,
        'ssid': _ssid,
        'subnetLock': _db.config.enableSubnetLock,
        'signedQrUrls': _db.config.requireSignedQrUrls,
        if (_db.config.hostAlias.isNotEmpty) 'hostAlias': _db.config.hostAlias,
      },
    );

    _pushTelemetryToRepository();
    return status;
  }

  /// Gracefully shuts down all WebSocket connections and the HTTP server.
  Future<void> stop() async {
    _backupScheduler.stop();
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;

    final activeConnections = _allWsConnections.values.toList();
    _allWsConnections.clear();
    for (final conn in activeConnections) {
      conn.handshakeTimer?.cancel();
      try {
        await conn.channel.sink.close(1000, 'Host server shutting down');
      } catch (_) {}
    }
    _activeStaffTokens.clear();

    final server = _server;
    _server = null;
    _startedAt = null;
    if (server != null) {
      await server.close(force: true);
      await _appendLog(
        category: AuditCategory.lanServer,
        action: 'LAN_SERVER_STOPPED',
        message: 'LAN Host server stopped.',
        metadata: {'port': _port},
      );
    }

    _pushTelemetryToRepository();
  }

  /// Updates the active auto-backup interval without restarting the server.
  void refreshAutoBackupSchedule(int intervalMinutes) {
    if (!isRunning) return;
    _backupScheduler.configure(intervalMinutes);
  }

  /// Forcibly disconnects a connected WebSocket client by its `deviceId`.
  Future<bool> disconnectDevice(String deviceId) async {
    if (deviceId == hostDeviceId) return false;
    final matching = _allWsConnections.values
        .where((c) => !c.isCustomer && c.device.deviceId == deviceId)
        .toList();
    if (matching.isEmpty) return false;

    for (final conn in matching) {
      conn.handshakeTimer?.cancel();
      _allWsConnections.remove(conn.connectionId);
      try {
        await conn.channel.sink.close(4000, 'Disconnected by administrator');
      } catch (_) {}
    }

    await _appendLog(
      category: AuditCategory.lanServer,
      severity: AuditSeverity.warning,
      action: 'DEVICE_DISCONNECTED',
      message:
          'Admin disconnected device ${matching.first.device.name} ($deviceId).',
      metadata: {'deviceId': deviceId, 'ip': matching.first.device.ip},
    );

    await _broadcastDeviceList();
    return true;
  }

  /// Revokes a single staff Bearer session (`jti`) and closes any linked WS socket.
  Future<bool> revokeStaffSession(String jti) async {
    final clean = jti.trim();
    if (clean.isEmpty) return false;
    final existing = _activeStaffTokens.remove(clean);
    _revokedJtis.add(clean);

    final matchingWs = _allWsConnections.values
        .where((c) => c.authJti == clean)
        .toList();
    for (final conn in matchingWs) {
      conn.handshakeTimer?.cancel();
      _allWsConnections.remove(conn.connectionId);
      try {
        await conn.channel.sink.close(4003, 'Session revoked');
      } catch (_) {}
    }

    if (existing != null || matchingWs.isNotEmpty) {
      await _appendLog(
        category: AuditCategory.auth,
        severity: AuditSeverity.warning,
        action: 'STAFF_SESSION_REVOKED',
        message: existing != null
            ? 'Revoked LAN session for ${existing.displayName} (${existing.role}).'
            : 'Revoked LAN staff session.',
        metadata: {'userId': existing?.userId ?? 'unknown'},
      );
      await _broadcastDeviceList();
      return true;
    }
    return false;
  }

  /// Immediately revokes ALL active staff Bearer tokens and drops all staff WS sockets.
  Future<int> revokeAllStaffTokens({String reason = 'Revoked by admin'}) async {
    final count = _activeStaffTokens.length;
    _activeStaffTokens.clear();
    _globalRevokedBefore = DateTime.now().toUtc();

    final staffSockets = _allWsConnections.values
        .where((c) => !c.isCustomer)
        .toList();
    for (final conn in staffSockets) {
      conn.handshakeTimer?.cancel();
      _allWsConnections.remove(conn.connectionId);
      try {
        await conn.channel.sink.close(4003, 'All staff sessions revoked');
      } catch (_) {}
    }

    await _appendLog(
      category: AuditCategory.auth,
      severity: AuditSeverity.critical,
      action: 'TOKENS_REVOKED',
      message: 'Revoked all active LAN staff tokens ($count): $reason',
      metadata: {'revokedCount': count, 'reason': reason},
    );
    await _broadcastDeviceList();
    return count;
  }

  /// Bans a client IP address persistently, revoking its sessions and closing its sockets.
  Future<bool> banIp(String ip, {String reason = 'Blocked by admin'}) async {
    final normalized = PgValidators.normalizeIp(ip);
    if (normalized.isEmpty || PgValidators.isLoopbackIp(normalized)) {
      return false;
    }
    final existing = _db.config.bannedIps.map(PgValidators.normalizeIp).toSet();
    if (!existing.add(normalized)) {
      return false;
    }

    final nextConfig = _db.config.copyWith(
      bannedIps: existing.toList()..sort(),
      updatedAt: DateTime.now().toUtc(),
    );
    await _db.saveConfig(nextConfig);

    // Revoke active staff tokens from this IP
    final jtisToRevoke = _activeStaffTokens.values
        .where((s) => PgValidators.normalizeIp(s.ip) == normalized)
        .map((s) => s.jti)
        .toList();
    for (final jti in jtisToRevoke) {
      _activeStaffTokens.remove(jti);
      _revokedJtis.add(jti);
    }

    // Close all WS connections from this IP
    final sockets = _allWsConnections.values
        .where((c) => PgValidators.normalizeIp(c.remoteIp) == normalized)
        .toList();
    for (final conn in sockets) {
      conn.handshakeTimer?.cancel();
      _allWsConnections.remove(conn.connectionId);
      try {
        await conn.channel.sink.close(4003, 'IP address banned');
      } catch (_) {}
    }

    await _appendLog(
      category: AuditCategory.lanServer,
      severity: AuditSeverity.critical,
      action: 'IP_BANNED',
      message: 'Banned IP $normalized from LAN Host: $reason',
      metadata: {'ip': normalized, 'reason': reason},
    );
    await _syncAndBroadcast(
      WsEventType.configUpdated,
      nextConfig.toPublicJson(),
    );
    await _broadcastDeviceList();
    return true;
  }

  /// Removes an IP address from the persistent ban list.
  Future<bool> unbanIp(String ip) async {
    final normalized = PgValidators.normalizeIp(ip);
    final current = _db.config.bannedIps.map(PgValidators.normalizeIp).toList();
    if (!current.contains(normalized)) return false;

    final nextList = current.where((e) => e != normalized).toList();
    final nextConfig = _db.config.copyWith(
      bannedIps: nextList,
      updatedAt: DateTime.now().toUtc(),
    );
    await _db.saveConfig(nextConfig);

    await _appendLog(
      category: AuditCategory.lanServer,
      severity: AuditSeverity.info,
      action: 'IP_UNBANNED',
      message: 'Removed IP $normalized from LAN blocklist.',
      metadata: {'ip': normalized},
    );
    await _syncAndBroadcast(
      WsEventType.configUpdated,
      nextConfig.toPublicJson(),
    );
    return true;
  }

  /// Rotates `qrSigningSecret` and increments `qrKeyVersion`, invalidating all old table QRs.
  Future<RestaurantConfig> rotateQrSigningKey() async {
    final nextConfig = _db.config.copyWith(
      qrSigningSecret: SecurityUtils.generateSecretKey(),
      qrKeyVersion: _db.config.qrKeyVersion + 1,
      updatedAt: DateTime.now().toUtc(),
    );
    await _db.saveConfig(nextConfig);
    await _appendLog(
      category: AuditCategory.lanServer,
      severity: AuditSeverity.warning,
      action: 'QR_KEY_ROTATED',
      message:
          'Rotated Table QR HMAC signing key to v${nextConfig.qrKeyVersion}. Previously printed table QRs must be reprinted.',
      metadata: {'qrKeyVersion': nextConfig.qrKeyVersion},
    );
    await _syncAndBroadcast(
      WsEventType.configUpdated,
      nextConfig.toPublicJson(),
    );
    return nextConfig;
  }

  @override
  Future<void> broadcastEvent(WsEvent event) async {
    if (_allWsConnections.isEmpty) return;
    final deadIds = <String>[];
    var removedStaff = false;

    for (final entry in _allWsConnections.entries) {
      final conn = entry.value;
      if (!conn.isAuthenticated) continue;
      final scoped = _scopeEventForConnection(conn, event);
      if (scoped == null) continue;
      try {
        conn.channel.sink.add(jsonEncode(scoped.toJson()));
      } catch (_) {
        deadIds.add(entry.key);
        if (!conn.isCustomer) removedStaff = true;
      }
    }

    if (deadIds.isNotEmpty) {
      for (final id in deadIds) {
        final c = _allWsConnections.remove(id);
        c?.handshakeTimer?.cancel();
      }
      if (removedStaff) {
        await _broadcastDeviceList();
      }
    }
  }

  @override
  Future<bool> forwardMutation({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async {
    return false;
  }

  // --- Router & Middleware ---

  Router _buildRouter() {
    final router = Router();

    // WebSocket Hub (authenticated staff + scoped table/session customer)
    router.get('/ws', _handleWebSocketUpgrade);

    // Health (minimal unauthenticated; rich when Bearer-authenticated) & Pre-Login Directory
    router.get('/api/v1/health', _handleHealth);
    router.get('/api/v1/auth/login-info', _handleAuthLoginInfo);

    // Auth
    router.post('/api/v1/auth/pin', _handleAuthPin);
    router.post('/api/v1/auth/login', _handleAuthLogin);
    router.post('/api/v1/auth/logout', _handleAuthLogout);
    router.get('/api/v1/auth/sessions', _handleGetStaffSessions);
    router.delete('/api/v1/auth/sessions/<jti>', _handleRevokeStaffSession);

    // Security Controls (Admin / LAN Manager)
    router.get('/api/v1/security/status', _handleGetSecurityStatus);
    router.post('/api/v1/security/ban-ip', _handleBanIp);
    router.delete('/api/v1/security/ban-ip/<ip>', _handleUnbanIp);
    router.post('/api/v1/security/rotate-qr-key', _handleRotateQrKey);
    router.post('/api/v1/security/revoke-all-tokens', _handleRevokeAllTokens);

    // Bootstrap (Bearer required)
    router.get('/api/v1/bootstrap', _handleBootstrap);

    // Config
    router.get('/api/v1/config', _handleGetConfig);
    router.put('/api/v1/config', _handlePutConfig);

    // Menu Categories (registered BEFORE /api/v1/menu/<id>)
    router.get('/api/v1/menu/categories', _handleGetCategories);
    router.post('/api/v1/menu/categories', _handleUpsertCategory);
    router.put('/api/v1/menu/categories/<id>', _handleUpdateCategory);
    router.delete('/api/v1/menu/categories/<id>', _handleDeleteCategory);

    // Menu Items
    router.get('/api/v1/menu', _handleGetMenu);
    router.post('/api/v1/menu', _handleUpsertMenuItem);
    router.put('/api/v1/menu/<id>', _handleUpdateMenuItem);
    router.delete('/api/v1/menu/<id>', _handleDeleteMenuItem);

    // Tables
    router.get('/api/v1/tables', _handleGetTables);
    router.post('/api/v1/tables', _handleUpsertTable);
    router.put('/api/v1/tables/<id>', _handleUpdateTable);
    router.delete('/api/v1/tables/<id>', _handleDeleteTable);

    // Accounts (sanitized public projections only)
    router.get('/api/v1/accounts', _handleGetAccounts);
    router.post('/api/v1/accounts', _handleUpsertAccount);
    router.put('/api/v1/accounts/<id>', _handleUpdateAccount);
    router.delete('/api/v1/accounts/<id>', _handleDeleteAccount);

    // Bills
    router.get('/api/v1/bills', _handleGetBills);
    router.post('/api/v1/bills', _handleCreateBill);
    router.post('/api/v1/bills/<id>/void', _handleVoidBill);
    router.put('/api/v1/bills/<id>', _handleUpdateBill);
    router.delete('/api/v1/bills/<id>', _handleDeleteBill);

    // KOTs (specific item/lifecycle routes BEFORE /<id>)
    router.get('/api/v1/kots', _handleGetKots);
    router.post('/api/v1/kots', _handleCreateKot);
    router.post('/api/v1/kots/<id>/items/<itemIndex>/ready', _handleToggleKotItemReady);
    router.post('/api/v1/kots/<id>/items/<itemIndex>/serve', _handleToggleKotItemServed);
    router.post('/api/v1/kots/<id>/serve-ready', _handleServeReadyKotItems);
    router.post('/api/v1/kots/<id>/status', _handleUpdateKotStatus);
    router.put('/api/v1/kots/<id>', _handleUpdateKot);

    // Sessions (specific lifecycle routes BEFORE /<sessionId>)
    router.get('/api/v1/sessions', _handleGetSessions);
    router.post('/api/v1/sessions', _handleUpsertSession);
    router.post(
      '/api/v1/sessions/<sessionId>/waiter-verify',
      _handleWaiterVerifySession,
    );
    router.post('/api/v1/sessions/<sessionId>/close', _handleCloseSession);
    router.get('/api/v1/sessions/<sessionId>', _handleGetSessionById);
    router.put('/api/v1/sessions/<sessionId>', _handleUpdateSession);

    // Expenses
    router.get('/api/v1/expenses', _handleGetExpenses);
    router.post('/api/v1/expenses', _handleUpsertExpense);
    router.put('/api/v1/expenses/<id>', _handleUpdateExpense);
    router.delete('/api/v1/expenses/<id>', _handleDeleteExpense);

    // Audit Logs
    router.get('/api/v1/logs', _handleGetLogs);
    router.post('/api/v1/logs', _handlePostLog);

    // Devices
    router.get('/api/v1/devices', _handleGetDevices);
    router.delete('/api/v1/devices/<deviceId>', _handleDeleteDevice);

    // Customer Public & Self-Order Lifecycle
    router.get('/api/v1/public/table/<tableId>', _handlePublicTable);
    router.post('/api/v1/public/session/draft', _handlePublicCreateDraft);
    router.post(
      '/api/v1/public/session/<sessionId>/self-order',
      _handlePublicSelfOrder,
    );
    router.get(
      '/api/v1/public/session/<sessionId>',
      _handlePublicGetSession,
    );

    // Offline Customer QR Web App hooks
    router.get('/order/assets/<path|.*>', _handleOrderAsset);
    router.get('/order/<tableId>', _handleOrderPage);

    return router;
  }

  Middleware _errorMiddleware() {
    return (Handler inner) {
      return (Request request) async {
        try {
          return await inner(request);
        } on HijackException {
          rethrow;
        } on _PayloadTooLargeException {
          return _jsonResponse(413, {
            'error': 'Request payload exceeds maximum allowed size.',
          });
        } on FormatException {
          return _jsonResponse(400, {'error': 'Malformed JSON payload.'});
        } catch (_) {
          // Never leak raw Dart exceptions, socket addresses, or filesystem paths.
          return _jsonResponse(500, {'error': 'Internal server error.'});
        }
      };
    };
  }

  Middleware _securityHeadersMiddleware() {
    return (Handler inner) {
      return (Request request) async {
        final origin = request.headers['origin']?.trim();
        final originAllowed =
            origin != null && origin.isNotEmpty && _isAllowedOrigin(origin);

        if (request.method == 'OPTIONS') {
          if (origin != null && origin.isNotEmpty && !originAllowed) {
            return _jsonResponse(403, {'error': 'Cross-origin request blocked.'});
          }
          return Response(
            204,
            headers: _buildSecurityHeaders(
              requestPath: '/${request.url.path}',
              allowedOrigin: originAllowed ? origin : null,
            ),
          );
        }

        final response = await inner(request);
        if (response.statusCode == 101) return response;

        final headers = _buildSecurityHeaders(
          requestPath: '/${request.url.path}',
          allowedOrigin: originAllowed ? origin : null,
          existingCacheControl: response.headers['cache-control'],
        );
        return response.change(headers: headers);
      };
    };
  }

  Map<String, String> _buildSecurityHeaders({
    required String requestPath,
    String? allowedOrigin,
    String? existingCacheControl,
  }) {
    final isApi = requestPath.startsWith('/api/');
    final isAsset = requestPath.startsWith('/order/assets/');
    final csp = isApi || isAsset
        ? "default-src 'none'; frame-ancestors 'none'"
        : "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; connect-src 'self' ws: wss:; base-uri 'none'; form-action 'self'; frame-ancestors 'none'";

    return <String, String>{
      'Referrer-Policy': 'no-referrer',
      'X-Content-Type-Options': 'nosniff',
      'X-Frame-Options': 'DENY',
      'Permissions-Policy':
          'camera=(), microphone=(), geolocation=(), payment=()',
      'Cross-Origin-Resource-Policy': 'same-origin',
      'Content-Security-Policy': csp,
      if (isApi) ...{
        'Cache-Control': 'no-store, no-cache, must-revalidate',
        'Pragma': 'no-cache',
      } else if (!isAsset && existingCacheControl == null) ...{
        'Cache-Control': 'no-store',
      },
      if (allowedOrigin != null) ...{
        'Access-Control-Allow-Origin': allowedOrigin,
        'Vary': 'Origin',
        'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
        'Access-Control-Allow-Headers':
            'Content-Type, Authorization, X-Device-Id, X-Session-Token, X-Table-Sig, X-Client-Fp',
      },
    };
  }

  Middleware _networkGuardMiddleware() {
    return (Handler inner) {
      return (Request request) async {
        final remoteIp = _extractSocketRemoteIp(request);
        if (remoteIp.isEmpty) {
          return _jsonResponse(403, {'error': 'Client address unavailable.'});
        }

        // 1. Persistent IP ban list (loopback cannot be banned).
        if (!PgValidators.isLoopbackIp(remoteIp) &&
            _db.config.bannedIps.any(
              (b) => PgValidators.normalizeIp(b) == remoteIp,
            )) {
          return _jsonResponse(403, {
            'error': 'Access denied from this network address.',
          });
        }

        // 2. Private-LAN & same-/24 subnet lock (actual TCP socket ONLY; never trusts X-Forwarded-For).
        if (_db.config.enableSubnetLock && !PgValidators.isLoopbackIp(remoteIp)) {
          final isPrivate = PgValidators.isPrivateLanIpv4(remoteIp);
          final sameSubnet =
              PgValidators.isLoopbackIp(_lanIp) ||
              PgValidators.isSameSubnet24(_lanIp, remoteIp);
          if (!isPrivate || !sameSubnet) {
            unawaited(
              _appendThrottledSecurityLog(
                key: 'subnet::$remoteIp',
                action: 'SECURITY_SUBNET_BLOCKED',
                message:
                    'Blocked connection from unauthorized IP $remoteIp outside local restaurant subnet.',
                metadata: {'ip': remoteIp},
              ),
            );
            return _jsonResponse(403, {
              'error': 'Access restricted to local restaurant Wi-Fi subnet.',
            });
          }
        }

        // 3. Anti-DNS-Rebinding Host header validation.
        final hostHeader = request.headers['host']?.trim() ?? '';
        if (!_isValidHostHeader(hostHeader)) {
          unawaited(
            _appendThrottledSecurityLog(
              key: 'host::$remoteIp::$hostHeader',
              action: 'SECURITY_HOST_REJECTED',
              message:
                  'Rejected request with disallowed Host header from $remoteIp.',
              metadata: {'ip': remoteIp},
            ),
          );
          return _jsonResponse(403, {'error': 'Invalid Host header.'});
        }

        // 4. Cross-origin Origin check (block cross-site LAN pivoting on mutating & WS routes).
        final origin = request.headers['origin']?.trim();
        if (origin != null && origin.isNotEmpty && !_isAllowedOrigin(origin)) {
          final method = request.method.toUpperCase();
          final path = '/${request.url.path}';
          if (method != 'GET' && method != 'HEAD' || path == '/ws') {
            return _jsonResponse(403, {
              'error': 'Cross-origin request blocked.',
            });
          }
        }

        // 5. Sliding-window rate limiting per actual socket IP.
        final path = '/${request.url.path}';
        if (path == '/api/v1/public/session/draft' &&
            request.method.toUpperCase() == 'POST') {
          final retryAfter = _checkRateLimit(
            'draft::$remoteIp',
            maxRequests: 15,
            window: const Duration(minutes: 1),
          );
          if (retryAfter != null) {
            return _rateLimitResponse(retryAfter);
          }
        } else if (path.startsWith('/api/v1/public/') ||
            path.startsWith('/order/')) {
          final retryAfter = _checkRateLimit(
            'pub::$remoteIp',
            maxRequests: 120,
            window: const Duration(minutes: 1),
          );
          if (retryAfter != null) {
            return _rateLimitResponse(retryAfter);
          }
        } else if (path.startsWith('/api/')) {
          final retryAfter = _checkRateLimit(
            'api::$remoteIp',
            maxRequests: 360,
            window: const Duration(minutes: 1),
          );
          if (retryAfter != null) {
            return _rateLimitResponse(retryAfter);
          }
        }

        return inner(request);
      };
    };
  }

  String _extractSocketRemoteIp(Request request) {
    final connInfo =
        request.context['shelf.io.connection_info'] as HttpConnectionInfo?;
    final raw = connInfo?.remoteAddress.address ?? '';
    return PgValidators.normalizeIp(raw);
  }

  Set<String> _allowedHostNames() {
    final hosts = <String>{
      '127.0.0.1',
      'localhost',
      '::1',
      _lanIp.toLowerCase(),
      ..._localAllowedIpv4s.map((e) => e.toLowerCase()),
    };
    final alias = _db.config.hostAlias.trim().toLowerCase();
    if (alias.isNotEmpty && PgValidators.isValidLocalHostname(alias)) {
      hosts.add(alias);
    }
    return hosts;
  }

  bool _isValidHostHeader(String rawHostHeader) {
    if (rawHostHeader.isEmpty ||
        rawHostHeader.length > 260 ||
        rawHostHeader.contains('@') ||
        rawHostHeader.contains('/') ||
        rawHostHeader.contains('\\') ||
        rawHostHeader.contains(',') ||
        rawHostHeader.contains(' ')) {
      return false;
    }

    String host;
    int? parsedPort;
    if (rawHostHeader.startsWith('[')) {
      final endBracket = rawHostHeader.indexOf(']');
      if (endBracket <= 1) return false;
      host = rawHostHeader.substring(1, endBracket).toLowerCase();
      final rest = rawHostHeader.substring(endBracket + 1);
      if (rest.isNotEmpty) {
        if (!rest.startsWith(':')) return false;
        parsedPort = int.tryParse(rest.substring(1));
        if (parsedPort == null) return false;
      }
    } else {
      final colonIdx = rawHostHeader.lastIndexOf(':');
      if (colonIdx > 0) {
        host = rawHostHeader.substring(0, colonIdx).toLowerCase();
        parsedPort = int.tryParse(rawHostHeader.substring(colonIdx + 1));
        if (parsedPort == null) return false;
      } else {
        host = rawHostHeader.toLowerCase();
      }
    }

    if (parsedPort != null && parsedPort != port) {
      return false;
    }
    return _allowedHostNames().contains(host);
  }

  bool _isAllowedOrigin(String origin) {
    final uri = Uri.tryParse(origin);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) return false;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return false;
    if (uri.userInfo.isNotEmpty) return false;
    final effectivePort = uri.hasPort ? uri.port : (scheme == 'https' ? 443 : 80);
    if (effectivePort != port) return false;
    return _allowedHostNames().contains(uri.host.toLowerCase());
  }

  int? _checkRateLimit(
    String key, {
    required int maxRequests,
    required Duration window,
  }) {
    final now = DateTime.now().toUtc();
    final cutoff = now.subtract(window);
    final bucket = _rateBuckets.putIfAbsent(key, () => <DateTime>[]);
    bucket.removeWhere((t) => t.isBefore(cutoff));
    if (bucket.length >= maxRequests) {
      final oldest = bucket.first;
      final secs = window.inSeconds - now.difference(oldest).inSeconds;
      return secs < 1 ? 1 : secs;
    }
    bucket.add(now);
    return null;
  }

  Response _rateLimitResponse(int retryAfterSeconds, {String? message}) {
    return Response(
      429,
      body: jsonEncode({
        'error':
            message ??
            'Too many requests. Please wait ${retryAfterSeconds}s and try again.',
        'retryAfterSeconds': retryAfterSeconds,
      }),
      headers: {
        'Content-Type': 'application/json; charset=utf-8',
        'Retry-After': retryAfterSeconds.toString(),
      },
    );
  }

  Future<void> _appendThrottledSecurityLog({
    required String key,
    required String action,
    required String message,
    AuditSeverity severity = AuditSeverity.warning,
    Map<String, dynamic> metadata = const {},
  }) async {
    final now = DateTime.now().toUtc();
    final last = _securityLogThrottle[key];
    if (last != null && now.difference(last) < const Duration(seconds: 30)) {
      return;
    }
    _securityLogThrottle[key] = now;
    await _appendLog(
      category: AuditCategory.lanServer,
      severity: severity,
      action: action,
      message: message,
      metadata: metadata,
    );
  }

  // --- WebSocket Handler ---

  FutureOr<Response> _handleWebSocketUpgrade(Request request) {
    final remoteIp = _extractSocketRemoteIp(request);
    if (_allWsConnections.length >= _maxWsTotalConnections) {
      return _jsonResponse(503, {'error': 'WebSocket connection limit reached.'});
    }
    final perIp = _allWsConnections.values
        .where((c) => c.remoteIp == remoteIp)
        .length;
    if (perIp >= _maxWsPerIpConnections) {
      return _jsonResponse(429, {'error': 'Too many active connections from this device.'});
    }

    final upgradeAuth = _authenticateBearer(request);
    final upgradeCookieSig = _extractCookie(request, 'pg_tbl_sig');
    final userAgent = request.headers['user-agent'] ?? '';

    final wsHandler = webSocketHandler((
      WebSocketChannel channel,
      String? protocol,
    ) {
      final connectionId = _uuid.v4();
      final now = DateTime.now().toUtc();
      final device = LanDevice(
        deviceId: 'client-${connectionId.substring(0, 8)}',
        name: upgradeAuth?.user.displayName ?? 'LAN Terminal',
        role: upgradeAuth?.user.role.wireValue ?? 'pending',
        ip: remoteIp,
        connectedAt: now,
        lastHeartbeat: now,
      );
      final conn = _WsClientConnection(
        connectionId: connectionId,
        channel: channel,
        remoteIp: remoteIp,
        userAgent: userAgent,
        upgradeCookieTableSig: upgradeCookieSig,
        device: device,
      );

      if (upgradeAuth != null) {
        conn.isAuthenticated = true;
        conn.isCustomer = false;
        conn.authJti = upgradeAuth.jti;
        conn.userId = upgradeAuth.user.id;
        conn.userRole = upgradeAuth.user.role;
      } else {
        conn.handshakeTimer = Timer(wsHandshakeTimeout, () {
          if (!conn.isAuthenticated) {
            _allWsConnections.remove(connectionId);
            try {
              channel.sink.add(
                jsonEncode({
                  'type': 'AUTH_ERROR',
                  'error': 'Authentication handshake timeout.',
                }),
              );
              unawaited(channel.sink.close(4008, 'Authentication timeout'));
            } catch (_) {}
          }
        });
      }

      _allWsConnections[connectionId] = conn;
      if (conn.isAuthenticated && !conn.isCustomer) {
        unawaited(_broadcastDeviceList());
      }

      channel.stream.listen(
        (dynamic message) => unawaited(_handleWsClientMessage(conn, message)),
        onDone: () => unawaited(_handleWsDisconnect(conn)),
        onError: (_) => unawaited(_handleWsDisconnect(conn)),
        cancelOnError: true,
      );
    });

    return wsHandler(request);
  }

  Future<void> _handleWsClientMessage(
    _WsClientConnection conn,
    dynamic rawMessage,
  ) async {
    if (rawMessage is! String) return;
    if (utf8.encode(rawMessage).length > _maxWsFrameBytes) {
      try {
        await conn.channel.sink.close(1009, 'Message too large');
      } catch (_) {}
      return;
    }

    final data = CsvJsonUtils.tryDecodeMap(rawMessage);
    if (data == null) return;
    final type = (data['type'] ?? '').toString().toUpperCase();
    final now = DateTime.now().toUtc();

    switch (type) {
      case 'REGISTER':
        final requestedRole = (data['role'] ?? '').toString().trim().toLowerCase();
        final requestedId = data['deviceId']?.toString().trim();
        final requestedName = data['name']?.toString().trim();

        if (requestedRole == 'customer') {
          await _registerCustomerWs(conn, data, now);
          return;
        }

        // Staff registration requires a valid Bearer token (from REGISTER frame or upgrade header).
        final frameToken = (data['token'] ?? '').toString().trim();
        ({UserAccount user, String jti})? verified;
        if (frameToken.isNotEmpty) {
          verified = _verifyBearerTokenString(frameToken);
        } else if (conn.isAuthenticated &&
            !conn.isCustomer &&
            conn.authJti != null) {
          verified = _verifyActiveJti(conn.authJti!);
        }

        if (verified == null) {
          try {
            conn.channel.sink.add(
              jsonEncode({
                'type': 'AUTH_ERROR',
                'error': 'Valid staff Bearer token is required for WebSocket sync.',
              }),
            );
            await conn.channel.sink.close(4003, 'Unauthorized');
          } catch (_) {}
          _allWsConnections.remove(conn.connectionId);
          return;
        }

        conn.handshakeTimer?.cancel();
        conn.handshakeTimer = null;
        conn.isAuthenticated = true;
        conn.isCustomer = false;
        conn.authJti = verified.jti;
        conn.userId = verified.user.id;
        conn.userRole = verified.user.role;
        conn.device = conn.device.copyWith(
          deviceId: (requestedId != null && requestedId.isNotEmpty)
              ? requestedId
              : conn.device.deviceId,
          name: (requestedName != null && requestedName.isNotEmpty)
              ? requestedName
              : verified.user.displayName,
          role: verified.user.role.wireValue,
          lastHeartbeat: now,
        );

        await _appendLog(
          category: AuditCategory.lanServer,
          action: 'DEVICE_CONNECTED',
          message:
              '${conn.device.name} (${conn.device.role}) joined over authenticated LAN WS.',
          user: verified.user,
          metadata: {
            'deviceId': conn.device.deviceId,
            'role': conn.device.role,
            'ip': conn.device.ip,
          },
        );
        await _broadcastDeviceList();
        try {
          conn.channel.sink.add(
            jsonEncode({
              'type': 'REGISTERED',
              'deviceId': conn.device.deviceId,
              'role': conn.device.role,
              'timestamp': now.toIso8601String(),
            }),
          );
        } catch (_) {}

      case 'HEARTBEAT':
      case 'PING':
        if (!conn.isAuthenticated) return;
        conn.device = conn.device.copyWith(lastHeartbeat: now);
        try {
          conn.channel.sink.add(
            jsonEncode({
              'type': 'PONG',
              'timestamp': now.toIso8601String(),
            }),
          );
        } catch (_) {}
      default:
        break;
    }
  }

  Future<void> _registerCustomerWs(
    _WsClientConnection conn,
    Map<String, dynamic> data,
    DateTime now,
  ) async {
    final tableRef = (data['tableId'] ?? data['tableCode'] ?? '')
        .toString()
        .trim();
    final table = tableRef.isNotEmpty ? _findTable(tableRef) : null;
    if (table == null) {
      try {
        conn.channel.sink.add(
          jsonEncode({
            'type': 'AUTH_ERROR',
            'error': 'Valid tableId is required for customer WebSocket.',
          }),
        );
        await conn.channel.sink.close(4003, 'Invalid table');
      } catch (_) {}
      _allWsConnections.remove(conn.connectionId);
      return;
    }

    final sigFromFrame = (data['tableSig'] ?? data['sig'] ?? '').toString().trim();
    final sigFromCookie = _extractTableSigFromCookieValue(
      conn.upgradeCookieTableSig,
      table.id,
    );
    final effectiveSig = sigFromFrame.isNotEmpty ? sigFromFrame : sigFromCookie;

    if (_db.config.requireSignedQrUrls &&
        !SecurityUtils.verifyTableQr(
          secret: _db.config.qrSigningSecret,
          tableId: table.id,
          keyVersion: _db.config.qrKeyVersion,
          signature: effectiveSig,
        )) {
      try {
        conn.channel.sink.add(
          jsonEncode({
            'type': 'AUTH_ERROR',
            'error': 'Invalid table QR signature.',
          }),
        );
        await conn.channel.sink.close(4003, 'Invalid table signature');
      } catch (_) {}
      _allWsConnections.remove(conn.connectionId);
      return;
    }

    String? verifiedSessionId;
    final reqSessionId = (data['sessionId'] ?? '').toString().trim();
    final reqSessionToken =
        (data['sessionToken'] ?? data['token'] ?? '').toString().trim();
    final clientFp = (data['clientFp'] ?? '').toString().trim();

    if (reqSessionId.isNotEmpty && reqSessionToken.isNotEmpty) {
      final session = _db.sessions
          .where((s) => s.sessionId == reqSessionId && s.tableId == table.id)
          .firstOrNull;
      if (session != null &&
          session.isOpen &&
          _matchesCustomerBindingRaw(
            session: session,
            remoteIp: conn.remoteIp,
            clientFp: clientFp,
            userAgent: conn.userAgent,
          ) &&
          (_isValidSessionToken(session, reqSessionToken) ||
              (session.previousToken != null &&
                  SecurityUtils.constantTimeEquals(
                    session.previousToken!,
                    reqSessionToken,
                  )))) {
        verifiedSessionId = session.sessionId;
      }
    }

    conn.handshakeTimer?.cancel();
    conn.handshakeTimer = null;
    conn.isAuthenticated = true;
    conn.isCustomer = true;
    conn.customerTableId = table.id;
    conn.customerSessionId = verifiedSessionId;
    conn.device = conn.device.copyWith(
      role: 'customer',
      name: 'Table ${table.code} Guest',
      lastHeartbeat: now,
    );

    try {
      conn.channel.sink.add(
        jsonEncode({
          'type': 'REGISTERED',
          'role': 'customer',
          'tableId': table.id,
          'sessionId': verifiedSessionId,
          'timestamp': now.toIso8601String(),
        }),
      );
    } catch (_) {}
  }

  WsEvent? _scopeEventForConnection(_WsClientConnection conn, WsEvent event) {
    if (conn.isCustomer) {
      if (event.type == WsEventType.menuUpdated) {
        return WsEvent(
          type: WsEventType.menuUpdated,
          payload: const {'refreshed': true},
          timestamp: event.timestamp,
          originDeviceId: hostDeviceId,
        );
      }
      final mySid = conn.customerSessionId;
      if (mySid == null || mySid.isEmpty) return null;

      if (event.type == WsEventType.sessionVerified ||
          event.type == WsEventType.sessionClosed) {
        if (event.payload['sessionId']?.toString() != mySid) return null;
        return WsEvent(
          type: event.type,
          payload: {
            'sessionId': event.payload['sessionId'],
            'tableId': event.payload['tableId'],
            'tableCode': event.payload['tableCode'],
            'status': event.payload['status'],
            'verifiedAt': event.payload['verifiedAt'],
            'closedAt': event.payload['closedAt'],
          },
          timestamp: event.timestamp,
          originDeviceId: hostDeviceId,
        );
      }

      if (event.type == WsEventType.kotCreated ||
          event.type == WsEventType.kotUpdated) {
        if (event.payload['sessionId']?.toString() != mySid) return null;
        return WsEvent(
          type: event.type,
          payload: {
            'id': event.payload['id'],
            'kotNumber': event.payload['kotNumber'],
            'sessionId': event.payload['sessionId'],
            'status': event.payload['status'],
            'source': event.payload['source'],
            'items': event.payload['items'],
            'notes': event.payload['notes'],
            'createdAt': event.payload['createdAt'],
            'updatedAt': event.payload['updatedAt'],
          },
          timestamp: event.timestamp,
          originDeviceId: hostDeviceId,
        );
      }
      return null;
    }

    // Authenticated Staff WS scoping
    final account = conn.userId == null
        ? null
        : _db.accounts.where((a) => a.id == conn.userId && a.isActive).firstOrNull;
    if (account == null) return null;

    final isAdmin = account.role == UserRole.admin;
    final perms = account.permissions;

    switch (event.type) {
      case WsEventType.logAdded:
        if (!isAdmin &&
            !perms.canAccessReports &&
            !perms.canManageLanAndBackups) {
          return null;
        }
        final meta = event.payload['metadata'];
        return WsEvent(
          type: event.type,
          payload: {
            ...event.payload,
            if (meta is Map)
              'metadata': SecurityUtils.redactSensitiveMap(
                Map<String, dynamic>.from(meta),
              ),
          },
          timestamp: event.timestamp,
          originDeviceId: event.originDeviceId,
        );
      case WsEventType.expenseUpdated:
        if (!isAdmin && !perms.canAccessReports) return null;
        return event;
      case WsEventType.billCreated:
        if (!isAdmin &&
            !perms.canMakeDirectBill &&
            !perms.canCloseSession &&
            !perms.canAccessReports) {
          return null;
        }
        return event;
      case WsEventType.deviceListUpdated:
        if (!isAdmin &&
            !perms.canManageLanAndBackups &&
            account.role != UserRole.manager) {
          return null;
        }
        return event;
      case WsEventType.configUpdated:
        return WsEvent(
          type: event.type,
          payload: _db.config.toPublicJson(
            includeAdminFields: isAdmin || perms.canManageLanAndBackups,
          ),
          timestamp: event.timestamp,
          originDeviceId: event.originDeviceId,
        );
      case WsEventType.sessionDraftReady:
      case WsEventType.sessionVerified:
      case WsEventType.sessionClosed:
        final clean = Map<String, dynamic>.from(event.payload)
          ..remove('token')
          ..remove('previousToken')
          ..remove('boundClientIp')
          ..remove('boundDeviceFingerprint');
        return WsEvent(
          type: event.type,
          payload: clean,
          timestamp: event.timestamp,
          originDeviceId: event.originDeviceId,
        );
      case WsEventType.fullReload:
        return WsEvent(
          type: event.type,
          payload: _exportRoleScopedBootstrap(account),
          timestamp: event.timestamp,
          originDeviceId: event.originDeviceId,
        );
      default:
        return event;
    }
  }

  Future<void> _handleWsDisconnect(_WsClientConnection conn) async {
    conn.handshakeTimer?.cancel();
    final removed = _allWsConnections.remove(conn.connectionId);
    if (removed != null && removed.isAuthenticated && !removed.isCustomer) {
      await _broadcastDeviceList();
    }
  }

  void _startHeartbeatMonitor() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(heartbeatCheckInterval, (_) async {
      if (_allWsConnections.isEmpty) return;
      final cutoff = DateTime.now().toUtc().subtract(heartbeatTimeout);
      final stale = _allWsConnections.values
          .where((c) => c.device.lastHeartbeat.isBefore(cutoff))
          .toList();
      if (stale.isEmpty) return;
      var removedStaff = false;
      for (final conn in stale) {
        conn.handshakeTimer?.cancel();
        _allWsConnections.remove(conn.connectionId);
        if (!conn.isCustomer) removedStaff = true;
        try {
          await conn.channel.sink.close(4001, 'Heartbeat timeout');
        } catch (_) {}
      }
      if (removedStaff) {
        await _broadcastDeviceList();
      }
    });
  }

  Future<void> _broadcastDeviceList() async {
    final devices = connectedDevices;
    _repository?.updateConnectedDevices(devices);
    await broadcastEvent(
      WsEvent(
        type: WsEventType.deviceListUpdated,
        payload: {'devices': devices.map((d) => d.toJson()).toList()},
        timestamp: DateTime.now().toUtc(),
        originDeviceId: hostDeviceId,
      ),
    );
  }

  // --- Auth Helpers & RBAC ---

  void _pruneExpiredTokens() {
    final now = DateTime.now().toUtc();
    _activeStaffTokens.removeWhere((_, info) => !info.expiresAt.isAfter(now));
  }

  ({UserAccount user, String jti})? _authenticateBearer(Request request) {
    final authHeader = request.headers['authorization']?.trim() ?? '';
    if (authHeader.length < 8 ||
        !authHeader.toLowerCase().startsWith('bearer ')) {
      return null;
    }
    final rawToken = authHeader.substring(7).trim();
    return _verifyBearerTokenString(rawToken);
  }

  ({UserAccount user, String jti})? _verifyBearerTokenString(String rawToken) {
    if (rawToken.isEmpty) return null;
    final claims = SecurityUtils.verifySignedBearerToken(
      secret: _bearerSigningKey,
      token: rawToken,
    );
    if (claims == null) return null;

    final jti = (claims['jti'] ?? '').toString();
    final sub = (claims['sub'] ?? '').toString();
    final role = (claims['role'] ?? '').toString();
    final iatSec = (claims['iat'] as num?)?.toInt() ?? 0;
    final issuedAt = DateTime.fromMillisecondsSinceEpoch(
      iatSec * 1000,
      isUtc: true,
    );

    if (_revokedJtis.contains(jti)) return null;
    final sessionInfo = _activeStaffTokens[jti];
    if (sessionInfo == null ||
        !sessionInfo.expiresAt.isAfter(DateTime.now().toUtc())) {
      _activeStaffTokens.remove(jti);
      return null;
    }

    if (_globalRevokedBefore != null &&
        !issuedAt.isAfter(_globalRevokedBefore!)) {
      return null;
    }
    final userCutoff = _userRevokedBefore[sub];
    if (userCutoff != null && !issuedAt.isAfter(userCutoff)) {
      return null;
    }

    final account = _db.accounts
        .where((a) => a.id == sub && a.isActive)
        .firstOrNull;
    if (account == null || account.role.wireValue != role) {
      return null;
    }

    return (user: account, jti: jti);
  }

  ({UserAccount user, String jti})? _verifyActiveJti(String jti) {
    if (_revokedJtis.contains(jti)) return null;
    final info = _activeStaffTokens[jti];
    if (info == null || !info.expiresAt.isAfter(DateTime.now().toUtc())) {
      return null;
    }
    final account = _db.accounts
        .where((a) => a.id == info.userId && a.isActive)
        .firstOrNull;
    if (account == null || account.role.wireValue != info.role) return null;
    return (user: account, jti: jti);
  }

  ({UserAccount? user, String? jti, Response? error}) _requireAuth(
    Request request, {
    bool Function(UserAccount user)? allow,
    String forbiddenMessage = 'Insufficient permissions for this action.',
  }) {
    final auth = _authenticateBearer(request);
    if (auth == null) {
      return (
        user: null,
        jti: null,
        error: _jsonResponse(401, {'error': 'Authentication required.'}),
      );
    }
    if (allow != null && !allow(auth.user)) {
      return (
        user: null,
        jti: null,
        error: _jsonResponse(403, {'error': forbiddenMessage}),
      );
    }
    return (user: auth.user, jti: auth.jti, error: null);
  }

  bool _isAdminOrLanManager(UserAccount user) =>
      user.role == UserRole.admin || user.permissions.canManageLanAndBackups;

  ({String token, DateTime expiresAt, String jti}) _issueStaffToken(
    UserAccount user, {
    required String remoteIp,
    String deviceId = '',
  }) {
    _pruneExpiredTokens();
    final now = DateTime.now().toUtc();
    final expiresAt = now.add(tokenTtl);
    final jti = SecurityUtils.generateToken(byteLength: 16);
    final token = SecurityUtils.createSignedBearerToken(
      secret: _bearerSigningKey,
      userId: user.id,
      role: user.role.wireValue,
      jti: jti,
      issuedAt: now,
      expiresAt: expiresAt,
    );
    _activeStaffTokens[jti] = StaffTokenSessionInfo(
      jti: jti,
      userId: user.id,
      username: user.username,
      displayName: user.displayName,
      role: user.role.wireValue,
      ip: remoteIp,
      deviceId: deviceId,
      issuedAt: now,
      expiresAt: expiresAt,
    );
    return (token: token, expiresAt: expiresAt, jti: jti);
  }

  Future<void> _revokeTokensForUser(String userId) async {
    _userRevokedBefore[userId] = DateTime.now().toUtc();
    final matchingJtis = _activeStaffTokens.values
        .where((s) => s.userId == userId)
        .map((s) => s.jti)
        .toList();
    for (final jti in matchingJtis) {
      _activeStaffTokens.remove(jti);
      _revokedJtis.add(jti);
    }
    final matchingWs = _allWsConnections.values
        .where((c) => !c.isCustomer && c.userId == userId)
        .toList();
    for (final conn in matchingWs) {
      conn.handshakeTimer?.cancel();
      _allWsConnections.remove(conn.connectionId);
      try {
        await conn.channel.sink.close(4003, 'Account credentials updated');
      } catch (_) {}
    }
    if (matchingWs.isNotEmpty) {
      await _broadcastDeviceList();
    }
  }

  int? _checkAuthLockout(List<String> keys) {
    final now = DateTime.now().toUtc();
    int? maxRemaining;
    for (final key in keys) {
      final bucket = _authFailures[key];
      if (bucket == null || bucket.lockedUntil == null) continue;
      if (bucket.lockedUntil!.isAfter(now)) {
        final secs = bucket.lockedUntil!.difference(now).inSeconds + 1;
        if (maxRemaining == null || secs > maxRemaining) {
          maxRemaining = secs;
        }
      } else {
        bucket.lockedUntil = null;
      }
    }
    return maxRemaining;
  }

  Future<int?> _recordAuthFailure(
    List<String> keys, {
    required String remoteIp,
    String? username,
  }) async {
    final now = DateTime.now().toUtc();
    final cutoff = now.subtract(authFailureWindow);
    int? triggeredLockoutSecs;

    for (final key in keys) {
      final bucket = _authFailures.putIfAbsent(key, _AuthFailureBucket.new);
      bucket.failures.removeWhere((t) => t.isBefore(cutoff));
      bucket.failures.add(now);
      if (bucket.failures.length >= authMaxFailures) {
        bucket.lockoutCount++;
        final mult = bucket.lockoutCount == 1
            ? 1
            : (bucket.lockoutCount == 2 ? 3 : 5);
        final lockDuration = Duration(
          seconds: authLockoutBase.inSeconds * mult,
        );
        bucket.lockedUntil = now.add(lockDuration);
        bucket.failures.clear();
        if (triggeredLockoutSecs == null ||
            lockDuration.inSeconds > triggeredLockoutSecs) {
          triggeredLockoutSecs = lockDuration.inSeconds;
        }
      }
    }

    if (triggeredLockoutSecs != null) {
      await _appendLog(
        category: AuditCategory.auth,
        severity: AuditSeverity.critical,
        action: 'AUTH_LOCKOUT_TRIGGERED',
        message:
            'Brute-force lockout triggered for $remoteIp (${triggeredLockoutSecs}s cooldown).',
        metadata: {
          'ip': remoteIp,
          if (username != null && username.isNotEmpty) 'username': username,
          'retryAfterSeconds': triggeredLockoutSecs,
        },
      );
    }
    return triggeredLockoutSecs;
  }

  void _clearAuthFailures(List<String> keys) {
    for (final key in keys) {
      _authFailures.remove(key);
    }
  }

  // --- Health, Login Info & Bootstrap ---

  Response _handleHealth(Request request) {
    final auth = _authenticateBearer(request);
    final nowIso = DateTime.now().toUtc().toIso8601String();
    if (auth == null) {
      return _jsonResponse(200, {
        'ok': true,
        'service': 'plategrid-local',
        'restaurantName': _db.config.name,
        'authRequired': true,
        'timestamp': nowIso,
      });
    }

    final uptimeSeconds = _startedAt == null
        ? 0
        : DateTime.now().toUtc().difference(_startedAt!).inSeconds;
    final canSeeRawIp =
        auth.user.role == UserRole.admin ||
        auth.user.role == UserRole.manager ||
        auth.user.permissions.canManageLanAndBackups ||
        !_db.config.maskHostIpInUi;

    return _jsonResponse(200, {
      'ok': true,
      'service': 'plategrid-local',
      'restaurantName': _db.config.name,
      'hostName': _db.config.hostDeviceName,
      'port': port,
      'lanIp': canSeeRawIp ? _lanIp : SecurityUtils.maskIpAddress(_lanIp),
      'hostAlias': _db.config.hostAlias,
      'ssid': _ssid,
      'uptimeSeconds': uptimeSeconds,
      'activeDevices': connectedDevices.length,
      'connectedClients': connectedClientCount,
      'timestamp': nowIso,
    });
  }

  Response _handleAuthLoginInfo(Request request) {
    final staff = _db.accounts
        .where((a) => a.isActive)
        .map(
          (a) => {
            'id': a.id,
            'username': a.username,
            'displayName': a.displayName,
            'role': a.role.wireValue,
          },
        )
        .toList();
    return _jsonResponse(200, {
      'restaurantName': _db.config.name,
      'staff': staff,
    });
  }

  Response _handleBootstrap(Request request) {
    final check = _requireAuth(request);
    if (check.error != null) return check.error!;
    return _jsonResponse(200, _exportRoleScopedBootstrap(check.user!));
  }

  Map<String, dynamic> _exportRoleScopedBootstrap(UserAccount user) {
    final isAdmin = user.role == UserRole.admin;
    final perms = user.permissions;
    return _db.exportPublicSyncState(
      includeAdminFields: isAdmin || perms.canManageLanAndBackups,
      includeSessionTokens: false,
      includeLogs:
          isAdmin || perms.canAccessReports || perms.canManageLanAndBackups,
      includeExpenses: isAdmin || perms.canAccessReports,
      includeBills:
          isAdmin ||
          perms.canMakeDirectBill ||
          perms.canCloseSession ||
          perms.canAccessReports,
    );
  }

  // --- Auth ---

  Future<Response> _handleAuthPin(Request request) async {
    final remoteIp = _extractSocketRemoteIp(request);
    final body = await _readJsonBody(request, maxBytes: 8 * 1024);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final pin = (body['pin'] ?? '').toString().trim();
    final username = (body['username'] ?? '').toString().trim().toLowerCase();
    if (pin.isEmpty) {
      return _jsonResponse(400, {'error': 'PIN is required.'});
    }

    final throttleKeys = <String>[
      'ip::$remoteIp',
      if (username.isNotEmpty) 'acct::$remoteIp::$username',
    ];
    final lockedSecs = _checkAuthLockout(throttleKeys);
    if (lockedSecs != null) {
      return _rateLimitResponse(
        lockedSecs,
        message: 'Too many failed login attempts. Try again in ${lockedSecs}s.',
      );
    }

    final UserAccount? match;
    if (username.isNotEmpty) {
      final candidate = _db.accounts
          .where((a) => a.isActive && a.username.toLowerCase() == username)
          .firstOrNull;
      match =
          (candidate != null &&
              SecurityUtils.verifySecret(
                pin,
                candidate.pinSalt,
                candidate.pinHash,
              ))
          ? candidate
          : null;
    } else {
      match = _db.accounts
          .where(
            (a) =>
                a.isActive &&
                a.pinHash.isNotEmpty &&
                SecurityUtils.verifySecret(pin, a.pinSalt, a.pinHash),
          )
          .firstOrNull;
    }

    if (match == null) {
      await _appendLog(
        category: AuditCategory.auth,
        severity: AuditSeverity.warning,
        action: 'LOGIN_FAILED',
        message: 'Failed LAN PIN login attempt from $remoteIp.',
        metadata: {'ip': remoteIp},
      );
      final newLock = await _recordAuthFailure(
        throttleKeys,
        remoteIp: remoteIp,
        username: username,
      );
      if (newLock != null) {
        return _rateLimitResponse(
          newLock,
          message: 'Too many failed login attempts. Locked for ${newLock}s.',
        );
      }
      return _jsonResponse(401, {'error': 'Invalid credentials.'});
    }

    _clearAuthFailures(throttleKeys);
    final issued = _issueStaffToken(
      match,
      remoteIp: remoteIp,
      deviceId: request.headers['x-device-id']?.trim() ?? '',
    );
    await _appendLog(
      category: AuditCategory.auth,
      action: 'LOGIN_SUCCESS',
      message: '${match.displayName} authenticated via PIN over LAN.',
      user: match,
      metadata: {'ip': remoteIp},
    );
    return _jsonResponse(200, {
      'ok': true,
      'token': issued.token,
      'expiresAt': issued.expiresAt.toIso8601String(),
      'user': match.toPublicJson(),
    });
  }

  Future<Response> _handleAuthLogin(Request request) async {
    final remoteIp = _extractSocketRemoteIp(request);
    final body = await _readJsonBody(request, maxBytes: 8 * 1024);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final username = (body['username'] ?? '').toString().trim().toLowerCase();
    final password = (body['password'] ?? '').toString();
    if (username.isEmpty || password.isEmpty) {
      return _jsonResponse(400, {
        'error': 'Username and password are required.',
      });
    }

    final throttleKeys = <String>['ip::$remoteIp', 'acct::$remoteIp::$username'];
    final lockedSecs = _checkAuthLockout(throttleKeys);
    if (lockedSecs != null) {
      return _rateLimitResponse(
        lockedSecs,
        message: 'Too many failed login attempts. Try again in ${lockedSecs}s.',
      );
    }

    final candidate = _db.accounts
        .where((a) => a.isActive && a.username.toLowerCase() == username)
        .firstOrNull;
    if (candidate == null ||
        !SecurityUtils.verifySecret(
          password,
          candidate.passwordSalt,
          candidate.passwordHash,
        )) {
      await _appendLog(
        category: AuditCategory.auth,
        severity: AuditSeverity.warning,
        action: 'LOGIN_FAILED',
        message: 'Failed LAN password login attempt from $remoteIp.',
        metadata: {'ip': remoteIp},
      );
      final newLock = await _recordAuthFailure(
        throttleKeys,
        remoteIp: remoteIp,
        username: username,
      );
      if (newLock != null) {
        return _rateLimitResponse(
          newLock,
          message: 'Too many failed login attempts. Locked for ${newLock}s.',
        );
      }
      return _jsonResponse(401, {'error': 'Invalid credentials.'});
    }

    _clearAuthFailures(throttleKeys);
    final issued = _issueStaffToken(
      candidate,
      remoteIp: remoteIp,
      deviceId: request.headers['x-device-id']?.trim() ?? '',
    );
    await _appendLog(
      category: AuditCategory.auth,
      action: 'LOGIN_SUCCESS',
      message: '${candidate.displayName} authenticated via password over LAN.',
      user: candidate,
      metadata: {'ip': remoteIp},
    );
    return _jsonResponse(200, {
      'ok': true,
      'token': issued.token,
      'expiresAt': issued.expiresAt.toIso8601String(),
      'user': candidate.toPublicJson(),
    });
  }

  Future<Response> _handleAuthLogout(Request request) async {
    final check = _requireAuth(request);
    if (check.error != null) return check.error!;
    await revokeStaffSession(check.jti!);
    await _appendLog(
      category: AuditCategory.auth,
      action: 'LOGOUT',
      message: '${check.user!.displayName} signed out over LAN.',
      user: check.user,
    );
    return _jsonResponse(200, {'ok': true});
  }

  Response _handleGetStaffSessions(Request request) {
    final check = _requireAuth(request, allow: _isAdminOrLanManager);
    if (check.error != null) return check.error!;
    return _jsonResponse(
      200,
      activeStaffSessions.map((s) => s.toJson()).toList(),
    );
  }

  Future<Response> _handleRevokeStaffSession(
    Request request,
    String jti,
  ) async {
    final check = _requireAuth(request, allow: _isAdminOrLanManager);
    if (check.error != null) return check.error!;
    final ok = await revokeStaffSession(jti);
    if (!ok) {
      return _jsonResponse(404, {'error': 'Staff session not found.'});
    }
    return _jsonResponse(200, {'revokedJti': jti});
  }

  // --- Security Admin Routes ---

  Response _handleGetSecurityStatus(Request request) {
    final check = _requireAuth(request, allow: _isAdminOrLanManager);
    if (check.error != null) return check.error!;
    final cfg = _db.config;
    return _jsonResponse(200, {
      'enableSubnetLock': cfg.enableSubnetLock,
      'requireSignedQrUrls': cfg.requireSignedQrUrls,
      'bindSessionToClientIp': cfg.bindSessionToClientIp,
      'maskHostIpInUi': cfg.maskHostIpInUi,
      'hostAlias': cfg.hostAlias,
      'qrKeyVersion': cfg.qrKeyVersion,
      'bannedIps': cfg.bannedIps,
      'activeStaffSessionCount': activeStaffSessions.length,
    });
  }

  Future<Response> _handleBanIp(Request request) async {
    final check = _requireAuth(request, allow: _isAdminOrLanManager);
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: 8 * 1024);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final ip = (body['ip'] ?? '').toString().trim();
    if (!PgValidators.isValidIpv4(ip) || PgValidators.isLoopbackIp(ip)) {
      return _jsonResponse(400, {'error': 'Provide a valid non-loopback IPv4.'});
    }
    final reason = (body['reason'] ?? 'Blocked by admin').toString().trim();
    await banIp(ip, reason: reason.isEmpty ? 'Blocked by admin' : reason);
    return _jsonResponse(200, {'bannedIps': _db.config.bannedIps});
  }

  Future<Response> _handleUnbanIp(Request request, String ip) async {
    final check = _requireAuth(request, allow: _isAdminOrLanManager);
    if (check.error != null) return check.error!;
    final String decodedIp;
    try {
      decodedIp = Uri.decodeComponent(ip);
    } on ArgumentError {
      return _jsonResponse(400, {'error': 'Malformed IP parameter.'});
    }
    final removed = await unbanIp(decodedIp);
    if (!removed) {
      return _jsonResponse(404, {'error': 'IP not found in blocklist.'});
    }
    return _jsonResponse(200, {'bannedIps': _db.config.bannedIps});
  }

  Future<Response> _handleRotateQrKey(Request request) async {
    final check = _requireAuth(request, allow: _isAdminOrLanManager);
    if (check.error != null) return check.error!;
    final updated = await rotateQrSigningKey();
    return _jsonResponse(200, {'qrKeyVersion': updated.qrKeyVersion});
  }

  Future<Response> _handleRevokeAllTokens(Request request) async {
    final check = _requireAuth(request, allow: _isAdminOrLanManager);
    if (check.error != null) return check.error!;
    final count = await revokeAllStaffTokens(
      reason: 'Triggered by ${check.user!.displayName}',
    );
    return _jsonResponse(200, {'revokedCount': count});
  }

  // --- Config ---

  Response _handleGetConfig(Request request) {
    final check = _requireAuth(request);
    if (check.error != null) return check.error!;
    return _jsonResponse(
      200,
      _db.config.toPublicJson(
        includeAdminFields: _isAdminOrLanManager(check.user!),
      ),
    );
  }

  Future<Response> _handlePutConfig(Request request) async {
    final check = _requireAuth(request, allow: _isAdminOrLanManager);
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: _maxStaffBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});

    if (body['hostAlias'] != null) {
      final aliasErr = PgValidators.hostAliasOptional(
        body['hostAlias'].toString(),
      );
      if (aliasErr != null) {
        return _jsonResponse(400, {'error': aliasErr});
      }
    }
    if (body['lanPort'] != null) {
      final portErr = PgValidators.port(body['lanPort'].toString());
      if (portErr != null) {
        return _jsonResponse(400, {'error': portErr});
      }
    }

    final current = _db.config;
    final sanitizedBody = Map<String, dynamic>.from(body)
      ..remove('qrSigningSecret')
      ..remove('lanSecuritySecret')
      ..remove('qrKeyVersion');

    final merged = RestaurantConfig.fromJson({
      ...current.toJson(),
      ...sanitizedBody,
      'qrSigningSecret': current.qrSigningSecret,
      'qrKeyVersion': current.qrKeyVersion,
      'nextKotSeq': current.nextKotSeq,
      'nextBillSeq': current.nextBillSeq,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    });
    await _db.saveConfig(merged);
    if (merged.autoBackupIntervalMinutes != current.autoBackupIntervalMinutes) {
      refreshAutoBackupSchedule(merged.autoBackupIntervalMinutes);
    }
    await _appendLog(
      category: AuditCategory.lanServer,
      action: 'CONFIG_UPDATED',
      message: 'Updated restaurant & security configuration.',
      user: check.user,
    );
    await _syncAndBroadcast(
      WsEventType.configUpdated,
      merged.toPublicJson(),
    );
    return _jsonResponse(200, merged.toPublicJson(includeAdminFields: true));
  }

  // --- Menu Categories ---

  Response _handleGetCategories(Request request) {
    final check = _requireAuth(request);
    if (check.error != null) return check.error!;
    return _jsonResponse(
      200,
      _db.menuCategories.map((c) => c.toJson()).toList(),
    );
  }

  Future<Response> _handleUpsertCategory(Request request) async {
    final check = _requireAuth(
      request,
      allow: (u) => u.role == UserRole.admin || u.permissions.canEditMenu,
    );
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: _maxStaffBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final id = (body['id'] ?? '').toString().trim();
    final cat = MenuCategory.fromJson({
      ...body,
      'id': id.isNotEmpty ? id : 'cat-${_uuid.v4().substring(0, 8)}',
    });
    if (cat.name.trim().isEmpty) {
      return _jsonResponse(400, {'error': 'Category name is required.'});
    }
    final next = _upsertById(_db.menuCategories, cat, (c) => c.id);
    await _db.saveMenu(categories: next, items: _db.menuItems);
    await _appendLog(
      category: AuditCategory.menu,
      action: 'MENU_CATEGORY_SAVED',
      message: 'Saved menu category "${cat.name}".',
      user: check.user,
      metadata: {'categoryId': cat.id},
    );
    await _syncAndBroadcast(WsEventType.menuUpdated, {'categoryId': cat.id});
    return _jsonResponse(200, cat.toJson());
  }

  Future<Response> _handleUpdateCategory(Request request, String id) async {
    final check = _requireAuth(
      request,
      allow: (u) => u.role == UserRole.admin || u.permissions.canEditMenu,
    );
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: _maxStaffBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final existing = _db.menuCategories.where((c) => c.id == id).firstOrNull;
    if (existing == null) {
      return _jsonResponse(404, {'error': 'Category not found.'});
    }
    final updated = MenuCategory.fromJson({
      ...existing.toJson(),
      ...body,
      'id': id,
    });
    final next = _upsertById(_db.menuCategories, updated, (c) => c.id);
    await _db.saveMenu(categories: next, items: _db.menuItems);
    await _appendLog(
      category: AuditCategory.menu,
      action: 'MENU_CATEGORY_UPDATED',
      message: 'Updated menu category "${updated.name}".',
      user: check.user,
      metadata: {'categoryId': id},
    );
    await _syncAndBroadcast(WsEventType.menuUpdated, {'categoryId': id});
    return _jsonResponse(200, updated.toJson());
  }

  Future<Response> _handleDeleteCategory(Request request, String id) async {
    final check = _requireAuth(
      request,
      allow: (u) => u.role == UserRole.admin || u.permissions.canEditMenu,
    );
    if (check.error != null) return check.error!;
    final exists = _db.menuCategories.any((c) => c.id == id);
    if (!exists) return _jsonResponse(404, {'error': 'Category not found.'});
    final next = _db.menuCategories.where((c) => c.id != id).toList();
    await _db.saveMenu(categories: next, items: _db.menuItems);
    await _appendLog(
      category: AuditCategory.menu,
      action: 'MENU_CATEGORY_DELETED',
      message: 'Deleted menu category "$id".',
      user: check.user,
      metadata: {'categoryId': id},
    );
    await _syncAndBroadcast(WsEventType.menuUpdated, {'deletedCategoryId': id});
    return _jsonResponse(200, {'deletedId': id});
  }

  // --- Menu Items ---

  Response _handleGetMenu(Request request) {
    final check = _requireAuth(request);
    if (check.error != null) return check.error!;
    return _jsonResponse(200, {
      'categories': _db.menuCategories.map((c) => c.toJson()).toList(),
      'items': _db.menuItems.map((i) => i.toJson()).toList(),
    });
  }

  Future<Response> _handleUpsertMenuItem(Request request) async {
    final check = _requireAuth(
      request,
      allow: (u) => u.role == UserRole.admin || u.permissions.canEditMenu,
    );
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: _maxStaffBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final rawId = (body['id'] ?? '').toString().trim();
    final item = MenuItem.fromJson({
      ...body,
      'id': rawId.isNotEmpty ? rawId : 'item-${_uuid.v4().substring(0, 8)}',
    });
    if (item.name.trim().isEmpty) {
      return _jsonResponse(400, {'error': 'Menu item name is required.'});
    }
    if (item.price < 0 || !item.price.isFinite) {
      return _jsonResponse(400, {'error': 'Menu item price must be >= 0.'});
    }
    final isNew = !_db.menuItems.any((i) => i.id == item.id);
    final next = _upsertById(_db.menuItems, item, (i) => i.id);
    await _db.saveMenu(categories: _db.menuCategories, items: next);
    await _appendLog(
      category: AuditCategory.menu,
      action: isNew ? 'MENU_ITEM_CREATED' : 'MENU_ITEM_UPDATED',
      message: '${isNew ? 'Created' : 'Updated'} menu item "${item.name}".',
      user: check.user,
      metadata: {'itemId': item.id, 'price': item.price},
    );
    await _syncAndBroadcast(WsEventType.menuUpdated, {'itemId': item.id});
    return _jsonResponse(isNew ? 201 : 200, item.toJson());
  }

  Future<Response> _handleUpdateMenuItem(Request request, String id) async {
    final check = _requireAuth(
      request,
      allow: (u) => u.role == UserRole.admin || u.permissions.canEditMenu,
    );
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: _maxStaffBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final existing = _db.menuItems.where((i) => i.id == id).firstOrNull;
    if (existing == null) {
      return _jsonResponse(404, {'error': 'Menu item not found.'});
    }
    final updated = MenuItem.fromJson({
      ...existing.toJson(),
      ...body,
      'id': id,
    });
    if (updated.price < 0 || !updated.price.isFinite) {
      return _jsonResponse(400, {'error': 'Menu item price must be >= 0.'});
    }
    final next = _upsertById(_db.menuItems, updated, (i) => i.id);
    await _db.saveMenu(categories: _db.menuCategories, items: next);
    await _appendLog(
      category: AuditCategory.menu,
      action: 'MENU_ITEM_UPDATED',
      message: 'Updated menu item "${updated.name}".',
      user: check.user,
      metadata: {'itemId': id, 'price': updated.price},
    );
    await _syncAndBroadcast(WsEventType.menuUpdated, {'itemId': id});
    return _jsonResponse(200, updated.toJson());
  }

  Future<Response> _handleDeleteMenuItem(Request request, String id) async {
    final check = _requireAuth(
      request,
      allow: (u) => u.role == UserRole.admin || u.permissions.canEditMenu,
    );
    if (check.error != null) return check.error!;
    final existing = _db.menuItems.where((i) => i.id == id).firstOrNull;
    if (existing == null) {
      return _jsonResponse(404, {'error': 'Menu item not found.'});
    }
    final next = _db.menuItems.where((i) => i.id != id).toList();
    await _db.saveMenu(categories: _db.menuCategories, items: next);
    await _appendLog(
      category: AuditCategory.menu,
      action: 'MENU_ITEM_DELETED',
      message: 'Deleted menu item "${existing.name}".',
      user: check.user,
      metadata: {'itemId': id},
    );
    await _syncAndBroadcast(WsEventType.menuUpdated, {'deletedItemId': id});
    return _jsonResponse(200, {'deletedId': id});
  }

  // --- Tables ---

  Response _handleGetTables(Request request) {
    final check = _requireAuth(request);
    if (check.error != null) return check.error!;
    return _jsonResponse(200, _db.tables.map((t) => t.toJson()).toList());
  }

  Future<Response> _handleUpsertTable(Request request) async {
    final check = _requireAuth(
      request,
      allow: (u) =>
          u.role == UserRole.admin ||
          u.permissions.canManageTables ||
          u.permissions.canCloseSession ||
          u.permissions.canVerifyCustomerSession,
    );
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: _maxTableBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});

    final rawId = (body['id'] ?? '').toString().trim();
    final existing = rawId.isEmpty
        ? null
        : _db.tables.where((t) => t.id == rawId).firstOrNull;

    final canManageFull =
        check.user!.role == UserRole.admin ||
        check.user!.permissions.canManageTables;
    if (!canManageFull) {
      if (existing == null) {
        return _jsonResponse(403, {
          'error': 'Only managers/admins can create tables.',
        });
      }
      // Waiters/cashiers may only update live status & currentSessionId on existing tables.
      final statusOnly = existing.copyWith(
        status: TableStatus.fromWire(
          body['status']?.toString() ?? existing.status.wireValue,
        ),
        currentSessionId: body['currentSessionId']?.toString(),
        clearSessionId:
            body.containsKey('currentSessionId') &&
            body['currentSessionId'] == null,
        updatedAt: DateTime.now().toUtc(),
      );
      final next = _upsertById(_db.tables, statusOnly, (t) => t.id);
      await _db.saveTables(next);
      await _syncAndBroadcast(WsEventType.tableUpdated, statusOnly.toJson());
      return _jsonResponse(200, statusOnly.toJson());
    }

    final now = DateTime.now().toUtc();
    final table = TableModel.fromJson({
      ...body,
      'id': rawId.isNotEmpty ? rawId : 'tbl-${_uuid.v4().substring(0, 8)}',
      'updatedAt': now.toIso8601String(),
    });
    final codeErr = PgValidators.tableCode(table.code);
    if (codeErr != null) {
      return _jsonResponse(400, {'error': codeErr});
    }
    final isNew = existing == null;
    final next = _upsertById(_db.tables, table, (t) => t.id);
    await _db.saveTables(next);
    await _appendLog(
      category: AuditCategory.tables,
      action: isNew ? 'TABLE_CREATED' : 'TABLE_UPDATED',
      message: '${isNew ? 'Created' : 'Updated'} table ${table.code}.',
      user: check.user,
      metadata: {'tableId': table.id, 'code': table.code},
    );
    await _syncAndBroadcast(WsEventType.tableUpdated, table.toJson());
    return _jsonResponse(isNew ? 201 : 200, table.toJson());
  }

  Future<Response> _handleUpdateTable(Request request, String id) async {
    final check = _requireAuth(
      request,
      allow: (u) =>
          u.role == UserRole.admin ||
          u.permissions.canManageTables ||
          u.permissions.canCloseSession ||
          u.permissions.canVerifyCustomerSession,
    );
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: _maxTableBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final existing = _db.tables.where((t) => t.id == id).firstOrNull;
    if (existing == null) {
      return _jsonResponse(404, {'error': 'Table not found.'});
    }
    final canManageFull =
        check.user!.role == UserRole.admin ||
        check.user!.permissions.canManageTables;
    final updated = canManageFull
        ? TableModel.fromJson({
            ...existing.toJson(),
            ...body,
            'id': id,
            'updatedAt': DateTime.now().toUtc().toIso8601String(),
          })
        : existing.copyWith(
            status: TableStatus.fromWire(
              body['status']?.toString() ?? existing.status.wireValue,
            ),
            currentSessionId: body['currentSessionId']?.toString(),
            clearSessionId:
                body.containsKey('currentSessionId') &&
                body['currentSessionId'] == null,
            updatedAt: DateTime.now().toUtc(),
          );
    final codeErr = PgValidators.tableCode(updated.code);
    if (codeErr != null) {
      return _jsonResponse(400, {'error': codeErr});
    }
    final next = _upsertById(_db.tables, updated, (t) => t.id);
    await _db.saveTables(next);
    await _appendLog(
      category: AuditCategory.tables,
      action: 'TABLE_UPDATED',
      message: 'Updated table ${updated.code}.',
      user: check.user,
      metadata: {'tableId': id, 'status': updated.status.wireValue},
    );
    await _syncAndBroadcast(WsEventType.tableUpdated, updated.toJson());
    return _jsonResponse(200, updated.toJson());
  }

  Future<Response> _handleDeleteTable(Request request, String id) async {
    final check = _requireAuth(
      request,
      allow: (u) => u.role == UserRole.admin || u.permissions.canManageTables,
    );
    if (check.error != null) return check.error!;
    final existing = _db.tables.where((t) => t.id == id).firstOrNull;
    if (existing == null) {
      return _jsonResponse(404, {'error': 'Table not found.'});
    }
    final next = _db.tables.where((t) => t.id != id).toList();
    await _db.saveTables(next);
    await _appendLog(
      category: AuditCategory.tables,
      action: 'TABLE_DELETED',
      message: 'Deleted table ${existing.code}.',
      user: check.user,
      metadata: {'tableId': id},
    );
    await _syncAndBroadcast(WsEventType.tableUpdated, {'deletedId': id});
    return _jsonResponse(200, {'deletedId': id});
  }

  // --- Accounts ---

  Response _handleGetAccounts(Request request) {
    final check = _requireAuth(request);
    if (check.error != null) return check.error!;
    return _jsonResponse(
      200,
      _db.accounts.map((a) => a.toPublicJson()).toList(),
    );
  }

  Future<Response> _handleUpsertAccount(Request request) async {
    final check = _requireAuth(
      request,
      allow: (u) => u.role == UserRole.admin || u.permissions.canManageAccounts,
    );
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: _maxStaffBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final rawId = (body['id'] ?? '').toString().trim();
    final id = rawId.isNotEmpty ? rawId : 'usr-${_uuid.v4().substring(0, 8)}';
    final existing = _db.accounts.where((a) => a.id == id).firstOrNull;
    final built = _buildAccountFromBody(
      id: id,
      body: body,
      existing: existing,
      actor: check.user!,
    );
    if (built.error != null) {
      return _jsonResponse(built.statusCode, {'error': built.error});
    }
    final account = built.account!;

    if (existing != null &&
        _wouldRemoveLastActiveAdmin(previous: existing, updated: account)) {
      return _jsonResponse(409, {
        'error': 'Cannot disable or demote the last active Admin account.',
      });
    }

    final next = _upsertById(_db.accounts, account, (a) => a.id);
    await _db.saveAccounts(next);
    if (existing != null && _credentialsOrPrivilegeChanged(existing, account)) {
      await _revokeTokensForUser(account.id);
    }
    await _appendLog(
      category: AuditCategory.accounts,
      action: existing == null ? 'ACCOUNT_CREATED' : 'ACCOUNT_UPDATED',
      message:
          '${existing == null ? 'Created' : 'Updated'} staff account ${account.username}.',
      user: check.user,
      metadata: {'accountId': account.id, 'role': account.role.wireValue},
    );
    await _syncAndBroadcast(WsEventType.accountUpdated, account.toPublicJson());
    return _jsonResponse(existing == null ? 201 : 200, account.toPublicJson());
  }

  Future<Response> _handleUpdateAccount(Request request, String id) async {
    final check = _requireAuth(
      request,
      allow: (u) => u.role == UserRole.admin || u.permissions.canManageAccounts,
    );
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: _maxStaffBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final existing = _db.accounts.where((a) => a.id == id).firstOrNull;
    if (existing == null) {
      return _jsonResponse(404, {'error': 'Account not found.'});
    }
    final built = _buildAccountFromBody(
      id: id,
      body: body,
      existing: existing,
      actor: check.user!,
    );
    if (built.error != null) {
      return _jsonResponse(built.statusCode, {'error': built.error});
    }
    final updated = built.account!;
    if (_wouldRemoveLastActiveAdmin(previous: existing, updated: updated)) {
      return _jsonResponse(409, {
        'error': 'Cannot disable or demote the last active Admin account.',
      });
    }

    final next = _upsertById(_db.accounts, updated, (a) => a.id);
    await _db.saveAccounts(next);
    if (_credentialsOrPrivilegeChanged(existing, updated)) {
      await _revokeTokensForUser(updated.id);
    }
    await _appendLog(
      category: AuditCategory.accounts,
      action: 'ACCOUNT_UPDATED',
      message: 'Updated staff account ${updated.username}.',
      user: check.user,
      metadata: {'accountId': id, 'role': updated.role.wireValue},
    );
    await _syncAndBroadcast(WsEventType.accountUpdated, updated.toPublicJson());
    return _jsonResponse(200, updated.toPublicJson());
  }

  Future<Response> _handleDeleteAccount(Request request, String id) async {
    final check = _requireAuth(
      request,
      allow: (u) => u.role == UserRole.admin || u.permissions.canManageAccounts,
    );
    if (check.error != null) return check.error!;
    final existing = _db.accounts.where((a) => a.id == id).firstOrNull;
    if (existing == null) {
      return _jsonResponse(404, {'error': 'Account not found.'});
    }
    if (existing.role == UserRole.admin && check.user!.role != UserRole.admin) {
      return _jsonResponse(403, {
        'error': 'Only an Admin can delete an Admin account.',
      });
    }
    if (existing.role == UserRole.admin && existing.isActive) {
      final otherActiveAdmins = _db.accounts
          .where((a) => a.id != id && a.role == UserRole.admin && a.isActive)
          .length;
      if (otherActiveAdmins == 0) {
        return _jsonResponse(409, {
          'error': 'Cannot delete the last active Admin account.',
        });
      }
    }
    final next = _db.accounts.where((a) => a.id != id).toList();
    await _db.saveAccounts(next);
    await _revokeTokensForUser(id);
    await _appendLog(
      category: AuditCategory.accounts,
      severity: AuditSeverity.warning,
      action: 'ACCOUNT_DELETED',
      message: 'Deleted staff account ${existing.username}.',
      user: check.user,
      metadata: {'accountId': id},
    );
    await _syncAndBroadcast(WsEventType.accountUpdated, {'deletedId': id});
    return _jsonResponse(200, {'deletedId': id});
  }

  bool _credentialsOrPrivilegeChanged(
    UserAccount previous,
    UserAccount updated,
  ) {
    return !updated.isActive ||
        updated.role != previous.role ||
        updated.pinHash != previous.pinHash ||
        updated.passwordHash != previous.passwordHash ||
        jsonEncode(updated.permissions.toJson()) !=
            jsonEncode(previous.permissions.toJson());
  }

  bool _wouldRemoveLastActiveAdmin({
    required UserAccount previous,
    required UserAccount updated,
  }) {
    final wasActiveAdmin = previous.role == UserRole.admin && previous.isActive;
    final stillActiveAdmin = updated.role == UserRole.admin && updated.isActive;
    if (!wasActiveAdmin || stillActiveAdmin) return false;
    return _db.accounts
        .where(
          (a) =>
              a.id != previous.id &&
              a.role == UserRole.admin &&
              a.isActive,
        )
        .isEmpty;
  }

  ({UserAccount? account, String? error, int statusCode}) _buildAccountFromBody({
    required String id,
    required Map<String, dynamic> body,
    required UserAccount actor,
    UserAccount? existing,
  }) {
    final now = DateTime.now().toUtc();
    final baseJson =
        existing?.toJson() ??
        <String, dynamic>{'id': id, 'createdAt': now.toIso8601String()};
    final username = (body['username'] ?? baseJson['username'] ?? '')
        .toString()
        .trim();
    final userErr = PgValidators.username(username);
    if (userErr != null) {
      return (account: null, error: userErr, statusCode: 400);
    }

    final duplicateUsername = _db.accounts.any(
      (a) => a.id != id && a.username.toLowerCase() == username.toLowerCase(),
    );
    if (duplicateUsername) {
      return (
        account: null,
        error: 'Username "$username" already exists.',
        statusCode: 409,
      );
    }

    final targetRole = UserRole.fromWire(
      (body['role'] ?? baseJson['role'])?.toString(),
    );
    if (targetRole == UserRole.admin && actor.role != UserRole.admin) {
      return (
        account: null,
        error: 'Only an Admin can create or promote Admin accounts.',
        statusCode: 403,
      );
    }
    if (existing?.role == UserRole.admin && actor.role != UserRole.admin) {
      return (
        account: null,
        error: 'Only an Admin can modify Admin accounts.',
        statusCode: 403,
      );
    }

    // Never allow clients to overwrite existing credential hashes/salts directly.
    String pinSalt = (baseJson['pinSalt'] ?? '').toString();
    String pinHash = (baseJson['pinHash'] ?? '').toString();
    final plainPin = body['pin']?.toString().trim();
    if (plainPin != null && plainPin.isNotEmpty) {
      final pinErr = PgValidators.pin(plainPin);
      if (pinErr != null) {
        return (account: null, error: pinErr, statusCode: 400);
      }
      pinSalt = SecurityUtils.generateSalt();
      pinHash = SecurityUtils.hashSecret(plainPin, pinSalt);
    } else if (existing == null) {
      return (
        account: null,
        error: 'A valid 4–6 digit PIN is required for new accounts.',
        statusCode: 400,
      );
    }

    String passwordSalt = (baseJson['passwordSalt'] ?? '').toString();
    String passwordHash = (baseJson['passwordHash'] ?? '').toString();
    final plainPassword = body['password']?.toString();
    if (plainPassword != null && plainPassword.isNotEmpty) {
      final passErr = PgValidators.password(plainPassword);
      if (passErr != null) {
        return (account: null, error: passErr, statusCode: 400);
      }
      passwordSalt = SecurityUtils.generateSalt();
      passwordHash = SecurityUtils.hashSecret(plainPassword, passwordSalt);
    } else if (existing == null) {
      return (
        account: null,
        error: 'A password (6+ chars) is required for new accounts.',
        statusCode: 400,
      );
    }

    final sanitized = Map<String, dynamic>.from(body)
      ..remove('pin')
      ..remove('password')
      ..remove('pinSalt')
      ..remove('pinHash')
      ..remove('passwordSalt')
      ..remove('passwordHash');

    final merged = <String, dynamic>{
      ...baseJson,
      ...sanitized,
      'id': id,
      'username': username,
      'displayName':
          (body['displayName'] ?? baseJson['displayName'] ?? username)
              .toString()
              .trim(),
      'role': targetRole.wireValue,
      'pinSalt': pinSalt,
      'pinHash': pinHash,
      'passwordSalt': passwordSalt,
      'passwordHash': passwordHash,
      'updatedAt': now.toIso8601String(),
    };

    return (
      account: UserAccount.fromJson(merged),
      error: null,
      statusCode: 200,
    );
  }

  // --- Bills ---

  Response _handleGetBills(Request request) {
    final check = _requireAuth(
      request,
      allow: (u) =>
          u.role == UserRole.admin ||
          u.permissions.canMakeDirectBill ||
          u.permissions.canCloseSession ||
          u.permissions.canAccessReports,
    );
    if (check.error != null) return check.error!;
    return _jsonResponse(200, _db.bills.map((b) => b.toJson()).toList());
  }

  String? _validateBillAuthority(UserAccount actor, BillModel bill) {
    if (!bill.subtotal.isFinite ||
        bill.subtotal < 0 ||
        !bill.grandTotal.isFinite ||
        bill.grandTotal < 0 ||
        !bill.discountValue.isFinite ||
        bill.discountValue < 0 ||
        !bill.discountAmount.isFinite ||
        bill.discountAmount < 0) {
      return 'Bill totals and discounts must be finite non-negative numbers.';
    }
    if (bill.discountType != DiscountType.none &&
        (bill.discountValue > 0 || bill.discountAmount > 0)) {
      if (actor.role != UserRole.admin && !actor.permissions.canApplyDiscount) {
        return 'Your account does not have permission to apply discounts.';
      }
      final effectivePct = bill.discountType == DiscountType.percent
          ? bill.discountValue
          : (bill.subtotal > 0
                ? (bill.discountAmount / bill.subtotal) * 100.0
                : 100.0);
      if (effectivePct > 100.0 + 0.01) {
        return 'Discount cannot exceed 100%.';
      }
      if (actor.role != UserRole.admin &&
          effectivePct > actor.permissions.maxDiscountPercent + 0.01) {
        return 'Discount exceeds your maximum allowed limit (${actor.permissions.maxDiscountPercent.toStringAsFixed(0)}%).';
      }
    }
    return null;
  }

  Future<Response> _handleCreateBill(Request request) async {
    final check = _requireAuth(
      request,
      allow: (u) =>
          u.role == UserRole.admin ||
          u.permissions.canMakeDirectBill ||
          u.permissions.canCloseSession,
    );
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: _maxStaffBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});

    final actor = check.user!;
    final now = DateTime.now().toUtc();
    final rawId = (body['id'] ?? '').toString().trim();

    // Prevent table double-billing when settling a table session.
    final sessionId = body['sessionId']?.toString().trim();
    if (sessionId != null && sessionId.isNotEmpty) {
      final alreadyBilled = _db.bills.any(
        (b) => !b.isVoided && b.sessionId == sessionId,
      );
      if (alreadyBilled) {
        return _jsonResponse(409, {
          'error': 'A bill has already been created for this session.',
        });
      }
    }

    // Validate bill fields before allocating bill number.
    final previewBill = BillModel.fromJson({
      ...body,
      'id': rawId.isNotEmpty ? rawId : 'bill-${_uuid.v4().substring(0, 8)}',
      'billNumber': 'PENDING',
      'createdByUserId': actor.id,
      'createdByName': actor.displayName,
      'createdAt': now.toIso8601String(),
    });
    final validationErr = _validateBillAuthority(actor, previewBill);
    if (validationErr != null) {
      return _jsonResponse(
        validationErr.contains('permission') || validationErr.contains('limit')
            ? 403
            : 400,
        {'error': validationErr},
      );
    }

    // Always allocate an authoritative Host bill number (prevents client collisions).
    final billNumber = await _db.allocateNextBillNumber();
    final bill = previewBill.copyWith(billNumber: billNumber);
    final next = _upsertById(_db.bills, bill, (b) => b.id, prepend: true);
    await _db.saveBills(next);
    await _appendLog(
      category: AuditCategory.billing,
      action: 'BILL_CREATED',
      message:
          'Created bill ${bill.billNumber} (${PgFormatters.inr(bill.grandTotal)}).',
      user: actor,
      metadata: {'billId': bill.id, 'billNumber': bill.billNumber},
    );
    await _syncAndBroadcast(WsEventType.billCreated, bill.toJson());
    return _jsonResponse(201, bill.toJson());
  }

  Future<Response> _handleUpdateBill(Request request, String id) async {
    final check = _requireAuth(
      request,
      allow: (u) =>
          u.role == UserRole.admin ||
          u.permissions.canMakeDirectBill ||
          u.permissions.canCloseSession,
    );
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: _maxStaffBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final existing = _db.bills.where((b) => b.id == id).firstOrNull;
    if (existing == null) {
      return _jsonResponse(404, {'error': 'Bill not found.'});
    }
    if (existing.isVoided) {
      return _jsonResponse(409, {'error': 'Voided bills cannot be modified.'});
    }
    final updated = BillModel.fromJson({
      ...existing.toJson(),
      ...body,
      'id': id,
      'billNumber': existing.billNumber,
      'isVoided': existing.isVoided,
    });
    final validationErr = _validateBillAuthority(check.user!, updated);
    if (validationErr != null) {
      return _jsonResponse(403, {'error': validationErr});
    }
    final next = _upsertById(_db.bills, updated, (b) => b.id);
    await _db.saveBills(next);
    await _appendLog(
      category: AuditCategory.billing,
      action: 'BILL_UPDATED',
      message: 'Updated bill ${updated.billNumber}.',
      user: check.user,
      metadata: {'billId': id},
    );
    await _syncAndBroadcast(WsEventType.billUpdated, updated.toJson());
    return _jsonResponse(200, updated.toJson());
  }

  Future<Response> _handleDeleteBill(Request request, String id) async {
    final check = _requireAuth(
      request,
      allow: (u) => u.role == UserRole.admin || u.permissions.canVoidItem,
    );
    if (check.error != null) return check.error!;
    final existing = _db.bills.where((b) => b.id == id).firstOrNull;
    if (existing == null) {
      return _jsonResponse(404, {'error': 'Bill not found.'});
    }
    final next = _db.bills.where((b) => b.id != id).toList();
    await _db.saveBills(next);
    await _appendLog(
      category: AuditCategory.billing,
      severity: AuditSeverity.critical,
      action: 'BILL_DELETED',
      message: 'Deleted bill ${existing.billNumber}.',
      user: check.user,
      metadata: {'billId': id, 'billNumber': existing.billNumber},
    );
    await _syncAndBroadcast(WsEventType.billDeleted, {'deletedId': id});
    return _jsonResponse(200, {'deletedId': id});
  }

  Future<Response> _handleVoidBill(Request request, String id) async {
    final check = _requireAuth(
      request,
      allow: (u) => u.role == UserRole.admin || u.permissions.canVoidItem,
    );
    if (check.error != null) return check.error!;
    final body =
        await _readJsonBody(request, maxBytes: 16 * 1024) ??
        const <String, dynamic>{};
    final existing = _db.bills.where((b) => b.id == id).firstOrNull;
    if (existing == null) {
      return _jsonResponse(404, {'error': 'Bill not found.'});
    }
    final reason = (body['reason'] ?? 'Voided via LAN').toString().trim();
    final updated = existing.copyWith(
      isVoided: true,
      voidReason: reason.isEmpty ? 'Voided via LAN' : reason,
      voidedByUserId: check.user!.id,
    );
    final next = _upsertById(_db.bills, updated, (b) => b.id);
    await _db.saveBills(next);
    await _appendLog(
      category: AuditCategory.billing,
      severity: AuditSeverity.critical,
      action: 'BILL_VOIDED',
      message: 'Voided bill ${updated.billNumber}: ${updated.voidReason}',
      user: check.user,
      metadata: {'billId': id, 'reason': updated.voidReason},
    );
    await _syncAndBroadcast(WsEventType.billCreated, updated.toJson());
    return _jsonResponse(200, updated.toJson());
  }

  // --- KOTs ---

  Response _handleGetKots(Request request) {
    final check = _requireAuth(request);
    if (check.error != null) return check.error!;
    return _jsonResponse(200, _db.kots.map((k) => k.toJson()).toList());
  }

  Future<Response> _handleCreateKot(Request request) async {
    final check = _requireAuth(
      request,
      allow: (u) => u.role != UserRole.kitchen,
    );
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: _maxStaffBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final actor = check.user!;
    final now = DateTime.now().toUtc();
    final rawId = (body['id'] ?? '').toString().trim();

    KotOrder? kot;
    ({int statusCode, String message})? validationErr;
    TableSession? updatedSession;

    await _db.runExclusive(() async {
      final preview = KotOrder.fromJson({
        ...body,
        'id': rawId.isNotEmpty ? rawId : 'kot-${_uuid.v4().substring(0, 8)}',
        'kotNumber': 'PENDING',
        'createdByUserId': actor.id,
        'createdByName': actor.displayName,
        'createdAt': now.toIso8601String(),
        'updatedAt': now.toIso8601String(),
      });
      validationErr = KotWorkflow.validateNewKot(
        preview,
        sessions: _db.sessions,
        bills: _db.bills,
      );
      if (validationErr != null) return;

      final kotNumber = await _db.allocateNextKotNumber();
      final created = preview.copyWith(kotNumber: kotNumber);
      kot = created;
      final nextKots = _upsertById(_db.kots, created, (k) => k.id, prepend: true);
      await _db.saveKots(nextKots);

      // Atomically link KOT into active TableSession so concurrent multi-waiter orders never collide.
      final sid = created.sessionId?.trim();
      if (sid != null && sid.isNotEmpty) {
        final session = _db.sessions
            .where((s) => s.sessionId == sid && s.isOpen)
            .firstOrNull;
        if (session != null && !session.kotIds.contains(created.id)) {
          updatedSession = session.copyWith(
            kotIds: [...session.kotIds, created.id],
          );
          await _db.saveSessions(
            _upsertById(_db.sessions, updatedSession!, (s) => s.sessionId),
          );
        }
      }
    });

    if (validationErr != null) {
      return _jsonResponse(validationErr!.statusCode, {
        'error': validationErr!.message,
      });
    }
    final createdKot = kot!;

    await _appendLog(
      category: AuditCategory.ordersKot,
      action: 'KOT_CREATED',
      message:
          'Created ${createdKot.kotNumber} (${createdKot.source.label}) for ${createdKot.tableCode ?? 'Counter'}.',
      user: actor,
      metadata: {'kotId': createdKot.id, 'kotNumber': createdKot.kotNumber},
    );
    await _syncAndBroadcast(WsEventType.kotCreated, createdKot.toJson());
    if (updatedSession != null) {
      await broadcastEvent(
        WsEvent(
          type: WsEventType.sessionVerified,
          payload: updatedSession!.toPublicJson(),
          timestamp: now,
          originDeviceId: hostDeviceId,
        ),
      );
    }
    return _jsonResponse(201, createdKot.toJson());
  }

  Future<Response> _handleUpdateKot(Request request, String id) async {
    final check = _requireAuth(request);
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: _maxStaffBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final existing = _db.kots.where((k) => k.id == id).firstOrNull;
    if (existing == null) {
      return _jsonResponse(404, {'error': 'KOT not found.'});
    }
    final now = DateTime.now().toUtc();
    final incoming = KotOrder.fromJson({
      ...existing.toJson(),
      ...body,
      'id': id,
      'kotNumber': existing.kotNumber,
      'updatedAt': now.toIso8601String(),
    });

    final newlyVoidedKot =
        incoming.status == KotStatus.voided &&
        existing.status != KotStatus.voided;
    final prevVoidedCount = existing.items.where((i) => i.isVoided).length;
    final nextVoidedCount = incoming.items.where((i) => i.isVoided).length;
    if ((newlyVoidedKot || nextVoidedCount > prevVoidedCount) &&
        check.user!.role != UserRole.admin &&
        !check.user!.permissions.canVoidItem) {
      return _jsonResponse(403, {
        'error': 'Your account does not have permission to void KOT items.',
      });
    }

    final outcome = KotWorkflow.validateAndNormalizeUpsert(
      existing: existing,
      incoming: incoming,
      now: now,
      sessions: _db.sessions,
      bills: _db.bills,
    );
    if (!outcome.isOk) {
      return _jsonResponse(outcome.statusCode, {
        'error': outcome.errorMessage,
      });
    }
    final updated = outcome.kot!;

    final next = _upsertById(_db.kots, updated, (k) => k.id);
    await _db.saveKots(next);
    await _appendLog(
      category: AuditCategory.ordersKot,
      severity: (newlyVoidedKot || updated.status == KotStatus.voided)
          ? AuditSeverity.warning
          : AuditSeverity.info,
      action: (newlyVoidedKot || updated.status == KotStatus.voided)
          ? 'KOT_VOIDED'
          : 'KOT_UPDATED',
      message: 'Updated ${updated.kotNumber} (${updated.status.label}).',
      user: check.user,
      metadata: {'kotId': id, 'status': updated.status.wireValue},
    );
    await _syncAndBroadcast(WsEventType.kotUpdated, updated.toJson());
    return _jsonResponse(200, updated.toJson());
  }

  Future<Response> _handleToggleKotItemReady(
    Request request,
    String id,
    String itemIndexRaw,
  ) async {
    final check = _requireAuth(request);
    if (check.error != null) return check.error!;
    final itemIndex = int.tryParse(itemIndexRaw);
    if (itemIndex == null) {
      return _jsonResponse(400, {'error': 'Invalid item index.'});
    }
    final now = DateTime.now().toUtc();
    KotOrder? updatedKot;
    KotWorkflowOutcome? outcome;
    var notFound = false;

    await _db.runExclusive(() async {
      final existing = _db.kots.where((k) => k.id == id).firstOrNull;
      if (existing == null) {
        notFound = true;
        return;
      }
      outcome = KotWorkflow.applyToggleItemReady(
        existing,
        itemIndex,
        now,
        sessions: _db.sessions,
        bills: _db.bills,
      );
      if (!outcome!.isOk) return;
      updatedKot = outcome!.kot!;
      await _db.saveKots(_upsertById(_db.kots, updatedKot!, (k) => k.id));
    });

    if (notFound) return _jsonResponse(404, {'error': 'KOT not found.'});
    if (!outcome!.isOk) {
      return _jsonResponse(outcome!.statusCode, {
        'error': outcome!.errorMessage,
      });
    }
    final updated = updatedKot!;
    final item = updated.items[itemIndex];
    await _appendLog(
      category: AuditCategory.ordersKot,
      action: 'KOT_ITEM_READY',
      message:
          '${updated.kotNumber}${updated.tableCode != null ? ' (Table ${updated.tableCode})' : ''}: ${item.name} marked ${item.isDone ? 'Ready' : 'Cooking'}.',
      user: check.user,
      metadata: {
        'kotId': id,
        'itemIndex': itemIndex,
        'isDone': item.isDone,
        'status': updated.status.wireValue,
      },
    );
    await _syncAndBroadcast(WsEventType.kotUpdated, updated.toJson());
    return _jsonResponse(200, updated.toJson());
  }

  Future<Response> _handleToggleKotItemServed(
    Request request,
    String id,
    String itemIndexRaw,
  ) async {
    final check = _requireAuth(request);
    if (check.error != null) return check.error!;
    final itemIndex = int.tryParse(itemIndexRaw);
    if (itemIndex == null) {
      return _jsonResponse(400, {'error': 'Invalid item index.'});
    }
    final now = DateTime.now().toUtc();
    KotOrder? updatedKot;
    KotWorkflowOutcome? outcome;
    var notFound = false;

    await _db.runExclusive(() async {
      final existing = _db.kots.where((k) => k.id == id).firstOrNull;
      if (existing == null) {
        notFound = true;
        return;
      }
      outcome = KotWorkflow.applyToggleItemServed(
        existing,
        itemIndex,
        now,
        sessions: _db.sessions,
        bills: _db.bills,
      );
      if (!outcome!.isOk) return;
      updatedKot = outcome!.kot!;
      await _db.saveKots(_upsertById(_db.kots, updatedKot!, (k) => k.id));
    });

    if (notFound) return _jsonResponse(404, {'error': 'KOT not found.'});
    if (!outcome!.isOk) {
      return _jsonResponse(outcome!.statusCode, {
        'error': outcome!.errorMessage,
      });
    }
    final updated = updatedKot!;
    final item = updated.items[itemIndex];
    await _appendLog(
      category: AuditCategory.ordersKot,
      action: 'KOT_ITEM_SERVED',
      message:
          '${updated.kotNumber}${updated.tableCode != null ? ' (Table ${updated.tableCode})' : ''}: ${item.name} marked ${item.isServed ? 'Served' : 'Processing'}.',
      user: check.user,
      metadata: {
        'kotId': id,
        'itemIndex': itemIndex,
        'isServed': item.isServed,
        'status': updated.status.wireValue,
      },
    );
    await _syncAndBroadcast(WsEventType.kotUpdated, updated.toJson());
    return _jsonResponse(200, updated.toJson());
  }

  Future<Response> _handleServeReadyKotItems(
    Request request,
    String id,
  ) async {
    final check = _requireAuth(request);
    if (check.error != null) return check.error!;
    final now = DateTime.now().toUtc();
    KotOrder? updatedKot;
    KotWorkflowOutcome? outcome;
    var notFound = false;

    await _db.runExclusive(() async {
      final existing = _db.kots.where((k) => k.id == id).firstOrNull;
      if (existing == null) {
        notFound = true;
        return;
      }
      outcome = KotWorkflow.applyServeReadyItems(
        existing,
        now,
        sessions: _db.sessions,
        bills: _db.bills,
      );
      if (!outcome!.isOk) return;
      updatedKot = outcome!.kot!;
      await _db.saveKots(_upsertById(_db.kots, updatedKot!, (k) => k.id));
    });

    if (notFound) return _jsonResponse(404, {'error': 'KOT not found.'});
    if (!outcome!.isOk) {
      return _jsonResponse(outcome!.statusCode, {
        'error': outcome!.errorMessage,
      });
    }
    final updated = updatedKot!;
    await _appendLog(
      category: AuditCategory.ordersKot,
      action: 'KOT_READY_ITEMS_SERVED',
      message:
          'Served ready items on ${updated.kotNumber}${updated.tableCode != null ? ' (Table ${updated.tableCode})' : ''}.',
      user: check.user,
      metadata: {
        'kotId': id,
        'servedLines': updated.servedItemLineCount,
        'cookingLines': updated.cookingItemLineCount,
        'status': updated.status.wireValue,
      },
    );
    await _syncAndBroadcast(WsEventType.kotUpdated, updated.toJson());
    return _jsonResponse(200, updated.toJson());
  }

  Future<Response> _handleUpdateKotStatus(Request request, String id) async {
    final check = _requireAuth(request);
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: 16 * 1024);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final statusRaw = body['status']?.toString();
    if (statusRaw == null || statusRaw.isEmpty) {
      return _jsonResponse(400, {'error': 'Status is required.'});
    }
    final status = KotStatus.fromWire(statusRaw);
    if (status == KotStatus.voided &&
        check.user!.role != UserRole.admin &&
        !check.user!.permissions.canVoidItem) {
      return _jsonResponse(403, {
        'error': 'Your account does not have permission to void KOTs.',
      });
    }
    final now = DateTime.now().toUtc();
    KotOrder? updatedKot;
    KotWorkflowOutcome? outcome;
    var notFound = false;

    await _db.runExclusive(() async {
      final existing = _db.kots.where((k) => k.id == id).firstOrNull;
      if (existing == null) {
        notFound = true;
        return;
      }
      outcome = KotWorkflow.applyStatusChange(
        existing,
        status,
        now,
        sessions: _db.sessions,
        bills: _db.bills,
      );
      if (!outcome!.isOk) return;
      updatedKot = outcome!.kot!;
      await _db.saveKots(_upsertById(_db.kots, updatedKot!, (k) => k.id));
    });

    if (notFound) return _jsonResponse(404, {'error': 'KOT not found.'});
    if (!outcome!.isOk) {
      return _jsonResponse(outcome!.statusCode, {
        'error': outcome!.errorMessage,
      });
    }
    final updated = updatedKot!;
    await _appendLog(
      category: AuditCategory.ordersKot,
      severity: status == KotStatus.voided
          ? AuditSeverity.warning
          : AuditSeverity.info,
      action: 'KOT_STATUS_CHANGED',
      message: '${updated.kotNumber} moved to ${status.label}.',
      user: check.user,
      metadata: {'kotId': id, 'status': status.wireValue},
    );
    await _syncAndBroadcast(WsEventType.kotUpdated, updated.toJson());
    return _jsonResponse(200, updated.toJson());
  }

  // --- Sessions ---

  Response _handleGetSessions(Request request) {
    final check = _requireAuth(request);
    if (check.error != null) return check.error!;
    return _jsonResponse(
      200,
      _db.sessions.map((s) => s.toPublicJson()).toList(),
    );
  }

  Response _handleGetSessionById(Request request, String sessionId) {
    final check = _requireAuth(request);
    if (check.error != null) return check.error!;
    final session = _db.sessions
        .where((s) => s.sessionId == sessionId)
        .firstOrNull;
    if (session == null) {
      return _jsonResponse(404, {'error': 'Session not found.'});
    }
    return _jsonResponse(200, session.toPublicJson());
  }

  Future<Response> _handleUpsertSession(Request request) async {
    final check = _requireAuth(
      request,
      allow: (u) =>
          u.role == UserRole.admin ||
          u.permissions.canVerifyCustomerSession ||
          u.permissions.canCloseSession,
    );
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: _maxStaffBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final rawId = (body['sessionId'] ?? '').toString().trim();
    final existing = rawId.isEmpty
        ? null
        : _db.sessions.where((s) => s.sessionId == rawId).firstOrNull;
    final now = DateTime.now().toUtc();

    final session = TableSession.fromJson({
      ...?existing?.toJson(),
      ...body,
      'sessionId':
          rawId.isNotEmpty ? rawId : 'SES-${_uuid.v4().substring(0, 8)}',
      'token': existing != null
          ? existing.token
          : SecurityUtils.generateToken(byteLength: 32),
      'boundClientIp': existing?.boundClientIp,
      'boundDeviceFingerprint': existing?.boundDeviceFingerprint,
      'previousToken': existing?.previousToken,
      'createdAt': existing?.createdAt.toIso8601String() ?? now.toIso8601String(),
    });
    final isNew = existing == null;
    final next = _upsertById(
      _db.sessions,
      session,
      (s) => s.sessionId,
      prepend: true,
    );
    await _db.saveSessions(next);
    final eventType = switch (session.status) {
      SessionStatus.draftQr => WsEventType.sessionDraftReady,
      SessionStatus.waiterVerified => WsEventType.sessionVerified,
      SessionStatus.closed => WsEventType.sessionClosed,
      SessionStatus.billing => WsEventType.tableUpdated,
    };
    await _appendLog(
      category: AuditCategory.sessions,
      action: isNew ? 'SESSION_CREATED' : 'SESSION_UPDATED',
      message:
          'Session ${session.sessionId} (${session.tableCode}) set to ${session.status.label}.',
      user: check.user,
      metadata: {'sessionId': session.sessionId, 'tableId': session.tableId},
    );
    await _syncAndBroadcast(eventType, session.toPublicJson());
    return _jsonResponse(isNew ? 201 : 200, session.toPublicJson());
  }

  Future<Response> _handleUpdateSession(
    Request request,
    String sessionId,
  ) async {
    final check = _requireAuth(
      request,
      allow: (u) =>
          u.role == UserRole.admin ||
          u.permissions.canVerifyCustomerSession ||
          u.permissions.canCloseSession,
    );
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: _maxStaffBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final existing = _db.sessions
        .where((s) => s.sessionId == sessionId)
        .firstOrNull;
    if (existing == null) {
      return _jsonResponse(404, {'error': 'Session not found.'});
    }
    final updated = TableSession.fromJson({
      ...existing.toJson(),
      ...body,
      'sessionId': sessionId,
      'token': existing.token,
      'boundClientIp': existing.boundClientIp,
      'boundDeviceFingerprint': existing.boundDeviceFingerprint,
      'previousToken': existing.previousToken,
    });
    final next = _upsertById(_db.sessions, updated, (s) => s.sessionId);
    await _db.saveSessions(next);
    final eventType = switch (updated.status) {
      SessionStatus.draftQr => WsEventType.sessionDraftReady,
      SessionStatus.waiterVerified => WsEventType.sessionVerified,
      SessionStatus.closed => WsEventType.sessionClosed,
      SessionStatus.billing => WsEventType.tableUpdated,
    };
    await _syncAndBroadcast(eventType, updated.toPublicJson());
    return _jsonResponse(200, updated.toPublicJson());
  }

  // --- Expenses ---

  Response _handleGetExpenses(Request request) {
    final check = _requireAuth(
      request,
      allow: (u) => u.role == UserRole.admin || u.permissions.canAccessReports,
    );
    if (check.error != null) return check.error!;
    return _jsonResponse(200, _db.expenses.map((e) => e.toJson()).toList());
  }

  Future<Response> _handleUpsertExpense(Request request) async {
    final check = _requireAuth(
      request,
      allow: (u) => u.role == UserRole.admin || u.permissions.canAccessReports,
    );
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: _maxStaffBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final now = DateTime.now().toUtc();
    final rawId = (body['id'] ?? '').toString().trim();
    final expense = ExpenseItem.fromJson({
      ...body,
      'id': rawId.isNotEmpty ? rawId : 'exp-${_uuid.v4().substring(0, 8)}',
      'recordedByUserId': check.user!.id,
      'date': body['date'] ?? now.toIso8601String(),
      'createdAt': body['createdAt'] ?? now.toIso8601String(),
    });
    if (expense.amount < 0 || !expense.amount.isFinite) {
      return _jsonResponse(400, {'error': 'Expense amount must be >= 0.'});
    }
    final isNew = !_db.expenses.any((e) => e.id == expense.id);
    final next = _upsertById(_db.expenses, expense, (e) => e.id, prepend: true);
    await _db.saveExpenses(next);
    await _appendLog(
      category: AuditCategory.billing,
      action: isNew ? 'EXPENSE_CREATED' : 'EXPENSE_UPDATED',
      message:
          '${isNew ? 'Recorded' : 'Updated'} expense "${expense.title}" (${PgFormatters.inr(expense.amount)}).',
      user: check.user,
      metadata: {'expenseId': expense.id, 'amount': expense.amount},
    );
    await _syncAndBroadcast(WsEventType.expenseUpdated, expense.toJson());
    return _jsonResponse(isNew ? 201 : 200, expense.toJson());
  }

  Future<Response> _handleUpdateExpense(Request request, String id) async {
    final check = _requireAuth(
      request,
      allow: (u) => u.role == UserRole.admin || u.permissions.canAccessReports,
    );
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: _maxStaffBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final existing = _db.expenses.where((e) => e.id == id).firstOrNull;
    if (existing == null) {
      return _jsonResponse(404, {'error': 'Expense not found.'});
    }
    final updated = ExpenseItem.fromJson({
      ...existing.toJson(),
      ...body,
      'id': id,
    });
    final next = _upsertById(_db.expenses, updated, (e) => e.id);
    await _db.saveExpenses(next);
    await _syncAndBroadcast(WsEventType.expenseUpdated, updated.toJson());
    return _jsonResponse(200, updated.toJson());
  }

  Future<Response> _handleDeleteExpense(Request request, String id) async {
    final check = _requireAuth(
      request,
      allow: (u) => u.role == UserRole.admin || u.permissions.canAccessReports,
    );
    if (check.error != null) return check.error!;
    final exists = _db.expenses.any((e) => e.id == id);
    if (!exists) return _jsonResponse(404, {'error': 'Expense not found.'});
    final next = _db.expenses.where((e) => e.id != id).toList();
    await _db.saveExpenses(next);
    await _appendLog(
      category: AuditCategory.billing,
      action: 'EXPENSE_DELETED',
      message: 'Deleted expense "$id".',
      user: check.user,
      metadata: {'expenseId': id},
    );
    await _syncAndBroadcast(WsEventType.expenseUpdated, {'deletedId': id});
    return _jsonResponse(200, {'deletedId': id});
  }

  // --- Audit Logs ---

  Response _handleGetLogs(Request request) {
    final check = _requireAuth(
      request,
      allow: (u) =>
          u.role == UserRole.admin ||
          u.permissions.canAccessReports ||
          u.permissions.canManageLanAndBackups,
    );
    if (check.error != null) return check.error!;
    final categoryFilter = request.url.queryParameters['category']?.trim();
    final severityFilter = request.url.queryParameters['severity']?.trim();
    final limitRaw = int.tryParse(request.url.queryParameters['limit'] ?? '');

    Iterable<AuditLog> results = _db.logs;
    if (categoryFilter != null && categoryFilter.isNotEmpty) {
      final cat = AuditCategory.fromWire(categoryFilter);
      results = results.where(
        (l) => l.category == cat || l.category.wireValue == categoryFilter,
      );
    }
    if (severityFilter != null && severityFilter.isNotEmpty) {
      final sev = AuditSeverity.fromWire(severityFilter);
      results = results.where(
        (l) => l.severity == sev || l.severity.wireValue == severityFilter,
      );
    }
    if (limitRaw != null && limitRaw > 0) {
      results = results.take(limitRaw.clamp(1, 500));
    }
    return _jsonResponse(
      200,
      results
          .map(
            (l) => {
              ...l.toJson(),
              'metadata': SecurityUtils.redactSensitiveMap(l.metadata),
            },
          )
          .toList(),
    );
  }

  Future<Response> _handlePostLog(Request request) async {
    final check = _requireAuth(request);
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: 32 * 1024);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});
    final rawMeta = body['metadata'];
    final safeMeta = rawMeta is Map
        ? SecurityUtils.redactSensitiveMap(Map<String, dynamic>.from(rawMeta))
        : const <String, dynamic>{};
    final entry = AuditLog.fromJson({
      ...body,
      'id': (body['id'] ?? '').toString().isNotEmpty ? body['id'] : _uuid.v4(),
      'userId': check.user!.id,
      'userName': check.user!.displayName,
      'userRole': check.user!.role.wireValue,
      'metadata': safeMeta,
      'timestamp': body['timestamp'] ?? DateTime.now().toUtc().toIso8601String(),
    });
    await _db.appendLog(entry);
    await _syncAndBroadcast(WsEventType.logAdded, entry.toJson());
    return _jsonResponse(201, entry.toJson());
  }

  // --- Devices ---

  Response _handleGetDevices(Request request) {
    final check = _requireAuth(
      request,
      allow: (u) =>
          u.role == UserRole.admin ||
          u.role == UserRole.manager ||
          u.permissions.canManageLanAndBackups,
    );
    if (check.error != null) return check.error!;
    return _jsonResponse(
      200,
      connectedDevices.map((d) => d.toJson()).toList(),
    );
  }

  Future<Response> _handleDeleteDevice(
    Request request,
    String deviceId,
  ) async {
    final check = _requireAuth(request, allow: _isAdminOrLanManager);
    if (check.error != null) return check.error!;
    if (deviceId == hostDeviceId) {
      return _jsonResponse(400, {'error': 'Cannot disconnect the Host server.'});
    }
    final kicked = await disconnectDevice(deviceId);
    if (!kicked) {
      return _jsonResponse(404, {'error': 'Device not connected.'});
    }
    return _jsonResponse(200, {'disconnectedId': deviceId});
  }

  // --- Customer Public & Table Session Lifecycle ---

  String? _extractCookie(Request request, String name) {
    final header = request.headers['cookie'];
    if (header == null || header.isEmpty) return null;
    for (final part in header.split(';')) {
      final idx = part.indexOf('=');
      if (idx <= 0) continue;
      final k = part.substring(0, idx).trim();
      if (k == name) {
        final rawVal = part.substring(idx + 1).trim();
        try {
          return Uri.decodeComponent(rawVal);
        } on ArgumentError {
          return null;
        }
      }
    }
    return null;
  }

  String _extractTableSigFromCookieValue(String? cookieVal, String tableId) {
    if (cookieVal == null || cookieVal.isEmpty) return '';
    final colonIdx = cookieVal.indexOf(':');
    if (colonIdx <= 0) return '';
    final cookieTableId = cookieVal.substring(0, colonIdx).trim().toLowerCase();
    if (cookieTableId != tableId.trim().toLowerCase()) return '';
    return cookieVal.substring(colonIdx + 1).trim();
  }

  String _extractTableSig(
    Request request,
    TableModel table, {
    String? bodySig,
  }) {
    final headerSig = request.headers['x-table-sig']?.trim() ?? '';
    if (headerSig.isNotEmpty) return headerSig;
    final querySig = request.url.queryParameters['sig']?.trim() ?? '';
    if (querySig.isNotEmpty) return querySig;
    if (bodySig != null && bodySig.trim().isNotEmpty) return bodySig.trim();
    return _extractTableSigFromCookieValue(
      _extractCookie(request, 'pg_tbl_sig'),
      table.id,
    );
  }

  bool _verifyTableAccess(
    Request request,
    TableModel table, {
    String? bodySig,
  }) {
    if (!_db.config.requireSignedQrUrls) return true;
    final sig = _extractTableSig(request, table, bodySig: bodySig);
    final ok = SecurityUtils.verifyTableQr(
      secret: _db.config.qrSigningSecret,
      tableId: table.id,
      keyVersion: _db.config.qrKeyVersion,
      signature: sig,
    );
    if (!ok) {
      final remoteIp = _extractSocketRemoteIp(request);
      unawaited(
        _appendThrottledSecurityLog(
          key: 'qrsig::$remoteIp::${table.id}',
          action: 'SECURITY_QR_SIG_INVALID',
          message:
              'Rejected unsigned or invalid QR signature request for table ${table.code} from $remoteIp.',
          metadata: {'tableId': table.id, 'ip': remoteIp},
        ),
      );
    }
    return ok;
  }

  bool _matchesCustomerBindingRaw({
    required TableSession session,
    required String remoteIp,
    required String clientFp,
    required String userAgent,
  }) {
    if (!_db.config.bindSessionToClientIp) return true;
    final boundIp = session.boundClientIp?.trim() ?? '';
    if (boundIp.isNotEmpty &&
        PgValidators.normalizeIp(boundIp) != PgValidators.normalizeIp(remoteIp)) {
      return false;
    }
    final boundFp = session.boundDeviceFingerprint?.trim() ?? '';
    if (boundFp.isNotEmpty) {
      if (clientFp.trim().isEmpty) return false;
      final actualFp = SecurityUtils.hashDeviceFingerprint(clientFp, userAgent);
      if (!SecurityUtils.constantTimeEquals(boundFp, actualFp)) return false;
    }
    return true;
  }

  bool _verifyCustomerBinding(Request request, TableSession session) {
    final remoteIp = _extractSocketRemoteIp(request);
    final clientFp = request.headers['x-client-fp'] ?? '';
    final userAgent = request.headers['user-agent'] ?? '';
    final ok = _matchesCustomerBindingRaw(
      session: session,
      remoteIp: remoteIp,
      clientFp: clientFp,
      userAgent: userAgent,
    );
    if (!ok) {
      unawaited(
        _appendThrottledSecurityLog(
          key: 'sessbind::$remoteIp::${session.sessionId}',
          action: 'SESSION_IP_MISMATCH',
          message:
              'Blocked session access for ${session.sessionId} due to IP/device mismatch from $remoteIp.',
          metadata: {'sessionId': session.sessionId, 'ip': remoteIp},
        ),
      );
    }
    return ok;
  }

  Response _handlePublicTable(Request request, String tableId) {
    final table = _findTable(tableId);
    if (table == null) {
      return _jsonResponse(404, {'error': 'Table not found.'});
    }
    if (!_verifyTableAccess(request, table)) {
      return _jsonResponse(403, {
        'error':
            'Invalid or missing table QR signature. Please scan the official QR tent at your table.',
      });
    }

    final categories = _db.menuCategories.where((c) => c.isActive).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final items = _db.menuItems.where((i) => i.isAvailable).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final activeSession = _findActiveSessionForTable(table);
    final cfg = _db.config;

    return _jsonResponse(200, {
      'restaurant': {
        'name': cfg.name,
        'address': cfg.address,
        'phone': cfg.phone,
        'gstin': cfg.gstin,
        'currencySymbol': cfg.currencySymbol,
        'gstEnabledByDefault': cfg.gstEnabledByDefault,
        'defaultGstPercent': cfg.defaultGstPercent,
        'enableCustomerSelfOrder': cfg.enableCustomerSelfOrder,
        'wifiSsid': cfg.wifiSsid,
        'billFooterNote': cfg.billFooterNote,
      },
      'table': {
        'id': table.id,
        'code': table.code,
        'name': table.name,
        'zone': table.zone,
        'capacity': table.capacity,
        'status': table.status.wireValue,
        'qrHeadline': table.qrHeadline,
        'qrAccentColorHex': table.qrAccentColorHex,
        'qrWifiNote': table.qrWifiNote,
        'customLogoBase64': table.customLogoBase64,
      },
      'categories': categories.map((c) => c.toJson()).toList(),
      'items': items.map((i) => i.toJson()).toList(),
      'activeSession': activeSession == null
          ? null
          : {
              'sessionId': activeSession.sessionId,
              'status': activeSession.status.wireValue,
              'kotCount': activeSession.kotIds.length,
              'createdAt': activeSession.createdAt.toIso8601String(),
            },
    });
  }

  Future<Response> _handlePublicCreateDraft(Request request) async {
    final body = await _readJsonBody(request, maxBytes: _maxPublicBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});

    final tableRef = (body['tableId'] ?? '').toString().trim();
    final table = _findTable(tableRef);
    if (table == null) {
      return _jsonResponse(404, {'error': 'Table not found.'});
    }
    if (!_verifyTableAccess(
      request,
      table,
      bodySig: body['sig']?.toString(),
    )) {
      return _jsonResponse(403, {
        'error':
            'Invalid or missing table QR signature. Please scan the official QR tent at your table.',
      });
    }

    // Block clobbering an active verified or billing session on this table.
    final existingActive = _findActiveSessionForTable(table);
    if (existingActive != null &&
        (existingActive.status == SessionStatus.waiterVerified ||
            existingActive.status == SessionStatus.billing)) {
      return _jsonResponse(409, {
        'error':
            'This table already has an active dining session. Please ask your waiter.',
      });
    }

    final resolved = _resolveAuthoritativeItems(body['items']);
    if (resolved.error != null) {
      return _jsonResponse(400, {'error': resolved.error});
    }

    final now = DateTime.now().toUtc();
    final remoteIp = _extractSocketRemoteIp(request);
    final clientFp = request.headers['x-client-fp']?.trim() ?? '';
    final fpHash = clientFp.isNotEmpty
        ? SecurityUtils.hashDeviceFingerprint(
            clientFp,
            request.headers['user-agent'] ?? '',
          )
        : null;

    final sessionId = 'SES-${_uuid.v4().substring(0, 8).toUpperCase()}';
    final token = SecurityUtils.generateToken(byteLength: 32);
    final customerNote = (body['customerNote'] ?? '').toString().trim();
    final guestCountRaw = (body['guestCount'] as num?)?.toInt() ?? 2;
    final guestCount = guestCountRaw.clamp(1, 30);

    final session = TableSession(
      sessionId: sessionId,
      tableId: table.id,
      tableCode: table.code,
      status: SessionStatus.draftQr,
      token: token,
      draftItems: resolved.items,
      customerNote: customerNote.length > 300
          ? customerNote.substring(0, 300)
          : customerNote,
      guestCount: guestCount,
      createdAt: now,
      boundClientIp: remoteIp,
      boundDeviceFingerprint: fpHash,
    );

    final updatedTable = table.copyWith(
      status: TableStatus.draftCart,
      currentSessionId: session.sessionId,
      updatedAt: now,
    );

    await _db.runExclusive(() async {
      await _db.saveSessions([session, ..._db.sessions]);
      await _db.saveTables(
        _upsertById(_db.tables, updatedTable, (t) => t.id),
      );
    });

    final subtotal = PgFormatters.roundMoney(
      resolved.items.fold<double>(0, (sum, item) => sum + item.lineSubtotal),
    );
    final totalTax = PgFormatters.roundMoney(
      resolved.items.fold<double>(0, (sum, item) => sum + item.lineTax),
    );
    final qrPayload = LanNetworkUtils.buildSessionQrPayload(
      sessionId: session.sessionId,
      tableId: table.id,
      tableCode: table.code,
      token: token,
    );

    await _appendLog(
      category: AuditCategory.sessions,
      action: 'SESSION_DRAFT_CREATED',
      message:
          'Customer created QR draft cart $sessionId for table ${table.code} (${resolved.items.length} line items).',
      metadata: {
        'sessionId': sessionId,
        'tableId': table.id,
        'subtotal': subtotal,
      },
    );

    await _syncAndBroadcast(
      WsEventType.sessionDraftReady,
      session.toPublicJson(),
    );
    await broadcastEvent(
      WsEvent(
        type: WsEventType.tableUpdated,
        payload: updatedTable.toJson(),
        timestamp: now,
        originDeviceId: hostDeviceId,
      ),
    );

    return _jsonResponse(201, {
      'sessionId': session.sessionId,
      'token': token,
      'tableId': table.id,
      'tableCode': table.code,
      'status': session.status.wireValue,
      'qrPayload': qrPayload,
      'items': resolved.items.map((i) => i.toJson()).toList(),
      'subtotal': subtotal,
      'totalTax': totalTax,
      'estimatedTotal': PgFormatters.roundMoney(subtotal + totalTax),
      'customerNote': session.customerNote,
    });
  }

  Future<Response> _handlePublicGetSession(
    Request request,
    String sessionId,
  ) async {
    final session = _db.sessions
        .where((s) => s.sessionId == sessionId)
        .firstOrNull;
    if (session == null) {
      return _jsonResponse(404, {'error': 'Session not found.'});
    }

    // Strictly require X-Session-Token header (never accept ?token= in URL query).
    final token = (request.headers['x-session-token'] ?? '').trim();
    if (token.isEmpty) {
      return _jsonResponse(403, {
        'error': 'Session token must be passed via X-Session-Token header.',
      });
    }

    if (!_verifyCustomerBinding(request, session)) {
      return _jsonResponse(403, {
        'error': 'Session is bound to another device on this network.',
      });
    }

    String? rotatedTokenToIssue;
    if (_isValidSessionToken(session, token)) {
      // Valid current token.
    } else if (session.status == SessionStatus.waiterVerified &&
        session.previousToken != null &&
        session.previousToken!.isNotEmpty &&
        SecurityUtils.constantTimeEquals(session.previousToken!, token)) {
      // Same-IP & same-device one-time rotation claim after waiter verification.
      rotatedTokenToIssue = session.token;
      final cleared = session.copyWith(clearPreviousToken: true);
      await _db.saveSessions(
        _upsertById(_db.sessions, cleared, (s) => s.sessionId),
      );
    } else {
      return _jsonResponse(403, {'error': 'Invalid or expired session token.'});
    }

    final linkedKots = _db.kots
        .where(
          (k) =>
              k.sessionId == session.sessionId || session.kotIds.contains(k.id),
        )
        .map(
          (k) => {
            'id': k.id,
            'kotNumber': k.kotNumber,
            'status': k.status.wireValue,
            'source': k.source.wireValue,
            'items': k.items.map((i) => i.toJson()).toList(),
            'notes': k.notes,
            'createdAt': k.createdAt.toIso8601String(),
            'updatedAt': k.updatedAt.toIso8601String(),
          },
        )
        .toList();

    return _jsonResponse(200, {
      'sessionId': session.sessionId,
      'tableId': session.tableId,
      'tableCode': session.tableCode,
      'status': session.status.wireValue,
      'createdAt': session.createdAt.toIso8601String(),
      'verifiedAt': session.verifiedAt?.toIso8601String(),
      'closedAt': session.closedAt?.toIso8601String(),
      'customerNote': session.customerNote,
      'draftItems': session.draftItems.map((i) => i.toJson()).toList(),
      'kots': linkedKots,
      'rotatedToken': ?rotatedTokenToIssue,
    });
  }

  Future<Response> _handleWaiterVerifySession(
    Request request,
    String sessionId,
  ) async {
    final check = _requireAuth(
      request,
      allow: (u) =>
          u.role == UserRole.admin || u.permissions.canVerifyCustomerSession,
    );
    if (check.error != null) return check.error!;
    final body = await _readJsonBody(request, maxBytes: _maxStaffBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});

    final session = _db.sessions
        .where((s) => s.sessionId == sessionId)
        .firstOrNull;
    if (session == null) {
      return _jsonResponse(404, {'error': 'Session not found.'});
    }
    if (session.status == SessionStatus.closed) {
      return _jsonResponse(409, {'error': 'Session is already closed.'});
    }
    if (session.status != SessionStatus.draftQr) {
      return _jsonResponse(409, {
        'error': 'Session is already verified and active.',
      });
    }

    final suppliedToken = body['token']?.toString().trim();
    if (suppliedToken != null &&
        suppliedToken.isNotEmpty &&
        !_isValidSessionToken(session, suppliedToken)) {
      return _jsonResponse(403, {'error': 'Session token mismatch.'});
    }

    // Always derive waiter identity from authenticated Bearer token.
    final waiter = check.user!;
    final waiterId = waiter.id;
    final waiterName = waiter.displayName;

    List<OrderLineItem> items = session.draftItems;
    if (body['items'] != null) {
      final resolved = _resolveAuthoritativeItems(body['items']);
      if (resolved.error != null) {
        return _jsonResponse(400, {'error': resolved.error});
      }
      items = resolved.items;
    }
    if (items.isEmpty) {
      return _jsonResponse(400, {'error': 'Cannot verify an empty order.'});
    }

    final customerNote = body['customerNote'] != null
        ? body['customerNote'].toString().trim()
        : session.customerNote;

    final now = DateTime.now().toUtc();
    final rotatedToken = SecurityUtils.generateToken(byteLength: 32);
    late final KotOrder kot;
    late final TableSession updatedSession;
    TableModel? updatedTable;

    await _db.runExclusive(() async {
      final kotNumber = await _db.allocateNextKotNumber();
      kot = KotOrder(
        id: 'kot-${_uuid.v4().substring(0, 8)}',
        kotNumber: kotNumber,
        sessionId: session.sessionId,
        tableId: session.tableId,
        tableCode: session.tableCode,
        source: KotSource.table,
        status: KotStatus.newOrder,
        items: items,
        createdByUserId: waiterId,
        createdByName: waiterName,
        createdAt: now,
        updatedAt: now,
        notes: customerNote,
      );

      updatedSession = session.copyWith(
        status: SessionStatus.waiterVerified,
        token: rotatedToken,
        previousToken: session.token,
        draftItems: items,
        kotIds: [...session.kotIds, kot.id],
        verifiedByWaiterId: waiterId,
        verifiedByWaiterName: waiterName,
        verifiedAt: now,
        customerNote: customerNote,
      );

      final table = _db.tables
          .where((t) => t.id == session.tableId)
          .firstOrNull;
      if (table != null) {
        updatedTable = table.copyWith(
          status: TableStatus.activeSession,
          currentSessionId: session.sessionId,
          updatedAt: now,
        );
      }

      await _db.saveKots([kot, ..._db.kots]);
      await _db.saveSessions(
        _upsertById(_db.sessions, updatedSession, (s) => s.sessionId),
      );
      if (updatedTable != null) {
        await _db.saveTables(
          _upsertById(_db.tables, updatedTable!, (t) => t.id),
        );
      }
    });

    await _appendLog(
      category: AuditCategory.sessions,
      action: 'SESSION_VERIFIED',
      message:
          '$waiterName verified session $sessionId for table ${session.tableCode} and sent ${kot.kotNumber}.',
      user: waiter,
      metadata: {
        'sessionId': sessionId,
        'kotId': kot.id,
        'kotNumber': kot.kotNumber,
        'waiterId': waiterId,
      },
    );

    await _syncAndBroadcast(
      WsEventType.sessionVerified,
      updatedSession.toPublicJson(),
    );
    await broadcastEvent(
      WsEvent(
        type: WsEventType.kotCreated,
        payload: kot.toJson(),
        timestamp: now,
        originDeviceId: hostDeviceId,
      ),
    );
    if (updatedTable != null) {
      await broadcastEvent(
        WsEvent(
          type: WsEventType.tableUpdated,
          payload: updatedTable!.toJson(),
          timestamp: now,
          originDeviceId: hostDeviceId,
        ),
      );
    }

    return _jsonResponse(200, {
      'session': updatedSession.toPublicJson(),
      'kot': kot.toJson(),
      'table': updatedTable?.toJson(),
    });
  }

  Future<Response> _handlePublicSelfOrder(
    Request request,
    String sessionId,
  ) async {
    final body = await _readJsonBody(request, maxBytes: _maxPublicBodyBytes);
    if (body == null) return _jsonResponse(400, {'error': 'Invalid JSON body'});

    final session = _db.sessions
        .where((s) => s.sessionId == sessionId)
        .firstOrNull;
    if (session == null) {
      return _jsonResponse(404, {'error': 'Session not found.'});
    }

    // Never accept session token from URL query parameters.
    final token = (request.headers['x-session-token'] ?? body['token'] ?? '')
        .toString()
        .trim();

    if (session.status == SessionStatus.closed) {
      return _jsonResponse(403, {
        'error': 'This table session has been closed and its token revoked.',
        'status': session.status.wireValue,
      });
    }
    if (!_verifyCustomerBinding(request, session)) {
      return _jsonResponse(403, {
        'error': 'Session is bound to another device on this network.',
      });
    }
    if (!_isValidSessionToken(session, token)) {
      final isPreRotation =
          session.previousToken != null &&
          session.previousToken!.isNotEmpty &&
          SecurityUtils.constantTimeEquals(session.previousToken!, token);
      return _jsonResponse(403, {
        'error': isPreRotation
            ? 'Session token rotated after verification. Refresh session status to claim new token.'
            : 'Invalid session token.',
        if (isPreRotation) 'tokenRotated': true,
      });
    }
    if (session.status != SessionStatus.waiterVerified) {
      return _jsonResponse(409, {
        'error':
            'Waiter verification is required before adding self-order items.',
        'status': session.status.wireValue,
      });
    }
    if (!_db.config.enableCustomerSelfOrder) {
      return _jsonResponse(403, {
        'error': 'Customer self-ordering is currently disabled.',
      });
    }

    final resolved = _resolveAuthoritativeItems(body['items']);
    if (resolved.error != null) {
      return _jsonResponse(400, {'error': resolved.error});
    }
    final rawNote = (body['note'] ?? '').toString().trim();
    final note = rawNote.length > 300 ? rawNote.substring(0, 300) : rawNote;

    final now = DateTime.now().toUtc();
    late final KotOrder kot;
    late final TableSession updatedSession;
    TableModel? updatedTable;

    await _db.runExclusive(() async {
      final kotNumber = await _db.allocateNextKotNumber();
      kot = KotOrder(
        id: 'kot-${_uuid.v4().substring(0, 8)}',
        kotNumber: kotNumber,
        sessionId: session.sessionId,
        tableId: session.tableId,
        tableCode: session.tableCode,
        source: KotSource.customerSelfOrder,
        status: KotStatus.newOrder,
        items: resolved.items,
        createdByUserId: 'customer-qr',
        createdByName: 'Table ${session.tableCode} QR',
        createdAt: now,
        updatedAt: now,
        notes: note,
      );
      updatedSession = session.copyWith(kotIds: [...session.kotIds, kot.id]);

      final table = _db.tables
          .where((t) => t.id == session.tableId)
          .firstOrNull;
      if (table != null) {
        updatedTable = table.copyWith(updatedAt: now);
      }

      await _db.saveKots([kot, ..._db.kots]);
      await _db.saveSessions(
        _upsertById(_db.sessions, updatedSession, (s) => s.sessionId),
      );
      if (updatedTable != null) {
        await _db.saveTables(
          _upsertById(_db.tables, updatedTable!, (t) => t.id),
        );
      }
    });

    await _appendLog(
      category: AuditCategory.ordersKot,
      action: 'CUSTOMER_SELF_ORDER',
      message:
          'Table ${session.tableCode} placed add-on self-order ${kot.kotNumber}.',
      metadata: {
        'sessionId': sessionId,
        'kotId': kot.id,
        'kotNumber': kot.kotNumber,
        'itemCount': resolved.items.length,
      },
    );

    await _syncAndBroadcast(WsEventType.kotCreated, kot.toJson());
    if (updatedTable != null) {
      await broadcastEvent(
        WsEvent(
          type: WsEventType.tableUpdated,
          payload: updatedTable!.toJson(),
          timestamp: now,
          originDeviceId: hostDeviceId,
        ),
      );
    }

    return _jsonResponse(201, {
      'kot': kot.toJson(),
      'session': updatedSession.toPublicJson(),
    });
  }

  Future<Response> _handleCloseSession(
    Request request,
    String sessionId,
  ) async {
    final session = _db.sessions
        .where((s) => s.sessionId == sessionId)
        .firstOrNull;
    final check = _requireAuth(
      request,
      allow: (u) {
        if (u.role == UserRole.admin || u.permissions.canCloseSession) {
          return true;
        }
        return session?.status == SessionStatus.draftQr &&
            u.permissions.canVerifyCustomerSession;
      },
    );
    if (check.error != null) return check.error!;
    if (session == null) {
      return _jsonResponse(404, {'error': 'Session not found.'});
    }

    final body =
        await _readJsonBody(request, maxBytes: 16 * 1024) ??
        const <String, dynamic>{};

    final now = DateTime.now().toUtc();
    final closedSession = session.copyWith(
      status: SessionStatus.closed,
      token: 'REVOKED_${SecurityUtils.generateToken(byteLength: 16)}',
      clearPreviousToken: true,
      closedAt: now,
    );
    TableModel? freedTable;

    await _db.runExclusive(() async {
      final nextSessions = _upsertById(
        _db.sessions,
        closedSession,
        (s) => s.sessionId,
      );
      final table = _db.tables
          .where((t) => t.id == session.tableId)
          .firstOrNull;
      if (table != null &&
          (table.currentSessionId == null ||
              table.currentSessionId == sessionId)) {
        freedTable = table.copyWith(
          status: TableStatus.free,
          clearSessionId: true,
          updatedAt: now,
        );
      }
      await _db.saveSessions(nextSessions);
      if (freedTable != null) {
        await _db.saveTables(
          _upsertById(_db.tables, freedTable!, (t) => t.id),
        );
      }
    });

    final reason = (body['reason'] ?? 'Session completed').toString().trim();

    await _appendLog(
      category: AuditCategory.sessions,
      action: 'SESSION_CLOSED',
      message:
          'Closed session $sessionId for table ${session.tableCode}: $reason',
      user: check.user,
      metadata: {
        'sessionId': sessionId,
        'tableId': session.tableId,
        'closedByUserId': check.user!.id,
        'reason': reason,
      },
    );

    await _syncAndBroadcast(
      WsEventType.sessionClosed,
      closedSession.toPublicJson(),
    );
    if (freedTable != null) {
      await broadcastEvent(
        WsEvent(
          type: WsEventType.tableUpdated,
          payload: freedTable!.toJson(),
          timestamp: now,
          originDeviceId: hostDeviceId,
        ),
      );
    }

    return _jsonResponse(200, {
      'session': closedSession.toPublicJson(),
      'table': freedTable?.toJson(),
    });
  }

  // --- Offline Customer Web App Hooks ---

  Future<Response> _handleOrderAsset(Request request, String path) async {
    final res = await _customerWebRegistry.handleAsset(path, request.url);
    if (res == null) {
      return _jsonResponse(404, {'error': 'Asset not found.'});
    }
    return Response(
      res.statusCode,
      body: res.body,
      headers: {'Content-Type': res.contentType, ...res.headers},
    );
  }

  Future<Response> _handleOrderPage(Request request, String tableId) async {
    final table = _findTable(tableId);
    if (table == null) {
      return Response.notFound(
        _buildFallbackHtml(
          title: 'Table Not Found',
          subtitle: 'This dining table is not registered on PlateGrid Local.',
          bodyHtml:
              '<p>Please scan the official table QR tent or ask a staff member for assistance.</p>',
        ),
        headers: const {'Content-Type': 'text/html; charset=utf-8'},
      );
    }

    if (!_verifyTableAccess(request, table)) {
      return Response.forbidden(
        _buildFallbackHtml(
          title: 'Invalid or Expired Table QR',
          subtitle:
              'Table QR verification failed for ${_db.config.name}.',
          bodyHtml:
              '<p>For your security, please scan the official QR tent placed on your table or ask your waiter for assistance.</p>',
        ),
        headers: const {'Content-Type': 'text/html; charset=utf-8'},
      );
    }

    final verifiedSig = _extractTableSig(request, table);
    final extraHeaders = <String, String>{};
    if (verifiedSig.isNotEmpty) {
      final cookieVal = Uri.encodeComponent('${table.id}:$verifiedSig');
      extraHeaders['Set-Cookie'] =
          'pg_tbl_sig=$cookieVal; Path=/; HttpOnly; SameSite=Strict';
    }

    final categories = _db.menuCategories.where((c) => c.isActive).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final items = _db.menuItems.where((i) => i.isAvailable).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final activeSession = _findActiveSessionForTable(table);

    // Always pass relative '/ws' — NEVER leak raw LAN IP or untrusted Host header!
    final customResponse = await _customerWebRegistry.buildOrderPage(
      table: table,
      config: _db.config,
      categories: categories,
      items: items,
      activeSession: activeSession,
      wsUrl: '/ws',
    );

    if (customResponse != null) {
      return Response(
        customResponse.statusCode,
        body: customResponse.body,
        headers: {
          'Content-Type': customResponse.contentType,
          ...customResponse.headers,
          ...extraHeaders,
        },
      );
    }

    final menuRows = items.take(20).map((item) {
      return '<div class="row"><span>${LanNetworkUtils.escapeHtml(item.name)}</span>'
          '<span class="mono">${LanNetworkUtils.escapeHtml(PgFormatters.inr(item.price, symbol: _db.config.currencySymbol))}</span></div>';
    }).join();

    return Response.ok(
      _buildFallbackHtml(
        title: _db.config.name,
        subtitle: 'Table ${table.code} · ${table.zone}',
        bodyHtml:
            '<p class="muted">Offline LAN Menu Preview (Customer Web App module ready to register).</p>'
            '<div class="list">$menuRows</div>',
      ),
      headers: {
        'Content-Type': 'text/html; charset=utf-8',
        ...extraHeaders,
      },
    );
  }

  String _buildFallbackHtml({
    required String title,
    required String subtitle,
    required String bodyHtml,
  }) {
    final t = LanNetworkUtils.escapeHtml(title);
    final s = LanNetworkUtils.escapeHtml(subtitle);
    return '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="referrer" content="no-referrer">
<title>$t — PlateGrid Local</title>
<style>
  body{margin:0;background:#F7F5F0;color:#14171F;font-family:system-ui,-apple-system,sans-serif;padding:24px;}
  .card{max-width:520px;margin:0 auto;background:#FFFFFF;border:1px solid #E5E7EB;border-radius:14px;padding:24px;}
  .brand{display:inline-block;background:#FCEEE7;color:#C2511E;font-weight:700;font-size:12px;padding:4px 10px;border-radius:999px;margin-bottom:12px;}
  h1{margin:0 0 6px;font-size:22px;}
  .sub{margin:0 0 18px;color:#475569;font-size:14px;}
  .muted{color:#64748B;font-size:13px;}
  .list{border-top:1px solid #E5E7EB;margin-top:12px;}
  .row{display:flex;justify-content:space-between;padding:10px 0;border-bottom:1px solid #E5E7EB;font-size:14px;}
  .mono{font-family:ui-monospace,Consolas,monospace;font-weight:600;color:#14171F;}
</style>
</head>
<body>
  <div class="card">
    <div class="brand">PlateGrid Local · Offline LAN</div>
    <h1>$t</h1>
    <p class="sub">$s</p>
    $bodyHtml
  </div>
</body>
</html>''';
  }

  // --- Helpers ---

  Future<void> _ensureSigningSecretPersisted() async {
    if (_db.config.qrSigningSecret.trim().isNotEmpty) return;
    await _db.saveConfig(
      _db.config.copyWith(
        qrSigningSecret: SecurityUtils.generateSecretKey(),
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  TableModel? _findTable(String tableIdOrCode) {
    final normalized = tableIdOrCode.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    return _db.tables
        .where(
          (t) =>
              t.id.toLowerCase() == normalized ||
              t.code.toLowerCase() == normalized,
        )
        .firstOrNull;
  }

  TableSession? _findActiveSessionForTable(TableModel table) {
    final currentId = table.currentSessionId;
    if (currentId != null && currentId.isNotEmpty) {
      final matched = _db.sessions
          .where((s) => s.sessionId == currentId && s.isOpen)
          .firstOrNull;
      if (matched != null) return matched;
    }
    return _db.sessions
        .where((s) => s.tableId == table.id && s.isOpen)
        .firstOrNull;
  }

  bool _isValidSessionToken(TableSession session, String supplied) {
    if (supplied.isEmpty ||
        session.token.isEmpty ||
        session.token.startsWith('REVOKED_')) {
      return false;
    }
    return SecurityUtils.constantTimeEquals(session.token, supplied);
  }

  ({List<OrderLineItem> items, String? error}) _resolveAuthoritativeItems(
    Object? rawItems,
  ) {
    if (rawItems is! List || rawItems.isEmpty) {
      return (items: const [], error: 'Order must contain at least one item.');
    }
    if (rawItems.length > 100) {
      return (items: const [], error: 'Too many line items in a single order.');
    }

    final resolved = <OrderLineItem>[];
    for (final rawEntry in rawItems) {
      if (rawEntry is! Map) {
        return (items: const [], error: 'Each line item must be an object.');
      }
      final entry = Map<String, dynamic>.from(rawEntry);
      final menuItemId = (entry['menuItemId'] ?? entry['id'] ?? '')
          .toString()
          .trim();
      final qty = (entry['qty'] as num?)?.toInt() ?? 0;
      if (menuItemId.isEmpty || qty <= 0 || qty > 99) {
        return (
          items: const [],
          error: 'Each item requires a valid menuItemId and qty between 1 and 99.',
        );
      }

      final menuItem = _db.menuItems
          .where((m) => m.id == menuItemId)
          .firstOrNull;
      if (menuItem == null || !menuItem.isAvailable) {
        return (
          items: const [],
          error: 'Menu item "$menuItemId" is not available.',
        );
      }

      final variantNameRaw = entry['variantName']?.toString().trim();
      String? resolvedVariantName;
      double unitPrice = menuItem.price;
      if (variantNameRaw != null && variantNameRaw.isNotEmpty) {
        final variant = menuItem.variants
            .where((v) => v.name.toLowerCase() == variantNameRaw.toLowerCase())
            .firstOrNull;
        if (variant != null) {
          resolvedVariantName = variant.name;
          unitPrice = variant.price;
        }
      }

      final addOns = <OrderAddOn>[];
      final rawAddOns = entry['addOns'];
      if (rawAddOns is List) {
        for (final rawAddOn in rawAddOns) {
          final addOnName = rawAddOn is Map
              ? (rawAddOn['name'] ?? '').toString().trim()
              : rawAddOn.toString().trim();
          if (addOnName.isEmpty) continue;
          final matchedAddOn = menuItem.addOns
              .where((a) => a.name.toLowerCase() == addOnName.toLowerCase())
              .firstOrNull;
          if (matchedAddOn != null) {
            addOns.add(
              OrderAddOn(name: matchedAddOn.name, price: matchedAddOn.price),
            );
          }
        }
      }

      final rawNotes = (entry['notes'] ?? '').toString().trim();
      resolved.add(
        OrderLineItem(
          menuItemId: menuItem.id,
          name: menuItem.name,
          variantName: resolvedVariantName,
          addOns: addOns,
          qty: qty,
          unitPrice: unitPrice,
          gstPercent: menuItem.gstPercent,
          notes: rawNotes.length > 200 ? rawNotes.substring(0, 200) : rawNotes,
          dietaryType: menuItem.dietaryType,
        ),
      );
    }

    return (items: resolved, error: null);
  }

  Future<void> _handleAutoBackupCreated(BackupSnapshot snapshot) async {
    await _appendLog(
      category: AuditCategory.backups,
      action: 'AUTO_BACKUP_CREATED',
      message:
          'Auto-backup snapshot saved: ${snapshot.filename} (${LanNetworkUtils.formatBytes(snapshot.sizeBytes)}).',
      metadata: {
        'filename': snapshot.filename,
        'checksumSha256': snapshot.checksumSha256,
        'sizeBytes': snapshot.sizeBytes,
      },
    );
    await _syncAndBroadcast(WsEventType.logAdded, _db.logs.first.toJson());
  }

  Future<void> _appendLog({
    required AuditCategory category,
    AuditSeverity severity = AuditSeverity.info,
    required String action,
    required String message,
    UserAccount? user,
    Map<String, dynamic> metadata = const {},
  }) async {
    await _db.appendLog(
      AuditLog(
        id: _uuid.v4(),
        timestamp: DateTime.now().toUtc(),
        category: category,
        severity: severity,
        action: action,
        message: message,
        userId: user?.id ?? 'system',
        userName: user?.displayName ?? 'System',
        userRole: user?.role.wireValue ?? 'system',
        deviceId: hostDeviceId,
        metadata: SecurityUtils.redactSensitiveMap(metadata),
      ),
    );
  }

  Future<void> _syncAndBroadcast(
    String eventType,
    Map<String, dynamic> payload,
  ) async {
    final repo = _repository;
    if (repo != null) {
      await repo.reloadFromDatabase();
    }
    await broadcastEvent(
      WsEvent(
        type: eventType,
        payload: payload,
        timestamp: DateTime.now().toUtc(),
        originDeviceId: hostDeviceId,
      ),
    );
  }

  void _pushTelemetryToRepository() {
    final repo = _repository;
    if (repo == null) return;
    repo.setLanStatus(status);
    repo.updateConnectedDevices(isRunning ? connectedDevices : const []);
  }

  Future<Map<String, dynamic>?> _readJsonBody(
    Request request, {
    int maxBytes = _maxStaffBodyBytes,
  }) async {
    final declaredLen = int.tryParse(request.headers['content-length'] ?? '');
    if (declaredLen != null && declaredLen > maxBytes) {
      throw const _PayloadTooLargeException();
    }
    final bytes = <int>[];
    await for (final chunk in request.read()) {
      bytes.addAll(chunk);
      if (bytes.length > maxBytes) {
        throw const _PayloadTooLargeException();
      }
    }
    if (bytes.isEmpty) return const <String, dynamic>{};
    final raw = utf8.decode(bytes);
    if (raw.trim().isEmpty) return const <String, dynamic>{};
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return null;
  }

  Response _jsonResponse(int statusCode, Object? data) {
    return Response(
      statusCode,
      body: jsonEncode(data),
      headers: const {'Content-Type': 'application/json; charset=utf-8'},
    );
  }

  List<T> _upsertById<T>(
    List<T> list,
    T item,
    String Function(T) idOf, {
    bool prepend = false,
  }) {
    final id = idOf(item);
    final idx = list.indexWhere((e) => idOf(e) == id);
    if (idx >= 0) {
      final copy = List<T>.from(list);
      copy[idx] = item;
      return copy;
    }
    return prepend ? [item, ...list] : [...list, item];
  }
}
