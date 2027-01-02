import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../features/billing/bill_calculator.dart';
import '../models/models.dart';
import '../storage/json_database.dart';
import '../utils/utils.dart';

/// Thrown when a cloud sync mutation or local offline validation fails
/// (HTTP 401/403/405/409/429/503 or unreachable network).
class SyncMutationException implements Exception {
  const SyncMutationException(
    this.message, {
    this.statusCode,
    this.retryAfterSeconds,
  });

  final String message;
  final int? statusCode;
  final int? retryAfterSeconds;

  @override
  String toString() => message;
}

/// Alias kept for features and tests using [PosActionException].
typedef PosActionException = SyncMutationException;

/// Pluggable cloud sync delegate implemented by `CloudSyncService`.
///
/// Keeps `lib/core/` free of circular dependencies on `features/cloud_sync/`.
abstract class SyncDelegate {
  Future<bool> forwardMutation({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  });

  int? get lastMutationStatusCode;
  Map<String, dynamic>? get lastMutationResponseBody;
  String? get lastMutationError;

  Future<void> logout();
  Future<void> drainOutbox();
  Future<void> refreshBootstrap();
  Future<bool> updateDeviceSettings({
    String? deviceId,
    bool? isPrintHost,
    bool? autoPrintBills,
    bool? autoPrintKots,
  });
  Future<void> revokeDevice(String deviceId);
  Future<void> rotateQrKey();
  Future<void> revokeAllStaffTokens();
  Future<CloudUploadResult> uploadLocalDataToCloud({
    void Function(CloudUploadProgress progress)? onProgress,
    bool replaceRemote = false,
  });
}

/// Unified reactive state snapshot exposed across the entire PlateGrid app.
class PlateGridState {
  const PlateGridState({
    required this.config,
    this.accounts = const [],
    this.menuCategories = const [],
    this.menuItems = const [],
    this.tables = const [],
    this.sessions = const [],
    this.pendingQrOrders = const [],
    this.kots = const [],
    this.bills = const [],
    this.expenses = const [],
    this.logs = const [],
    this.stockItems = const [],
    this.stockMovements = const [],
    this.connectedDevices = const [],
    this.reconciliationConflicts = const [],
    this.currentUser,
    this.authToken,
    this.authLockoutUntil,
    this.cloudStatus = const CloudSyncStatus(),
    this.latestQrScanAlert,
    this.latestWaiterCallAlert,
    this.activeWaiterCalls = const [],
    this.isLoading = false,
    this.lastError,
  });

  final RestaurantConfig config;
  final List<UserAccount> accounts;
  final List<MenuCategory> menuCategories;
  final List<MenuItem> menuItems;
  final List<TableModel> tables;
  final List<TableSession> sessions;
  final List<PendingQrOrder> pendingQrOrders;
  final List<KotOrder> kots;
  final List<BillModel> bills;
  final List<ExpenseItem> expenses;
  final List<AuditLog> logs;
  final List<StockItem> stockItems;
  final List<StockMovement> stockMovements;
  final List<PairedDevice> connectedDevices;
  final List<SyncConflictItem> reconciliationConflicts;
  final UserAccount? currentUser;
  final String? authToken;
  final DateTime? authLockoutUntil;
  final CloudSyncStatus cloudStatus;
  final TableQrScanAlert? latestQrScanAlert;
  final WaiterCallAlert? latestWaiterCallAlert;
  final List<WaiterCallAlert> activeWaiterCalls;
  final bool isLoading;
  final String? lastError;

  bool get isAuthenticated => currentUser != null && currentUser!.isActive;

  int get lowStockCount =>
      stockItems.where((s) => s.isActive && s.isLowStock).length;

  int get outOfStockCount =>
      stockItems.where((s) => s.isActive && s.isOutOfStock).length;

  int get stockAttentionCount => lowStockCount + outOfStockCount;

  double get totalStockValuation => double.parse(
    stockItems
        .where((s) => s.isActive)
        .fold<double>(0.0, (sum, s) => sum + s.totalValue)
        .toStringAsFixed(2),
  );

  /// Count of pending customer QR orders/sessions awaiting waiter verification.
  int get pendingDraftSessionsCount =>
      pendingQrOrders.where((o) => o.isPending).length +
      sessions.where((s) => s.status == SessionStatus.draftQr).length;

  /// Count of active KDS tickets (`newOrder`, `preparing`, `ready`).
  int get activeKotCount => kots.where((k) => k.isActiveOnKds).length;

  /// Returns `true` when [kot] belongs to a closed table session or settled bill.
  bool isKotLockedAfterSettlement(KotOrder kot) =>
      KotWorkflow.isKotLockedAfterSettlement(
        kot,
        sessions: sessions,
        bills: bills,
      );

  /// Table-specific pickup alerts for full-ready or split-timing partially-ready KOTs.
  List<ReadyPickupAlert> get readyPickupAlerts =>
      KotWorkflow.computeReadyPickupAlerts(
        kots: kots,
        sessions: sessions,
        bills: bills,
      );

  int get readyToServeKotCount => readyPickupAlerts.length;

  int get readyToServeItemCount =>
      readyPickupAlerts.fold<int>(0, (s, a) => s + a.readyItems.length);

  /// Unsynced menu/catalog changes waiting to be pushed to the live hosted web menu.
  List<String> get pendingMenuChanges => config.pendingMenuChanges;

  bool get hasPendingMenuChanges => config.hasPendingMenuChanges;

