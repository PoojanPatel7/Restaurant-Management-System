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
import 'backup_utils.dart';
import 'cloud_menu_sync_service.dart';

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

/// Reactive UI state for Live Web Menu sync and JSON Backup & Restore.
class WebMenuBackupsState {
  const WebMenuBackupsState({
    this.isPushingMenu = false,
    this.isCheckingStatus = false,
    this.isBackupBusy = false,
    this.snapshots = const [],
    this.liveStatus,
    this.lastSavedPath,
    this.noticeMessage,
    this.errorMessage,
  });

  final bool isPushingMenu;
  final bool isCheckingStatus;
  final bool isBackupBusy;
  final List<BackupSnapshot> snapshots;
  final LiveCloudMenuStatus? liveStatus;
  final String? lastSavedPath;
  final String? noticeMessage;
  final String? errorMessage;

  bool get isBusy => isPushingMenu || isCheckingStatus || isBackupBusy;

  WebMenuBackupsState copyWith({
    bool? isPushingMenu,
    bool? isCheckingStatus,
    bool? isBackupBusy,
    List<BackupSnapshot>? snapshots,
    LiveCloudMenuStatus? liveStatus,
    String? lastSavedPath,
    String? noticeMessage,
    bool clearNotice = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return WebMenuBackupsState(
      isPushingMenu: isPushingMenu ?? this.isPushingMenu,
      isCheckingStatus: isCheckingStatus ?? this.isCheckingStatus,
      isBackupBusy: isBackupBusy ?? this.isBackupBusy,
      snapshots: snapshots ?? this.snapshots,
      liveStatus: liveStatus ?? this.liveStatus,
      lastSavedPath: lastSavedPath ?? this.lastSavedPath,
      noticeMessage: clearNotice ? null : (noticeMessage ?? this.noticeMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Injectable [CloudMenuSyncService] provider.
final cloudMenuSyncServiceProvider = Provider<CloudMenuSyncService>(
  (ref) => CloudMenuSyncService(),
);

/// Manages Cloud Web Menu publishing, auto-backup scheduling, and JSON recovery.
class WebMenuBackupsController extends StateNotifier<WebMenuBackupsState> {
  WebMenuBackupsController({
    required AppDataRepository repository,
    required CloudMenuSyncService syncService,
    required PlateGridState Function() readAppState,
    bool enableAutoScheduler = true,
  }) : _repo = repository,
       _sync = syncService,
       _getState = readAppState,
       super(const WebMenuBackupsState()) {
    _scheduler = AutoBackupScheduler(
      database: repository.database,
      onSnapshotCreated: (_) => refreshSnapshots(),
    );
    if (enableAutoScheduler) {
      _scheduler.configure(_getState().config.autoBackupIntervalMinutes);
    }
  }

  final AppDataRepository _repo;
  final CloudMenuSyncService _sync;
  final PlateGridState Function() _getState;
  late final AutoBackupScheduler _scheduler;

  /// Starts (or refreshes) the periodic auto-backup timer from current config.
  void ensureAutoBackupScheduled() {
    if (_scheduler.isActive) return;
    _scheduler.configure(_getState().config.autoBackupIntervalMinutes);
  }

  /// Stops any active periodic auto-backup timer.
  void stopAutoBackupScheduler() {
    _scheduler.stop();
  }

  void clearMessages() {
    state = state.copyWith(clearNotice: true, clearError: true);
  }

  /// Pushes ALL current categories, menu items (with availability), tables,
  /// and restaurant settings to the live Firebase hosted menu in one atomic commit.
  Future<CloudMenuPushResult?> pushMenuToLiveWeb() async {
    if (state.isPushingMenu) return null;
    state = state.copyWith(
      isPushingMenu: true,
      clearNotice: true,
      clearError: true,
    );

    try {
      final appState = _getState();
      final pendingCount = appState.config.pendingMenuChanges.length;
      final actorName = appState.currentUser?.displayName ?? 'POS Admin';

      final result = await _sync.pushLiveMenu(
        config: appState.config,
        categories: appState.menuCategories,
        items: appState.menuItems,
        tables: appState.tables,
        pushedBy: actorName,
      );

      await _repo.markMenuSynced(
        version: result.menuVersion,
        pushedAt: result.pushedAt,
      );

      await _repo.logEvent(
        category: AuditCategory.webMenu,
        action: 'LIVE_MENU_PUSHED',
        message:
            'Pushed live web menu v${result.menuVersion} (${result.availableItemCount}/${result.totalItemCount} available dishes across ${result.categoryCount} categories${pendingCount > 0 ? ', $pendingCount queued changes' : ''}).',
        metadata: {
          'menuVersion': result.menuVersion,
          'categoryCount': result.categoryCount,
          'totalItemCount': result.totalItemCount,
          'availableItemCount': result.availableItemCount,
          'pendingCountCleared': pendingCount,
          'hostedUrl': result.hostedUrl,
        },
      );

      state = state.copyWith(
        isPushingMenu: false,
        liveStatus: LiveCloudMenuStatus(
          isLive: true,
          menuVersion: result.menuVersion,
          totalItemCount: result.totalItemCount,
          availableItemCount: result.availableItemCount,
          categoryCount: result.categoryCount,
          pushedAt: result.pushedAt,
          pushedBy: actorName,
          restaurantName: appState.config.name,
        ),
        noticeMessage:
            'Live web menu updated (v${result.menuVersion} · ${result.availableItemCount}/${result.totalItemCount} items available).',
      );
      return result;
    } on CloudMenuSyncException catch (e) {
      state = state.copyWith(isPushingMenu: false, errorMessage: e.message);
      return null;
    } catch (e) {
      state = state.copyWith(
        isPushingMenu: false,
        errorMessage: 'Menu push failed: $e',
      );
      return null;
    }
  }

  /// Fetches live status metadata from Firebase Firestore to verify connectivity.
  Future<LiveCloudMenuStatus?> checkLiveMenuStatus() async {
    if (state.isCheckingStatus) return null;
    state = state.copyWith(
      isCheckingStatus: true,
      clearNotice: true,
      clearError: true,
    );

    try {
      final projectId = _getState().config.firebaseProjectId;
      final status = await _sync.fetchLiveMenuStatus(
        firebaseProjectId: projectId,
      );
      state = state.copyWith(
        isCheckingStatus: false,
        liveStatus: status,
        noticeMessage: status.isLive
            ? 'Live web menu reachable (v${status.menuVersion} · ${status.availableItemCount}/${status.totalItemCount} items live).'
            : 'Firebase is connected, but no menu has been pushed yet. Tap "Push Menu to Live Web" to publish.',
      );
      return status;
    } on CloudMenuSyncException catch (e) {
      state = state.copyWith(isCheckingStatus: false, errorMessage: e.message);
      return null;
    } catch (e) {
      state = state.copyWith(
        isCheckingStatus: false,
        errorMessage: 'Connection test failed: $e',
      );
      return null;
    }
  }

  /// Saves restaurant profile & hosted web menu settings.
  Future<void> updateWebMenuSettings({
    String? restaurantName,
    String? address,
    String? phone,
    String? gstin,
    String? hostedMenuUrl,
    String? firebaseProjectId,
    String? cloudSyncKey,
    bool? hideUnavailableOnWebMenu,
  }) async {
    final current = _getState().config;
    final next = current.copyWith(
      name: restaurantName?.trim().isNotEmpty == true
          ? restaurantName!.trim()
          : current.name,
      address: address != null ? address.trim() : current.address,
      phone: phone != null ? phone.trim() : current.phone,
      gstin: gstin != null ? gstin.trim() : current.gstin,
      hostedMenuUrl: hostedMenuUrl != null
          ? hostedMenuUrl.trim().replaceAll(RegExp(r'/+$'), '')
          : current.hostedMenuUrl,
      firebaseProjectId: firebaseProjectId != null
          ? firebaseProjectId.trim()
          : current.firebaseProjectId,
      cloudSyncKey: cloudSyncKey != null
          ? cloudSyncKey.trim()
          : current.cloudSyncKey,
      hideUnavailableOnWebMenu:
          hideUnavailableOnWebMenu ?? current.hideUnavailableOnWebMenu,
    );
    await _repo.updateConfig(
      next,
      markMenuPendingIfWebFacingChanged: true,
    );
    await _repo.logEvent(
      category: AuditCategory.webMenu,
      action: 'WEB_MENU_SETTINGS_UPDATED',
      message: 'Updated hosted web menu & restaurant display settings.',
      metadata: {
        'hostedMenuUrl': next.hostedMenuUrl,
        'firebaseProjectId': next.firebaseProjectId,
        'hideUnavailableOnWebMenu': next.hideUnavailableOnWebMenu,
      },
    );
    state = state.copyWith(
      clearError: true,
      noticeMessage: 'Web menu settings saved. Push to Live Web to publish changes.',
    );
  }

  /// Marks or releases a table as Pre-Booked locally AND pushes immediately
  /// to Firebase Live Web Hosting so guests scanning that table QR see it live.
  ///
  /// Returns `(updatedTable, pushedLive)`. If offline, local booking still
  /// succeeds and stays queued for the next push.
  Future<(TableModel, bool)> setTablePreBookedLive({
    required String tableId,
    required bool preBooked,
    String guestName = '',
    String bookingTime = '',
    String note = '',
    UserAccount? actor,
  }) async {
    final updated = await _repo.setTablePreBooked(
      tableId: tableId,
      preBooked: preBooked,
      guestName: guestName,
      bookingTime: bookingTime,
      note: note,
      actor: actor,
    );
    final config = _getState().config;
    if (!config.isWebMenuConfigured) {
      return (updated, false);
    }
    final pushed = await pushMenuToLiveWeb();
    return (updated, pushed != null);
  }

  // --- Local JSON Backups ---

  Future<void> refreshSnapshots() async {
    try {
      final list = await _repo.listSnapshots();
      if (mounted) {
        state = state.copyWith(snapshots: list);
      }
    } catch (_) {}
  }

  Future<void> setAutoBackupInterval(int minutes) async {
    final nextConfig = _getState().config.copyWith(
      autoBackupIntervalMinutes: minutes,
    );
    await _repo.updateConfig(nextConfig);
    _scheduler.configure(minutes);
    await _repo.logEvent(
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

  Future<BackupSnapshot?> backupNow() async {
    state = state.copyWith(
      isBackupBusy: true,
      clearNotice: true,
      clearError: true,
    );
    try {
      final snapshot = await _repo.saveSnapshot(reason: 'manual');
      await _repo.logEvent(
        category: AuditCategory.backups,
        action: 'BACKUP_CREATED',
        message: 'Manual backup created: ${snapshot.filename}.',
        metadata: {
          'filename': snapshot.filename,
          'checksumSha256': snapshot.checksumSha256,
          'sizeBytes': snapshot.sizeBytes,
        },
      );
      final list = await _repo.listSnapshots();
      state = state.copyWith(
        isBackupBusy: false,
        snapshots: list,
        lastSavedPath: snapshot.path,
        noticeMessage:
            'Backup saved: ${snapshot.filename} (${BackupUtils.formatBytes(snapshot.sizeBytes)})',
      );
      return snapshot;
    } catch (e) {
      state = state.copyWith(
        isBackupBusy: false,
        errorMessage: 'Backup failed: $e',
      );
      return null;
    }
  }

  Future<Uri?> exportBackupToFile({String? passphrase}) async {
    state = state.copyWith(
      isBackupBusy: true,
      clearNotice: true,
      clearError: true,
    );
    try {
      final jsonContent = await _repo.database.exportFullBackupJson(
        reason: 'export',
        passphrase: passphrase,
      );
      final fileName =
          'plategrid_backup_${PgFormatters.fileTimestamp(DateTime.now())}.json';
      final uri = await FilePicker.saveFile(
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(jsonContent)),
        mimeType: 'application/json',
        dialogTitle: 'Export PlateGrid POS Backup (.json)',
      );
      state = state.copyWith(
        isBackupBusy: false,
        noticeMessage: uri == null
            ? 'Export cancelled.'
            : 'Backup exported to ${uri.toString()}',
      );
      return uri;
    } catch (_) {
      state = state.copyWith(
        isBackupBusy: false,
        errorMessage: 'Backup export failed.',
      );
      return null;
    }
  }

  Future<void> shareBackupSnapshot(BackupSnapshot snapshot) async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(snapshot.path)],
          text: 'PlateGrid POS backup: ${snapshot.filename}',
          subject: 'PlateGrid POS Backup',
        ),
      );
    } catch (e) {
      state = state.copyWith(errorMessage: 'Share failed: $e');
    }
  }

  Future<PickedBackupFile?> pickAndValidateBackup() async {
    clearMessages();
    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: 'Select PlateGrid POS Backup (.json)',
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (picked == null) return null;
      final bytes = await picked.readAsBytes();
      final rawJson = utf8.decode(bytes);
      final preview = BackupUtils.validateAndPreviewBackup(rawJson);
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

  Future<BackupSnapshot?> restoreFromBackupJson(
    String rawJson, {
    String? passphrase,
  }) async {
    state = state.copyWith(
      isBackupBusy: true,
      clearNotice: true,
      clearError: true,
    );
    try {
      final actor = _getState().currentUser;
      final safety = await _repo.database.restoreFromBackupJson(
        rawJson,
        actorUserId: actor?.id ?? 'system',
        actorUserName: actor?.displayName ?? 'System',
        actorUserRole: actor?.role.wireValue ?? 'admin',
        passphrase: passphrase,
      );
      await _repo.reloadFromDatabase();
      final list = await _repo.listSnapshots();
      state = state.copyWith(
        isBackupBusy: false,
        snapshots: list,
        noticeMessage:
            'Restore complete. Safety snapshot saved: ${safety.filename}',
      );
      return safety;
    } on BackupValidationException catch (e) {
      state = state.copyWith(isBackupBusy: false, errorMessage: e.message);
      return null;
    } catch (_) {
      state = state.copyWith(
        isBackupBusy: false,
        errorMessage: 'Restore failed due to an unexpected error.',
      );
      return null;
    }
  }

  @override
  void dispose() {
    _scheduler.dispose();
    super.dispose();
  }
}

/// Primary controller provider for the Live Web Menu & Backups module.
final webMenuBackupsControllerProvider =
    StateNotifierProvider<WebMenuBackupsController, WebMenuBackupsState>((ref) {
      final repo = ref.watch(appDataProvider.notifier);
      final sync = ref.watch(cloudMenuSyncServiceProvider);
      return WebMenuBackupsController(
        repository: repo,
        syncService: sync,
        readAppState: () => ref.read(appDataProvider),
        enableAutoScheduler: false,
      );
    });
