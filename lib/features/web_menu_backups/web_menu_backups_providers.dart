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

/// Reactive UI state for local JSON Backup, Auto-Backup scheduling & Restore.
class WebMenuBackupsState {
  const WebMenuBackupsState({
    this.isBackupBusy = false,
    this.isUploadingToCloud = false,
    this.uploadProgress,
    this.snapshots = const [],
    this.lastSavedPath,
    this.noticeMessage,
    this.errorMessage,
  });

  final bool isBackupBusy;
  final bool isUploadingToCloud;
  final CloudUploadProgress? uploadProgress;
  final List<BackupSnapshot> snapshots;
  final String? lastSavedPath;
  final String? noticeMessage;
  final String? errorMessage;

  bool get isBusy => isBackupBusy || isUploadingToCloud;

  WebMenuBackupsState copyWith({
    bool? isBackupBusy,
    bool? isUploadingToCloud,
    CloudUploadProgress? uploadProgress,
    bool clearUploadProgress = false,
    List<BackupSnapshot>? snapshots,
    String? lastSavedPath,
    String? noticeMessage,
    bool clearNotice = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return WebMenuBackupsState(
      isBackupBusy: isBackupBusy ?? this.isBackupBusy,
      isUploadingToCloud: isUploadingToCloud ?? this.isUploadingToCloud,
      uploadProgress: clearUploadProgress
          ? null
          : (uploadProgress ?? this.uploadProgress),
      snapshots: snapshots ?? this.snapshots,
      lastSavedPath: lastSavedPath ?? this.lastSavedPath,
      noticeMessage: clearNotice ? null : (noticeMessage ?? this.noticeMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Manages local auto-backup scheduling, snapshot exports, and verified JSON recovery.
class WebMenuBackupsController extends StateNotifier<WebMenuBackupsState> {
  WebMenuBackupsController({
    required AppDataRepository repository,
    required PlateGridState Function() readAppState,
    bool enableAutoScheduler = true,
  }) : _repo = repository,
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
        dialogTitle: 'Export Dawatos POS Backup (.json)',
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
          text: 'Dawatos POS backup: ${snapshot.filename}',
          subject: 'Dawatos POS Backup',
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
        dialogTitle: 'Select Dawatos POS Backup (.json)',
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

  Future<PickedBackupFile?> loadSnapshotForRestore(
    BackupSnapshot snapshot,
  ) async {
    clearMessages();
    try {
      final rawJson = await _repo.database.readSnapshotJson(snapshot);
      if (rawJson == null || rawJson.trim().isEmpty) {
        state = state.copyWith(
          errorMessage: 'Snapshot file could not be read from local storage.',
        );
        return null;
      }
      final preview = BackupUtils.validateAndPreviewBackup(rawJson);
      return PickedBackupFile(
        filename: snapshot.filename,
        rawJson: rawJson,
        preview: preview,
      );
    } catch (e) {
      state = state.copyWith(
        errorMessage: 'Could not open snapshot file: $e',
      );
      return null;
    }
  }

  Future<BackupSnapshot?> restoreFromBackupJson(
    String rawJson, {
    String? passphrase,
    bool uploadToCloud = true,
    bool replaceRemote = false,
  }) async {
    if (state.isBusy) return null;
    final shouldUpload = uploadToCloud && _getState().cloudStatus.isPaired;
    state = state.copyWith(
      isBackupBusy: true,
      isUploadingToCloud: shouldUpload,
      clearUploadProgress: true,
      clearNotice: true,
      clearError: true,
    );
    try {
      final safety = await _repo.restoreFromBackupJson(
        rawJson,
        passphrase: passphrase,
        uploadToCloud: false,
      );
      String cloudSummary = '';
      if (shouldUpload) {
        try {
          final result = await _repo.uploadLocalDataToCloud(
            replaceRemote: replaceRemote,
            onProgress: (p) {
              if (mounted) {
                state = state.copyWith(uploadProgress: p);
              }
            },
          );
          cloudSummary = ' · ${result.message}';
        } catch (cloudErr) {
          final list = await _repo.listSnapshots();
          final next = _getState();
          if (mounted) {
            state = state.copyWith(
              isBackupBusy: false,
              isUploadingToCloud: false,
              clearUploadProgress: true,
              snapshots: list,
              noticeMessage:
                  'Restored ${next.bills.length} bills, ${next.expenses.length} expenses, '
                  '${next.tables.length} tables & ${next.menuItems.length} menu items locally. '
                  'Safety snapshot: ${safety.filename}',
              errorMessage:
                  'Cloud upload could not finish yet ($cloudErr). Tap "Upload Data to Cloud" to retry.',
            );
          }
          return safety;
        }
      }

      final list = await _repo.listSnapshots();
      final next = _getState();
      if (mounted) {
        state = state.copyWith(
          isBackupBusy: false,
          isUploadingToCloud: false,
          clearUploadProgress: true,
          snapshots: list,
          noticeMessage:
              'Restored ${next.bills.length} bills, ${next.expenses.length} expenses, '
              '${next.tables.length} tables & ${next.menuItems.length} menu items'
              '$cloudSummary. Safety snapshot saved: ${safety.filename}',
        );
      }
      return safety;
    } on BackupValidationException catch (e) {
      if (mounted) {
        state = state.copyWith(
          isBackupBusy: false,
          isUploadingToCloud: false,
          clearUploadProgress: true,
          errorMessage: e.message,
        );
      }
      return null;
    } catch (e) {
      if (mounted) {
        state = state.copyWith(
          isBackupBusy: false,
          isUploadingToCloud: false,
          clearUploadProgress: true,
          errorMessage: 'Restore failed: $e',
        );
      }
      return null;
    }
  }

  /// Directly uploads all current local POS & stock data to Cloud without pausing sync.
  Future<CloudUploadResult?> uploadLocalDataToCloud({
    bool replaceRemote = false,
  }) async {
    if (state.isBusy) return null;
    state = state.copyWith(
      isUploadingToCloud: true,
      clearUploadProgress: true,
      clearNotice: true,
      clearError: true,
    );
    try {
      final result = await _repo.uploadLocalDataToCloud(
        replaceRemote: replaceRemote,
        onProgress: (p) {
          if (mounted) {
            state = state.copyWith(uploadProgress: p);
          }
        },
      );
      final list = await _repo.listSnapshots();
      if (mounted) {
        state = state.copyWith(
          isUploadingToCloud: false,
          clearUploadProgress: true,
          snapshots: list,
          noticeMessage: result.message,
        );
      }
      return result;
    } catch (e) {
      if (mounted) {
        state = state.copyWith(
          isUploadingToCloud: false,
          clearUploadProgress: true,
          errorMessage: 'Cloud upload failed: $e',
        );
      }
      return null;
    }
  }

  @override
  void dispose() {
    _scheduler.dispose();
    super.dispose();
  }
}

/// Primary controller provider for Local Backups & Auto-Backup Scheduling.
final webMenuBackupsControllerProvider =
    StateNotifierProvider<WebMenuBackupsController, WebMenuBackupsState>((ref) {
      final repo = ref.watch(appDataProvider.notifier);
      return WebMenuBackupsController(
        repository: repo,
        readAppState: () => ref.read(appDataProvider),
        enableAutoScheduler: false,
      );
    });