  PlateGridState copyWith({
    RestaurantConfig? config,
    List<UserAccount>? accounts,
    List<MenuCategory>? menuCategories,
    List<MenuItem>? menuItems,
    List<TableModel>? tables,
    List<TableSession>? sessions,
    List<PendingQrOrder>? pendingQrOrders,
    List<KotOrder>? kots,
    List<BillModel>? bills,
    List<ExpenseItem>? expenses,
    List<AuditLog>? logs,
    List<StockItem>? stockItems,
    List<StockMovement>? stockMovements,
    List<PairedDevice>? connectedDevices,
    List<SyncConflictItem>? reconciliationConflicts,
    UserAccount? currentUser,
    bool clearCurrentUser = false,
    String? authToken,
    bool clearAuthToken = false,
    DateTime? authLockoutUntil,
    bool clearAuthLockout = false,
    CloudSyncStatus? cloudStatus,
    TableQrScanAlert? latestQrScanAlert,
    bool clearLatestQrScanAlert = false,
    WaiterCallAlert? latestWaiterCallAlert,
    bool clearLatestWaiterCallAlert = false,
    List<WaiterCallAlert>? activeWaiterCalls,
    bool? isLoading,
    String? lastError,
    bool clearError = false,
  }) {
    return PlateGridState(
      config: config ?? this.config,
      accounts: accounts ?? this.accounts,
      menuCategories: menuCategories ?? this.menuCategories,
      menuItems: menuItems ?? this.menuItems,
      tables: tables ?? this.tables,
      sessions: sessions ?? this.sessions,
      pendingQrOrders: pendingQrOrders ?? this.pendingQrOrders,
      kots: kots ?? this.kots,
      bills: bills ?? this.bills,
      expenses: expenses ?? this.expenses,
      logs: logs ?? this.logs,
      stockItems: stockItems ?? this.stockItems,
      stockMovements: stockMovements ?? this.stockMovements,
      connectedDevices: connectedDevices ?? this.connectedDevices,
      reconciliationConflicts:
          reconciliationConflicts ?? this.reconciliationConflicts,
      currentUser: clearCurrentUser ? null : (currentUser ?? this.currentUser),
      authToken: clearAuthToken ? null : (authToken ?? this.authToken),
      authLockoutUntil: clearAuthLockout
          ? null
          : (authLockoutUntil ?? this.authLockoutUntil),
      cloudStatus: cloudStatus ?? this.cloudStatus,
      latestQrScanAlert: clearLatestQrScanAlert
          ? null
          : (latestQrScanAlert ?? this.latestQrScanAlert),
      latestWaiterCallAlert: clearLatestWaiterCallAlert
          ? null
          : (latestWaiterCallAlert ?? this.latestWaiterCallAlert),
      activeWaiterCalls: activeWaiterCalls ?? this.activeWaiterCalls,
      isLoading: isLoading ?? this.isLoading,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

/// Central repository controller backed by encrypted SQLite ([JsonDatabase])
/// + optional cloud [SyncDelegate] with offline Counter PC outbox queueing.
class AppDataRepository extends StateNotifier<PlateGridState> {
  AppDataRepository({
    required JsonDatabase database,
    required this.deviceId,
  }) : _db = database,
       super(_stateFromDb(database));

  static const Uuid _uuid = Uuid();
  static final RegExp _uuidRegExp = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static String? _cloudUuidOrNull(String rawId) {
    final trimmed = rawId.trim();
    return _uuidRegExp.hasMatch(trimmed) ? trimmed : null;
  }
  static const int _maxFailedAuthAttempts = 5;
  static const Duration _authFailureWindow = Duration(minutes: 5);
  static const Duration _baseAuthLockout = Duration(seconds: 60);
  static const Duration _maxAuthLockout = Duration(seconds: 300);
  static const int _maxPendingMenuChanges = 60;

  final JsonDatabase _db;
  final String deviceId;
  SyncDelegate? _syncDelegate;
  Future<void> Function()? _onRemoteLogout;
  final List<DateTime> _failedAuthTimestamps = <DateTime>[];
  int _lockoutEscalationCount = 0;

  JsonDatabase get database => _db;

  /// Read-only snapshot of current floor tables for helper services.
  List<TableModel> get tablesSnapshot => state.tables;

  /// Read-only snapshot of active dining sessions for helper services.
  List<TableSession> get sessionsSnapshot => state.sessions;

  /// `true` when this terminal is paired to a cloud restaurant backend.
  bool get isCloudPaired => state.cloudStatus.isPaired;

  /// `true` when paired AND connected to the cloud API.
  bool get isCloudOnline =>
      state.cloudStatus.isOnline && _syncDelegate != null;

  bool get _shouldDelegateToCloud =>
      state.cloudStatus.isOnline && _syncDelegate != null;

  bool get _isPairedOffline =>
      state.cloudStatus.isPaired && !state.cloudStatus.isOnline;

  Future<Map<String, dynamic>?> _forwardOrThrow({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async {
    final delegate = _syncDelegate;
    if (delegate == null) {
      throw const SyncMutationException(
        'Cloud sync delegate is not connected.',
        statusCode: 503,
      );
    }
    final ok = await delegate.forwardMutation(
      method: method,
      path: path,
      body: body,
    );
    final statusCode = delegate.lastMutationStatusCode;
    final respBody = delegate.lastMutationResponseBody;
    final error = delegate.lastMutationError;
    if (!ok) {
      final retryAfter = (respBody?['retryAfterSeconds'] as num?)?.toInt();
      if (statusCode == 429 && retryAfter != null && retryAfter > 0) {
        applyExternalAuthLockout(Duration(seconds: retryAfter));
      }
      final err =
          error ??
          respBody?['detail']?.toString() ??
          respBody?['error']?.toString() ??
          (statusCode != null
              ? 'Cloud server rejected request (HTTP $statusCode).'
              : 'Unable to reach cloud backend.');
      if (mounted) {
        state = state.copyWith(lastError: err);
      }
      throw SyncMutationException(
        err,
        statusCode: statusCode,
        retryAfterSeconds: retryAfter,
      );
    }
    if (mounted && state.lastError != null) {
      state = state.copyWith(clearError: true);
    }
    return respBody;
  }

  Future<void> _invokeLogoutHook() async {
    final hook = _onRemoteLogout;
    if (hook != null) {
      try {
        await hook();
        return;
      } catch (_) {}
    }
    final delegate = _syncDelegate;
    if (delegate != null && state.cloudStatus.isPaired) {
      try {
        await delegate.logout();
      } catch (_) {}
    }
  }

  /// Remaining brute-force cooldown duration, or `null` when unlocked.
  Duration? get authLockoutRemaining {
    final until = state.authLockoutUntil;
    if (until == null) return null;
    final remaining = until.difference(DateTime.now().toUtc());
    if (remaining <= Duration.zero) return null;
    return remaining;
  }

  bool get isAuthLockedOut => authLockoutRemaining != null;

  /// Registers an async logout hook (revoking cloud JWT/refresh session).
  void registerLogoutHook(Future<void> Function()? hook) {
    _onRemoteLogout = hook;
  }

  /// Uploads current local/restored POS collections & inventory directly to Cloud.
  Future<CloudUploadResult> uploadLocalDataToCloud({
    void Function(CloudUploadProgress progress)? onProgress,
    bool replaceRemote = false,
  }) async {
    final delegate = _syncDelegate;
    if (!state.cloudStatus.isPaired || delegate == null) {
      throw const SyncMutationException(
        'Pair this terminal with Dawatos Cloud before uploading data.',
        statusCode: 503,
      );
    }
    await _db.setMetaValue('local_restore_hold', '0');
    return delegate.uploadLocalDataToCloud(
      onProgress: onProgress,
      replaceRemote: replaceRemote,
    );
  }

  /// Stores or clears the active cloud Bearer access token without logging it.
  void setAuthToken(String? token) {
    if (!mounted) return;
    final clean = token?.trim();
    if (clean == null || clean.isEmpty) {
      state = state.copyWith(clearAuthToken: true);
    } else {
      state = state.copyWith(authToken: clean);
    }
  }

  /// Public read-only snapshot of the current repository state.
  PlateGridState get snapshot => state;

  /// Applies a server-enforced lockout cooldown (e.g. HTTP 429 `Retry-After`).
  void applyExternalAuthLockout(Duration duration) {
    if (!mounted || duration <= Duration.zero) return;
    final until = DateTime.now().toUtc().add(duration);
    state = state.copyWith(authLockoutUntil: until);
  }

  /// Clears any expired or resolved auth lockout state.
  void clearAuthLockout() {
    _failedAuthTimestamps.clear();
    _lockoutEscalationCount = 0;
    if (mounted && state.authLockoutUntil != null) {
      state = state.copyWith(clearAuthLockout: true);
    }
  }

  String _sanitizeLogInput(String raw) {
    final stripped = raw
        .replaceAll(RegExp(r'[\r\n\t\x00-\x1F\x7F]'), ' ')
        .trim();
    return stripped.length > 64 ? stripped.substring(0, 64) : stripped;
  }

  Future<void> _recordFailedAuthAttempt(String method) async {
    final now = DateTime.now().toUtc();
    final cutoff = now.subtract(_authFailureWindow);
    _failedAuthTimestamps.removeWhere((t) => t.isBefore(cutoff));
    _failedAuthTimestamps.add(now);
    if (_failedAuthTimestamps.length >= _maxFailedAuthAttempts) {
      _lockoutEscalationCount++;
      final factor = 1 << (_lockoutEscalationCount - 1).clamp(0, 3);
      final rawSeconds = _baseAuthLockout.inSeconds * factor;
      final clampedSeconds = rawSeconds.clamp(
        _baseAuthLockout.inSeconds,
        _maxAuthLockout.inSeconds,
      );
      final until = now.add(Duration(seconds: clampedSeconds));
      _failedAuthTimestamps.clear();
      if (mounted) {
        state = state.copyWith(authLockoutUntil: until);
      }
      await logEvent(
        category: AuditCategory.auth,
        severity: AuditSeverity.critical,
        action: 'AUTH_LOCKOUT',
        message:
            'Terminal temporarily locked for ${clampedSeconds}s after $_maxFailedAuthAttempts failed $method login attempts.',
        metadata: {'method': method, 'cooldownSeconds': clampedSeconds},
      );
    }
  }

  static PlateGridState _stateFromDb(JsonDatabase db) {
    final hasCloudPair =
        db.config.restaurantId.trim().isNotEmpty &&
        db.config.cloudApiBaseUrl.trim().isNotEmpty;
    return PlateGridState(
      config: db.config,
      accounts: db.accounts,
      menuCategories: db.menuCategories,
      menuItems: db.menuItems,
      tables: db.tables,
      sessions: db.sessions,
      kots: db.kots,
      bills: db.bills,
      expenses: db.expenses,
      logs: db.logs,
      stockItems: db.stockItems,
      stockMovements: db.stockMovements,
      cloudStatus: CloudSyncStatus(
        mode: hasCloudPair ? AppMode.offlineCounter : AppMode.unpaired,
        isOnline: false,
        isPaired: hasCloudPair,
        cloudApiBaseUrl: db.config.cloudApiBaseUrl,
        publicOrderBaseUrl: db.config.publicOrderBaseUrl,
        restaurantId: db.config.restaurantId,
        restaurantSlug: db.config.slug,
        restaurantName: db.config.name,
        deviceName: db.config.hostDeviceName,
      ),
    );
  }

  /// Registers or clears the cloud sync delegate.
  void registerSyncDelegate(SyncDelegate? delegate) {
    _syncDelegate = delegate;
  }

  /// Updates live cloud sync status telemetry.
  void setCloudStatus(CloudSyncStatus status) {
    if (!mounted) return;
    state = state.copyWith(cloudStatus: status);
  }

  /// Updates paired terminal device list (and syncs connected device count badge).
  void updatePairedDevices(List<PairedDevice> devices) {
    if (!mounted) return;
    final activeCount = devices.where((d) => !d.isRevoked).length;
    state = state.copyWith(
      connectedDevices: List.unmodifiable(devices),
      cloudStatus: state.cloudStatus.copyWith(connectedDeviceCount: activeCount),
    );
  }

  void setPendingQrOrders(List<PendingQrOrder> orders) {
    if (!mounted) return;
    state = state.copyWith(pendingQrOrders: List.unmodifiable(orders));
  }

  /// Reloads outbox pending count and reconciliation conflicts from SQLite.
  Future<void> refreshOutboxAndConflicts() async {
    if (!_db.isInitialized || !mounted) return;
    final pendingCount = await _db.countPendingOutbox();
    final conflicts = await _db.listConflicts();
    if (!mounted) return;
    state = state.copyWith(
      reconciliationConflicts: conflicts,
      cloudStatus: state.cloudStatus.copyWith(
        pendingOutboxCount: pendingCount,
        conflictCount: conflicts.length,
      ),
    );
  }

  /// Dismisses a reconciled offline conflict banner item in SQLite.
  Future<void> dismissConflict(String idempotencyKey) async {
    await _db.resolveConflict(idempotencyKey);
    await refreshOutboxAndConflicts();
  }

  /// Reloads all 9 collections + SQLite outbox/conflicts from disk into reactive state.
  ///
  /// When [preserveActiveSession] is `true` (such as right after restoring a
  /// JSON backup), the currently authenticated operator is NEVER logged out even
  /// if the restored backup came from another device or uses different user IDs.
  Future<void> reloadFromDatabase({bool preserveActiveSession = false}) async {
    await _db.reload();
    final pendingCount = await _db.countPendingOutbox();
    final conflicts = await _db.listConflicts();
    if (!mounted) return;

    final previousUser = state.currentUser;
    final previousConfig = state.config;
    var nextAccounts = _db.accounts;
    var nextConfig = _db.config;

    UserAccount? resolvedUser;
    if (previousUser != null) {
      final byId = nextAccounts
          .where((a) => a.id == previousUser.id && a.isActive)
          .firstOrNull;
      if (byId != null) {
        resolvedUser = _preserveLocalLegalAcceptance(byId, previousUser);
      } else if (preserveActiveSession) {
        final normalizedUsername = previousUser.username.trim().toLowerCase();
        final byUsernameIdx = nextAccounts.indexWhere(
          (a) =>
              a.isActive &&
              a.username.trim().toLowerCase() == normalizedUsername,
        );
        if (byUsernameIdx >= 0) {
          final matched = nextAccounts[byUsernameIdx];
          final merged = matched.copyWith(
            id: previousUser.id,
            displayName: previousUser.displayName.isNotEmpty
                ? previousUser.displayName
                : matched.displayName,
            role: previousUser.role,
            permissions: previousUser.permissions,
            pinSalt: matched.pinSalt.isNotEmpty
                ? matched.pinSalt
                : previousUser.pinSalt,
            pinHash: matched.pinHash.isNotEmpty
                ? matched.pinHash
                : previousUser.pinHash,
            passwordSalt: matched.passwordSalt.isNotEmpty
                ? matched.passwordSalt
                : previousUser.passwordSalt,
            passwordHash: matched.passwordHash.isNotEmpty
                ? matched.passwordHash
                : previousUser.passwordHash,
            isActive: true,
          );
          resolvedUser = _preserveLocalLegalAcceptance(merged, previousUser);
          final updated = List<UserAccount>.from(nextAccounts);
          updated[byUsernameIdx] = resolvedUser;
          nextAccounts = updated;
          await _db.saveAccounts(nextAccounts);
        } else {
          resolvedUser = _preserveLocalLegalAcceptance(
            previousUser,
            previousUser,
          );
          nextAccounts = [resolvedUser, ...nextAccounts];
          await _db.saveAccounts(nextAccounts);
        }
      }
    }

    if (preserveActiveSession) {
      final needsCloudMetaPatch =
          (nextConfig.cloudApiBaseUrl.trim().isEmpty &&
              previousConfig.cloudApiBaseUrl.trim().isNotEmpty) ||
          (nextConfig.pairingCode.trim().isEmpty &&
              previousConfig.pairingCode.trim().isNotEmpty) ||
          ((nextConfig.ownerEmail?.trim().isEmpty ?? true) &&
              (previousConfig.ownerEmail?.trim().isNotEmpty ?? false)) ||
          ((nextConfig.customMenuUrl?.trim().isEmpty ?? true) &&
              (previousConfig.customMenuUrl?.trim().isNotEmpty ?? false));
      if (needsCloudMetaPatch) {
        nextConfig = nextConfig.copyWith(
          cloudApiBaseUrl: nextConfig.cloudApiBaseUrl.trim().isNotEmpty
              ? nextConfig.cloudApiBaseUrl
              : previousConfig.cloudApiBaseUrl,
          pairingCode: nextConfig.pairingCode.trim().isNotEmpty
              ? nextConfig.pairingCode
              : previousConfig.pairingCode,
          ownerEmail: (nextConfig.ownerEmail?.trim().isNotEmpty ?? false)
              ? nextConfig.ownerEmail
              : previousConfig.ownerEmail,
          customMenuUrl: (nextConfig.customMenuUrl?.trim().isNotEmpty ?? false)
              ? nextConfig.customMenuUrl
              : previousConfig.customMenuUrl,
          menuUrlMode: (nextConfig.customMenuUrl?.trim().isNotEmpty ?? false)
              ? nextConfig.menuUrlMode
              : previousConfig.menuUrlMode,
        );
        await _db.saveConfig(nextConfig);
      }
    }

    if (!mounted) return;
    final keepUser = resolvedUser != null && resolvedUser.isActive;
    state = state.copyWith(
      config: nextConfig,
      accounts: nextAccounts,
      menuCategories: _db.menuCategories,
      menuItems: _db.menuItems,
      tables: _db.tables,
      sessions: _db.sessions,
      kots: _db.kots,
      bills: _db.bills,
      expenses: _db.expenses,
      logs: _db.logs,
      stockItems: _db.stockItems,
      stockMovements: _db.stockMovements,
      reconciliationConflicts: conflicts,
      cloudStatus: state.cloudStatus.copyWith(
        restaurantName: nextConfig.name,
        publicOrderBaseUrl: nextConfig.publicOrderBaseUrl,
        pendingOutboxCount: pendingCount,
        conflictCount: conflicts.length,
      ),
      currentUser: keepUser ? resolvedUser : null,
      clearCurrentUser: previousUser != null && !keepUser,
      clearError: true,
    );
  }

  // --- Live Web Menu Pending Change Tracking ---

  /// Appends a pending live-menu change summary and persists it to `config.json`.
  Future<void> recordPendingMenuChange(String summary) async {
    final clean = summary.trim();
    if (clean.isEmpty) return;
    final current = List<String>.from(state.config.pendingMenuChanges);
    current.insert(0, clean);
    if (current.length > _maxPendingMenuChanges) {
      current.removeRange(_maxPendingMenuChanges, current.length);
    }
    final nextConfig = state.config.copyWith(
      pendingMenuChanges: current,
      updatedAt: DateTime.now().toUtc(),
    );
    await _db.saveConfig(nextConfig);
    if (mounted) {
      state = state.copyWith(config: nextConfig);
    }
  }

  /// Marks all pending menu changes as pushed to the live hosted web menu.
  Future<void> markMenuSynced({
    required int version,
    required DateTime pushedAt,
  }) async {
    final nextConfig = state.config.copyWith(
      liveMenuVersion: version,
      lastMenuPushAt: pushedAt.toUtc(),
      pendingMenuChanges: const [],
      updatedAt: DateTime.now().toUtc(),
    );
    await _db.saveConfig(nextConfig);
    if (mounted) {
      state = state.copyWith(config: nextConfig);
    }
  }

  // --- Auth ---

  /// Signs in locally using username + PIN (used in standalone/unpaired tests).
  Future<UserAccount?> loginWithPin({
    required String username,
    required String pin,
  }) async {
    if (isAuthLockedOut) return null;
    if (state.authLockoutUntil != null) {
      state = state.copyWith(clearAuthLockout: true);
    }
    final normalized = username.trim().toLowerCase();
    final safeUser = _sanitizeLogInput(username);
    final account = state.accounts
        .where((a) => a.isActive && a.username.toLowerCase() == normalized)
        .firstOrNull;
    if (account == null ||
        account.pinSalt.isEmpty ||
        account.pinHash.isEmpty ||
        !SecurityUtils.verifySecret(pin, account.pinSalt, account.pinHash)) {
      await logEvent(
        category: AuditCategory.auth,
        severity: AuditSeverity.warning,
        action: 'LOGIN_FAILED',
        message: 'Failed PIN login attempt for "$safeUser".',
      );
      await _recordFailedAuthAttempt('PIN');
      return null;
    }
    clearAuthLockout();
    state = state.copyWith(currentUser: account, clearError: true);
    await logEvent(
      category: AuditCategory.auth,
      action: 'LOGIN_PIN',
      message: '${account.displayName} signed in with PIN.',
      user: account,
    );
    return account;
  }

  /// Signs in locally using username + password (used in standalone/unpaired tests).
  Future<UserAccount?> loginWithPassword({
    required String username,
    required String password,
  }) async {
    if (isAuthLockedOut) return null;
    if (state.authLockoutUntil != null) {
      state = state.copyWith(clearAuthLockout: true);
    }
    final normalized = username.trim().toLowerCase();
    final safeUser = _sanitizeLogInput(username);
    final account = state.accounts
        .where((a) => a.isActive && a.username.toLowerCase() == normalized)
        .firstOrNull;
    if (account == null ||
        account.passwordSalt.isEmpty ||
        account.passwordHash.isEmpty ||
        !SecurityUtils.verifySecret(
          password,
          account.passwordSalt,
          account.passwordHash,
        )) {
      await logEvent(
        category: AuditCategory.auth,
        severity: AuditSeverity.warning,
        action: 'LOGIN_FAILED',
        message: 'Failed password login attempt for "$safeUser".',
      );
      await _recordFailedAuthAttempt('password');
      return null;
    }
    clearAuthLockout();
    state = state.copyWith(currentUser: account, clearError: true);
    await logEvent(
      category: AuditCategory.auth,
      action: 'LOGIN_PASSWORD',
      message: '${account.displayName} signed in with password.',
      user: account,
    );
    return account;
  }

  /// Fast floor-staff sign-in by unique PIN across active accounts.
  Future<UserAccount?> loginByPinOnly(String pin) async {
    if (isAuthLockedOut) return null;
    if (state.authLockoutUntil != null) {
      state = state.copyWith(clearAuthLockout: true);
    }
    final match = state.accounts
        .where(
          (a) =>
              a.isActive &&
              a.pinSalt.isNotEmpty &&
              a.pinHash.isNotEmpty &&
              SecurityUtils.verifySecret(pin, a.pinSalt, a.pinHash),
        )
        .firstOrNull;
    if (match == null) {
      await logEvent(
        category: AuditCategory.auth,
        severity: AuditSeverity.warning,
        action: 'LOGIN_PIN_FAILED',
        message: 'Unrecognized quick-PIN entered.',
      );
      await _recordFailedAuthAttempt('quick-PIN');
      return null;
    }
    clearAuthLockout();
    state = state.copyWith(currentUser: match, clearError: true);
    await logEvent(
      category: AuditCategory.auth,
      action: 'LOGIN_QUICK_PIN',
      message: '${match.displayName} signed in via quick PIN.',
      user: match,
    );
    return match;
  }

  /// Explicitly sets the active authenticated user and optional cloud token.
  UserAccount _preserveLocalLegalAcceptance(
    UserAccount incoming,
    UserAccount? previous,
  ) {
    final fallback =
        previous ??
        state.accounts.where((a) => a.id == incoming.id).firstOrNull ??
        _db.accounts.where((a) => a.id == incoming.id).firstOrNull;
    if (fallback == null) return incoming;
    return incoming.copyWith(
      acceptedPrivacyVersion:
          incoming.acceptedPrivacyVersion ?? fallback.acceptedPrivacyVersion,
      acceptedPrivacyAt:
          incoming.acceptedPrivacyAt ?? fallback.acceptedPrivacyAt,
      acceptedTermsVersion:
          incoming.acceptedTermsVersion ?? fallback.acceptedTermsVersion,
      acceptedTermsAt: incoming.acceptedTermsAt ?? fallback.acceptedTermsAt,
    );
  }

  void setCurrentUser(UserAccount? user, {String? authToken}) {
    if (!mounted) return;
    if (user == null || !user.isActive) {
      state = state.copyWith(clearCurrentUser: true, clearAuthToken: true);
    } else {
      clearAuthLockout();
      final hydratedUser = _preserveLocalLegalAcceptance(user, null);
      final cleanToken = authToken?.trim();
      state = state.copyWith(
        currentUser: hydratedUser,
        authToken: (cleanToken != null && cleanToken.isNotEmpty)
            ? cleanToken
            : null,
        clearAuthToken: cleanToken == null || cleanToken.isEmpty,
        clearError: true,
      );
    }
  }

  /// Locks the terminal immediately, revoking active cloud session state if paired.
  Future<void> lockSession({String reason = 'manual'}) async {
    final previous = state.currentUser;
    if (mounted) {
      state = state.copyWith(clearCurrentUser: true, clearAuthToken: true);
    }
    if (previous != null && !_shouldDelegateToCloud) {
      await logEvent(
        category: AuditCategory.auth,
        action: 'TERMINAL_LOCKED',
        message: reason == 'idle_timeout'
            ? 'Terminal auto-locked after inactivity for ${previous.displayName}.'
            : '${previous.displayName} locked the terminal.',
        user: previous,
        metadata: {'reason': reason},
      );
    }
    await _invokeLogoutHook();
  }

  Future<void> logout() async {
    final previous = state.currentUser;
    if (previous != null && !state.cloudStatus.isPaired) {
      await logEvent(
        category: AuditCategory.auth,
        action: 'LOGOUT',
        message: '${previous.displayName} signed out.',
        user: previous,
      );
    }
    await _invokeLogoutHook();
    if (mounted) {
      state = state.copyWith(clearCurrentUser: true, clearAuthToken: true);
    }
  }

  // --- Config ---

  Future<void> updateConfig(
    RestaurantConfig config, {
    bool markMenuPendingIfWebFacingChanged = false,
  }) async {
    final prev = state.config;
    var stamped = config.copyWith(updatedAt: DateTime.now().toUtc());
    if (markMenuPendingIfWebFacingChanged) {
      final webFacingChanged =
          prev.name != stamped.name ||
          prev.tagline != stamped.tagline ||
          prev.address != stamped.address ||
          prev.phone != stamped.phone ||
          prev.email != stamped.email ||
          prev.website != stamped.website ||
          prev.gstin != stamped.gstin ||
          prev.logoBase64 != stamped.logoBase64 ||
          prev.currencySymbol != stamped.currencySymbol ||
          prev.gstEnabledByDefault != stamped.gstEnabledByDefault ||
          prev.defaultGstPercent != stamped.defaultGstPercent ||
          prev.hideUnavailableOnWebMenu != stamped.hideUnavailableOnWebMenu;
      if (webFacingChanged) {
        final nextPending = List<String>.from(stamped.pendingMenuChanges)
          ..insert(0, 'Updated restaurant / web menu display settings');
        if (nextPending.length > _maxPendingMenuChanges) {
          nextPending.removeRange(_maxPendingMenuChanges, nextPending.length);
        }
        stamped = stamped.copyWith(pendingMenuChanges: nextPending);
      }
    }
    if (_shouldDelegateToCloud) {
      final menuRoutingChanged =
          stamped.customMenuUrl != state.config.customMenuUrl ||
          stamped.menuUrlMode != state.config.menuUrlMode;
      final resp = await _forwardOrThrow(
        method: 'PUT',
        path: '/api/v1/config',
        body: {
          'name': stamped.name,
          'tagline': stamped.tagline,
          'owner_name': stamped.ownerName,
          'email': stamped.email,
          'website': stamped.website,
          'logo_base64': stamped.logoBase64?.trim() ?? '',
          'address': stamped.address,
          if (stamped.city.trim().isNotEmpty) 'city': stamped.city.trim(),
          if (RegExp(r'^[0-9A-Za-z]{2}$').hasMatch(stamped.stateCode.trim()))
            'state_code': stamped.stateCode.trim(),
          'phone': stamped.phone,
          'gstin': stamped.gstin,
          'currency_symbol': stamped.currencySymbol,
          'gst_enabled_default': stamped.gstEnabledByDefault,
          'default_gst_percent': stamped.defaultGstPercent,
          'printer_paper_size': stamped.printerPaperSize.cloudWireValue,
          'wifi_ssid': stamped.wifiSsid,
          'bill_footer_note': stamped.billFooterNote,
          'enable_customer_self_order': stamped.enableCustomerSelfOrder,
          'require_waiter_qr_approval': stamped.requireWaiterQrApproval,
          'high_ticket_verify_threshold': stamped.highTicketVerifyThreshold,
          'hide_menu_when_closed': stamped.hideMenuWhenClosed,
          'custom_menu_url': stamped.customMenuUrl?.trim() ?? '',
          'menu_url_mode': stamped.menuUrlMode,
          if (stamped.qrCardTheme != null) 'qr_card_theme': stamped.qrCardTheme,
          if (stamped.qrAccentPreset != null)
            'qr_accent_preset': stamped.qrAccentPreset,
          if (stamped.qrShowTableBadge != null)
            'qr_show_table_badge': stamped.qrShowTableBadge,
        },
      );
      final synced = resp != null
          ? RestaurantConfig.mergeServerResponse(stamped, resp)
          : stamped;
      await _db.saveConfig(synced);
      if (mounted) {
        state = state.copyWith(
          config: synced,
          cloudStatus: state.cloudStatus.copyWith(
            publicOrderBaseUrl: synced.publicOrderBaseUrl,
            restaurantName: synced.name,
          ),
        );
      }
      if (menuRoutingChanged) {
        try {
          await _syncDelegate?.refreshBootstrap();
        } catch (_) {
          // Table QR URLs will refresh on next bootstrap/sync cycle.
        }
      }
      return;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before changing restaurant settings.',
        statusCode: 503,
      );
    }
    await _db.saveConfig(stamped);
    if (mounted) {
      state = state.copyWith(config: stamped);
    }
  }

  /// Persists terminal-local printer & receipt preferences immediately (works
  /// seamlessly offline and in Cloud Live mode without disrupting local state)
  /// and best-effort syncs paper size to cloud when online.
  Future<void> updateLocalPrinterConfig(RestaurantConfig next) async {
    final prevPaper = state.config.printerPaperSize;
    final stamped = next.copyWith(updatedAt: DateTime.now().toUtc());
    await _db.saveConfig(stamped);
    if (mounted) {
      state = state.copyWith(config: stamped);
    }
    if (_shouldDelegateToCloud && prevPaper != stamped.printerPaperSize) {
      try {
        await _forwardOrThrow(
          method: 'PUT',
          path: '/api/v1/config',
          body: {
            'name': stamped.name,
            'printer_paper_size': stamped.printerPaperSize.cloudWireValue,
          },
        );
      } catch (_) {
        // Local terminal preference is already saved; cloud sync is best-effort.
      }
    }
  }

  // --- Accounts ---

  bool _isLastActiveAdminInList(List<UserAccount> accounts, UserAccount target) {
    if (!target.isActive || target.role != UserRole.admin) return false;
    final activeAdmins = accounts
        .where((a) => a.isActive && a.role == UserRole.admin)
        .length;
    return activeAdmins <= 1;
  }

  Future<void> upsertAccount(
    UserAccount account, {
    String? plainPin,
    String? plainPassword,
  }) async {
    final existing = state.accounts
        .where((a) => a.id == account.id)
        .firstOrNull;
    if (existing != null &&
        _isLastActiveAdminInList(state.accounts, existing) &&
        (!account.isActive || account.role != UserRole.admin)) {
      throw StateError(
        'Cannot disable or demote the last active Admin account.',
      );
    }

    final now = DateTime.now().toUtc();
    final updated = account.copyWith(updatedAt: now);
    if (_shouldDelegateToCloud) {
      final isUpdate = existing != null;
      final cloudId = _cloudUuidOrNull(updated.id);
      final payload = <String, dynamic>{
        if (!isUpdate && cloudId != null) 'id': cloudId,
        'username': updated.username,
        'display_name': updated.displayName,
        'role': updated.role.wireValue,
        'is_active': updated.isActive,
        'permissions': updated.permissions.toJson(),
        if (plainPin != null && plainPin.trim().isNotEmpty)
          'pin': plainPin.trim(),
        if (plainPassword != null && plainPassword.isNotEmpty)
          'password': plainPassword,
      };
      final resp = await _forwardOrThrow(
        method: isUpdate ? 'PUT' : 'POST',
        path: isUpdate
            ? '/api/v1/accounts/${Uri.encodeComponent(updated.id)}'
            : '/api/v1/accounts',
        body: payload,
      );
      if (resp != null && (resp['id'] ?? '').toString().isNotEmpty && mounted) {
        final parsed = UserAccount.fromJson(resp);
        final hydrated = existing != null
            ? parsed.copyWith(
                acceptedPrivacyVersion:
                    parsed.acceptedPrivacyVersion ??
                    existing.acceptedPrivacyVersion,
                acceptedPrivacyAt:
                    parsed.acceptedPrivacyAt ?? existing.acceptedPrivacyAt,
                acceptedTermsVersion:
                    parsed.acceptedTermsVersion ??
                    existing.acceptedTermsVersion,
                acceptedTermsAt:
                    parsed.acceptedTermsAt ?? existing.acceptedTermsAt,
              )
            : parsed;
        final next = _upsertById(state.accounts, hydrated, (a) => a.id);
        await _db.saveAccounts(next);
        final isCurrentUser = state.currentUser?.id == hydrated.id;
        state = state.copyWith(
          accounts: next,
          currentUser: isCurrentUser && hydrated.isActive
              ? hydrated
              : state.currentUser,
          clearCurrentUser: isCurrentUser && !hydrated.isActive,
        );
      }
      return;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before modifying staff accounts.',
        statusCode: 503,
      );
    }
    final next = _upsertById(state.accounts, updated, (a) => a.id);
    await _db.saveAccounts(next);
    final isCurrentUser = state.currentUser?.id == updated.id;
    state = state.copyWith(
      accounts: next,
      currentUser: isCurrentUser && updated.isActive
          ? updated
          : state.currentUser,
      clearCurrentUser: isCurrentUser && !updated.isActive,
    );
  }

  /// Marks the currently signed-in user as having accepted the Dawatos
  /// Privacy Policy and/or Terms & Conditions (persisted locally for every
  /// staff role, both offline and cloud-paired, and logged to the audit trail).
  Future<void> acceptLegalPolicy({
    bool privacy = false,
    bool terms = false,
  }) async {
    final current = state.currentUser;
    if (current == null || (!privacy && !terms)) return;
    final now = DateTime.now().toUtc();
    final updated = current.copyWith(
      acceptedPrivacyVersion:
          privacy ? LegalPolicyVersions.privacyVersion : null,
      acceptedPrivacyAt: privacy ? now : null,
      acceptedTermsVersion: terms ? LegalPolicyVersions.termsVersion : null,
      acceptedTermsAt: terms ? now : null,
      updatedAt: now,
    );
    final next = _upsertById(state.accounts, updated, (a) => a.id);
    await _db.saveAccounts(next);
    if (!mounted) return;
    state = state.copyWith(accounts: next, currentUser: updated);
    final acceptedLabels = <String>[
      if (privacy) 'Privacy Policy v${LegalPolicyVersions.privacyVersion}',
      if (terms) 'Terms & Conditions v${LegalPolicyVersions.termsVersion}',
    ];
    await logEvent(
      category: AuditCategory.accounts,
      action: 'LEGAL_POLICY_ACCEPTED',
      message:
          '${updated.displayName} (${updated.role.label}) accepted ${acceptedLabels.join(' & ')}.',
      metadata: {
        'userId': updated.id,
        'privacyVersion': updated.acceptedPrivacyVersion,
        'termsVersion': updated.acceptedTermsVersion,
      },
    );
  }

  Future<void> deleteAccount(String id) async {
    final existing = state.accounts.where((a) => a.id == id).firstOrNull;
    if (existing != null &&
        _isLastActiveAdminInList(state.accounts, existing)) {
      throw StateError('Cannot delete the last active Admin account.');
    }

    if (_shouldDelegateToCloud) {
      await _forwardOrThrow(
        method: 'DELETE',
        path: '/api/v1/accounts/${Uri.encodeComponent(id)}',
      );
      final next = state.accounts.where((a) => a.id != id).toList();
      await _db.saveAccounts(next);
      if (mounted) {
        state = state.copyWith(
          accounts: next,
          clearCurrentUser: state.currentUser?.id == id,
        );
      }
      return;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before deleting staff accounts.',
        statusCode: 503,
      );
    }
    final next = state.accounts.where((a) => a.id != id).toList();
    await _db.saveAccounts(next);
    state = state.copyWith(
      accounts: next,
      clearCurrentUser: state.currentUser?.id == id,
    );
  }

  // --- Menu ---

  Future<void> upsertCategory(MenuCategory category) async {
    final prev = state.menuCategories
        .where((c) => c.id == category.id)
        .firstOrNull;
    final String summary;
    if (prev == null) {
      summary = 'Added category "${category.name}"';
    } else if (prev.isActive != category.isActive) {
      summary =
          'Category "${category.name}" ${category.isActive ? "shown" : "hidden"} on menu';
    } else if (prev.name != category.name) {
      summary = 'Renamed category "${prev.name}" → "${category.name}"';
    } else {
      summary = 'Updated category "${category.name}"';
    }
    if (_shouldDelegateToCloud) {
      final exists = prev != null;
      final cloudId = _cloudUuidOrNull(category.id);
      final resp = await _forwardOrThrow(
        method: exists ? 'PUT' : 'POST',
        path: exists
            ? '/api/v1/menu/categories/${Uri.encodeComponent(category.id)}'
            : '/api/v1/menu/categories',
        body: {
          if (!exists && cloudId != null) 'id': cloudId,
          'name': category.name,
          'sort_order': category.sortOrder,
          'is_active': category.isActive,
        },
      );
      final hydrated = resp != null && (resp['id'] ?? '').toString().isNotEmpty
          ? MenuCategory.fromJson(resp)
          : category;
      final next = _upsertById(state.menuCategories, hydrated, (c) => c.id);
      await _db.saveMenu(categories: next, items: state.menuItems);
      if (mounted) {
        state = state.copyWith(menuCategories: next);
      }
      await recordPendingMenuChange(summary);
      return;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before editing menu categories.',
        statusCode: 503,
      );
    }
    final next = _upsertById(state.menuCategories, category, (c) => c.id);
    await _db.saveMenu(categories: next, items: state.menuItems);
    state = state.copyWith(menuCategories: next);
    await recordPendingMenuChange(summary);
  }

  Future<void> deleteCategory(String id) async {
    final prev = state.menuCategories.where((c) => c.id == id).firstOrNull;
    if (_shouldDelegateToCloud) {
      await _forwardOrThrow(
        method: 'DELETE',
        path: '/api/v1/menu/categories/${Uri.encodeComponent(id)}',
      );
      final nextCats = state.menuCategories.where((c) => c.id != id).toList();
      await _db.saveMenu(categories: nextCats, items: state.menuItems);
      if (mounted) {
        state = state.copyWith(menuCategories: nextCats);
      }
      await recordPendingMenuChange(
        'Deleted category "${prev?.name ?? id}"',
      );
      return;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before editing menu categories.',
        statusCode: 503,
      );
    }
    final nextCats = state.menuCategories.where((c) => c.id != id).toList();
    await _db.saveMenu(categories: nextCats, items: state.menuItems);
    state = state.copyWith(menuCategories: nextCats);
    await recordPendingMenuChange(
      'Deleted category "${prev?.name ?? id}"',
    );
  }

