import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/models.dart';
import '../storage/json_database.dart';
import '../utils/utils.dart';

/// Thrown when a POS workflow or persistence rule rejects an action.
class PosActionException implements Exception {
  const PosActionException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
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
    this.currentUser,
    this.authLockoutUntil,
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
  final UserAccount? currentUser;
  final DateTime? authLockoutUntil;
  final bool isLoading;
  final String? lastError;

  bool get isAuthenticated => currentUser != null && currentUser!.isActive;

  /// Count of pending customer draft sessions awaiting waiter verification.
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
    List<KotOrder>? kots,
    List<BillModel>? bills,
    List<ExpenseItem>? expenses,
    List<AuditLog>? logs,
    UserAccount? currentUser,
    bool clearCurrentUser = false,
    DateTime? authLockoutUntil,
    bool clearAuthLockout = false,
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
      currentUser: clearCurrentUser ? null : (currentUser ?? this.currentUser),
      authLockoutUntil: clearAuthLockout
          ? null
          : (authLockoutUntil ?? this.authLockoutUntil),
      isLoading: isLoading ?? this.isLoading,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

/// Central repository controller backed by local atomic [JsonDatabase].
class AppDataRepository extends StateNotifier<PlateGridState> {
  AppDataRepository({
    required JsonDatabase database,
    required this.deviceId,
  }) : _db = database,
       super(_stateFromDb(database));

  static const Uuid _uuid = Uuid();
  static const int _maxFailedAuthAttempts = 5;
  static const Duration _authFailureWindow = Duration(minutes: 5);
  static const Duration _baseAuthLockout = Duration(seconds: 60);
  static const Duration _maxAuthLockout = Duration(seconds: 300);
  static const int _maxPendingMenuChanges = 60;

  final JsonDatabase _db;
  final String deviceId;
  final List<DateTime> _failedAuthTimestamps = <DateTime>[];
  int _lockoutEscalationCount = 0;

  JsonDatabase get database => _db;

  /// Remaining brute-force cooldown duration, or `null` when unlocked.
  Duration? get authLockoutRemaining {
    final until = state.authLockoutUntil;
    if (until == null) return null;
    final remaining = until.difference(DateTime.now().toUtc());
    if (remaining <= Duration.zero) return null;
    return remaining;
  }

  bool get isAuthLockedOut => authLockoutRemaining != null;

  /// Applies a lockout cooldown duration.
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

  /// Signs in using username + numeric PIN (verified via salted SHA-256).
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

  /// Signs in using username + password (verified via salted SHA-256).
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

  /// Explicitly sets the active user.
  void setCurrentUser(UserAccount? user) {
    if (user == null || !user.isActive) {
      state = state.copyWith(clearCurrentUser: true);
    } else {
      clearAuthLockout();
      state = state.copyWith(currentUser: user, clearError: true);
    }
  }

  /// Locks the terminal immediately, requiring re-authentication.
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
    if (mounted) {
      state = state.copyWith(clearCurrentUser: true);
    }
  }

