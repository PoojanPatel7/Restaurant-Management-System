import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/storage/json_database.dart';
import 'lan_utils.dart';

/// Web-safe stub for [LanHostServer].
///
/// Browsers cannot bind raw TCP sockets (`dart:io` `HttpServer`). Running on
/// Windows/macOS/Linux/Android/iOS uses `lan_host_server_io.dart` with full
/// embedded `shelf` HTTP + WebSocket hosting.
class LanHostServer implements LanSyncDelegate {
  LanHostServer({
    required JsonDatabase database,
    AppDataRepository? repository,
    CustomerWebAppRegistry? customerWebRegistry,
    this.hostDeviceId = 'host',
    this.heartbeatTimeout = const Duration(seconds: 90),
    this.heartbeatCheckInterval = const Duration(seconds: 30),
  }) : _db = database {
    _backupScheduler = AutoBackupScheduler(database: _db);
  }

  final JsonDatabase _db;
  final String hostDeviceId;
  final Duration heartbeatTimeout;
  final Duration heartbeatCheckInterval;
  late final AutoBackupScheduler _backupScheduler;

  bool get isRunning => false;
  int get port => _db.config.lanPort;
  String get lanIp => '127.0.0.1';
  String get ssid => _db.config.wifiSsid;
  DateTime? get startedAt => null;
  String get baseUrl => 'http://$lanIp:$port';
  String get wsUrl => 'ws://$lanIp:$port/ws';
  AutoBackupScheduler get backupScheduler => _backupScheduler;

  List<LanDevice> get connectedDevices => const [];
  int get connectedClientCount => 0;
  List<StaffTokenSessionInfo> get activeStaffSessions => const [];
  List<String> get bannedIps => _db.config.bannedIps;

  LanStatus get status => LanStatus(
    mode: AppMode.host,
    isOnline: false,
    hostIp: lanIp,
    port: port,
    ssid: ssid,
    hostAlias: _db.config.hostAlias,
    maskHostIp: _db.config.maskHostIpInUi,
    errorMessage:
        'Embedded LAN HTTP server requires native desktop or mobile OS.',
  );

  Future<LanStatus> start({
    int? port,
    String bindAddress = '0.0.0.0',
    String? advertisedIp,
    String? wifiSsid,
  }) async {
    throw UnsupportedError(
      'Embedded LAN HTTP server is unavailable in Chrome/Web preview. '
      'Run on Windows/macOS/Linux/Android/iOS to host on local Wi-Fi.',
    );
  }

  Future<void> stop() async {
    _backupScheduler.stop();
  }

  void refreshAutoBackupSchedule(int intervalMinutes) {
    _backupScheduler.stop();
  }

  Future<bool> disconnectDevice(String deviceId) async => false;

  Future<bool> revokeStaffSession(String jti) async => false;

  Future<int> revokeAllStaffTokens({String reason = 'Revoked by admin'}) async =>
      0;

  Future<bool> banIp(String ip, {String reason = 'Blocked by admin'}) async =>
      false;

  Future<bool> unbanIp(String ip) async => false;

  Future<RestaurantConfig> rotateQrSigningKey() async => _db.config;

  String signTableUrl(TableModel table) =>
      LanNetworkUtils.buildSignedTableOrderUrl(
        host: lanIp,
        port: port,
        table: table,
        config: _db.config,
      );

  @override
  Future<void> broadcastEvent(WsEvent event) async {}

  @override
  Future<bool> forwardMutation({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async => false;
}