  Future<void> upsertMenuItem(MenuItem item) async {
    final prev = state.menuItems.where((i) => i.id == item.id).firstOrNull;
    final sym = state.config.currencySymbol;
    final String summary;
    if (prev == null) {
      summary =
          'Added "${item.name}" (${PgFormatters.inr(item.price, symbol: sym, trimZeroDecimals: true)})';
    } else if (prev.isAvailable != item.isAvailable &&
        prev.name == item.name &&
        prev.price == item.price &&
        prev.categoryId == item.categoryId) {
      summary =
          '"${item.name}" marked ${item.isAvailable ? "Available" : "Out of Stock"}';
    } else if (prev.price != item.price) {
      summary =
          'Updated "${item.name}" price (${PgFormatters.inr(prev.price, symbol: sym, trimZeroDecimals: true)} → ${PgFormatters.inr(item.price, symbol: sym, trimZeroDecimals: true)})';
    } else {
      summary = 'Updated "${item.name}"';
    }
    if (_shouldDelegateToCloud) {
      final exists = prev != null;
      final cloudId = _cloudUuidOrNull(item.id);
      final resp = await _forwardOrThrow(
        method: exists ? 'PUT' : 'POST',
        path: exists
            ? '/api/v1/menu/${Uri.encodeComponent(item.id)}'
            : '/api/v1/menu',
        body: {
          if (!exists && cloudId != null) 'id': cloudId,
          'category_id': item.categoryId,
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
      final hydrated = resp != null && (resp['id'] ?? '').toString().isNotEmpty
          ? MenuItem.fromJson(resp)
          : item;
      final next = _upsertById(state.menuItems, hydrated, (i) => i.id);
      await _db.saveMenu(categories: state.menuCategories, items: next);
      if (mounted) {
        state = state.copyWith(menuItems: next);
      }
      await recordPendingMenuChange(summary);
      return;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before editing menu items.',
        statusCode: 503,
      );
    }
    final next = _upsertById(state.menuItems, item, (i) => i.id);
    await _db.saveMenu(categories: state.menuCategories, items: next);
    state = state.copyWith(menuItems: next);
    await recordPendingMenuChange(summary);
  }

  Future<void> deleteMenuItem(String id) async {
    final prev = state.menuItems.where((i) => i.id == id).firstOrNull;
    if (_shouldDelegateToCloud) {
      await _forwardOrThrow(
        method: 'DELETE',
        path: '/api/v1/menu/${Uri.encodeComponent(id)}',
      );
      final next = state.menuItems.where((i) => i.id != id).toList();
      await _db.saveMenu(categories: state.menuCategories, items: next);
      if (mounted) {
        state = state.copyWith(menuItems: next);
      }
      await recordPendingMenuChange(
        'Removed "${prev?.name ?? id}" from menu',
      );
      return;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before deleting menu items.',
        statusCode: 503,
      );
    }
    final next = state.menuItems.where((i) => i.id != id).toList();
    await _db.saveMenu(categories: state.menuCategories, items: next);
    state = state.copyWith(menuItems: next);
    await recordPendingMenuChange(
      'Removed "${prev?.name ?? id}" from menu',
    );
  }

  // --- Tables & Sessions (Table-Open Gate + 4-Digit Rotating PIN) ---

