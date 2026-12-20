import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/storage/json_database.dart';
import '../../core/utils/utils.dart';
import 'lan_client_service.dart';
import 'lan_host_server.dart';
import 'lan_utils.dart';

/// Picked backup JSON bundle ready for validation preview & restore.
class PickedBackupFile {
  const PickedBackupFile({
    required this.filename,
    required this.rawJson,
    required this.preview,
  });

  final String filename;
  final String rawJson;
  final BackupPreviewSummary preview;
}

/// Reactive UI state for the LAN Server & Backup Control Center.
class LanUiState {
  const LanUiState({
    this.selectedMode = AppMode.host,
    this.isBusy = false,
    this.snapshots = const [],
    this.activeStaffSessions = const [],
    this.lastSavedPath,
    this.uptimeSeconds = 0,
    this.noticeMessage,
    this.errorMessage,
  });

  final AppMode selectedMode;
  final bool isBusy;
  final List<BackupSnapshot> snapshots;
  final List<StaffTokenSessionInfo> activeStaffSessions;
  final String? lastSavedPath;
  final int uptimeSeconds;
  final String? noticeMessage;
  final String? errorMessage;

  LanUiState copyWith({
    AppMode? selectedMode,
    bool? isBusy,
    List<BackupSnapshot>? snapshots,
    List<StaffTokenSessionInfo>? activeStaffSessions,
    String? lastSavedPath,
    int? uptimeSeconds,
    String? noticeMessage,
    bool clearNotice = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return LanUiState(
      selectedMode: selectedMode ?? this.selectedMode,
      isBusy: isBusy ?? this.isBusy,
      snapshots: snapshots ?? this.snapshots,
      activeStaffSessions: activeStaffSessions ?? this.activeStaffSessions,
      lastSavedPath: lastSavedPath ?? this.lastSavedPath,
      uptimeSeconds: uptimeSeconds ?? this.uptimeSeconds,
      noticeMessage: clearNotice ? null : (noticeMessage ?? this.noticeMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Shared Host server instance bound to the app's [JsonDatabase] and registries.
final lanHostServerProvider = Provider<LanHostServer>((ref) {
  final db = ref.watch(jsonDatabaseProvider);
  final repo = ref.watch(appDataProvider.notifier);
  final registry = ref.watch(customerWebAppRegistryProvider);
  final deviceId = ref.watch(deviceIdProvider);

  final server = LanHostServer(
    database: db,
    repository: repo,
    customerWebRegistry: registry,
    hostDeviceId: deviceId,
  );
  ref.onDispose(() {
    unawaited(server.stop());
  });
  return server;
});

/// Shared Client sync service instance for LAN terminal mode.
final lanClientServiceProvider = Provider<LanClientService>((ref) {
  final repo = ref.watch(appDataProvider.notifier);
  final deviceId = ref.watch(deviceIdProvider);
  final user = ref.read(currentUserProvider);

  final client = LanClientService(
    repository: repo,
    deviceId: deviceId,
    deviceName: user?.displayName ?? 'Staff Terminal',
    deviceRole: user?.role.wireValue ?? 'staff',
  );
  ref.onDispose(() {
    unawaited(client.dispose());
  });
  return client;
});

/// Orchestrates Host/Client switching, live uptime ticks, device kicks, and backups.
class LanController extends StateNotifier<LanUiState> {
  LanController({
    required this._repository,
    required this._hostServer,
    required this._clientService,
    required this._readAppState,
  }) : super(const LanUiState()) {
    unawaited(refreshSnapshots());
  }

  final AppDataRepository _repository;
  final LanHostServer _hostServer;
  final LanClientService _clientService;
  final PlateGridState Function() _readAppState;
  Timer? _uptimeTimer;

  void clearMessages() {
    state = state.copyWith(clearNotice: true, clearError: true);
  }

  /// Selects Host or Client tab/mode without tearing down silently if unneeded.
  void selectMode(AppMode mode) {
    state = state.copyWith(
      selectedMode: mode,
      clearNotice: true,
      clearError: true,
    );
  }

  /// Starts the embedded LAN Host server and attaches it as active sync delegate.
  Future<bool> startHost({int? port}) async {
    state = state.copyWith(isBusy: true, clearNotice: true, clearError: true);
    try {
      await _clientService.disconnect();

      final targetPort = port ?? _readAppState().config.lanPort;
      if (targetPort != _readAppState().config.lanPort &&
          targetPort > 0 &&
          targetPort <= 65535) {
        await _repository.updateConfig(
          _readAppState().config.copyWith(lanPort: targetPort),
        );
      }

      _repository.registerLanSyncDelegate(_hostServer);
      final lanStatus = await _hostServer.start(port: targetPort);
      _startUptimeTicker();

      state = state.copyWith(
        selectedMode: AppMode.host,
        isBusy: false,
        uptimeSeconds: 0,
        activeStaffSessions: _hostServer.activeStaffSessions,
        noticeMessage:
            'LAN Host running on port ${lanStatus.port} (subnet lock ${_readAppState().config.enableSubnetLock ? 'ON' : 'OFF'}).',
      );
      await refreshSnapshots();
      return true;
    } catch (_) {
      state = state.copyWith(
        isBusy: false,
        errorMessage:
            'Failed to start LAN Host. Verify the port is not in use.',
      );
      return false;
    }
  }

  /// Stops the embedded LAN Host server and switches delegate offline.
  Future<void> stopHost() async {
    state = state.copyWith(isBusy: true, clearNotice: true, clearError: true);
    await _hostServer.stop();
    _repository.registerLanSyncDelegate(null);
    _stopUptimeTicker();
    _repository.setLanStatus(
      _readAppState().lanStatus.copyWith(
        mode: AppMode.offline,
        isOnline: false,
        clearStartedAt: true,
        connectedClientCount: 0,
      ),
    );
    state = state.copyWith(
      isBusy: false,
      uptimeSeconds: 0,
      activeStaffSessions: const [],
      noticeMessage: 'LAN Host server stopped.',
    );
  }

  /// Connects this terminal to a remote Host server in Client Mode.
  Future<bool> connectClient({required String host, required int port}) async {
    state = state.copyWith(isBusy: true, clearNotice: true, clearError: true);
    try {
      if (_hostServer.isRunning) {
        await _hostServer.stop();
      }
      final user = _readAppState().currentUser;
      _repository.registerLanSyncDelegate(_clientService);

      final ok = await _clientService.connect(
        host: host,
        port: port,
        name: user?.displayName ?? 'Staff Terminal',
        role: user?.role.wireValue ?? 'staff',
      );
      if (ok) {
        _startUptimeTicker();
        state = state.copyWith(
          selectedMode: AppMode.client,
          isBusy: false,
          uptimeSeconds: 0,
          noticeMessage: 'Connected to Host at ${_clientService.baseUrl}',
        );
      } else {
        state = state.copyWith(
          selectedMode: AppMode.client,
          isBusy: false,
          errorMessage:
              _readAppState().lanStatus.errorMessage ??
              'Could not connect to Host server.',
        );
      }
      return ok;
    } catch (e) {
      state = state.copyWith(
        isBusy: false,
        errorMessage: 'Connection failed: $e',
      );
      return false;
    }
  }

  /// Connects in Client Mode from a scanned `PLATEGRID_LAN` QR payload.
  Future<bool> connectClientFromQr(String qrData) async {
    final endpoint = LanNetworkUtils.parseQrConnectPayload(qrData);
    if (endpoint == null) {
      state = state.copyWith(
        errorMessage: 'Scanned QR is not a valid PlateGrid Host code.',
      );
      return false;
    }
    return connectClient(host: endpoint.host, port: endpoint.port);
  }

  /// Disconnects from the remote Host server.
  Future<void> disconnectClient() async {
    state = state.copyWith(isBusy: true, clearNotice: true, clearError: true);
    await _clientService.disconnect();
    _repository.registerLanSyncDelegate(null);
    _stopUptimeTicker();
    state = state.copyWith(
      isBusy: false,
      uptimeSeconds: 0,
      noticeMessage: 'Disconnected from LAN Host.',
    );
  }

  /// Admin action to kick a connected WebSocket terminal.
  Future<bool> disconnectDevice(String deviceId) async {
    final ok = await _hostServer.disconnectDevice(deviceId);
    if (ok) {
      state = state.copyWith(
        activeStaffSessions: _hostServer.activeStaffSessions,
        noticeMessage: 'Disconnected device $deviceId.',
      );
    } else {
      state = state.copyWith(errorMessage: 'Device is no longer connected.');
    }
    return ok;
  }

  /// Refreshes active authenticated staff Bearer sessions from the Host server.
  void refreshStaffSessions() {
    state = state.copyWith(
      activeStaffSessions: _hostServer.activeStaffSessions,
    );
  }

  /// Updates security hardening toggles & host alias in `config.json`.
  Future<void> updateSecuritySettings({
    bool? enableSubnetLock,
    bool? requireSignedQrUrls,
    bool? bindSessionToClientIp,
    bool? maskHostIpInUi,
    String? hostAlias,
  }) async {
    if (hostAlias != null) {
      final err = PgValidators.hostAliasOptional(hostAlias);
      if (err != null) {
        state = state.copyWith(errorMessage: err);
        return;
      }
    }
    final current = _readAppState().config;
    final next = current.copyWith(
      enableSubnetLock: enableSubnetLock ?? current.enableSubnetLock,
      requireSignedQrUrls: requireSignedQrUrls ?? current.requireSignedQrUrls,
      bindSessionToClientIp:
          bindSessionToClientIp ?? current.bindSessionToClientIp,
      maskHostIpInUi: maskHostIpInUi ?? current.maskHostIpInUi,
      hostAlias: hostAlias != null ? hostAlias.trim() : current.hostAlias,
      updatedAt: DateTime.now().toUtc(),
    );
    await _repository.updateConfig(next);
    _repository.setLanStatus(
      _readAppState().lanStatus.copyWith(
        hostAlias: next.hostAlias,
        maskHostIp: next.maskHostIpInUi,
      ),
    );
    await _repository.logEvent(
      category: AuditCategory.lanServer,
      action: 'SECURITY_POLICY_UPDATED',
      message:
          'Updated LAN security settings (subnetLock=${next.enableSubnetLock}, signedQR=${next.requireSignedQrUrls}, ipBind=${next.bindSessionToClientIp}, maskIp=${next.maskHostIpInUi}).',
    );
    state = state.copyWith(
      clearError: true,
      noticeMessage: 'LAN security policy updated.',
    );
  }

  /// Rotates the HMAC Table QR signing key and bumps `qrKeyVersion`.
  Future<void> rotateQrSigningKey() async {
    state = state.copyWith(isBusy: true, clearNotice: true, clearError: true);
    try {
      final updated = await _hostServer.rotateQrSigningKey();
      await _repository.reloadFromDatabase();
      state = state.copyWith(
        isBusy: false,
        noticeMessage:
            'Rotated QR signing key to v${updated.qrKeyVersion}. Reprint table QR tents.',
      );
    } catch (_) {
      state = state.copyWith(
        isBusy: false,
        errorMessage: 'Failed to rotate QR signing key.',
      );
    }
  }

  /// Revokes a specific staff Bearer session by JTI.
  Future<void> revokeStaffSession(String jti) async {
    final ok = await _hostServer.revokeStaffSession(jti);
    state = state.copyWith(
      activeStaffSessions: _hostServer.activeStaffSessions,
      noticeMessage: ok ? 'Revoked staff session.' : null,
      errorMessage: ok ? null : 'Session was already revoked or expired.',
    );
  }

  /// Revokes all active LAN staff Bearer tokens immediately.
  Future<void> revokeAllStaffTokens() async {
    final count = await _hostServer.revokeAllStaffTokens();
    state = state.copyWith(
      activeStaffSessions: _hostServer.activeStaffSessions,
      noticeMessage: 'Revoked $count active LAN staff session(s).',
    );
  }

  /// Bans a LAN IP address persistently and disconnects its sessions.
  Future<void> banIp(String ip, {String reason = 'Blocked by admin'}) async {
    final ok = await _hostServer.banIp(ip, reason: reason);
    await _repository.reloadFromDatabase();
    state = state.copyWith(
      activeStaffSessions: _hostServer.activeStaffSessions,
      noticeMessage: ok ? 'Banned IP $ip from LAN Host.' : null,
      errorMessage: ok ? null : 'Could not ban IP "$ip".',
    );
  }

  /// Unbans a previously blocked IP address.
  Future<void> unbanIp(String ip) async {
    final ok = await _hostServer.unbanIp(ip);
    await _repository.reloadFromDatabase();
    state = state.copyWith(
      noticeMessage: ok ? 'Removed $ip from blocklist.' : null,
      errorMessage: ok ? null : 'IP "$ip" was not in blocklist.',
    );
  }

  /// Refreshes local backup snapshots from disk.
  Future<void> refreshSnapshots() async {
    try {
      final list = await _repository.listSnapshots();
      state = state.copyWith(snapshots: list);
    } catch (_) {
      // Ignore transient read errors.
    }
  }

  /// Updates the rolling auto-backup schedule (`0`, `30`, `120`, `1440` min).
  Future<void> setAutoBackupInterval(int minutes) async {
    final nextConfig = _readAppState().config.copyWith(
      autoBackupIntervalMinutes: minutes,
    );
    await _repository.updateConfig(nextConfig);
    _hostServer.refreshAutoBackupSchedule(minutes);
    await _repository.logEvent(
      category: AuditCategory.backups,
      action: 'AUTO_BACKUP_SCHEDULE_UPDATED',
      message:
          'Auto-backup schedule set to ${AutoBackupScheduler.labelForInterval(minutes)}.',
      metadata: {'intervalMinutes': minutes},
    );
    state = state.copyWith(
      noticeMessage:
          'Auto-backup schedule set to ${AutoBackupScheduler.labelForInterval(minutes)}.',
    );
  }

  /// Creates an immediate checksummed JSON snapshot under `backups/`.
  Future<BackupSnapshot?> backupNow() async {
    state = state.copyWith(isBusy: true, clearNotice: true, clearError: true);
    try {
      final snapshot = await _repository.saveSnapshot(reason: 'manual');
      await _repository.logEvent(
        category: AuditCategory.backups,
        action: 'BACKUP_CREATED',
        message: 'Manual backup created: ${snapshot.filename}.',
        metadata: {
          'filename': snapshot.filename,
          'checksumSha256': snapshot.checksumSha256,
          'sizeBytes': snapshot.sizeBytes,
        },
      );
      final list = await _repository.listSnapshots();
      state = state.copyWith(
        isBusy: false,
        snapshots: list,
        lastSavedPath: snapshot.path,
        noticeMessage:
            'Backup saved: ${snapshot.filename} (${LanNetworkUtils.formatBytes(snapshot.sizeBytes)})',
      );
      return snapshot;
    } catch (e) {
      state = state.copyWith(
        isBusy: false,
        errorMessage: 'Backup failed: $e',
      );
      return null;
    }
  }

  /// Exports a full checksummed & HMAC-signed `.json` backup via native save dialog.
  Future<Uri?> exportBackupToFile({String? passphrase}) async {
    state = state.copyWith(isBusy: true, clearNotice: true, clearError: true);
    try {
      final jsonContent = await _repository.database.exportFullBackupJson(
        reason: 'export',
        passphrase: passphrase,
      );
      final fileName =
          'plategrid_backup_${PgFormatters.fileTimestamp(DateTime.now())}.json';
      final uri = await FilePicker.saveFile(
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(jsonContent)),
        mimeType: 'application/json',
        dialogTitle: 'Export PlateGrid Local Backup (.json)',
      );
      state = state.copyWith(
        isBusy: false,
        noticeMessage: uri == null
            ? 'Export cancelled.'
            : 'Backup exported to ${uri.toString()}',
      );
      return uri;
    } catch (_) {
      state = state.copyWith(
        isBusy: false,
        errorMessage: 'Backup export failed.',
      );
      return null;
    }
  }

  /// Shares an existing snapshot file using the OS share sheet.
  Future<void> shareBackupSnapshot(BackupSnapshot snapshot) async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(snapshot.path)],
          text: 'PlateGrid Local backup: ${snapshot.filename}',
          subject: 'PlateGrid Local Backup',
        ),
      );
    } catch (e) {
      state = state.copyWith(errorMessage: 'Share failed: $e');
    }
  }

  /// Opens the native file picker to select and validate a `.json` backup file.
  Future<PickedBackupFile?> pickAndValidateBackup() async {
    clearMessages();
    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: 'Select PlateGrid Local Backup (.json)',
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (picked == null) return null;
      final bytes = await picked.readAsBytes();
      final rawJson = utf8.decode(bytes);
      final preview = LanNetworkUtils.validateAndPreviewBackup(rawJson);
      return PickedBackupFile(
        filename: picked.name,
        rawJson: rawJson,
        preview: preview,
      );
    } catch (e) {
      state = state.copyWith(errorMessage: 'Could not read backup file: $e');
      return null;
    }
  }

  /// Restores database from validated JSON, saves safety snapshot, and broadcasts `FULL_RELOAD`.
  Future<BackupSnapshot?> restoreFromBackupJson(
    String rawJson, {
    String? passphrase,
  }) async {
    state = state.copyWith(isBusy: true, clearNotice: true, clearError: true);
    try {
      final actor = _readAppState().currentUser;
      final safety = await _repository.database.restoreFromBackupJson(
        rawJson,
        actorUserId: actor?.id ?? 'system',
        actorUserName: actor?.displayName ?? 'System',
        actorUserRole: actor?.role.wireValue ?? 'admin',
        passphrase: passphrase,
      );
      await _repository.reloadFromDatabase();
      await _hostServer.broadcastEvent(
        WsEvent(
          type: WsEventType.fullReload,
          payload: _repository.database.exportPublicSyncState(),
          timestamp: DateTime.now().toUtc(),
          originDeviceId: _hostServer.hostDeviceId,
        ),
      );
      final list = await _repository.listSnapshots();
      state = state.copyWith(
        isBusy: false,
        snapshots: list,
        noticeMessage:
            'Restore complete. Safety snapshot saved: ${safety.filename}',
      );
      return safety;
    } on BackupValidationException catch (e) {
      state = state.copyWith(
        isBusy: false,
        errorMessage: e.message,
      );
      return null;
    } catch (_) {
      state = state.copyWith(
        isBusy: false,
        errorMessage: 'Restore failed due to an unexpected error.',
      );
      return null;
    }
  }

  void _startUptimeTicker() {
    _uptimeTimer?.cancel();
    _uptimeTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final started = _readAppState().lanStatus.startedAt;
      if (started == null) return;
      final secs = DateTime.now().toUtc().difference(started.toUtc()).inSeconds;
      state = state.copyWith(
        uptimeSeconds: secs < 0 ? 0 : secs,
        activeStaffSessions: _hostServer.activeStaffSessions,
      );
    });
  }

  void _stopUptimeTicker() {
    _uptimeTimer?.cancel();
    _uptimeTimer = null;
  }

  @override
  void dispose() {
    _stopUptimeTicker();
    super.dispose();
  }
}

/// Primary controller provider for the LAN & Backups module.
final lanControllerProvider = StateNotifierProvider<LanController, LanUiState>((
  ref,
) {
  final repo = ref.watch(appDataProvider.notifier);
  final host = ref.watch(lanHostServerProvider);
  final client = ref.watch(lanClientServiceProvider);
  return LanController(
    repository: repo,
    hostServer: host,
    clientService: client,
    readAppState: () => ref.read(appDataProvider),
  );
});

/// Convenience selector for local backup snapshots.
final lanSnapshotsProvider = Provider<List<BackupSnapshot>>(
  (ref) => ref.watch(lanControllerProvider.select((s) => s.snapshots)),
);
