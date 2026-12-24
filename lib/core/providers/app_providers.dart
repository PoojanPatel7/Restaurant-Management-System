import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/models.dart';
import '../storage/json_database.dart';
import '../utils/utils.dart';

/// Thrown when a LAN Client Mode mutation is rejected by the Host server
/// (HTTP 401/403/409/429/5xx or unreachable network).
class LanMutationException implements Exception {
  const LanMutationException(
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

/// Pluggable bridge implemented by Phase 2 LAN Host & Client services.
///
/// Keeps `lib/core/` free of imports from `features/lan/` (zero circular deps).
abstract class LanSyncDelegate {
  /// Broadcasts an event to connected WebSocket clients (Host mode).
  Future<void> broadcastEvent(WsEvent event);

  /// Forwards a mutation to the Host REST server (Client mode).
  /// Returns `true` when the Host accepted and persisted the mutation.
  Future<bool> forwardMutation({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  });
}

/// Pure-Dart HTTP response returned by a registered Customer QR Web App builder.
class CustomerWebResponse {
  const CustomerWebResponse({
    required this.body,
    this.contentType = 'text/html; charset=utf-8',
    this.statusCode = 200,
    this.headers = const {},
  });

  final String body;
  final String contentType;
  final int statusCode;
  final Map<String, String> headers;
}

/// Signature registered by `features/customer_qr` to render `GET /order/<tableId>`.
typedef CustomerOrderPageBuilder =
    FutureOr<String> Function({
      required TableModel table,
      required RestaurantConfig config,
      required List<MenuCategory> categories,
      required List<MenuItem> items,
      TableSession? activeSession,
      String? wsUrl,
    });

/// Signature for optional extra routes/assets served under `/order/*`.
typedef CustomerAssetHandler =
    FutureOr<CustomerWebResponse?> Function(String subPath, Uri requestUri);

/// Registry decoupling `lan_host_server.dart` (Phase 2) from `customer_qr` (Phase 3).
class CustomerWebAppRegistry {
  CustomerOrderPageBuilder? _orderPageBuilder;
  CustomerAssetHandler? _assetHandler;

  bool get hasOrderPageBuilder => _orderPageBuilder != null;

  void registerOrderPageBuilder(CustomerOrderPageBuilder builder) {
    _orderPageBuilder = builder;
  }

  void registerAssetHandler(CustomerAssetHandler handler) {
    _assetHandler = handler;
  }

  Future<CustomerWebResponse?> buildOrderPage({
    required TableModel table,
    required RestaurantConfig config,
    required List<MenuCategory> categories,
    required List<MenuItem> items,
    TableSession? activeSession,
    String? wsUrl,
  }) async {
    final builder = _orderPageBuilder;
    if (builder == null) return null;
    final html = await builder(
      table: table,
      config: config,
      categories: categories,
      items: items,
      activeSession: activeSession,
      wsUrl: wsUrl,
    );
    return CustomerWebResponse(body: html);
  }

  Future<CustomerWebResponse?> handleAsset(
    String subPath,
    Uri requestUri,
  ) async {
    final handler = _assetHandler;
    if (handler == null) return null;
    return await handler(subPath, requestUri);
  }

  void clear() {
    _orderPageBuilder = null;
    _assetHandler = null;
  }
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
    this.kots = const [],
    this.bills = const [],
    this.expenses = const [],
    this.logs = const [],
    this.connectedDevices = const [],
    this.currentUser,
    this.authToken,
    this.authLockoutUntil,
    this.lanStatus = const LanStatus(),
    this.isLoading = false,
    this.lastError,
  });

  final RestaurantConfig config;
  final List<UserAccount> accounts;
  final List<MenuCategory> menuCategories;
  final List<MenuItem> menuItems;
  final List<TableModel> tables;
  final List<TableSession> sessions;
  final List<KotOrder> kots;
  final List<BillModel> bills;
  final List<ExpenseItem> expenses;
  final List<AuditLog> logs;
  final List<LanDevice> connectedDevices;
  final UserAccount? currentUser;
  final String? authToken;
  final DateTime? authLockoutUntil;
  final LanStatus lanStatus;
  final bool isLoading;
  final String? lastError;

  bool get isAuthenticated => currentUser != null && currentUser!.isActive;

  /// Count of customer QR draft sessions awaiting waiter verification.
  int get pendingDraftSessionsCount =>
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