  Future<void> upsertTable(TableModel table) async {
    final prev = state.tables.where((t) => t.id == table.id).firstOrNull;
    final stamped = table.copyWith(updatedAt: DateTime.now().toUtc());
    Future<void> recordTablePending() async {
      if (prev == null ||
          prev.code != stamped.code ||
          prev.name != stamped.name ||
          prev.zone != stamped.zone ||
          prev.isPreBooked != stamped.isPreBooked) {
        final summary = prev == null
            ? 'Added table ${stamped.code} (${stamped.zone})'
            : (prev.isPreBooked != stamped.isPreBooked
                  ? (stamped.isPreBooked
                        ? 'Marked Table ${stamped.code} as Pre-Booked'
                        : 'Released Pre-Booking on Table ${stamped.code}')
                  : 'Updated table ${stamped.code} (${stamped.zone})');
        await recordPendingMenuChange(summary);
      }
    }

    if (_shouldDelegateToCloud) {
      final exists = prev != null;
      final cloudId = _cloudUuidOrNull(stamped.id);
      final resp = await _forwardOrThrow(
        method: exists ? 'PUT' : 'POST',
        path: exists
            ? '/api/v1/tables/${Uri.encodeComponent(stamped.id)}'
            : '/api/v1/tables',
        body: {
          if (!exists && cloudId != null) 'id': cloudId,
          'code': stamped.code,
          'name': stamped.name,
          'zone': stamped.zone,
          'capacity': stamped.capacity,
          if (stamped.shape != null) 'shape': stamped.shape!.wireValue,
          if (stamped.layoutX != null) 'layout_x': stamped.layoutX,
          if (stamped.layoutY != null) 'layout_y': stamped.layoutY,
          'layout_rotation_deg': stamped.layoutRotationDeg,
          'qr_headline': stamped.qrHeadline,
          'qr_accent_color_hex': stamped.qrAccentColorHex,
        },
      );
      final hydrated = resp != null && (resp['id'] ?? '').toString().isNotEmpty
          ? TableModel.fromJson(resp)
          : stamped;
      final next = _upsertById(state.tables, hydrated, (t) => t.id);
      await _db.saveTables(next);
      if (mounted) {
        state = state.copyWith(tables: next);
      }
      await recordTablePending();
      return;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before modifying floor tables.',
        statusCode: 503,
      );
    }
    final next = _upsertById(state.tables, stamped, (t) => t.id);
    await _db.saveTables(next);
    state = state.copyWith(tables: next);
    await recordTablePending();
  }

  /// Marks or unmarks a dining table as Pre-Booked (Admin, Manager, or Waiter).
  Future<TableModel> setTablePreBooked({
    required String tableId,
    required bool preBooked,
    String guestName = '',
    String bookingTime = '',
    String note = '',
    UserAccount? actor,
  }) async {
    final existing = state.tables.where((t) => t.id == tableId).firstOrNull;
    if (existing == null) {
      throw const SyncMutationException('Table not found.');
    }
    if (preBooked &&
        existing.status != TableStatus.free &&
        existing.status != TableStatus.preBooked) {
      throw SyncMutationException(
        'Table ${existing.code} currently has an active dining session and cannot be pre-booked.',
      );
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before pre-booking tables.',
        statusCode: 503,
      );
    }

    if (_shouldDelegateToCloud) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: preBooked
            ? '/api/v1/tables/${Uri.encodeComponent(tableId)}/prebook'
            : '/api/v1/tables/${Uri.encodeComponent(tableId)}/prebook/clear',
        body: preBooked
            ? {
                'guest_name': guestName.trim(),
                'booking_time': bookingTime.trim(),
                'note': note.trim(),
              }
            : null,
      );
      final staff = actor ?? state.currentUser;
      final now = DateTime.now().toUtc();
      final fallback = preBooked
          ? existing.copyWith(
              status: TableStatus.preBooked,
              clearSessionId: true,
              preBookedGuestName: guestName.trim(),
              preBookedTime: bookingTime.trim(),
              preBookedNote: note.trim(),
              preBookedBy: staff?.displayName ?? 'Staff',
              preBookedAt: now,
              updatedAt: now,
            )
          : existing.copyWith(
              status: existing.status == TableStatus.preBooked
                  ? TableStatus.free
                  : existing.status,
              clearPreBooking: true,
              updatedAt: now,
            );
      final hydrated = resp != null && (resp['id'] ?? '').toString().isNotEmpty
          ? TableModel.fromJson(resp)
          : fallback;
      final next = _upsertById(state.tables, hydrated, (t) => t.id);
      await _db.saveTables(next);
      if (mounted) {
        state = state.copyWith(tables: next);
      }
      return hydrated;
    }

    final staff = actor ?? state.currentUser;
    final now = DateTime.now().toUtc();
    final updated = preBooked
        ? existing.copyWith(
            status: TableStatus.preBooked,
            clearSessionId: true,
            preBookedGuestName: guestName.trim(),
            preBookedTime: bookingTime.trim(),
            preBookedNote: note.trim(),
            preBookedBy: staff?.displayName ?? 'Staff',
            preBookedAt: now,
            updatedAt: now,
          )
        : existing.copyWith(
            status: existing.status == TableStatus.preBooked
                ? TableStatus.free
                : existing.status,
            clearPreBooking: true,
            updatedAt: now,
          );

    await upsertTable(updated);
    await logEvent(
      category: AuditCategory.tables,
      action: preBooked ? 'TABLE_PRE_BOOKED' : 'TABLE_PRE_BOOKING_CLEARED',
      message: preBooked
          ? 'Marked Table ${updated.code} as Pre-Booked${updated.preBookedGuestName.isNotEmpty ? ' for ${updated.preBookedGuestName}' : ''}${updated.preBookedTime.isNotEmpty ? ' (${updated.preBookedTime})' : ''}.'
          : 'Released Pre-Booking for Table ${updated.code}.',
      metadata: {
        'tableId': updated.id,
        'tableCode': updated.code,
        'preBooked': preBooked,
        if (updated.preBookedGuestName.isNotEmpty)
          'guestName': updated.preBookedGuestName,
        if (updated.preBookedTime.isNotEmpty) 'time': updated.preBookedTime,
      },
    );
    return updated;
  }

  Future<void> deleteTable(String id) async {
    final prev = state.tables.where((t) => t.id == id).firstOrNull;
    if (_shouldDelegateToCloud) {
      await _forwardOrThrow(
        method: 'DELETE',
        path: '/api/v1/tables/${Uri.encodeComponent(id)}',
      );
      final next = state.tables.where((t) => t.id != id).toList();
      await _db.saveTables(next);
      if (mounted) {
        state = state.copyWith(tables: next);
      }
      if (prev != null) {
        await recordPendingMenuChange('Removed table ${prev.code}');
      }
      return;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before deleting tables.',
        statusCode: 503,
      );
    }
    final next = state.tables.where((t) => t.id != id).toList();
    await _db.saveTables(next);
    state = state.copyWith(tables: next);
    if (prev != null) {
      await recordPendingMenuChange('Removed table ${prev.code}');
    }
  }

  /// Opens/seats [tableId] and generates a live 4-digit rotating Table PIN.
  ///
  /// Rejects offline Counter mode cleanly so new guest QR sessions never fork
  /// when cloud connectivity is down.
  Future<TableSession> openTableSession(
    String tableId, {
    int guestCount = 2,
    String customerNote = '',
  }) async {
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before opening a new dining table or generating a Guest PIN.',
        statusCode: 503,
      );
    }
    if (_shouldDelegateToCloud) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/v1/tables/${Uri.encodeComponent(tableId)}/open',
        body: {
          'guest_count': guestCount,
          'customer_note': customerNote.trim(),
        },
      );
      final sessMap = resp?['session'];
      final tblMap = resp?['table'];
      if (sessMap is! Map) {
        throw const SyncMutationException('Malformed session response from server.');
      }
      final opened = TableSession.fromJson(Map<String, dynamic>.from(sessMap));
      final nextSessions = _upsertById(
        state.sessions,
        opened,
        (s) => s.sessionId,
        prepend: true,
      );
      var nextTables = state.tables;
      if (tblMap is Map) {
        final updatedTable = TableModel.fromJson(
          Map<String, dynamic>.from(tblMap),
        );
        if (updatedTable.id.isNotEmpty) {
          nextTables = _upsertById(nextTables, updatedTable, (t) => t.id);
        }
      }
      await _db.runExclusive(() async {
        await _db.saveSessions(nextSessions);
        await _db.saveTables(nextTables);
      });
      if (mounted) {
        state = state.copyWith(sessions: nextSessions, tables: nextTables);
      }
      return opened;
    }

    // Standalone/unit-test local table open.
    final table = state.tables.where((t) => t.id == tableId).firstOrNull;
    if (table == null) {
      throw StateError('Table $tableId not found.');
    }
    final existingOpen = state.sessions
        .where((s) => s.tableId == tableId && s.isOpen)
        .firstOrNull;
    if (existingOpen != null) {
      throw const SyncMutationException(
        'Table already has an active open session.',
        statusCode: 409,
      );
    }
    final lastPin = state.sessions
        .where((s) => s.tableId == tableId)
        .map((s) => s.tablePin)
        .whereType<String>()
        .firstOrNull;
    final now = DateTime.now().toUtc();
    final pin = SecurityUtils.generateTablePin(previousPin: lastPin);
    final session = TableSession(
      sessionId: _uuid.v4(),
      tableId: table.id,
      tableCode: table.code,
      status: SessionStatus.waiterVerified,
      token: SecurityUtils.generateToken(),
      tablePin: pin,
      pinVersion: 1,
      pinRotatedAt: now,
      tokenVersion: 1,
      verifiedByWaiterId: state.currentUser?.id,
      verifiedByWaiterName: state.currentUser?.displayName ?? 'Waiter',
      createdAt: now,
      verifiedAt: now,
      guestCount: guestCount,
      customerNote: customerNote.trim(),
    );
    final updatedTable = table.copyWith(
      status: TableStatus.activeSession,
      currentSessionId: session.sessionId,
      clearPreBooking: true,
      updatedAt: now,
    );
    final nextSessions = [session, ...state.sessions];
    final nextTables = _upsertById(state.tables, updatedTable, (t) => t.id);
    await _db.runExclusive(() async {
      await _db.saveSessions(nextSessions);
      await _db.saveTables(nextTables);
    });
    if (mounted) {
      state = state.copyWith(sessions: nextSessions, tables: nextTables);
    }
    return session;
  }

  /// Rotates the active 4-digit Table PIN, optionally kicking joined phones
  /// by incrementing `tokenVersion`.
  Future<TableSession> rotateTablePin(
    String tableId, {
    bool disconnectExistingGuests = false,
  }) async {
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud to rotate the Table PIN.',
        statusCode: 503,
      );
    }
    if (_shouldDelegateToCloud) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/v1/tables/${Uri.encodeComponent(tableId)}/rotate-pin',
        body: {'disconnect_existing_guests': disconnectExistingGuests},
      );
      if (resp == null || (resp['session_id'] ?? resp['sessionId']) == null) {
        throw const SyncMutationException('Malformed rotate-PIN response.');
      }
      final rotated = TableSession.fromJson(resp);
      final nextSessions = _upsertById(
        state.sessions,
        rotated,
        (s) => s.sessionId,
      );
      await _db.saveSessions(nextSessions);
      if (mounted) {
        state = state.copyWith(sessions: nextSessions);
      }
      return rotated;
    }

    final table = state.tables.where((t) => t.id == tableId).firstOrNull;
    final active = state.sessions
        .where(
          (s) =>
              s.tableId == tableId &&
              s.isOpen &&
              (table?.currentSessionId == null ||
                  s.sessionId == table!.currentSessionId),
        )
        .firstOrNull;
    if (active == null) {
      throw const SyncMutationException(
        'No active table session found to rotate PIN.',
        statusCode: 404,
      );
    }
    final now = DateTime.now().toUtc();
    final nextPin = SecurityUtils.generateTablePin(previousPin: active.tablePin);
    final rotated = active.copyWith(
      tablePin: nextPin,
      pinVersion: active.pinVersion + 1,
      pinFailedAttempts: 0,
      pinRotatedAt: now,
      tokenVersion: disconnectExistingGuests
          ? active.tokenVersion + 1
          : active.tokenVersion,
    );
    final nextSessions = _upsertById(
      state.sessions,
      rotated,
      (s) => s.sessionId,
    );
    await _db.saveSessions(nextSessions);
    if (mounted) {
      state = state.copyWith(sessions: nextSessions);
    }
    return rotated;
  }

  /// Transfers an active dining session and its open KOTs from [sourceTableId]
  /// to vacant [targetTableId].
  Future<void> transferTableSession(
    String sourceTableId,
    String targetTableId,
  ) async {
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before transferring tables.',
        statusCode: 503,
      );
    }
    if (_shouldDelegateToCloud) {
      await _forwardOrThrow(
        method: 'POST',
        path: '/api/v1/tables/${Uri.encodeComponent(sourceTableId)}/transfer',
        body: {'target_table_id': targetTableId},
      );
      await _syncDelegate?.refreshBootstrap();
      return;
    }

    final src = state.tables.where((t) => t.id == sourceTableId).firstOrNull;
    final dst = state.tables.where((t) => t.id == targetTableId).firstOrNull;
    if (src == null || dst == null) {
      throw const SyncMutationException('Table not found.', statusCode: 404);
    }
    if (dst.status != TableStatus.free) {
      throw const SyncMutationException(
        'Target table is not vacant.',
        statusCode: 409,
      );
    }
    final sess = state.sessions
        .where((s) => s.sessionId == src.currentSessionId && s.isOpen)
        .firstOrNull;
    if (sess == null) {
      throw const SyncMutationException(
        'No active session to transfer.',
        statusCode: 404,
      );
    }
    final now = DateTime.now().toUtc();
    final movedSess = sess.copyWith(tableId: dst.id, tableCode: dst.code);
    final freedSrc = src.copyWith(
      status: TableStatus.free,
      clearSessionId: true,
      updatedAt: now,
    );
    final occupiedDst = dst.copyWith(
      status: TableStatus.activeSession,
      currentSessionId: sess.sessionId,
      updatedAt: now,
    );
    final movedKots = state.kots
        .map(
          (k) => k.sessionId == sess.sessionId
              ? k.copyWith(tableId: dst.id, tableCode: dst.code, updatedAt: now)
              : k,
        )
        .toList();
    var nextTables = _upsertById(state.tables, freedSrc, (t) => t.id);
    nextTables = _upsertById(nextTables, occupiedDst, (t) => t.id);
    final nextSessions = _upsertById(
      state.sessions,
      movedSess,
      (s) => s.sessionId,
    );
    await _db.runExclusive(() async {
      await _db.saveTables(nextTables);
      await _db.saveSessions(nextSessions);
      await _db.saveKots(movedKots);
    });
    if (mounted) {
      state = state.copyWith(
        tables: nextTables,
        sessions: nextSessions,
        kots: movedKots,
      );
    }
  }

  /// Approves a pending high-ticket or verification-gated guest QR order -> KOT.
  Future<KotOrder?> approvePendingQrOrder(String orderId) async {
    if (_shouldDelegateToCloud) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/v1/pending-qr-orders/${Uri.encodeComponent(orderId)}/approve',
      );
      final kotRaw = resp?['kot'];
      final nextPending = state.pendingQrOrders
          .where((p) => p.id != orderId)
          .toList(growable: false);
      var nextKots = state.kots;
      var nextSessions = state.sessions;
      KotOrder? created;
      if (kotRaw is Map) {
        created = KotOrder.fromJson(Map<String, dynamic>.from(kotRaw));
        if (created.id.isNotEmpty) {
          nextKots = _upsertById(nextKots, created, (k) => k.id, prepend: true);
          if (created.sessionId != null) {
            nextSessions = nextSessions.map((s) {
              if (s.sessionId != created!.sessionId ||
                  s.kotIds.contains(created.id)) {
                return s;
              }
              return s.copyWith(kotIds: [...s.kotIds, created.id]);
            }).toList();
          }
        }
      }
      await _db.runExclusive(() async {
        await _db.saveKots(nextKots);
        if (!identical(nextSessions, state.sessions)) {
          await _db.saveSessions(nextSessions);
        }
      });
      if (mounted) {
        state = state.copyWith(
          pendingQrOrders: nextPending,
          kots: nextKots,
          sessions: nextSessions,
        );
      }
      return created;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before reviewing guest QR orders.',
        statusCode: 503,
      );
    }
    final pending = state.pendingQrOrders
        .where((p) => p.id == orderId)
        .firstOrNull;
    if (pending == null) return null;
    final kot = await createKot(
      KotOrder(
        id: _uuid.v4(),
        kotNumber: '',
        sessionId: pending.sessionId,
        tableId: pending.tableId,
        tableCode: pending.tableCode,
        source: KotSource.customerSelfOrder,
        status: KotStatus.newOrder,
        items: pending.items,
        notes: pending.customerNote,
        createdByUserId: state.currentUser?.id ?? 'system',
        createdByName: '${state.currentUser?.displayName ?? 'Staff'} (QR)',
        createdAt: DateTime.now().toUtc(),
        updatedAt: DateTime.now().toUtc(),
      ),
    );
    if (mounted) {
      state = state.copyWith(
        pendingQrOrders: state.pendingQrOrders
            .where((p) => p.id != orderId)
            .toList(growable: false),
      );
    }
    return kot;
  }

  /// Rejects a pending guest QR order.
  Future<void> rejectPendingQrOrder(String orderId) async {
    if (_shouldDelegateToCloud) {
      await _forwardOrThrow(
        method: 'POST',
        path: '/api/v1/pending-qr-orders/${Uri.encodeComponent(orderId)}/reject',
      );
    } else if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before rejecting guest QR orders.',
        statusCode: 503,
      );
    }
    if (mounted) {
      state = state.copyWith(
        pendingQrOrders: state.pendingQrOrders
            .where((p) => p.id != orderId)
            .toList(growable: false),
      );
    }
  }

  Future<void> upsertSession(
    TableSession session, {
    String? wsEventType,
  }) async {
    final next = _upsertById(state.sessions, session, (s) => s.sessionId);
    await _db.saveSessions(next);
    if (mounted) {
      state = state.copyWith(sessions: next);
    }
  }

  Future<void> closeSession(String sessionId) async {
    if (_shouldDelegateToCloud) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/v1/sessions/${Uri.encodeComponent(sessionId)}/close',
      );
      final closedRaw = resp?['session'];
      final tableRaw = resp?['table'];
      var nextSessions = state.sessions;
      var nextTables = state.tables;
      if (closedRaw is Map) {
        final closed = TableSession.fromJson(
          Map<String, dynamic>.from(closedRaw),
        );
        if (closed.sessionId.isNotEmpty) {
          nextSessions = _upsertById(nextSessions, closed, (s) => s.sessionId);
        }
      }
      if (tableRaw is Map) {
        final freed = TableModel.fromJson(Map<String, dynamic>.from(tableRaw));
        if (freed.id.isNotEmpty) {
          nextTables = _upsertById(nextTables, freed, (t) => t.id);
        }
      }
      await _db.runExclusive(() async {
        await _db.saveSessions(nextSessions);
        await _db.saveTables(nextTables);
      });
      if (mounted) {
        state = state.copyWith(sessions: nextSessions, tables: nextTables);
      }
      return;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: settle open cached tables instead of force-closing offline.',
        statusCode: 503,
      );
    }
    final existing = state.sessions
        .where((s) => s.sessionId == sessionId)
        .firstOrNull;
    if (existing == null) return;
    final now = DateTime.now().toUtc();
    final closed = existing.copyWith(
      status: SessionStatus.closed,
      closedAt: now,
      clearTablePin: true,
      tokenVersion: existing.tokenVersion + 1,
    );
    final nextSessions = _upsertById(
      state.sessions,
      closed,
      (s) => s.sessionId,
    );
    final nextTables = state.tables.map((t) {
      if (t.id == existing.tableId && t.currentSessionId == sessionId) {
        return t.copyWith(
          status: TableStatus.free,
          clearSessionId: true,
          updatedAt: now,
        );
      }
      return t;
    }).toList();

    await _db.runExclusive(() async {
      await _db.saveSessions(nextSessions);
      await _db.saveTables(nextTables);
    });
    if (mounted) {
      state = state.copyWith(sessions: nextSessions, tables: nextTables);
    }
  }

  /// Marks an active table & session as interim bill printed (`billPrinted` / `billing`).
  ///
  /// Allowed for non-kitchen staff (admin, manager, cashier, waiter).
  Future<void> markTableBillPrinted({
    required String tableId,
    String? sessionId,
  }) async {
    if (_shouldDelegateToCloud) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/v1/tables/${Uri.encodeComponent(tableId)}/mark-bill-printed',
      );
      var nextTables = state.tables;
      var nextSessions = state.sessions;
      final tblRaw = resp?['table'];
      if (tblRaw is Map) {
        final updatedTable = TableModel.fromJson(
          Map<String, dynamic>.from(tblRaw),
        );
        if (updatedTable.id.isNotEmpty) {
          nextTables = _upsertById(nextTables, updatedTable, (t) => t.id);
        }
      }
      final sessRaw = resp?['session'];
      if (sessRaw is Map) {
        final updatedSess = TableSession.fromJson(
          Map<String, dynamic>.from(sessRaw),
        );
        if (updatedSess.sessionId.isNotEmpty) {
          nextSessions = _upsertById(
            nextSessions,
            updatedSess,
            (s) => s.sessionId,
          );
        }
      }
      await _db.runExclusive(() async {
        await _db.saveTables(nextTables);
        await _db.saveSessions(nextSessions);
      });
      if (mounted) {
        state = state.copyWith(tables: nextTables, sessions: nextSessions);
      }
      return;
    }

    final existingTable = state.tables.where((t) => t.id == tableId).firstOrNull;
    if (existingTable == null) return;
    final now = DateTime.now().toUtc();
    final effSessionId = sessionId ?? existingTable.currentSessionId;
    final updatedTable = existingTable.copyWith(
      status: TableStatus.billPrinted,
      currentSessionId: effSessionId,
      updatedAt: now,
    );
    final nextTables = _upsertById(state.tables, updatedTable, (t) => t.id);
    final nextSessions = effSessionId == null
        ? state.sessions
        : state.sessions.map((s) {
            if (s.sessionId != effSessionId || s.status == SessionStatus.closed) {
              return s;
            }
            return s.copyWith(status: SessionStatus.billing);
          }).toList();
    await _db.runExclusive(() async {
      await _db.saveTables(nextTables);
      await _db.saveSessions(nextSessions);
    });
    if (mounted) {
      state = state.copyWith(tables: nextTables, sessions: nextSessions);
    }
  }

  // --- KOTs ---

  Future<String> allocateNextKotNumber() async {
    if (isCloudPaired) return '';
    return _db.allocateNextKotNumber();
  }

  Future<KotOrder> createKot(KotOrder kot) async {
    final validationErr = KotWorkflow.validateNewKot(
      kot,
      sessions: state.sessions,
      bills: state.bills,
    );
    if (validationErr != null) {
      if (validationErr.statusCode == 400) {
        throw ArgumentError(validationErr.message);
      }
      throw SyncMutationException(
        validationErr.message,
        statusCode: validationErr.statusCode,
      );
    }
    final now = DateTime.now().toUtc();
    final idemKey = kot.idempotencyKey ?? _uuid.v4();

    if (_shouldDelegateToCloud) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/v1/kots',
        body: {
          'idempotency_key': idemKey,
          if (kot.sessionId != null) 'session_id': kot.sessionId,
          if (kot.tableId != null) 'table_id': kot.tableId,
          if (kot.tableCode != null) 'table_code': kot.tableCode,
          'source': kot.source.wireValue,
          'items': kot.items
              .map(
                (i) => {
                  'menu_item_id': i.menuItemId,
                  if (i.menuItemId.startsWith('custom-')) ...{
                    'name': i.name,
                    'unit_price': i.unitPrice,
                    'gst_percent': i.gstPercent,
                    'dietary_type': i.dietaryType.wireValue,
                  },
                  if (i.variantName != null) 'variant_name': i.variantName,
                  'add_ons': i.addOns.map((a) => a.toJson()).toList(),
                  'qty': i.qty,
                  'notes': i.notes,
                  'prep_tags': i.prepTags,
                },
              )
              .toList(),
          'notes': kot.notes,
        },
      );
      final created = resp != null && (resp['id'] ?? '').toString().isNotEmpty
          ? KotOrder.fromJson(resp)
          : kot.copyWith(
              idempotencyKey: idemKey,
              createdAt: now,
              updatedAt: now,
            );
      final next = _upsertById(state.kots, created, (k) => k.id, prepend: true);
      final targetSessionId = created.sessionId ?? kot.sessionId;
      final targetTableId = created.tableId ?? kot.tableId;
      final nextSessions = targetSessionId == null
          ? state.sessions
          : state.sessions.map((s) {
              if (s.sessionId != targetSessionId) return s;
              final nextKotIds = s.kotIds.contains(created.id)
                  ? s.kotIds
                  : [...s.kotIds, created.id];
              final reopenedStatus = s.status == SessionStatus.billing
                  ? SessionStatus.waiterVerified
                  : s.status;
              return s.copyWith(kotIds: nextKotIds, status: reopenedStatus);
            }).toList();
      final nextTables = targetTableId == null
          ? state.tables
          : state.tables.map((t) {
              if (t.id == targetTableId &&
                  t.status == TableStatus.billPrinted) {
                return t.copyWith(
                  status: TableStatus.activeSession,
                  updatedAt: now,
                );
              }
              return t;
            }).toList();
      await _db.runExclusive(() async {
        await _db.saveKots(next);
        if (!identical(nextSessions, state.sessions)) {
          await _db.saveSessions(nextSessions);
        }
        if (!identical(nextTables, state.tables)) {
          await _db.saveTables(nextTables);
        }
      });
      if (mounted) {
        state = state.copyWith(
          kots: next,
          sessions: nextSessions,
          tables: nextTables,
        );
      }
      return created;
    }

    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: live KDS KOT dispatch requires cloud connectivity. Use Direct Counter Billing instead.',
        statusCode: 503,
      );
    }

    final kotNumber = kot.kotNumber.isEmpty
        ? await _db.allocateNextKotNumber()
        : kot.kotNumber;
    final ready = kot.copyWith(
      kotNumber: kotNumber,
      idempotencyKey: idemKey,
      createdAt: now,
      updatedAt: now,
    );

    final next = [ready, ...state.kots];
    await _db.saveKots(next);
    state = state.copyWith(kots: next, config: _db.config);
    return ready;
  }

  Future<void> upsertKot(KotOrder kot) async {
    final now = DateTime.now().toUtc();
    final existing = state.kots.where((k) => k.id == kot.id).firstOrNull;
    if (_shouldDelegateToCloud) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/v1/kots/${Uri.encodeComponent(kot.id)}/status',
        body: {'status': kot.status.wireValue},
      );
      final hydrated = resp != null && (resp['id'] ?? '').toString().isNotEmpty
          ? KotOrder.fromJson(resp)
          : kot.copyWith(updatedAt: now);
      final next = _upsertById(state.kots, hydrated, (k) => k.id);
      await _db.saveKots(next);
      if (mounted) {
        state = state.copyWith(kots: next);
      }
      return;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before updating KDS tickets.',
        statusCode: 503,
      );
    }
    final outcome = KotWorkflow.validateAndNormalizeUpsert(
      existing: existing,
      incoming: kot,
      now: now,
      sessions: state.sessions,
      bills: state.bills,
    );
    if (!outcome.isOk) {
      throw SyncMutationException(
        outcome.errorMessage!,
        statusCode: outcome.statusCode,
      );
    }
    final normalized = outcome.kot!;
    final next = _upsertById(state.kots, normalized, (k) => k.id);
    await _db.saveKots(next);
    state = state.copyWith(kots: next);
  }

  Future<void> toggleKotItemReady(String kotId, int itemIndex) async {
    if (_shouldDelegateToCloud) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/v1/kots/${Uri.encodeComponent(kotId)}/items/$itemIndex/ready',
      );
      if (resp != null && (resp['id'] ?? '').toString().isNotEmpty) {
        final hydrated = KotOrder.fromJson(resp);
        final next = _upsertById(state.kots, hydrated, (k) => k.id);
        await _db.saveKots(next);
        if (mounted) {
          state = state.copyWith(kots: next);
        }
      }
      return;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before updating KDS items.',
        statusCode: 503,
      );
    }
    final existing = state.kots.where((k) => k.id == kotId).firstOrNull;
    if (existing == null) return;
    final outcome = KotWorkflow.applyToggleItemReady(
      existing,
      itemIndex,
      DateTime.now().toUtc(),
      sessions: state.sessions,
      bills: state.bills,
    );
    if (!outcome.isOk) {
      throw SyncMutationException(
        outcome.errorMessage!,
        statusCode: outcome.statusCode,
      );
    }
    await upsertKot(outcome.kot!);
  }

  Future<void> toggleKotItemServed(String kotId, int itemIndex) async {
    if (_shouldDelegateToCloud) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/v1/kots/${Uri.encodeComponent(kotId)}/items/$itemIndex/serve',
      );
      if (resp != null && (resp['id'] ?? '').toString().isNotEmpty) {
        final hydrated = KotOrder.fromJson(resp);
        final next = _upsertById(state.kots, hydrated, (k) => k.id);
        await _db.saveKots(next);
        if (mounted) {
          state = state.copyWith(kots: next);
        }
      }
      return;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before marking items served.',
        statusCode: 503,
      );
    }
    final existing = state.kots.where((k) => k.id == kotId).firstOrNull;
    if (existing == null) return;
    final outcome = KotWorkflow.applyToggleItemServed(
      existing,
      itemIndex,
      DateTime.now().toUtc(),
      sessions: state.sessions,
      bills: state.bills,
    );
    if (!outcome.isOk) {
      throw SyncMutationException(
        outcome.errorMessage!,
        statusCode: outcome.statusCode,
      );
    }
    await upsertKot(outcome.kot!);
  }

  Future<void> serveReadyItemsForKot(String kotId) async {
    if (_shouldDelegateToCloud) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/v1/kots/${Uri.encodeComponent(kotId)}/serve-ready',
      );
      if (resp != null && (resp['id'] ?? '').toString().isNotEmpty) {
        final hydrated = KotOrder.fromJson(resp);
        final next = _upsertById(state.kots, hydrated, (k) => k.id);
        await _db.saveKots(next);
        if (mounted) {
          state = state.copyWith(kots: next);
        }
      }
      return;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before serving items.',
        statusCode: 503,
      );
    }
    final existing = state.kots.where((k) => k.id == kotId).firstOrNull;
    if (existing == null) return;
    final outcome = KotWorkflow.applyServeReadyItems(
      existing,
      DateTime.now().toUtc(),
      sessions: state.sessions,
      bills: state.bills,
    );
    if (!outcome.isOk) {
      throw SyncMutationException(
        outcome.errorMessage!,
        statusCode: outcome.statusCode,
      );
    }
    await upsertKot(outcome.kot!);
  }

  Future<void> updateKotStatus(String kotId, KotStatus status) async {
    if (_shouldDelegateToCloud) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/v1/kots/${Uri.encodeComponent(kotId)}/status',
        body: {'status': status.wireValue},
      );
      if (resp != null && (resp['id'] ?? '').toString().isNotEmpty) {
        final hydrated = KotOrder.fromJson(resp);
        final next = _upsertById(state.kots, hydrated, (k) => k.id);
        await _db.saveKots(next);
        if (mounted) {
          state = state.copyWith(kots: next);
        }
      }
      return;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before changing KOT status.',
        statusCode: 503,
      );
    }
    final existing = state.kots.where((k) => k.id == kotId).firstOrNull;
    if (existing == null) return;
    final outcome = KotWorkflow.applyStatusChange(
      existing,
      status,
      DateTime.now().toUtc(),
      sessions: state.sessions,
      bills: state.bills,
    );
    if (!outcome.isOk) {
      throw SyncMutationException(
        outcome.errorMessage!,
        statusCode: outcome.statusCode,
      );
    }
    await upsertKot(outcome.kot!);
  }

  /// Voids a single line item on a KOT and recalculates ticket status.
  Future<void> voidKotItem({
    required String kotId,
    required int itemIndex,
    required String reason,
  }) async {
    final cleanReason = reason.trim();
    if (_shouldDelegateToCloud) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path:
            '/api/v1/kots/${Uri.encodeComponent(kotId)}/items/$itemIndex/void',
        body: {'reason': cleanReason},
      );
      if (resp != null && (resp['id'] ?? '').toString().isNotEmpty) {
        final hydrated = KotOrder.fromJson(resp);
        final next = _upsertById(state.kots, hydrated, (k) => k.id);
        await _db.saveKots(next);
        if (mounted) {
          state = state.copyWith(kots: next);
        }
      }
      return;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before voiding KOT items.',
        statusCode: 503,
      );
    }
    final existing = state.kots.where((k) => k.id == kotId).firstOrNull;
    if (existing == null) return;
    final outcome = KotWorkflow.applyVoidItem(
      existing,
      itemIndex,
      cleanReason,
      DateTime.now().toUtc(),
      sessions: state.sessions,
      bills: state.bills,
    );
    if (!outcome.isOk) {
      throw SyncMutationException(
        outcome.errorMessage!,
        statusCode: outcome.statusCode,
      );
    }
    await upsertKot(outcome.kot!);
  }

  // --- Bills (Cloud Authoritative + Counter PC Offline Outbox OFF- Series) ---

  Future<String> allocateNextBillNumber() async {
    if (state.cloudStatus.isPaired && !state.cloudStatus.isOnline) {
      return _db.allocateNextOfflineBillNumber();
    }
    if (isCloudPaired) return '';
    return _db.allocateNextBillNumber();
  }

  void _validateBillPayload(BillModel bill) {
    final activeLines = bill.items.where((i) => !i.isVoided && i.qty > 0);
    if (activeLines.isEmpty) {
      throw ArgumentError('A bill must contain at least one active item.');
    }
    if (!bill.grandTotal.isFinite || bill.grandTotal < 0) {
      throw ArgumentError(
        'Bill grand total must be a valid non-negative amount.',
      );
    }
  }

  Map<String, dynamic> _billApiPayload(
    BillModel bill, {
    required String idempotencyKey,
    List<String>? cachedKotIds,
  }) {
    final splitCash = bill.paymentMode == PaymentMode.split
        ? (bill.paymentBreakdown['cash'] ?? 0)
        : 0.0;
    final splitUpi = bill.paymentMode == PaymentMode.split
        ? (bill.paymentBreakdown['upi'] ?? 0)
        : 0.0;
    final splitCard = bill.paymentMode == PaymentMode.split
        ? (bill.paymentBreakdown['card'] ?? 0)
        : 0.0;

    return {
      'idempotency_key': idempotencyKey,
      'order_type': bill.orderType.wireValue,
      if (bill.sessionId != null) 'session_id': bill.sessionId,
      if (bill.tableId != null) 'table_id': bill.tableId,
      if (bill.tableCode != null) 'table_code': bill.tableCode,
      if (bill.billNumber.startsWith('OFF-')) 'bill_number': bill.billNumber,
      'cached_kot_ids': ?cachedKotIds,
      'items': bill.items
          .map(
            (i) => {
              'menu_item_id': i.menuItemId,
              'name': i.name,
              if (i.variantName != null) 'variant_name': i.variantName,
              'add_ons': i.addOns.map((a) => a.toJson()).toList(),
              'qty': i.qty,
              'unit_price': i.unitPrice,
              'gst_percent': i.gstPercent,
              'notes': i.notes,
              'prep_tags': i.prepTags,
              'dietary_type': i.dietaryType.wireValue,
              'is_voided': i.isVoided,
            },
          )
          .toList(),
      'gst_enabled': bill.gstEnabled,
      'discount_type': bill.discountType.wireValue,
      'discount_value': bill.discountValue,
      'payment_mode': bill.paymentMode.wireValue,
      'cash_received': bill.cashReceived,
      'split_cash': splitCash,
      'split_upi': splitUpi,
      'split_card': splitCard,
      if (bill.paymentBreakdown.isNotEmpty)
        'payment_breakdown': bill.paymentBreakdown,
      'customer_name': bill.customerName,
      'customer_phone': bill.customerPhone,
      'notes': bill.notes,
      'created_at': bill.createdAt.toUtc().toIso8601String(),
    };
  }

  Future<BillModel> _createOfflineOutboxBill(
    BillModel bill, {
    required String idempotencyKey,
  }) async {
    if (bill.sessionId != null) {
      final duplicateSessionBill = state.bills.any(
        (b) => b.sessionId == bill.sessionId && !b.isVoided,
      );
      if (duplicateSessionBill) {
        throw const SyncMutationException(
          'This table session already has an active bill.',
          statusCode: 409,
        );
      }
      final cachedSession = state.sessions
          .where((s) => s.sessionId == bill.sessionId && s.isOpen)
          .firstOrNull;
      if (cachedSession == null) {
        throw const SyncMutationException(
          'Offline Counter Mode can only settle already-cached open table sessions.',
          statusCode: 409,
        );
      }
    }

    final offNumber = bill.billNumber.startsWith('OFF-')
        ? bill.billNumber
        : await _db.allocateNextOfflineBillNumber(date: bill.createdAt);

    final actor = state.currentUser;
    final computation = BillCalculator.compute(
      items: bill.items,
      discountType: bill.discountType,
      discountValue: bill.discountValue,
      gstEnabled: bill.gstEnabled,
      paymentMode: bill.paymentMode,
      cashReceived: bill.cashReceived,
      splitCash: bill.paymentBreakdown['cash'] ?? 0,
      splitUpi: bill.paymentBreakdown['upi'] ?? 0,
      splitCard: bill.paymentBreakdown['card'] ?? 0,
      canApplyDiscount: actor == null
          ? true
          : (actor.role == UserRole.admin ||
                actor.permissions.canApplyDiscount),
      maxDiscountPercent: actor == null
          ? 100
          : (actor.role == UserRole.admin
                ? 100
                : actor.permissions.maxDiscountPercent),
    );
    final authoritative = BillCalculator.buildBill(
      id: bill.id,
      billNumber: offNumber,
      orderType: bill.orderType,
      computation: computation,
      createdByUserId: bill.createdByUserId,
      createdByName: bill.createdByName,
      createdAt: bill.createdAt,
      sessionId: bill.sessionId,
      tableId: bill.tableId,
      tableCode: bill.tableCode,
      customerName: bill.customerName,
      customerPhone: bill.customerPhone,
      notes: bill.notes,
    ).copyWith(
      idempotencyKey: idempotencyKey,
      originMode: 'offline_outbox',
      taxBreakdown: {
        for (final e in computation.taxBreakdownByRate.entries)
          e.key.toString(): e.value,
      },
    );

    final cachedKotIds = bill.sessionId == null
        ? null
        : state.kots
              .where(
                (k) =>
                    k.sessionId == bill.sessionId &&
                    k.status != KotStatus.voided,
              )
              .map((k) => k.id)
              .toList(growable: false);

    final payload = _billApiPayload(
      authoritative,
      idempotencyKey: idempotencyKey,
      cachedKotIds: cachedKotIds,
    );

    await _db.enqueueOutbox(
      idempotencyKey: idempotencyKey,
      entity: bill.sessionId != null ? 'session_settlement' : 'bill',
      op: 'create',
      payload: payload,
    );

    final now = DateTime.now().toUtc();
    var nextSessions = state.sessions;
    var nextTables = state.tables;
    if (bill.sessionId != null) {
      final closedSess = state.sessions
          .where((s) => s.sessionId == bill.sessionId)
          .firstOrNull
          ?.copyWith(
            status: SessionStatus.closed,
            closedAt: now,
            clearTablePin: true,
          );
      if (closedSess != null) {
        nextSessions = _upsertById(nextSessions, closedSess, (s) => s.sessionId);
        nextTables = nextTables
            .map(
              (t) => t.id == closedSess.tableId &&
                      t.currentSessionId == closedSess.sessionId
                  ? t.copyWith(
                      status: TableStatus.free,
                      clearSessionId: true,
                      updatedAt: now,
                    )
                  : t,
            )
            .toList();
      }
    }

    final nextBills = [authoritative, ...state.bills];
    await _db.runExclusive(() async {
      await _db.saveBills(nextBills);
      if (bill.sessionId != null) {
        await _db.saveSessions(nextSessions);
        await _db.saveTables(nextTables);
      }
    });
    final pendingCount = await _db.countPendingOutbox();
    if (mounted) {
      state = state.copyWith(
        bills: nextBills,
        sessions: nextSessions,
        tables: nextTables,
        cloudStatus: state.cloudStatus.copyWith(
          pendingOutboxCount: pendingCount,
        ),
      );
    }
    return authoritative;
  }

  Future<BillModel> createBill(BillModel bill) async {
    _validateBillPayload(bill);
    final idempotencyKey = bill.idempotencyKey ?? _uuid.v4();

    if (_shouldDelegateToCloud) {
      try {
        final resp = await _forwardOrThrow(
          method: 'POST',
          path: '/api/v1/bills',
          body: _billApiPayload(bill, idempotencyKey: idempotencyKey),
        );
        final created =
            resp != null && (resp['id'] ?? '').toString().isNotEmpty
            ? BillModel.fromJson(resp)
            : bill.copyWith(idempotencyKey: idempotencyKey);
        final nextBills = _upsertById(
          state.bills,
          created,
          (b) => b.id,
          prepend: true,
        );
        var nextSessions = state.sessions;
        var nextTables = state.tables;
        if (created.sessionId != null) {
          final now = DateTime.now().toUtc();
          final targetSess = nextSessions
              .where((s) => s.sessionId == created.sessionId)
              .firstOrNull;
          if (targetSess != null) {
            nextSessions = _upsertById(
              nextSessions,
              targetSess.copyWith(
                status: SessionStatus.closed,
                closedAt: now,
                clearTablePin: true,
              ),
              (s) => s.sessionId,
            );
            nextTables = nextTables
                .map(
                  (t) => t.id == targetSess.tableId &&
                          t.currentSessionId == targetSess.sessionId
                      ? t.copyWith(
                          status: TableStatus.free,
                          clearSessionId: true,
                          updatedAt: now,
                        )
                      : t,
                )
                .toList();
          }
        }
        await _db.runExclusive(() async {
          await _db.saveBills(nextBills);
          await _db.saveSessions(nextSessions);
          await _db.saveTables(nextTables);
        });
        if (mounted) {
          state = state.copyWith(
            bills: nextBills,
            sessions: nextSessions,
            tables: nextTables,
          );
        }
        return created;
      } on SyncMutationException catch (e) {
        if (e.statusCode != null && e.statusCode != 503) {
          rethrow;
        }
        // Broadband dropped mid-call: fall back seamlessly to Counter offline outbox.
        if (mounted) {
          state = state.copyWith(
            cloudStatus: state.cloudStatus.copyWith(
              mode: AppMode.offlineCounter,
              isOnline: false,
            ),
          );
        }
        return _createOfflineOutboxBill(bill, idempotencyKey: idempotencyKey);
      }
    }

    if (_isPairedOffline) {
      return _createOfflineOutboxBill(bill, idempotencyKey: idempotencyKey);
    }

    final number = bill.billNumber.isEmpty
        ? await _db.allocateNextBillNumber()
        : bill.billNumber;
    final ready = bill.copyWith(
      billNumber: number,
      idempotencyKey: idempotencyKey,
    );

    final next = [ready, ...state.bills];
    await _db.saveBills(next);
    state = state.copyWith(bills: next, config: _db.config);
    return ready;
  }

  /// Updates an existing non-voided local bill (disabled for voided bills & cloud mode).
  Future<BillModel> updateBill(BillModel bill) async {
    final existing = state.bills.where((b) => b.id == bill.id).firstOrNull;
    if (existing?.isVoided == true) {
      throw const SyncMutationException(
        'Voided bills are immutable and cannot be edited or un-voided.',
        statusCode: 409,
      );
    }
    if (isCloudPaired) {
      throw const SyncMutationException(
        'Cloud invoices cannot be edited once issued. Void the bill with a reason instead.',
        statusCode: 405,
      );
    }
    _validateBillPayload(bill);
    final next = _upsertById(state.bills, bill, (b) => b.id);
    await _db.saveBills(next);
    if (!mounted) return bill;
    state = state.copyWith(bills: next);
    await logEvent(
      category: AuditCategory.billing,
      action: 'BILL_UPDATED',
      message: 'Updated bill ${bill.billNumber}.',
      metadata: {'billId': bill.id, 'grandTotal': bill.grandTotal},
    );
    return bill;
  }

  /// Hard-deletes a local non-voided test bill (blocked in Cloud Mode & on voided bills).
  Future<void> deleteBill(String billId) async {
    final existing = state.bills.where((b) => b.id == billId).firstOrNull;
    if (existing == null) return;
    if (existing.isVoided) {
      throw const SyncMutationException(
        'Voided bills are immutable and cannot be deleted.',
        statusCode: 409,
      );
    }
    if (isCloudPaired) {
      throw const SyncMutationException(
        'Hard deletion of bills is disabled. Void the bill with an audit reason instead.',
        statusCode: 405,
      );
    }
    final next = state.bills.where((b) => b.id != billId).toList();
    await _db.saveBills(next);
    if (!mounted) return;
    state = state.copyWith(bills: next);
    await logEvent(
      category: AuditCategory.billing,
      severity: AuditSeverity.critical,
      action: 'BILL_DELETED',
      message: 'Deleted bill ${existing.billNumber}.',
      metadata: {'billId': billId, 'billNumber': existing.billNumber},
    );
  }

  Future<void> voidBill(String billId, {required String reason}) async {
    if (reason.trim().length < 3) {
      throw ArgumentError('Void reason must be at least 3 characters.');
    }
    if (_shouldDelegateToCloud) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/v1/bills/${Uri.encodeComponent(billId)}/void',
        body: {'reason': reason.trim()},
      );
      if (resp != null && (resp['id'] ?? '').toString().isNotEmpty) {
        final hydrated = BillModel.fromJson(resp);
        final next = _upsertById(state.bills, hydrated, (b) => b.id);
        await _db.saveBills(next);
        if (mounted) {
          state = state.copyWith(bills: next);
        }
      }
      return;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before voiding settled invoices.',
        statusCode: 503,
      );
    }
    final existing = state.bills.where((b) => b.id == billId).firstOrNull;
    if (existing == null) return;
    if (existing.isVoided) {
      throw const SyncMutationException(
        'Bill is already voided and cannot be modified.',
        statusCode: 409,
      );
    }
    final updated = existing.copyWith(
      isVoided: true,
      voidReason: reason.trim(),
      voidedByUserId: state.currentUser?.id,
      voidedAt: DateTime.now().toUtc(),
    );
    final next = _upsertById(state.bills, updated, (b) => b.id);
    await _db.saveBills(next);
    if (!mounted) return;
    state = state.copyWith(bills: next);
    await logEvent(
      category: AuditCategory.billing,
      severity: AuditSeverity.critical,
      action: 'BILL_VOIDED',
      message: 'Voided bill ${updated.billNumber}: ${reason.trim()}',
      metadata: {'billId': billId, 'reason': reason.trim()},
    );
  }

  // --- Expenses ---

  Future<void> upsertExpense(ExpenseItem expense) async {
    final prev = state.expenses.where((e) => e.id == expense.id).firstOrNull;
    final exists = prev != null;
    final idemKey = expense.idempotencyKey ?? prev?.idempotencyKey ?? _uuid.v4();
    if (_shouldDelegateToCloud) {
      final cloudId = _cloudUuidOrNull(expense.id);
      final resp = await _forwardOrThrow(
        method: exists ? 'PUT' : 'POST',
        path: exists
            ? '/api/v1/expenses/${Uri.encodeComponent(expense.id)}'
            : '/api/v1/expenses',
        body: {
          if (!exists && cloudId != null) 'id': cloudId,
          'idempotency_key': idemKey,
          'title': expense.title,
          'category': expense.category,
          'amount': expense.amount,
          'payment_mode': expense.paymentMode.wireValue,
          'notes': expense.notes,
          'expense_date': expense.date.toUtc().toIso8601String(),
        },
      );
      final hydrated = resp != null && (resp['id'] ?? '').toString().isNotEmpty
          ? ExpenseItem.fromJson(resp)
          : expense.copyWith(idempotencyKey: idemKey);
      final next = _upsertById(state.expenses, hydrated, (e) => e.id);
      await _db.saveExpenses(next);
      if (mounted) {
        state = state.copyWith(expenses: next);
      }
      return;
    }
    if (_isPairedOffline) {
      final queued = expense.copyWith(idempotencyKey: idemKey);
      await _db.enqueueOutbox(
        idempotencyKey: idemKey,
        entity: 'expense',
        op: 'create',
        payload: {
          'title': queued.title,
          'category': queued.category,
          'amount': queued.amount,
          'payment_mode': queued.paymentMode.wireValue,
          'notes': queued.notes,
          'expense_date': queued.date.toUtc().toIso8601String(),
        },
      );
      final next = _upsertById(state.expenses, queued, (e) => e.id);
      await _db.saveExpenses(next);
      final pendingCount = await _db.countPendingOutbox();
      if (mounted) {
        state = state.copyWith(
          expenses: next,
          cloudStatus: state.cloudStatus.copyWith(
            pendingOutboxCount: pendingCount,
          ),
        );
      }
      return;
    }
    final next = _upsertById(state.expenses, expense, (e) => e.id);
    await _db.saveExpenses(next);
    state = state.copyWith(expenses: next);
  }

  Future<void> deleteExpense(String id) async {
    if (_shouldDelegateToCloud) {
      await _forwardOrThrow(
        method: 'DELETE',
        path: '/api/v1/expenses/${Uri.encodeComponent(id)}',
      );
      final next = state.expenses.where((e) => e.id != id).toList();
      await _db.saveExpenses(next);
      if (mounted) {
        state = state.copyWith(expenses: next);
      }
      return;
    }
    if (_isPairedOffline) {
      throw const SyncMutationException(
        'Offline Counter Mode: connect to cloud before deleting expenses.',
        statusCode: 503,
      );
    }
    final next = state.expenses.where((e) => e.id != id).toList();
    await _db.saveExpenses(next);
    state = state.copyWith(expenses: next);
  }

  // --- Stock & Inventory Management ---

  /// Creates or updates a [StockItem] in inventory (recording opening movement on create).
  Future<StockItem> upsertStockItem(
    StockItem item, {
    String openingReason = 'Opening Stock Entry',
  }) async {
    final cleanName = item.name.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('Stock item name is required.');
    }
    if (item.currentQty < 0 ||
        item.minThreshold < 0 ||
        item.parLevel < 0 ||
        item.unitCost < 0) {
      throw ArgumentError('Stock quantities and costs cannot be negative.');
    }

    final now = DateTime.now().toUtc();
    final existing = state.stockItems.where((s) => s.id == item.id).firstOrNull;
    final exists = existing != null;
    final effectiveId = item.id.trim().isEmpty ? _uuid.v4() : item.id.trim();
    final stamped = item.copyWith(
      id: effectiveId,
      name: cleanName,
      sku: item.sku.trim(),
      category: item.category.trim().isEmpty ? 'General' : item.category.trim(),
      supplierName: item.supplierName.trim(),
      supplierPhone: item.supplierPhone.trim(),
      storageLocation: item.storageLocation.trim().isEmpty
          ? 'Dry Store Rack'
          : item.storageLocation.trim(),
      notes: item.notes.trim(),
      createdAt: existing?.createdAt ?? item.createdAt,
      updatedAt: now,
      lastRestockedAt: (!exists && item.currentQty > 0)
          ? now
          : (item.lastRestockedAt ?? existing?.lastRestockedAt),
    );

    StockItem saved = stamped;
    if (_shouldDelegateToCloud) {
      final cloudId = _cloudUuidOrNull(stamped.id);
      try {
        final resp = await _forwardOrThrow(
          method: exists ? 'PUT' : 'POST',
          path: exists
              ? '/api/v1/stock/items/${Uri.encodeComponent(stamped.id)}'
              : '/api/v1/stock/items',
          body: {
            if (!exists && cloudId != null) 'id': cloudId,
            'name': stamped.name,
            'sku': stamped.sku,
            'category': stamped.category,
            'unit': stamped.unit.wireValue,
            'current_qty': stamped.currentQty,
            'min_threshold': stamped.minThreshold,
            'par_level': stamped.parLevel,
            'unit_cost': stamped.unitCost,
            'supplier_name': stamped.supplierName,
            'supplier_phone': stamped.supplierPhone,
            'storage_location': stamped.storageLocation,
            'linked_menu_item_ids': stamped.linkedMenuItemIds,
            'notes': stamped.notes,
            'is_active': stamped.isActive,
          },
        );
        if (resp != null && (resp['id'] ?? '').toString().isNotEmpty) {
          saved = StockItem.fromJson(resp);
        }
      } on SyncMutationException catch (e) {
        // Older cloud servers without /api/v1/stock gracefully keep local inventory working.
        if (e.statusCode != 404 && e.statusCode != 405 && e.statusCode != 501) {
          rethrow;
        }
      }
    }

    final nextItems = _upsertById(state.stockItems, saved, (s) => s.id);
    var nextMovements = state.stockMovements;
    if (!exists && saved.currentQty > 0) {
      final actor = state.currentUser;
      final openMov = StockMovement(
        id: _uuid.v4(),
        stockItemId: saved.id,
        stockItemName: saved.name,
        unit: saved.unit,
        type: StockMovementType.stockIn,
        quantityDelta: saved.currentQty,
        quantityBefore: 0,
        quantityAfter: saved.currentQty,
        unitCost: saved.unitCost,
        totalCost: double.parse(
          (saved.currentQty * saved.unitCost).toStringAsFixed(2),
        ),
        reason: openingReason,
        supplierName: saved.supplierName,
        performedByUserId: actor?.id ?? 'system',
        performedByName: actor?.displayName ?? 'System',
        createdAt: now,
        idempotencyKey: _uuid.v4(),
      );
      nextMovements = [openMov, ...nextMovements];
    }

    await _db.saveStock(items: nextItems, movements: nextMovements);
    if (mounted) {
      state = state.copyWith(
        stockItems: nextItems,
        stockMovements: nextMovements,
      );
    }

    await logEvent(
      category: AuditCategory.stock,
      action: exists ? 'STOCK_ITEM_UPDATED' : 'STOCK_ITEM_CREATED',
      message: exists
          ? 'Updated stock item "${saved.name}" (${saved.formattedQty}).'
          : 'Added stock item "${saved.name}" (${saved.formattedQty}).',
      metadata: {
        'stockItemId': saved.id,
        'sku': saved.sku,
        'category': saved.category,
        'currentQty': saved.currentQty,
        'unit': saved.unit.wireValue,
      },
    );
    return saved;
  }

  /// Deletes a [StockItem] from active inventory.
  Future<void> deleteStockItem(String stockItemId) async {
    final existing = state.stockItems
        .where((s) => s.id == stockItemId)
        .firstOrNull;
    if (existing == null) return;

    if (_shouldDelegateToCloud) {
      try {
        await _forwardOrThrow(
          method: 'DELETE',
          path: '/api/v1/stock/items/${Uri.encodeComponent(stockItemId)}',
        );
      } on SyncMutationException catch (e) {
        if (e.statusCode != 404 && e.statusCode != 405 && e.statusCode != 501) {
          rethrow;
        }
      }
    }

    final nextItems = state.stockItems
        .where((s) => s.id != stockItemId)
        .toList();
    await _db.saveStock(items: nextItems, movements: state.stockMovements);
    if (mounted) {
      state = state.copyWith(stockItems: nextItems);
    }
    await logEvent(
      category: AuditCategory.stock,
      severity: AuditSeverity.warning,
      action: 'STOCK_ITEM_DELETED',
      message: 'Removed stock item "${existing.name}" (${existing.sku}).',
      metadata: {'stockItemId': stockItemId, 'name': existing.name},
    );
  }

  /// Adds (`delta > 0`) or subtracts (`delta < 0`) quantity for a [StockItem],
  /// appending an immutable [StockMovement] audit entry and optionally logging
  /// a procurement expense.
  Future<StockMovement> adjustStockQuantity({
    required String stockItemId,
    required double delta,
    required StockMovementType type,
    String reason = '',
    String referenceNote = '',
    double? unitCostOverride,
    String? supplierName,
    bool recordAsExpense = false,
    PaymentMode expensePaymentMode = PaymentMode.cash,
  }) async {
    if (delta.abs() < 0.0005) {
      throw ArgumentError('Adjustment quantity must be greater than zero.');
    }
    final existing = state.stockItems
        .where((s) => s.id == stockItemId)
        .firstOrNull;
    if (existing == null) {
      throw const SyncMutationException(
        'Stock item not found in inventory.',
        statusCode: 404,
      );
    }

    final before = existing.currentQty;
    final rawAfter = before + delta;
    if (rawAfter < -0.0005) {
      throw SyncMutationException(
        'Cannot deduct ${existing.unit.formatQty(delta.abs())} — only ${existing.formattedQty} left in stock.',
        statusCode: 409,
      );
    }
    final after = rawAfter.abs() < 0.0005
        ? 0.0
        : double.parse(rawAfter.toStringAsFixed(3));
    final now = DateTime.now().toUtc();
    final effectiveUnitCost =
        (unitCostOverride != null && unitCostOverride >= 0)
        ? unitCostOverride
        : existing.unitCost;
    final effectiveSupplier =
        (supplierName != null && supplierName.trim().isNotEmpty)
        ? supplierName.trim()
        : existing.supplierName;
    final totalCost = double.parse(
      (delta.abs() * effectiveUnitCost).toStringAsFixed(2),
    );
    final actor = state.currentUser;
    final idemKey = _uuid.v4();

    var updatedItem = existing.copyWith(
      currentQty: after,
      unitCost: effectiveUnitCost,
      supplierName: effectiveSupplier,
      lastRestockedAt: delta > 0 ? now : existing.lastRestockedAt,
      updatedAt: now,
    );
    var movement = StockMovement(
      id: _uuid.v4(),
      stockItemId: existing.id,
      stockItemName: existing.name,
      unit: existing.unit,
      type: type,
      quantityDelta: double.parse(delta.toStringAsFixed(3)),
      quantityBefore: before,
      quantityAfter: after,
      unitCost: effectiveUnitCost,
      totalCost: totalCost,
      reason: reason.trim().isEmpty ? type.label : reason.trim(),
      referenceNote: referenceNote.trim(),
      supplierName: effectiveSupplier,
      performedByUserId: actor?.id ?? 'system',
      performedByName: actor?.displayName ?? 'System',
      createdAt: now,
      idempotencyKey: idemKey,
    );

    if (_shouldDelegateToCloud) {
      try {
        final resp = await _forwardOrThrow(
          method: 'POST',
          path: '/api/v1/stock/items/${Uri.encodeComponent(existing.id)}/adjust',
          body: {
            'idempotency_key': idemKey,
            'delta': movement.quantityDelta,
            'type': type.wireValue,
            'reason': movement.reason,
            'reference_note': movement.referenceNote,
            'unit_cost': effectiveUnitCost,
            'supplier_name': effectiveSupplier,
          },
        );
        if (resp != null) {
          final itemRaw = resp['item'];
          final movRaw = resp['movement'];
          if (itemRaw is Map) {
            updatedItem = StockItem.fromJson(
              Map<String, dynamic>.from(itemRaw),
            );
          }
          if (movRaw is Map) {
            movement = StockMovement.fromJson(
              Map<String, dynamic>.from(movRaw),
            );
          }
        }
      } on SyncMutationException catch (e) {
        if (e.statusCode != 404 && e.statusCode != 405 && e.statusCode != 501) {
          rethrow;
        }
      }
    }

    final nextItems = _upsertById(state.stockItems, updatedItem, (s) => s.id);
    final nextMovements = [movement, ...state.stockMovements];
    await _db.saveStock(items: nextItems, movements: nextMovements);
    if (mounted) {
      state = state.copyWith(
        stockItems: nextItems,
        stockMovements: nextMovements,
      );
    }

    if (recordAsExpense && delta > 0 && totalCost > 0) {
      try {
        await upsertExpense(
          ExpenseItem(
            id: _uuid.v4(),
            title: 'Restock: ${existing.name} (${movement.formattedDelta})',
            category: 'Ingredients',
            amount: totalCost,
            paymentMode: expensePaymentMode,
            notes: [
              if (effectiveSupplier.isNotEmpty) 'Vendor: $effectiveSupplier',
              if (referenceNote.trim().isNotEmpty) 'Ref: ${referenceNote.trim()}',
              if (reason.trim().isNotEmpty) reason.trim(),
            ].join(' · '),
            date: now,
            createdByUserId: actor?.id ?? 'system',
            createdByName: actor?.displayName ?? 'System',
            createdAt: now,
          ),
        );
      } catch (_) {}
    }

    final actionName = switch (type) {
      StockMovementType.stockIn => 'STOCK_IN',
      StockMovementType.stockOut || StockMovementType.saleDeduct => 'STOCK_OUT',
      StockMovementType.waste => 'STOCK_WASTE',
      StockMovementType.returnSupplier => 'STOCK_RETURN',
      StockMovementType.auditAdjust => 'STOCK_AUDIT_ADJUST',
    };
    await logEvent(
      category: AuditCategory.stock,
      severity: type == StockMovementType.waste || after <= 0
          ? AuditSeverity.warning
          : AuditSeverity.info,
      action: actionName,
      message:
          '${existing.name}: ${movement.formattedDelta} (${existing.unit.formatQty(before)} → ${existing.unit.formatQty(after)}) · ${movement.reason}',
      metadata: {
        'stockItemId': existing.id,
        'delta': movement.quantityDelta,
        'before': before,
        'after': after,
        'type': type.wireValue,
        'totalCost': totalCost,
      },
    );
    return movement;
  }

  /// Applies multiple stock add/minus operations in sequence (e.g. Restock Planner / Audit).
  Future<List<StockMovement>> bulkAdjustStock(
    List<StockAdjustmentInput> adjustments, {
    bool recordAsExpense = false,
    PaymentMode expensePaymentMode = PaymentMode.cash,
    String expenseBatchTitle = 'Bulk Inventory Restock',
  }) async {
    final recorded = <StockMovement>[];
    double batchPurchaseTotal = 0.0;
    final restockedNames = <String>[];

    for (final adj in adjustments) {
      if (adj.delta.abs() < 0.0005) continue;
      final mov = await adjustStockQuantity(
        stockItemId: adj.stockItemId,
        delta: adj.delta,
        type: adj.type,
        reason: adj.reason,
        referenceNote: adj.referenceNote,
        unitCostOverride: adj.unitCostOverride,
        supplierName: adj.supplierName,
        recordAsExpense: false,
      );
      recorded.add(mov);
      if (mov.quantityDelta > 0 && mov.totalCost > 0) {
        batchPurchaseTotal += mov.totalCost;
        restockedNames.add('${mov.stockItemName} (${mov.formattedDelta})');
      }
    }

    if (recordAsExpense && batchPurchaseTotal > 0) {
      final now = DateTime.now().toUtc();
      final actor = state.currentUser;
      try {
        await upsertExpense(
          ExpenseItem(
            id: _uuid.v4(),
            title: '$expenseBatchTitle (${restockedNames.length} items)',
            category: 'Ingredients',
            amount: double.parse(batchPurchaseTotal.toStringAsFixed(2)),
            paymentMode: expensePaymentMode,
            notes: restockedNames.take(6).join(', '),
            date: now,
            createdByUserId: actor?.id ?? 'system',
            createdByName: actor?.displayName ?? 'System',
            createdAt: now,
          ),
        );
      } catch (_) {}
    }
    return recorded;
  }

  // --- Logs ---

  Future<void> addLog(AuditLog entry) async {
    if (isCloudPaired) {
      // Cloud backend records authoritative hash-chained audit entries on every endpoint.
      return;
    }
    await _db.appendLog(entry);
    if (!mounted) return;
    state = state.copyWith(logs: _db.logs);
  }

  Future<void> logEvent({
    required AuditCategory category,
    AuditSeverity severity = AuditSeverity.info,
    required String action,
    required String message,
    UserAccount? user,
    Map<String, dynamic> metadata = const {},
  }) {
    if (!mounted && user == null) return Future<void>.value();
    final actor = user ?? state.currentUser;
    return addLog(
      AuditLog(
        id: _uuid.v4(),
        timestamp: DateTime.now().toUtc(),
        category: category,
        severity: severity,
        action: action,
        message: message,
        userId: actor?.id ?? 'system',
        userName: actor?.displayName ?? 'System',
        userRole: actor?.role.wireValue ?? 'system',
        deviceId: deviceId,
        metadata: metadata,
      ),
    );
  }

  // --- Backups ---

  Future<String> exportFullBackupJson({String reason = 'manual'}) =>
      _db.exportFullBackupJson(reason: reason);

  Future<BackupSnapshot> saveSnapshot({String reason = 'manual'}) =>
      _db.saveSnapshot(reason: reason);

  Future<List<BackupSnapshot>> listSnapshots() => _db.listSnapshots();

  Future<BackupSnapshot> restoreFromBackupJson(
    String jsonContent, {
    String? passphrase,
    bool uploadToCloud = false,
    bool replaceRemote = false,
    void Function(CloudUploadProgress progress)? onUploadProgress,
  }) async {
    final actor = state.currentUser;
    final safety = await _db.restoreFromBackupJson(
      jsonContent,
      actorUserId: actor?.id ?? 'system',
      actorUserName: actor?.displayName ?? 'System',
      actorUserRole: actor?.role.wireValue ?? 'admin',
      passphrase: passphrase,
    );
    await _db.setMetaValue('local_restore_hold', '0');
    await reloadFromDatabase(preserveActiveSession: true);
    if (uploadToCloud && state.cloudStatus.isPaired && _syncDelegate != null) {
      await _syncDelegate!.uploadLocalDataToCloud(
        onProgress: onUploadProgress,
        replaceRemote: replaceRemote,
      );
    }
    return safety;
  }

  // --- Cloud Bootstrap & Incremental Event Application ---

  /// Applies a full JSON snapshot from `/api/v1/sync/bootstrap` and caches
  /// menu, categories, tables, and sessions into encrypted SQLite WAL storage.
  Future<void> applyFullSyncState(Map<String, dynamic> payload) async {
    final configRaw = payload[DbCollections.config];
    final accountsRaw = payload[DbCollections.accounts];
    final menuRaw = payload[DbCollections.menu];
    final tablesRaw = payload[DbCollections.tables];
    final sessionsRaw = payload[DbCollections.sessions];
    final pendingQrRaw =
        payload['pending_qr_orders'] ?? payload['pendingQrOrders'];
    final kotsRaw = payload[DbCollections.kots];
    final billsRaw = payload[DbCollections.bills];
    final expensesRaw = payload[DbCollections.expenses];
    final logsRaw = payload[DbCollections.logs];
    final stockRaw = payload[DbCollections.stock];
    final devicesRaw = payload['devices'];
    final latestSeqRaw =
        payload['latest_event_seq'] ?? payload['latestEventSeq'];

    final existingById = {for (final a in state.accounts) a.id: a};

    final nextConfig = configRaw is Map
        ? RestaurantConfig.mergeServerResponse(
            state.config,
            Map<String, dynamic>.from(configRaw),
          ).copyWith(
            cloudApiBaseUrl: state.config.cloudApiBaseUrl.isNotEmpty
                ? state.config.cloudApiBaseUrl
                : null,
            pairingCode: state.config.pairingCode.isNotEmpty
                ? state.config.pairingCode
                : null,
            publicOrderBaseUrl: state.config.publicOrderBaseUrl.isNotEmpty
                ? state.config.publicOrderBaseUrl
                : null,
          )
        : state.config;

    final nextAccounts = accountsRaw is List
        ? accountsRaw.whereType<Map>().map((m) {
            final parsed = UserAccount.fromJson(Map<String, dynamic>.from(m));
            final prev = existingById[parsed.id];
            final withCreds = (prev != null && parsed.pinHash.isEmpty)
                ? parsed.copyWith(
                    pinSalt: prev.pinSalt,
                    pinHash: prev.pinHash,
                    passwordSalt: prev.passwordSalt,
                    passwordHash: prev.passwordHash,
                  )
                : parsed;
            return _preserveLocalLegalAcceptance(withCreds, prev);
          }).toList()
        : state.accounts;

    List<MenuCategory> nextCats = state.menuCategories;
    List<MenuItem> nextItems = state.menuItems;
    if (menuRaw is Map) {
      final cats = menuRaw['categories'];
      final items = menuRaw['items'];
      if (cats is List) {
        nextCats = cats
            .whereType<Map>()
            .map((m) => MenuCategory.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
      if (items is List) {
        nextItems = items
            .whereType<Map>()
            .map((m) => MenuItem.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
    }

    final nextTables = tablesRaw is List
        ? tablesRaw
              .whereType<Map>()
              .map((m) => TableModel.fromJson(Map<String, dynamic>.from(m)))
              .toList()
        : state.tables;
    final nextSessions = sessionsRaw is List
        ? sessionsRaw
              .whereType<Map>()
              .map((m) => TableSession.fromJson(Map<String, dynamic>.from(m)))
              .toList()
        : state.sessions;
    final nextPendingQr = pendingQrRaw is List
        ? pendingQrRaw
              .whereType<Map>()
              .map((m) => PendingQrOrder.fromJson(Map<String, dynamic>.from(m)))
              .toList()
        : state.pendingQrOrders;
    final nextKots = kotsRaw is List
        ? kotsRaw
              .whereType<Map>()
              .map((m) => KotOrder.fromJson(Map<String, dynamic>.from(m)))
              .toList()
        : state.kots;
    final nextBills = billsRaw is List
        ? billsRaw
              .whereType<Map>()
              .map((m) => BillModel.fromJson(Map<String, dynamic>.from(m)))
              .toList()
        : state.bills;
    final nextExpenses = expensesRaw is List
        ? expensesRaw
              .whereType<Map>()
              .map((m) => ExpenseItem.fromJson(Map<String, dynamic>.from(m)))
              .toList()
        : state.expenses;
    final nextLogs = logsRaw is List
        ? logsRaw
              .whereType<Map>()
              .map((m) => AuditLog.fromJson(Map<String, dynamic>.from(m)))
              .toList()
        : state.logs;
    var nextStockItems = state.stockItems;
    var nextStockMovements = state.stockMovements;
    if (stockRaw is Map) {
      final sItems = stockRaw['items'];
      final sMovs = stockRaw['movements'];
      if (sItems is List && sItems.isNotEmpty) {
        nextStockItems = sItems
            .whereType<Map>()
            .map((m) => StockItem.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
      if (sMovs is List) {
        nextStockMovements = sMovs
            .whereType<Map>()
            .map((m) => StockMovement.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
    }
    final nextDevices = devicesRaw is List
        ? devicesRaw
              .whereType<Map>()
              .map((m) => PairedDevice.fromJson(Map<String, dynamic>.from(m)))
              .toList()
        : state.connectedDevices;

    // Persist offline SQLite cache cleanly so Counter PC offline fallback works.
    await _db.runExclusive(() async {
      await _db.saveConfig(nextConfig);
      await _db.saveAccounts(nextAccounts);
      await _db.saveMenu(categories: nextCats, items: nextItems);
      await _db.saveTables(nextTables);
      await _db.saveSessions(nextSessions);
      await _db.saveKots(nextKots);
      if (billsRaw is List && nextBills.isNotEmpty) {
        // Merge unsynced offline bills if any still exist locally.
        final serverIds = nextBills.map((b) => b.id).toSet();
        final unsyncedLocal = state.bills
            .where((b) => b.isOfflineSeries && !serverIds.contains(b.id))
            .toList();
        await _db.saveBills([...unsyncedLocal, ...nextBills]);
      }
      if (expensesRaw is List && nextExpenses.isNotEmpty) {
        await _db.saveExpenses(nextExpenses);
      }
      if (logsRaw is List && nextLogs.isNotEmpty) {
        await _db.saveLogs(nextLogs);
      }
      if (stockRaw is Map) {
        await _db.saveStock(
          items: nextStockItems,
          movements: nextStockMovements,
        );
      }
      if (latestSeqRaw is num) {
        await _db.setMetaValue('last_event_seq', latestSeqRaw.toInt().toString());
      }
    });

    final pendingOutboxCount = await _db.countPendingOutbox();
    final conflicts = await _db.listConflicts();
    if (!mounted) return;

    final activeId = state.currentUser?.id;
    final syncedCurrent = activeId == null
        ? null
        : nextAccounts.where((a) => a.id == activeId).firstOrNull;
    final shouldKeepCurrent =
        activeId != null && syncedCurrent != null && syncedCurrent.isActive;

    final serverIds = nextBills.map((b) => b.id).toSet();
    final mergedBills = [
      ...state.bills.where((b) => b.isOfflineSeries && !serverIds.contains(b.id)),
      ...nextBills,
    ];

    state = state.copyWith(
      config: nextConfig,
      accounts: nextAccounts,
      menuCategories: nextCats,
      menuItems: nextItems,
      tables: nextTables,
      sessions: nextSessions,
      pendingQrOrders: nextPendingQr,
      kots: nextKots,
      bills: billsRaw is List ? mergedBills : state.bills,
      expenses: nextExpenses,
      logs: nextLogs,
      stockItems: nextStockItems,
      stockMovements: nextStockMovements,
      connectedDevices: nextDevices,
      reconciliationConflicts: conflicts,
      currentUser: shouldKeepCurrent ? syncedCurrent : state.currentUser,
      clearCurrentUser: activeId != null && !shouldKeepCurrent,
      cloudStatus: state.cloudStatus.copyWith(
        restaurantName: nextConfig.name,
        publicOrderBaseUrl: nextConfig.publicOrderBaseUrl,
        connectedDeviceCount: nextDevices.where((d) => !d.isRevoked).length,
        lastSyncAt: DateTime.now().toUtc(),
        lastEventSeq: latestSeqRaw is num
            ? latestSeqRaw.toInt()
            : state.cloudStatus.lastEventSeq,
        pendingOutboxCount: pendingOutboxCount,
        conflictCount: conflicts.length,
      ),
    );
  }

  /// Dismisses an active guest waiter-call alert for [tableId].
  void dismissWaiterCall(String tableId) {
    final cleanId = tableId.trim();
    if (cleanId.isEmpty || !mounted) return;
    final remaining = state.activeWaiterCalls
        .where((c) => c.tableId != cleanId)
        .toList(growable: false);
    if (remaining.length == state.activeWaiterCalls.length) return;
    state = state.copyWith(activeWaiterCalls: remaining);
  }

  /// Applies an incremental WebSocket broadcast received from cloud `/ws`.
  Future<void> applyRemoteWsEvent(WsEvent event) async {
    if (event.eventSeq != null && _db.isInitialized) {
      await _db.setMetaValue('last_event_seq', event.eventSeq.toString());
      if (mounted) {
        state = state.copyWith(
          cloudStatus: state.cloudStatus.copyWith(
            lastEventSeq: event.eventSeq,
            lastSyncAt: DateTime.now().toUtc(),
          ),
        );
      }
    }
    switch (event.type) {
      case WsEventType.fullReload:
        if (_syncDelegate != null) {
          await _syncDelegate!.refreshBootstrap();
        } else if (event.payload.isNotEmpty) {
          await applyFullSyncState(event.payload);
        }
      case WsEventType.kotCreated:
      case WsEventType.kotUpdated:
        final kot = KotOrder.fromJson(event.payload);
        if (kot.id.isNotEmpty) {
          final next = _upsertById(state.kots, kot, (k) => k.id, prepend: true);
          await _db.saveKots(next);
          if (mounted) {
            state = state.copyWith(
              kots: next,
              cloudStatus: state.cloudStatus.copyWith(
                lastSyncAt: DateTime.now().toUtc(),
              ),
            );
          }
        }
      case WsEventType.sessionOpened:
      case WsEventType.sessionUpdated:
      case WsEventType.sessionDraftReady:
      case WsEventType.sessionVerified:
      case WsEventType.sessionClosed:
      case WsEventType.pinRotated:
      case WsEventType.pinAutoRotated:
        final session = TableSession.fromJson(event.payload);
        if (session.sessionId.isNotEmpty) {
          final next = _upsertById(
            state.sessions,
            session,
            (s) => s.sessionId,
            prepend: true,
          );
          await _db.saveSessions(next);
          if (mounted) {
            state = state.copyWith(sessions: next);
          }
        }
      case WsEventType.pendingQrOrderCreated:
      case WsEventType.pendingQrOrderUpdated:
        final order = PendingQrOrder.fromJson(event.payload);
        if (order.id.isNotEmpty) {
          final nextPending = order.isPending
              ? _upsertById(
                  state.pendingQrOrders,
                  order,
                  (p) => p.id,
                  prepend: true,
                )
              : state.pendingQrOrders
                    .where((p) => p.id != order.id)
                    .toList(growable: false);
          if (mounted) {
            state = state.copyWith(pendingQrOrders: nextPending);
          }
        }
      case WsEventType.billCreated:
      case WsEventType.billUpdated:
        final bill = BillModel.fromJson(event.payload);
        if (bill.id.isNotEmpty) {
          final next = _upsertById(
            state.bills,
            bill,
            (b) => b.id,
            prepend: true,
          );
          await _db.saveBills(next);
          if (mounted) {
            state = state.copyWith(bills: next);
          }
        }
      case WsEventType.billDeleted:
        final deletedId =
            (event.payload['deleted_id'] ?? event.payload['deletedId'])
                ?.toString();
        if (deletedId != null && deletedId.isNotEmpty) {
          final next = state.bills.where((b) => b.id != deletedId).toList();
          await _db.saveBills(next);
          if (mounted) {
            state = state.copyWith(bills: next);
          }
        }
      case WsEventType.tableUpdated:
        final deletedId =
            event.payload['deleted_id'] ?? event.payload['deletedId'];
        if (deletedId != null) {
          final id = deletedId.toString();
          final next = state.tables.where((t) => t.id != id).toList();
          await _db.saveTables(next);
          if (mounted) {
            state = state.copyWith(tables: next);
          }
        } else {
          final table = TableModel.fromJson(event.payload);
          if (table.id.isNotEmpty) {
            final next = _upsertById(state.tables, table, (t) => t.id);
            await _db.saveTables(next);
            if (mounted) {
              state = state.copyWith(tables: next);
            }
          }
        }
      case WsEventType.tableQrScanned:
        final alert = TableQrScanAlert.fromJson(
          event.payload,
          fallbackTimestamp: event.timestamp,
        );
        if (alert.tableId.isNotEmpty &&
            alert.tableCode.isNotEmpty &&
            mounted) {
          state = state.copyWith(latestQrScanAlert: alert);
        }
      case WsEventType.waiterCalled:
        final call = WaiterCallAlert.fromJson(
          event.payload,
          fallbackTimestamp: event.timestamp,
        );
        if (call.tableId.isNotEmpty && call.tableCode.isNotEmpty && mounted) {
          final updated = <WaiterCallAlert>[
            call,
            ...state.activeWaiterCalls.where(
              (c) => c.tableId != call.tableId,
            ),
          ].take(20).toList(growable: false);
          state = state.copyWith(
            latestWaiterCallAlert: call,
            activeWaiterCalls: updated,
          );
        }
      case WsEventType.menuUpdated:
        var nextCats = state.menuCategories;
        var nextItems = state.menuItems;
        final deletedCatId =
            (event.payload['deleted_category_id'] ??
                    event.payload['deletedCategoryId'])
                ?.toString();
        final deletedItemId =
            (event.payload['deleted_item_id'] ?? event.payload['deletedItemId'])
                ?.toString();
        if (deletedCatId != null && deletedCatId.isNotEmpty) {
          nextCats = nextCats.where((c) => c.id != deletedCatId).toList();
        }
        if (deletedItemId != null && deletedItemId.isNotEmpty) {
          nextItems = nextItems.where((i) => i.id != deletedItemId).toList();
        }
        final catsRaw = event.payload['categories'];
        if (catsRaw is List) {
          nextCats = catsRaw
              .whereType<Map>()
              .map((m) => MenuCategory.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
        final itemsRaw = event.payload['items'];
        if (itemsRaw is List) {
          nextItems = itemsRaw
              .whereType<Map>()
              .map((m) => MenuItem.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
        final catRaw = event.payload['category'];
        if (catRaw is Map) {
          final cat = MenuCategory.fromJson(Map<String, dynamic>.from(catRaw));
          if (cat.id.isNotEmpty) {
            nextCats = _upsertById(nextCats, cat, (c) => c.id);
          }
        } else if (event.payload['category_id'] == null &&
            event.payload['id'] != null &&
            event.payload.containsKey('sort_order') &&
            !event.payload.containsKey('price')) {
          final cat = MenuCategory.fromJson(event.payload);
          if (cat.id.isNotEmpty) {
            nextCats = _upsertById(nextCats, cat, (c) => c.id);
          }
        }
        final itemRaw = event.payload['item'];
        if (itemRaw is Map) {
          final item = MenuItem.fromJson(Map<String, dynamic>.from(itemRaw));
          if (item.id.isNotEmpty) {
            nextItems = _upsertById(nextItems, item, (i) => i.id);
          }
        } else if ((event.payload['category_id'] ??
                    event.payload['categoryId']) !=
                null &&
            event.payload['id'] != null) {
          final item = MenuItem.fromJson(event.payload);
          if (item.id.isNotEmpty) {
            nextItems = _upsertById(nextItems, item, (i) => i.id);
          }
        }
        await _db.saveMenu(categories: nextCats, items: nextItems);
        if (mounted) {
          state = state.copyWith(
            menuCategories: nextCats,
            menuItems: nextItems,
            cloudStatus: state.cloudStatus.copyWith(
              lastSyncAt: DateTime.now().toUtc(),
            ),
          );
        }
      case WsEventType.configUpdated:
        final incoming = RestaurantConfig.mergeServerResponse(
          state.config,
          event.payload,
        );
        final mergedConfig = incoming.copyWith(
          cloudApiBaseUrl: incoming.cloudApiBaseUrl.isNotEmpty
              ? incoming.cloudApiBaseUrl
              : state.config.cloudApiBaseUrl,
          publicOrderBaseUrl: incoming.publicOrderBaseUrl.isNotEmpty
              ? incoming.publicOrderBaseUrl
              : state.config.publicOrderBaseUrl,
          qrSigningSecret: incoming.qrSigningSecret.isNotEmpty
              ? incoming.qrSigningSecret
              : state.config.qrSigningSecret,
        );
        await _db.saveConfig(mergedConfig);
        if (mounted) {
          state = state.copyWith(config: mergedConfig);
        }
      case WsEventType.logAdded:
        final log = AuditLog.fromJson(event.payload);
        if (log.id.isNotEmpty) {
          final next = _upsertById(
            state.logs,
            log,
            (l) => l.id,
            prepend: true,
          );
          await _db.saveLogs(next);
          if (mounted) {
            state = state.copyWith(logs: next);
          }
        }
      case WsEventType.deviceListUpdated:
        final devicesRaw = event.payload['devices'];
        if (devicesRaw is List) {
          final devices = devicesRaw
              .whereType<Map>()
              .map((m) => PairedDevice.fromJson(Map<String, dynamic>.from(m)))
              .toList();
          updatePairedDevices(devices);
        }
      case WsEventType.expenseUpdated:
        final deletedId =
            event.payload['deleted_id'] ?? event.payload['deletedId'];
        if (deletedId != null) {
          final id = deletedId.toString();
          final next = state.expenses.where((e) => e.id != id).toList();
          await _db.saveExpenses(next);
          if (mounted) {
            state = state.copyWith(expenses: next);
          }
        } else {
          final exp = ExpenseItem.fromJson(event.payload);
          if (exp.id.isNotEmpty) {
            final next = _upsertById(state.expenses, exp, (e) => e.id);
            await _db.saveExpenses(next);
            if (mounted) {
              state = state.copyWith(expenses: next);
            }
          }
        }
      case WsEventType.stockUpdated:
        var nextItems = state.stockItems;
        var nextMovements = state.stockMovements;
        final deletedItemId =
            (event.payload['deleted_item_id'] ??
                    event.payload['deletedItemId'] ??
                    event.payload['deleted_id'])
                ?.toString();
        if (deletedItemId != null && deletedItemId.isNotEmpty) {
          nextItems = nextItems.where((s) => s.id != deletedItemId).toList();
        }
        final itemRaw = event.payload['item'];
        if (itemRaw is Map) {
          final item = StockItem.fromJson(Map<String, dynamic>.from(itemRaw));
          if (item.id.isNotEmpty) {
            nextItems = _upsertById(nextItems, item, (s) => s.id);
          }
        }
        final movRaw = event.payload['movement'];
        if (movRaw is Map) {
          final mov = StockMovement.fromJson(Map<String, dynamic>.from(movRaw));
          if (mov.id.isNotEmpty) {
            nextMovements = _upsertById(
              nextMovements,
              mov,
              (m) => m.id,
              prepend: true,
            );
          }
        }
        final itemsListRaw = event.payload['items'];
        if (itemsListRaw is List) {
          nextItems = itemsListRaw
              .whereType<Map>()
              .map((m) => StockItem.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
        final movsListRaw = event.payload['movements'];
        if (movsListRaw is List) {
          nextMovements = movsListRaw
              .whereType<Map>()
              .map((m) => StockMovement.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
        await _db.saveStock(items: nextItems, movements: nextMovements);
        if (mounted) {
          state = state.copyWith(
            stockItems: nextItems,
            stockMovements: nextMovements,
          );
        }
      case WsEventType.accountUpdated:
        final deletedId =
            event.payload['deleted_id'] ?? event.payload['deletedId'];
        if (deletedId != null) {
          final id = deletedId.toString();
          final next = state.accounts.where((a) => a.id != id).toList();
          await _db.saveAccounts(next);
          if (mounted) {
            state = state.copyWith(
              accounts: next,
              clearCurrentUser: state.currentUser?.id == id,
            );
          }
        } else {
          final incoming = UserAccount.fromJson(event.payload);
          final prev = state.accounts
              .where((a) => a.id == incoming.id)
              .firstOrNull;
          final withCreds = (prev != null && incoming.pinHash.isEmpty)
              ? incoming.copyWith(
                  pinSalt: prev.pinSalt,
                  pinHash: prev.pinHash,
                  passwordSalt: prev.passwordSalt,
                  passwordHash: prev.passwordHash,
                )
              : incoming;
          final merged = _preserveLocalLegalAcceptance(withCreds, prev);
          if (merged.id.isNotEmpty) {
            final next = _upsertById(state.accounts, merged, (a) => a.id);
            await _db.saveAccounts(next);
            final isCurrent = state.currentUser?.id == merged.id;
            if (mounted) {
              state = state.copyWith(
                accounts: next,
                currentUser: isCurrent && merged.isActive
                    ? merged
                    : state.currentUser,
                clearCurrentUser: isCurrent && !merged.isActive,
              );
            }
          }
        }
      default:
        break;
    }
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

// --- Shared Riverpod Providers ---

/// Overridden at startup in `main.dart` with the opened [JsonDatabase] instance.
final jsonDatabaseProvider = Provider<JsonDatabase>((ref) {
  throw UnimplementedError(
    'jsonDatabaseProvider must be overridden with an initialized JsonDatabase in main().',
  );
});

/// Unique persistent/ephemeral device ID for this terminal instance.
final deviceIdProvider = Provider<String>((ref) => 'dev-${const Uuid().v4()}');

/// Central repository & reactive state notifier.
final appDataProvider = StateNotifierProvider<AppDataRepository, PlateGridState>(
  (ref) {
    final db = ref.watch(jsonDatabaseProvider);
    final deviceId = ref.watch(deviceIdProvider);
    return AppDataRepository(database: db, deviceId: deviceId);
  },
);

// Fine-grained convenience selectors.
final restaurantConfigProvider = Provider<RestaurantConfig>(
  (ref) => ref.watch(appDataProvider.select((s) => s.config)),
);

final accountsProvider = Provider<List<UserAccount>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.accounts)),
);

final menuCategoriesProvider = Provider<List<MenuCategory>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.menuCategories)),
);

final menuItemsProvider = Provider<List<MenuItem>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.menuItems)),
);

final pendingMenuChangesProvider = Provider<List<String>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.config.pendingMenuChanges)),
);

final hasPendingMenuChangesProvider = Provider<bool>(
  (ref) => ref.watch(
    appDataProvider.select((s) => s.config.hasPendingMenuChanges),
  ),
);

final tablesProvider = Provider<List<TableModel>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.tables)),
);

final sessionsProvider = Provider<List<TableSession>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.sessions)),
);