  Future<void> logout() async {
    final previous = state.currentUser;
    if (previous != null) {
      await logEvent(
        category: AuditCategory.auth,
        action: 'LOGOUT',
        message: '${previous.displayName} signed out.',
        user: previous,
      );
    }
    if (mounted) {
      state = state.copyWith(clearCurrentUser: true);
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
    await _db.saveConfig(stamped);
    if (mounted) {
      state = state.copyWith(config: stamped);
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

  Future<void> deleteAccount(String id) async {
    final existing = state.accounts.where((a) => a.id == id).firstOrNull;
    if (existing != null &&
        _isLastActiveAdminInList(state.accounts, existing)) {
      throw StateError('Cannot delete the last active Admin account.');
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
    final next = _upsertById(state.menuCategories, category, (c) => c.id);
    await _db.saveMenu(categories: next, items: state.menuItems);
    state = state.copyWith(menuCategories: next);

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
    await recordPendingMenuChange(summary);
  }

  Future<void> deleteCategory(String id) async {
    final prev = state.menuCategories.where((c) => c.id == id).firstOrNull;
    final nextCats = state.menuCategories.where((c) => c.id != id).toList();
    await _db.saveMenu(categories: nextCats, items: state.menuItems);
    state = state.copyWith(menuCategories: nextCats);
    await recordPendingMenuChange(
      'Deleted category "${prev?.name ?? id}"',
    );
  }

  Future<void> upsertMenuItem(MenuItem item) async {
    final prev = state.menuItems.where((i) => i.id == item.id).firstOrNull;
    final next = _upsertById(state.menuItems, item, (i) => i.id);
    await _db.saveMenu(categories: state.menuCategories, items: next);
    state = state.copyWith(menuItems: next);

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
    await recordPendingMenuChange(summary);
  }

  Future<void> deleteMenuItem(String id) async {
    final prev = state.menuItems.where((i) => i.id == id).firstOrNull;
    final next = state.menuItems.where((i) => i.id != id).toList();
    await _db.saveMenu(categories: state.menuCategories, items: next);
    state = state.copyWith(menuItems: next);
    await recordPendingMenuChange(
      'Removed "${prev?.name ?? id}" from menu',
    );
  }

  // --- Tables ---

  Future<void> upsertTable(TableModel table) async {
    final prev = state.tables.where((t) => t.id == table.id).firstOrNull;
    final stamped = table.copyWith(updatedAt: DateTime.now().toUtc());
    final next = _upsertById(state.tables, stamped, (t) => t.id);
    await _db.saveTables(next);
    state = state.copyWith(tables: next);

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
      throw const PosActionException('Table not found.');
    }
    if (preBooked &&
        existing.status != TableStatus.free &&
        existing.status != TableStatus.preBooked) {
      throw PosActionException(
        'Table ${existing.code} currently has an active dining session and cannot be pre-booked.',
      );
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
    final next = state.tables.where((t) => t.id != id).toList();
    await _db.saveTables(next);
    state = state.copyWith(tables: next);
    if (prev != null) {
      await recordPendingMenuChange('Removed table ${prev.code}');
    }
  }

  // --- Sessions ---

  Future<void> upsertSession(TableSession session) async {
    final next = _upsertById(state.sessions, session, (s) => s.sessionId);
    await _db.saveSessions(next);
    state = state.copyWith(sessions: next);
  }

  Future<void> closeSession(String sessionId) async {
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
  }

  // --- KOTs ---

  Future<String> allocateNextKotNumber() => _db.allocateNextKotNumber();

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
      throw PosActionException(
        validationErr.message,
        statusCode: validationErr.statusCode,
      );
    }
    final now = DateTime.now().toUtc();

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
    return ready;
  }

  Future<void> upsertKot(KotOrder kot) async {
    final now = DateTime.now().toUtc();
    final existing = state.kots.where((k) => k.id == kot.id).firstOrNull;
    final outcome = KotWorkflow.validateAndNormalizeUpsert(
      existing: existing,
      incoming: kot,
      now: now,
      sessions: state.sessions,
      bills: state.bills,
    );
    if (!outcome.isOk) {
      throw PosActionException(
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
      throw PosActionException(
        outcome.errorMessage!,
        statusCode: outcome.statusCode,
      );
    }
    await upsertKot(outcome.kot!);
  }

  Future<void> toggleKotItemServed(String kotId, int itemIndex) async {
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
      throw PosActionException(
        outcome.errorMessage!,
        statusCode: outcome.statusCode,
      );
    }
    await upsertKot(outcome.kot!);
  }

  Future<void> serveReadyItemsForKot(String kotId) async {
    final existing = state.kots.where((k) => k.id == kotId).firstOrNull;
    if (existing == null) return;
    final outcome = KotWorkflow.applyServeReadyItems(
      existing,
      DateTime.now().toUtc(),
      sessions: state.sessions,
      bills: state.bills,
    );
    if (!outcome.isOk) {
      throw PosActionException(
        outcome.errorMessage!,
        statusCode: outcome.statusCode,
      );
    }
    await upsertKot(outcome.kot!);
  }

  Future<void> updateKotStatus(String kotId, KotStatus status) async {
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
      throw PosActionException(
        outcome.errorMessage!,
        statusCode: outcome.statusCode,
      );
    }
    await upsertKot(outcome.kot!);
  }

  // --- Bills ---

  Future<String> allocateNextBillNumber() => _db.allocateNextBillNumber();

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

  Future<BillModel> createBill(BillModel bill) async {
    _validateBillPayload(bill);
    final number = bill.billNumber.isEmpty
        ? await _db.allocateNextBillNumber()
        : bill.billNumber;
    final ready = bill.copyWith(billNumber: number);

    final next = [ready, ...state.bills];
    await _db.saveBills(next);
    state = state.copyWith(bills: next, config: _db.config);
    return ready;
  }

  Future<BillModel> updateBill(BillModel bill) async {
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

  Future<void> deleteBill(String billId) async {
    final existing = state.bills.where((b) => b.id == billId).firstOrNull;
    if (existing == null) return;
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
    final next = _upsertById(state.expenses, expense, (e) => e.id);
    await _db.saveExpenses(next);
    state = state.copyWith(expenses: next);
  }

  Future<void> deleteExpense(String id) async {
    final next = state.expenses.where((e) => e.id != id).toList();
    await _db.saveExpenses(next);
    state = state.copyWith(expenses: next);
  }

  // --- Logs ---

  Future<void> addLog(AuditLog entry) async {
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

  Future<BackupSnapshot> restoreFromBackupJson(String jsonContent) async {
    final actor = state.currentUser;
    final safety = await _db.restoreFromBackupJson(
      jsonContent,
      actorUserId: actor?.id ?? 'system',
      actorUserName: actor?.displayName ?? 'System',
      actorUserRole: actor?.role.wireValue ?? 'admin',
    );
    await reloadFromDatabase();
    return safety;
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

final currentUserProvider = Provider<UserAccount?>(
  (ref) => ref.watch(appDataProvider.select((s) => s.currentUser)),
);

final authLockoutUntilProvider = Provider<DateTime?>(
  (ref) => ref.watch(appDataProvider.select((s) => s.authLockoutUntil)),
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