  PlateGridState copyWith({
    RestaurantConfig? config,
    List<UserAccount>? accounts,
    List<MenuCategory>? menuCategories,
    List<MenuItem>? menuItems,
    List<TableModel>? tables,
    List<TableSession>? sessions,
    List<KotOrder>? kots,
    List<BillModel>? bills,
    List<ExpenseItem>? expenses,
    List<AuditLog>? logs,
    List<LanDevice>? connectedDevices,
    UserAccount? currentUser,
    bool clearCurrentUser = false,
    String? authToken,
    bool clearAuthToken = false,
    DateTime? authLockoutUntil,
    bool clearAuthLockout = false,
    LanStatus? lanStatus,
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
      kots: kots ?? this.kots,
      bills: bills ?? this.bills,
      expenses: expenses ?? this.expenses,
      logs: logs ?? this.logs,
      connectedDevices: connectedDevices ?? this.connectedDevices,
      currentUser: clearCurrentUser ? null : (currentUser ?? this.currentUser),
      authToken: (clearCurrentUser || clearAuthToken)
          ? null
          : (authToken ?? this.authToken),
      authLockoutUntil: clearAuthLockout
          ? null
          : (authLockoutUntil ?? this.authLockoutUntil),
      lanStatus: lanStatus ?? this.lanStatus,
      isLoading: isLoading ?? this.isLoading,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

/// Central repository controller backed by [JsonDatabase] + optional [LanSyncDelegate].
class AppDataRepository extends StateNotifier<PlateGridState> {
  AppDataRepository({
    required JsonDatabase database,
    required this.deviceId,
    CustomerWebAppRegistry? customerWebRegistry,
  }) : _db = database,
       _customerWebRegistry = customerWebRegistry ?? CustomerWebAppRegistry(),
       super(_stateFromDb(database));

  static const Uuid _uuid = Uuid();
  static const int _maxFailedAuthAttempts = 5;
  static const Duration _authFailureWindow = Duration(minutes: 5);
  static const Duration _baseAuthLockout = Duration(seconds: 60);
  static const Duration _maxAuthLockout = Duration(seconds: 300);

  final JsonDatabase _db;
  final String deviceId;
  final CustomerWebAppRegistry _customerWebRegistry;
  LanSyncDelegate? _lanSyncDelegate;
  Future<void> Function()? _onRemoteLogout;
  final List<DateTime> _failedAuthTimestamps = <DateTime>[];
  int _lockoutEscalationCount = 0;

  JsonDatabase get database => _db;
  CustomerWebAppRegistry get customerWebRegistry => _customerWebRegistry;

  bool get isClientMode => state.lanStatus.mode == AppMode.client;
  bool get _isClientMode => isClientMode;

  ({int? statusCode, Map<String, dynamic>? body, String? error})
  _inspectDelegateMutation(LanSyncDelegate delegate) {
    try {
      final dynamic d = delegate;
      final status = d.lastMutationStatusCode as int?;
      final body = d.lastMutationResponseBody as Map<String, dynamic>?;
      final error = d.lastMutationError as String?;
      return (statusCode: status, body: body, error: error);
    } catch (_) {
      return (statusCode: null, body: null, error: null);
    }
  }

  Future<Map<String, dynamic>?> _forwardOrThrow({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async {
    final delegate = _lanSyncDelegate;
    if (delegate == null) {
      throw const LanMutationException(
        'LAN Client sync delegate is not connected.',
      );
    }
    final ok = await delegate.forwardMutation(
      method: method,
      path: path,
      body: body,
    );
    final info = _inspectDelegateMutation(delegate);
    if (!ok) {
      final retryAfter = (info.body?['retryAfterSeconds'] as num?)?.toInt();
      if (info.statusCode == 429 && retryAfter != null && retryAfter > 0) {
        applyExternalAuthLockout(Duration(seconds: retryAfter));
      }
      final err =
          info.error ??
          info.body?['error']?.toString() ??
          (info.statusCode != null
              ? 'Host rejected request (HTTP ${info.statusCode}).'
              : 'Unable to sync change with LAN Host.');
      if (mounted) {
        state = state.copyWith(lastError: err);
      }
      throw LanMutationException(
        err,
        statusCode: info.statusCode,
        retryAfterSeconds: retryAfter,
      );
    }
    if (mounted && state.lastError != null) {
      state = state.copyWith(clearError: true);
    }
    return info.body;
  }

  Future<void> _invokeClientLogoutIfNeeded() async {
    final hook = _onRemoteLogout;
    if (_isClientMode && hook != null) {
      try {
        await hook();
        return;
      } catch (_) {}
    }
    final delegate = _lanSyncDelegate;
    if (_isClientMode && delegate != null) {
      try {
        final dynamic d = delegate;
        await (d.logout() as Future<void>);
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

  /// Registers an optional async logout hook (used in Client Mode to revoke Host Bearer token).
  void registerLogoutHook(Future<void> Function()? hook) {
    _onRemoteLogout = hook;
  }

  /// Stores or clears the active LAN Bearer token without logging it.
  void setAuthToken(String? token) {
    if (!mounted) return;
    final clean = token?.trim();
    if (clean == null || clean.isEmpty) {
      state = state.copyWith(clearAuthToken: true);
    } else {
      state = state.copyWith(authToken: clean);
    }
  }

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
    final stripped = raw.replaceAll(RegExp(r'[\r\n\t\x00-\x1F\x7F]'), ' ').trim();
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
        metadata: {
          'method': method,
          'cooldownSeconds': clampedSeconds,
        },
      );
    }
  }

  static PlateGridState _stateFromDb(JsonDatabase db) {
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
      lanStatus: LanStatus(
        mode: AppMode.host,
        isOnline: false,
        port: db.config.lanPort,
        hostAlias: db.config.hostAlias,
        maskHostIp: db.config.maskHostIpInUi,
      ),
    );
  }

  /// Registers or clears the LAN Host/Client sync delegate.
  void registerLanSyncDelegate(LanSyncDelegate? delegate) {
    _lanSyncDelegate = delegate;
  }

  /// Updates live LAN status telemetry (mode, online flag, IP, port, SSID, clients).
  void setLanStatus(LanStatus status) {
    if (!mounted) return;
    state = state.copyWith(lanStatus: status);
  }

  /// Updates connected LAN terminal list (and syncs client count badge).
  void updateConnectedDevices(List<LanDevice> devices) {
    if (!mounted) return;
    final nonHostCount = devices.where((d) => !d.isHost).length;
    state = state.copyWith(
      connectedDevices: List.unmodifiable(devices),
      lanStatus: state.lanStatus.copyWith(connectedClientCount: nonHostCount),
    );
  }

  /// Reloads all 9 collections from disk into reactive state.
  Future<void> reloadFromDatabase() async {
    await _db.reload();
    final currentId = state.currentUser?.id;
    final refreshedUser = currentId == null
        ? null
        : _db.accounts.where((a) => a.id == currentId).firstOrNull;
    final keepUser = refreshedUser != null && refreshedUser.isActive;
    state = state.copyWith(
      config: _db.config,
      accounts: _db.accounts,
      menuCategories: _db.menuCategories,
      menuItems: _db.menuItems,
      tables: _db.tables,
      sessions: _db.sessions,
      kots: _db.kots,
      bills: _db.bills,
      expenses: _db.expenses,
      logs: _db.logs,
      currentUser: keepUser ? refreshedUser : null,
      clearCurrentUser: currentId != null && !keepUser,
      clearError: true,
    );
  }

  // --- Auth ---

  /// Signs in using username + numeric PIN (verified via salted SHA-256).
  Future<UserAccount?> loginWithPin({
    required String username,
    required String pin,
  }) async {
    if (isAuthLockedOut) {
      return null;
    }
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

  /// Signs in using username + password (verified via salted SHA-256).
  Future<UserAccount?> loginWithPassword({
    required String username,
    required String password,
  }) async {
    if (isAuthLockedOut) {
      return null;
    }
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
    if (isAuthLockedOut) {
      return null;
    }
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

  /// Explicitly sets the active user (used by Client Mode after remote Host auth).
  void setCurrentUser(UserAccount? user, {String? authToken}) {
    if (user == null || !user.isActive) {
      state = state.copyWith(clearCurrentUser: true, clearAuthToken: true);
    } else {
      clearAuthLockout();
      state = state.copyWith(
        currentUser: user,
        authToken: authToken,
        clearError: true,
      );
    }
  }

  /// Locks the terminal immediately, revoking active session state and requiring re-auth.
  Future<void> lockSession({String reason = 'manual'}) async {
    final previous = state.currentUser;
    if (previous != null) {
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
    await _invokeClientLogoutIfNeeded();
    if (mounted) {
      state = state.copyWith(clearCurrentUser: true, clearAuthToken: true);
    }
  }

  Future<void> logout() async {
    final previous = state.currentUser;
    if (previous != null && !_isClientMode) {
      await logEvent(
        category: AuditCategory.auth,
        action: 'LOGOUT',
        message: '${previous.displayName} signed out.',
        user: previous,
      );
    }
    await _invokeClientLogoutIfNeeded();
    if (mounted) {
      state = state.copyWith(clearCurrentUser: true, clearAuthToken: true);
    }
  }

  // --- Config ---

  Future<void> updateConfig(RestaurantConfig config) async {
    final stamped = config.copyWith(updatedAt: DateTime.now().toUtc());
    if (_isClientMode && _lanSyncDelegate != null) {
      final resp = await _forwardOrThrow(
        method: 'PUT',
        path: '/api/config',
        body: stamped.toPublicJson(includeAdminFields: true),
      );
      final synced = resp != null
          ? RestaurantConfig.fromJson({
              ...stamped.toJson(),
              ...resp,
              'qrSigningSecret': stamped.qrSigningSecret,
            })
          : stamped;
      if (mounted) {
        state = state.copyWith(
          config: synced,
          lanStatus: state.lanStatus.copyWith(
            hostAlias: synced.hostAlias,
            maskHostIp: synced.maskHostIpInUi,
          ),
        );
      }
      return;
    }
    await _db.saveConfig(stamped);
    state = state.copyWith(
      config: stamped,
      lanStatus: state.lanStatus.copyWith(
        hostAlias: stamped.hostAlias,
        maskHostIp: stamped.maskHostIpInUi,
      ),
    );
    await _emit(WsEventType.configUpdated, stamped.toPublicJson());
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
    if (_isClientMode && _lanSyncDelegate != null) {
      final payload = <String, dynamic>{
        ...updated.toPublicJson(),
        if (plainPin != null && plainPin.trim().isNotEmpty)
          'pin': plainPin.trim(),
        if (plainPassword != null && plainPassword.isNotEmpty)
          'password': plainPassword,
      };
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/accounts',
        body: payload,
      );
      if (resp != null && (resp['id'] ?? '').toString().isNotEmpty && mounted) {
        final hydrated = UserAccount.fromJson(resp);
        final isCurrentUser = state.currentUser?.id == hydrated.id;
        state = state.copyWith(
          accounts: _upsertById(state.accounts, hydrated, (a) => a.id),
          currentUser: isCurrentUser && hydrated.isActive
              ? hydrated
              : state.currentUser,
          clearCurrentUser: isCurrentUser && !hydrated.isActive,
        );
      }
      return;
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
    await _emit(WsEventType.accountUpdated, updated.toPublicJson());
  }

  Future<void> deleteAccount(String id) async {
    final existing = state.accounts.where((a) => a.id == id).firstOrNull;
    if (existing != null && _isLastActiveAdminInList(state.accounts, existing)) {
      throw StateError('Cannot delete the last active Admin account.');
    }

    if (_isClientMode && _lanSyncDelegate != null) {
      await _forwardOrThrow(
        method: 'DELETE',
        path: '/api/accounts/$id',
      );
      if (mounted) {
        state = state.copyWith(
          accounts: state.accounts.where((a) => a.id != id).toList(),
          clearCurrentUser: state.currentUser?.id == id,
        );
      }
      return;
    }
    final next = state.accounts.where((a) => a.id != id).toList();
    await _db.saveAccounts(next);
    state = state.copyWith(
      accounts: next,
      clearCurrentUser: state.currentUser?.id == id,
    );
    await _emit(WsEventType.accountUpdated, {'deletedId': id});
  }

  // --- Menu ---

  Future<void> upsertCategory(MenuCategory category) async {
    if (_isClientMode && _lanSyncDelegate != null) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/menu/categories',
        body: category.toJson(),
      );
      final hydrated = resp != null && (resp['id'] ?? '').toString().isNotEmpty
          ? MenuCategory.fromJson(resp)
          : category;
      if (mounted) {
        state = state.copyWith(
          menuCategories: _upsertById(
            state.menuCategories,
            hydrated,
            (c) => c.id,
          ),
        );
      }
      return;
    }
    final next = _upsertById(state.menuCategories, category, (c) => c.id);
    await _db.saveMenu(categories: next, items: state.menuItems);
    state = state.copyWith(menuCategories: next);
    await _emit(WsEventType.menuUpdated, {'categoryId': category.id});
  }

  Future<void> deleteCategory(String id) async {
    if (_isClientMode && _lanSyncDelegate != null) {
      await _forwardOrThrow(
        method: 'DELETE',
        path: '/api/menu/categories/$id',
      );
      if (mounted) {
        state = state.copyWith(
          menuCategories: state.menuCategories
              .where((c) => c.id != id)
              .toList(),
        );
      }
      return;
    }
    final nextCats = state.menuCategories.where((c) => c.id != id).toList();
    await _db.saveMenu(categories: nextCats, items: state.menuItems);
    state = state.copyWith(menuCategories: nextCats);
    await _emit(WsEventType.menuUpdated, {'deletedCategoryId': id});
  }

  Future<void> upsertMenuItem(MenuItem item) async {
    if (_isClientMode && _lanSyncDelegate != null) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/menu/items',
        body: item.toJson(),
      );
      final hydrated = resp != null && (resp['id'] ?? '').toString().isNotEmpty
          ? MenuItem.fromJson(resp)
          : item;
      if (mounted) {
        state = state.copyWith(
          menuItems: _upsertById(state.menuItems, hydrated, (i) => i.id),
        );
      }
      return;
    }
    final next = _upsertById(state.menuItems, item, (i) => i.id);
    await _db.saveMenu(categories: state.menuCategories, items: next);
    state = state.copyWith(menuItems: next);
    await _emit(WsEventType.menuUpdated, {'itemId': item.id});
  }

  Future<void> deleteMenuItem(String id) async {
    if (_isClientMode && _lanSyncDelegate != null) {
      await _forwardOrThrow(
        method: 'DELETE',
        path: '/api/menu/items/$id',
      );
      if (mounted) {
        state = state.copyWith(
          menuItems: state.menuItems.where((i) => i.id != id).toList(),
        );
      }
      return;
    }
    final next = state.menuItems.where((i) => i.id != id).toList();
    await _db.saveMenu(categories: state.menuCategories, items: next);
    state = state.copyWith(menuItems: next);
    await _emit(WsEventType.menuUpdated, {'deletedItemId': id});
  }

  // --- Tables ---

  Future<void> upsertTable(TableModel table) async {
    final stamped = table.copyWith(updatedAt: DateTime.now().toUtc());
    if (_isClientMode && _lanSyncDelegate != null) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/tables',
        body: stamped.toJson(),
      );
      final hydrated = resp != null && (resp['id'] ?? '').toString().isNotEmpty
          ? TableModel.fromJson(resp)
          : stamped;
      if (mounted) {
        state = state.copyWith(
          tables: _upsertById(state.tables, hydrated, (t) => t.id),
        );
      }
      return;
    }
    final next = _upsertById(state.tables, stamped, (t) => t.id);
    await _db.saveTables(next);
    state = state.copyWith(tables: next);
    await _emit(WsEventType.tableUpdated, stamped.toJson());
  }

  Future<void> deleteTable(String id) async {
    if (_isClientMode && _lanSyncDelegate != null) {
      await _forwardOrThrow(
        method: 'DELETE',
        path: '/api/tables/$id',
      );
      if (mounted) {
        state = state.copyWith(
          tables: state.tables.where((t) => t.id != id).toList(),
        );
      }
      return;
    }
    final next = state.tables.where((t) => t.id != id).toList();
    await _db.saveTables(next);
    state = state.copyWith(tables: next);
    await _emit(WsEventType.tableUpdated, {'deletedId': id});
  }

  // --- Sessions ---

  Future<void> upsertSession(
    TableSession session, {
    String? wsEventType,
  }) async {
    if (_isClientMode && _lanSyncDelegate != null) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/sessions',
        body: session.toPublicJson(),
      );
      final hydrated =
          resp != null && (resp['sessionId'] ?? '').toString().isNotEmpty
          ? TableSession.fromJson(resp)
          : session;
      if (mounted) {
        state = state.copyWith(
          sessions: _upsertById(
            state.sessions,
            hydrated,
            (s) => s.sessionId,
          ),
        );
      }
      return;
    }
    final next = _upsertById(state.sessions, session, (s) => s.sessionId);
    await _db.saveSessions(next);
    state = state.copyWith(sessions: next);
    final eventType = switch (session.status) {
      SessionStatus.draftQr => wsEventType ?? WsEventType.sessionDraftReady,
      SessionStatus.waiterVerified =>
        wsEventType ?? WsEventType.sessionVerified,
      SessionStatus.closed => wsEventType ?? WsEventType.sessionClosed,
      SessionStatus.billing => wsEventType ?? WsEventType.tableUpdated,
    };
    await _emit(eventType, session.toPublicJson());
  }

  Future<void> closeSession(String sessionId) async {
    if (_isClientMode && _lanSyncDelegate != null) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/sessions/${Uri.encodeComponent(sessionId)}/close',
      );
      final closedRaw = resp?['session'];
      final tableRaw = resp?['table'];
      if (mounted) {
        var nextSessions = state.sessions;
        var nextTables = state.tables;
        if (closedRaw is Map) {
          final closed = TableSession.fromJson(
            Map<String, dynamic>.from(closedRaw),
          );
          if (closed.sessionId.isNotEmpty) {
            nextSessions = _upsertById(
              nextSessions,
              closed,
              (s) => s.sessionId,
            );
          }
        }
        if (tableRaw is Map) {
          final freed = TableModel.fromJson(
            Map<String, dynamic>.from(tableRaw),
          );
          if (freed.id.isNotEmpty) {
            nextTables = _upsertById(nextTables, freed, (t) => t.id);
          }
        }
        state = state.copyWith(sessions: nextSessions, tables: nextTables);
      }
      return;
    }
    final existing = state.sessions
        .where((s) => s.sessionId == sessionId)
        .firstOrNull;
    if (existing == null) return;
    final now = DateTime.now().toUtc();
    final closed = existing.copyWith(
      status: SessionStatus.closed,
      closedAt: now,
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
    state = state.copyWith(sessions: nextSessions, tables: nextTables);
    await _emit(WsEventType.sessionClosed, closed.toPublicJson());
    final freedTable = nextTables
        .where((t) => t.id == existing.tableId)
        .firstOrNull;
    if (freedTable != null) {
      await _emit(WsEventType.tableUpdated, freedTable.toJson());
    }
  }

  // --- KOTs ---

  Future<String> allocateNextKotNumber() async {
    if (_isClientMode) return '';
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
      throw LanMutationException(
        validationErr.message,
        statusCode: validationErr.statusCode,
      );
    }
    final now = DateTime.now().toUtc();

    if (_isClientMode && _lanSyncDelegate != null) {
      final outbound = kot.copyWith(
        kotNumber: '',
        createdAt: now,
        updatedAt: now,
      );
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/kots',
        body: outbound.toJson(),
      );
      final created = resp != null && (resp['id'] ?? '').toString().isNotEmpty
          ? KotOrder.fromJson(resp)
          : outbound;
      if (mounted) {
        state = state.copyWith(
          kots: _upsertById(state.kots, created, (k) => k.id, prepend: true),
        );
      }
      return created;
    }

    final kotNumber = kot.kotNumber.isEmpty
        ? await _db.allocateNextKotNumber()
        : kot.kotNumber;
    final ready = kot.copyWith(
      kotNumber: kotNumber,
      createdAt: now,
      updatedAt: now,
    );

    final next = [ready, ...state.kots];
    await _db.saveKots(next);
    state = state.copyWith(kots: next, config: _db.config);
    await _emit(WsEventType.kotCreated, ready.toJson());
    return ready;
  }

  Future<void> upsertKot(KotOrder kot) async {
    final now = DateTime.now().toUtc();
    final existing = state.kots.where((k) => k.id == kot.id).firstOrNull;
    if (_isClientMode && _lanSyncDelegate != null) {
      final stamped = kot.copyWith(updatedAt: now);
      final resp = await _forwardOrThrow(
        method: 'PUT',
        path: '/api/kots/${Uri.encodeComponent(stamped.id)}',
        body: stamped.toJson(),
      );
      final hydrated = resp != null && (resp['id'] ?? '').toString().isNotEmpty
          ? KotOrder.fromJson(resp)
          : stamped;
      if (mounted) {
        state = state.copyWith(
          kots: _upsertById(state.kots, hydrated, (k) => k.id),
        );
      }
      return;
    }
    final outcome = KotWorkflow.validateAndNormalizeUpsert(
      existing: existing,
      incoming: kot,
      now: now,
      sessions: state.sessions,
      bills: state.bills,
    );
    if (!outcome.isOk) {
      throw LanMutationException(
        outcome.errorMessage!,
        statusCode: outcome.statusCode,
      );
    }
    final normalized = outcome.kot!;
    final next = _upsertById(state.kots, normalized, (k) => k.id);
    await _db.saveKots(next);
    state = state.copyWith(kots: next);
    await _emit(WsEventType.kotUpdated, normalized.toJson());
  }

  Future<void> toggleKotItemReady(String kotId, int itemIndex) async {
    if (_isClientMode && _lanSyncDelegate != null) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/kots/${Uri.encodeComponent(kotId)}/items/$itemIndex/ready',
      );
      if (resp != null && (resp['id'] ?? '').toString().isNotEmpty && mounted) {
        final hydrated = KotOrder.fromJson(resp);
        state = state.copyWith(
          kots: _upsertById(state.kots, hydrated, (k) => k.id),
        );
      }
      return;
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
      throw LanMutationException(
        outcome.errorMessage!,
        statusCode: outcome.statusCode,
      );
    }
    await upsertKot(outcome.kot!);
  }

  Future<void> toggleKotItemServed(String kotId, int itemIndex) async {
    if (_isClientMode && _lanSyncDelegate != null) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/kots/${Uri.encodeComponent(kotId)}/items/$itemIndex/serve',
      );
      if (resp != null && (resp['id'] ?? '').toString().isNotEmpty && mounted) {
        final hydrated = KotOrder.fromJson(resp);
        state = state.copyWith(
          kots: _upsertById(state.kots, hydrated, (k) => k.id),
        );
      }
      return;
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
      throw LanMutationException(
        outcome.errorMessage!,
        statusCode: outcome.statusCode,
      );
    }
    await upsertKot(outcome.kot!);
  }

  Future<void> serveReadyItemsForKot(String kotId) async {
    if (_isClientMode && _lanSyncDelegate != null) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/kots/${Uri.encodeComponent(kotId)}/serve-ready',
      );
      if (resp != null && (resp['id'] ?? '').toString().isNotEmpty && mounted) {
        final hydrated = KotOrder.fromJson(resp);
        state = state.copyWith(
          kots: _upsertById(state.kots, hydrated, (k) => k.id),
        );
      }
      return;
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
      throw LanMutationException(
        outcome.errorMessage!,
        statusCode: outcome.statusCode,
      );
    }
    await upsertKot(outcome.kot!);
  }

  Future<void> updateKotStatus(String kotId, KotStatus status) async {
    if (_isClientMode && _lanSyncDelegate != null) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/kots/${Uri.encodeComponent(kotId)}/status',
        body: {'status': status.wireValue},
      );
      if (resp != null && (resp['id'] ?? '').toString().isNotEmpty && mounted) {
        final hydrated = KotOrder.fromJson(resp);
        state = state.copyWith(
          kots: _upsertById(state.kots, hydrated, (k) => k.id),
        );
      }
      return;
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
      throw LanMutationException(
        outcome.errorMessage!,
        statusCode: outcome.statusCode,
      );
    }
    await upsertKot(outcome.kot!);
  }

  // --- Bills ---

  Future<String> allocateNextBillNumber() async {
    if (_isClientMode) return '';
    return _db.allocateNextBillNumber();
  }

  void _validateBillPayload(BillModel bill) {
    final activeLines = bill.items.where((i) => !i.isVoided && i.qty > 0);
    if (activeLines.isEmpty) {
      throw ArgumentError('A bill must contain at least one active item.');
    }
    if (!bill.grandTotal.isFinite || bill.grandTotal < 0) {
      throw ArgumentError('Bill grand total must be a valid non-negative amount.');
    }
  }

  Future<BillModel> createBill(BillModel bill) async {
    _validateBillPayload(bill);
    if (_isClientMode && _lanSyncDelegate != null) {
      final outbound = bill.copyWith(billNumber: '');
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/bills',
        body: outbound.toJson(),
      );
      final created = resp != null && (resp['id'] ?? '').toString().isNotEmpty
          ? BillModel.fromJson(resp)
          : outbound;
      if (mounted) {
        state = state.copyWith(
          bills: _upsertById(state.bills, created, (b) => b.id, prepend: true),
        );
      }
      return created;
    }

    final number = bill.billNumber.isEmpty
        ? await _db.allocateNextBillNumber()
        : bill.billNumber;
    final ready = bill.copyWith(billNumber: number);

    final next = [ready, ...state.bills];
    await _db.saveBills(next);
    state = state.copyWith(bills: next, config: _db.config);
    await _emit(WsEventType.billCreated, ready.toJson());
    return ready;
  }

  Future<BillModel> updateBill(BillModel bill) async {
    _validateBillPayload(bill);
    if (_isClientMode && _lanSyncDelegate != null) {
      final resp = await _forwardOrThrow(
        method: 'PUT',
        path: '/api/bills/${Uri.encodeComponent(bill.id)}',
        body: bill.toJson(),
      );
      final hydrated = resp != null && (resp['id'] ?? '').toString().isNotEmpty
          ? BillModel.fromJson(resp)
          : bill;
      if (mounted) {
        state = state.copyWith(
          bills: _upsertById(state.bills, hydrated, (b) => b.id),
        );
      }
      return hydrated;
    }

    final next = _upsertById(state.bills, bill, (b) => b.id);
    await _db.saveBills(next);
    if (!mounted) return bill;
    state = state.copyWith(bills: next);
    await _emit(WsEventType.billUpdated, bill.toJson());
    if (!mounted) return bill;
    await logEvent(
      category: AuditCategory.billing,
      action: 'BILL_UPDATED',
      message: 'Updated bill ${bill.billNumber}.',
      metadata: {'billId': bill.id, 'grandTotal': bill.grandTotal},
    );
    return bill;
  }

  Future<void> deleteBill(String billId) async {
    if (_isClientMode && _lanSyncDelegate != null) {
      await _forwardOrThrow(
        method: 'DELETE',
        path: '/api/bills/${Uri.encodeComponent(billId)}',
      );
      if (mounted) {
        state = state.copyWith(
          bills: state.bills.where((b) => b.id != billId).toList(),
        );
      }
      return;
    }

    final existing = state.bills.where((b) => b.id == billId).firstOrNull;
    if (existing == null) return;
    final next = state.bills.where((b) => b.id != billId).toList();
    await _db.saveBills(next);
    if (!mounted) return;
    state = state.copyWith(bills: next);
    await _emit(WsEventType.billDeleted, {'deletedId': billId});
    if (!mounted) return;
    await logEvent(
      category: AuditCategory.billing,
      severity: AuditSeverity.critical,
      action: 'BILL_DELETED',
      message: 'Deleted bill ${existing.billNumber}.',
      metadata: {'billId': billId, 'billNumber': existing.billNumber},
    );
  }

  Future<void> voidBill(String billId, {required String reason}) async {
    if (_isClientMode && _lanSyncDelegate != null) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/bills/${Uri.encodeComponent(billId)}/void',
        body: {'reason': reason},
      );
      if (resp != null && (resp['id'] ?? '').toString().isNotEmpty && mounted) {
        final hydrated = BillModel.fromJson(resp);
        state = state.copyWith(
          bills: _upsertById(state.bills, hydrated, (b) => b.id),
        );
      }
      return;
    }
    final existing = state.bills.where((b) => b.id == billId).firstOrNull;
    if (existing == null) return;
    final updated = existing.copyWith(
      isVoided: true,
      voidReason: reason,
      voidedByUserId: state.currentUser?.id,
    );
    final next = _upsertById(state.bills, updated, (b) => b.id);
    await _db.saveBills(next);
    if (!mounted) return;
    state = state.copyWith(bills: next);
    await _emit(WsEventType.billCreated, updated.toJson());
    if (!mounted) return;
    await logEvent(
      category: AuditCategory.billing,
      severity: AuditSeverity.critical,
      action: 'BILL_VOIDED',
      message: 'Voided bill ${updated.billNumber}: $reason',
      metadata: {'billId': billId, 'reason': reason},
    );
  }

  // --- Expenses ---

  Future<void> upsertExpense(ExpenseItem expense) async {
    if (_isClientMode && _lanSyncDelegate != null) {
      final resp = await _forwardOrThrow(
        method: 'POST',
        path: '/api/expenses',
        body: expense.toJson(),
      );
      final hydrated = resp != null && (resp['id'] ?? '').toString().isNotEmpty
          ? ExpenseItem.fromJson(resp)
          : expense;
      if (mounted) {
        state = state.copyWith(
          expenses: _upsertById(state.expenses, hydrated, (e) => e.id),
        );
      }
      return;
    }
    final next = _upsertById(state.expenses, expense, (e) => e.id);
    await _db.saveExpenses(next);
    state = state.copyWith(expenses: next);
    await _emit(WsEventType.expenseUpdated, expense.toJson());
  }

  Future<void> deleteExpense(String id) async {
    if (_isClientMode && _lanSyncDelegate != null) {
      await _forwardOrThrow(
        method: 'DELETE',
        path: '/api/expenses/${Uri.encodeComponent(id)}',
      );
      if (mounted) {
        state = state.copyWith(
          expenses: state.expenses.where((e) => e.id != id).toList(),
        );
      }
      return;
    }
    final next = state.expenses.where((e) => e.id != id).toList();
    await _db.saveExpenses(next);
    state = state.copyWith(expenses: next);
    await _emit(WsEventType.expenseUpdated, {'deletedId': id});
  }

  // --- Logs ---

  Future<void> addLog(AuditLog entry) async {
    if (_isClientMode && _lanSyncDelegate != null) {
      final ok = await _lanSyncDelegate!.forwardMutation(
        method: 'POST',
        path: '/api/logs',
        body: entry.toJson(),
      );
      if (ok && mounted) {
        state = state.copyWith(
          logs: _upsertById(state.logs, entry, (l) => l.id, prepend: true),
        );
      }
      return;
    }
    await _db.appendLog(entry);
    if (!mounted) return;
    state = state.copyWith(logs: _db.logs);
    await _emit(WsEventType.logAdded, entry.toJson());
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

  Future<BackupSnapshot> restoreFromBackupJson(String jsonContent) async {
    final actor = state.currentUser;
    final safety = await _db.restoreFromBackupJson(
      jsonContent,
      actorUserId: actor?.id ?? 'system',
      actorUserName: actor?.displayName ?? 'System',
      actorUserRole: actor?.role.wireValue ?? 'admin',
    );
    await reloadFromDatabase();
    await _emit(WsEventType.fullReload, _db.exportPublicSyncState());
    return safety;
  }

  // --- Remote sync application (Client Mode) ---

  /// Applies a full JSON snapshot fetched from `GET /api/sync/state`.
  Future<void> applyFullSyncState(Map<String, dynamic> payload) async {
    final configRaw = payload[DbCollections.config];
    final accountsRaw = payload[DbCollections.accounts];
    final menuRaw = payload[DbCollections.menu];
    final tablesRaw = payload[DbCollections.tables];
    final sessionsRaw = payload[DbCollections.sessions];
    final kotsRaw = payload[DbCollections.kots];
    final billsRaw = payload[DbCollections.bills];
    final expensesRaw = payload[DbCollections.expenses];
    final logsRaw = payload[DbCollections.logs];

    final existingById = {for (final a in state.accounts) a.id: a};

    final nextConfig = configRaw is Map
        ? RestaurantConfig.fromJson(Map<String, dynamic>.from(configRaw))
        : state.config;

    final nextAccounts = accountsRaw is List
        ? accountsRaw.whereType<Map>().map((m) {
            final parsed = UserAccount.fromJson(Map<String, dynamic>.from(m));
            final prev = existingById[parsed.id];
            if (prev != null && parsed.pinHash.isEmpty) {
              return parsed.copyWith(
                pinSalt: prev.pinSalt,
                pinHash: prev.pinHash,
                passwordSalt: prev.passwordSalt,
                passwordHash: prev.passwordHash,
              );
            }
            return parsed;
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

    final activeId = state.currentUser?.id;
    final syncedCurrent = activeId == null
        ? null
        : nextAccounts.where((a) => a.id == activeId).firstOrNull;
    final shouldKeepCurrent =
        activeId != null && syncedCurrent != null && syncedCurrent.isActive;

    state = state.copyWith(
      config: nextConfig,
      accounts: nextAccounts,
      menuCategories: nextCats,
      menuItems: nextItems,
      tables: nextTables,
      sessions: nextSessions,
      kots: nextKots,
      bills: nextBills,
      expenses: nextExpenses,
      logs: nextLogs,
      currentUser: shouldKeepCurrent ? syncedCurrent : state.currentUser,
      clearCurrentUser: activeId != null && !shouldKeepCurrent,
      lanStatus: state.lanStatus.copyWith(
        hostAlias: nextConfig.hostAlias,
        maskHostIp: nextConfig.maskHostIpInUi,
        lastSyncAt: DateTime.now().toUtc(),
      ),
    );
  }

  /// Applies an incremental WebSocket broadcast received from the LAN Host.
  Future<void> applyRemoteWsEvent(WsEvent event) async {
    switch (event.type) {
      case WsEventType.fullReload:
        await applyFullSyncState(event.payload);
      case WsEventType.kotCreated:
      case WsEventType.kotUpdated:
        final kot = KotOrder.fromJson(event.payload);
        if (kot.id.isNotEmpty) {
          state = state.copyWith(
            kots: _upsertById(state.kots, kot, (k) => k.id, prepend: true),
            lanStatus: state.lanStatus.copyWith(
              lastSyncAt: DateTime.now().toUtc(),
            ),
          );
        }
      case WsEventType.sessionDraftReady:
      case WsEventType.sessionVerified:
      case WsEventType.sessionClosed:
        final session = TableSession.fromJson(event.payload);
        if (session.sessionId.isNotEmpty) {
          state = state.copyWith(
            sessions: _upsertById(
              state.sessions,
              session,
              (s) => s.sessionId,
              prepend: true,
            ),
          );
        }
      case WsEventType.billCreated:
      case WsEventType.billUpdated:
        final bill = BillModel.fromJson(event.payload);
        if (bill.id.isNotEmpty) {
          state = state.copyWith(
            bills: _upsertById(state.bills, bill, (b) => b.id, prepend: true),
          );
        }
      case WsEventType.billDeleted:
        final deletedId = event.payload['deletedId']?.toString();
        if (deletedId != null && deletedId.isNotEmpty) {
          state = state.copyWith(
            bills: state.bills.where((b) => b.id != deletedId).toList(),
          );
        }
      case WsEventType.tableUpdated:
        if (event.payload['deletedId'] != null) {
          final id = event.payload['deletedId'].toString();
          state = state.copyWith(
            tables: state.tables.where((t) => t.id != id).toList(),
          );
        } else {
          final table = TableModel.fromJson(event.payload);
          if (table.id.isNotEmpty) {
            state = state.copyWith(
              tables: _upsertById(state.tables, table, (t) => t.id),
            );
          }
        }
      case WsEventType.menuUpdated:
        var nextCats = state.menuCategories;
        var nextItems = state.menuItems;
        final deletedCatId = event.payload['deletedCategoryId']?.toString();
        final deletedItemId = event.payload['deletedItemId']?.toString();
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
        }
        final itemRaw = event.payload['item'];
        if (itemRaw is Map) {
          final item = MenuItem.fromJson(Map<String, dynamic>.from(itemRaw));
          if (item.id.isNotEmpty) {
            nextItems = _upsertById(nextItems, item, (i) => i.id);
          }
        }
        state = state.copyWith(
          menuCategories: nextCats,
          menuItems: nextItems,
          lanStatus: state.lanStatus.copyWith(
            lastSyncAt: DateTime.now().toUtc(),
          ),
        );
      case WsEventType.configUpdated:
        final incoming = RestaurantConfig.fromJson(event.payload);
        final mergedConfig = incoming.copyWith(
          qrSigningSecret: incoming.qrSigningSecret.isNotEmpty
              ? incoming.qrSigningSecret
              : state.config.qrSigningSecret,
          wifiPassword: incoming.wifiPassword.isNotEmpty
              ? incoming.wifiPassword
              : state.config.wifiPassword,
        );
        state = state.copyWith(
          config: mergedConfig,
          lanStatus: state.lanStatus.copyWith(
            hostAlias: mergedConfig.hostAlias,
            maskHostIp: mergedConfig.maskHostIpInUi,
          ),
        );
      case WsEventType.logAdded:
        final log = AuditLog.fromJson(event.payload);
        if (log.id.isNotEmpty) {
          state = state.copyWith(
            logs: _upsertById(state.logs, log, (l) => l.id, prepend: true),
          );
        }
      case WsEventType.deviceListUpdated:
        final devicesRaw = event.payload['devices'];
        if (devicesRaw is List) {
          final devices = devicesRaw
              .whereType<Map>()
              .map((m) => LanDevice.fromJson(Map<String, dynamic>.from(m)))
              .toList();
          updateConnectedDevices(devices);
        }
      case WsEventType.expenseUpdated:
        if (event.payload['deletedId'] != null) {
          final id = event.payload['deletedId'].toString();
          state = state.copyWith(
            expenses: state.expenses.where((e) => e.id != id).toList(),
          );
        } else {
          final exp = ExpenseItem.fromJson(event.payload);
          if (exp.id.isNotEmpty) {
            state = state.copyWith(
              expenses: _upsertById(state.expenses, exp, (e) => e.id),
            );
          }
        }
      case WsEventType.accountUpdated:
        if (event.payload['deletedId'] != null) {
          final id = event.payload['deletedId'].toString();
          state = state.copyWith(
            accounts: state.accounts.where((a) => a.id != id).toList(),
            clearCurrentUser: state.currentUser?.id == id,
          );
        } else {
          final incoming = UserAccount.fromJson(event.payload);
          final prev = state.accounts
              .where((a) => a.id == incoming.id)
              .firstOrNull;
          final merged = (prev != null && incoming.pinHash.isEmpty)
              ? incoming.copyWith(
                  pinSalt: prev.pinSalt,
                  pinHash: prev.pinHash,
                  passwordSalt: prev.passwordSalt,
                  passwordHash: prev.passwordHash,
                )
              : incoming;
          if (merged.id.isNotEmpty) {
            final isCurrent = state.currentUser?.id == merged.id;
            state = state.copyWith(
              accounts: _upsertById(state.accounts, merged, (a) => a.id),
              currentUser: isCurrent && merged.isActive
                  ? merged
                  : state.currentUser,
              clearCurrentUser: isCurrent && !merged.isActive,
            );
          }
        }
      default:
        break;
    }
  }

  Future<void> _emit(String type, Map<String, dynamic> payload) async {
    final delegate = _lanSyncDelegate;
    if (delegate == null) return;
    await delegate.broadcastEvent(
      WsEvent(
        type: type,
        payload: payload,
        timestamp: DateTime.now().toUtc(),
        originDeviceId: deviceId,
      ),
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

// --- Shared Riverpod Providers ---

/// Overridden at startup in `main.dart` with the opened [JsonDatabase] instance.
final jsonDatabaseProvider = Provider<JsonDatabase>((ref) {
  throw UnimplementedError(
    'jsonDatabaseProvider must be overridden with an initialized JsonDatabase in main().',
  );
});

/// Unique ephemeral ID for this terminal instance.
final deviceIdProvider = Provider<String>((ref) => 'dev-${const Uuid().v4()}');

/// Shared registry allowing `customer_qr` (Phase 3) to hook into `lan_host_server` (Phase 2).
final customerWebAppRegistryProvider = Provider<CustomerWebAppRegistry>(
  (ref) => CustomerWebAppRegistry(),
);

/// Central repository & reactive state notifier.
final appDataProvider = StateNotifierProvider<AppDataRepository, PlateGridState>(
  (ref) {
    final db = ref.watch(jsonDatabaseProvider);
    final deviceId = ref.watch(deviceIdProvider);
    final registry = ref.watch(customerWebAppRegistryProvider);
    return AppDataRepository(
      database: db,
      deviceId: deviceId,
      customerWebRegistry: registry,
    );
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

final tablesProvider = Provider<List<TableModel>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.tables)),
);

final sessionsProvider = Provider<List<TableSession>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.sessions)),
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

final connectedDevicesProvider = Provider<List<LanDevice>>(
  (ref) => ref.watch(appDataProvider.select((s) => s.connectedDevices)),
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

final lanStatusProvider = Provider<LanStatus>(
  (ref) => ref.watch(appDataProvider.select((s) => s.lanStatus)),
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
      'system' => ThemeMode.system,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.dark,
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
/// persisted in `ui_prefs.json` outside the 9 POS data collections.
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