final pendingQrOrdersProvider = Provider<List<PendingQrOrder>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.pendingQrOrders)),
);

final kotsProvider = Provider<List<KotOrder>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.kots)),
);

final readyPickupAlertsProvider = Provider<List<ReadyPickupAlert>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.readyPickupAlerts)),
);

final billsProvider = Provider<List<BillModel>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.bills)),
);

final expensesProvider = Provider<List<ExpenseItem>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.expenses)),
);

final logsProvider = Provider<List<AuditLog>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.logs)),
);

final stockItemsProvider = Provider<List<StockItem>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.stockItems)),
);

final stockMovementsProvider = Provider<List<StockMovement>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.stockMovements)),
);

final stockAttentionCountProvider = Provider<int>(
  (ref) => ref.watch(appDataProvider.select((s) => s.stockAttentionCount)),
);

final connectedDevicesProvider = Provider<List<PairedDevice>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.connectedDevices)),
);

final reconciliationConflictsProvider = Provider<List<SyncConflictItem>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.reconciliationConflicts)),
);

final currentUserProvider = Provider<UserAccount?>(
  (ref) => ref.watch(appDataProvider.select((s) => s.currentUser)),
);

final authTokenProvider = Provider<String?>(
  (ref) => ref.watch(appDataProvider.select((s) => s.authToken)),
);

final authLockoutUntilProvider = Provider<DateTime?>(
  (ref) => ref.watch(appDataProvider.select((s) => s.authLockoutUntil)),
);

final cloudStatusProvider = Provider<CloudSyncStatus>(
  (ref) => ref.watch(appDataProvider.select((s) => s.cloudStatus)),
);

/// Persisted ThemeMode controller for Light, Dark, and System appearance modes.
class ThemeModeController extends StateNotifier<ThemeMode> {
  ThemeModeController({JsonDatabase? database})
    : _database = database,
      super(_initialMode(database));

  final JsonDatabase? _database;

  static ThemeMode _initialMode(JsonDatabase? db) {
    final saved = db?.loadUiThemeModeSync();
    return switch (saved) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.system,
    };
  }

  void setThemeMode(ThemeMode mode) {
    if (state == mode) return;
    state = mode;
    final wire = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    final db = _database;
    if (db != null) {
      unawaited(db.saveUiThemeMode(wire));
    }
  }

  void toggle({Brightness? platformBrightness}) {
    final currentlyDark = switch (state) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system => platformBrightness != Brightness.light,
    };
    setThemeMode(currentlyDark ? ThemeMode.light : ThemeMode.dark);
  }
}

/// Active app appearance mode (Light Alabaster, Dark Deep Ink, or System)
/// persisted in `ui_prefs.json` outside synced POS collections.
final themeModeProvider = StateNotifierProvider<ThemeModeController, ThemeMode>(
  (ref) {
    JsonDatabase? db;
    try {
      db = ref.watch(jsonDatabaseProvider);
    } catch (_) {}
    return ThemeModeController(database: db);
  },
);

/// Controls distraction-free Kitchen Focus Mode when viewing the KDS route.
final kdsFullscreenProvider = StateProvider<bool>((ref) => false);

/// Controls immersive full-screen QR camera scanner mode on `/waiter/verify`.
final qrScannerFullscreenProvider = StateProvider<bool>((ref) => false);
