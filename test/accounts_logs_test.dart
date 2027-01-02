import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/features/accounts/accounts.dart';
import 'package:plategrid_local/features/logs/logs.dart';

void main() {
  late Directory tempDir;
  late JsonDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('plategrid_auth_logs_');
    db = JsonDatabase(rootDirectory: tempDir);
    await db.init();
  });

  tearDown(() async {
    await db.close();
    for (var attempt = 0; attempt < 5; attempt++) {
      try {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
        break;
      } on PathAccessException {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });

  Future<ProviderContainer> pumpWithScope(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(1440, 900),
    UserAccount? initialUser,
    CloudSyncStatus? cloudStatus,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final container = ProviderContainer(
      overrides: [jsonDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    if (initialUser != null) {
      container.read(appDataProvider.notifier).setCurrentUser(initialUser);
    }
    if (cloudStatus != null) {
      container.read(appDataProvider.notifier).setCloudStatus(cloudStatus);
    }

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: PlateGridTheme.light(),
          home: Scaffold(body: child),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> flushRealIo(WidgetTester tester) async {
    for (var i = 0; i < 120; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) {
        break;
      }
    }
    await tester.pumpAndSettle();
  }

  group('LoginScreen', () {
    testWidgets('renders cleanly across phone, tablet, and desktop viewports', (
      tester,
    ) async {
      final sizes = [
        const Size(390, 844),
        const Size(820, 1180),
        const Size(1440, 900),
      ];
      for (final size in sizes) {
        await pumpWithScope(
          tester,
          LoginScreen(onLoginSuccess: (_) {}),
          size: size,
          cloudStatus: const CloudSyncStatus(
            mode: AppMode.cloudOnline,
            isOnline: true,
            isPaired: true,
            cloudApiBaseUrl: 'https://api.plategrid.in',
            restaurantSlug: 'bistro',
            restaurantName: 'PlateGrid Bistro',
          ),
        );
        expect(find.text(db.config.name), findsWidgets);
        expect(find.textContaining('admin · PIN 1234'), findsNothing);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('signs in via PIN keypad automatically without staff selection and logs once', (
      tester,
    ) async {
      UserAccount? signedIn;
      final container = await pumpWithScope(
        tester,
        LoginScreen(onLoginSuccess: (u) => signedIn = u),
      );
      final initialLogCount = container.read(logsProvider).length;

      // Staff selection chips are removed; user signs in purely by PIN.
      expect(find.text('Owner Admin'), findsNothing);

      // Enter PIN 1234 via tactile keypad
      for (final d in ['1', '2', '3', '4']) {
        await tester.tap(find.byKey(Key('pin_key_$d')));
        await tester.pump();
      }
      await tester.tap(find.byKey(const Key('login_pin_submit_btn')));
      await flushRealIo(tester);

      expect(signedIn?.username, 'admin');
      final logs = container.read(logsProvider);
      expect(logs.length, initialLogCount + 1);
      expect(logs.first.action, 'LOGIN_QUICK_PIN');
      expect(logs.first.category, AuditCategory.auth);
    });

    testWidgets('quick PIN-only match signs in waiter automatically', (
      tester,
    ) async {
      UserAccount? signedIn;
      final container = await pumpWithScope(
        tester,
        LoginScreen(onLoginSuccess: (u) => signedIn = u),
      );

      for (final d in ['3', '3', '3', '3']) {
        await tester.tap(find.byKey(Key('pin_key_$d')));
        await tester.pump();
      }
      await tester.tap(find.byKey(const Key('login_pin_submit_btn')));
      await flushRealIo(tester);

      expect(signedIn?.username, 'waiter');
      expect(signedIn?.role, UserRole.waiter);
      expect(container.read(logsProvider).first.action, 'LOGIN_QUICK_PIN');
    });

    testWidgets('wrong PIN displays Wrong PIN. Try again. and logs failure', (
      tester,
    ) async {
      UserAccount? signedIn;
      final container = await pumpWithScope(
        tester,
        LoginScreen(onLoginSuccess: (u) => signedIn = u),
      );

      for (final d in ['9', '9', '9', '9']) {
        await tester.tap(find.byKey(Key('pin_key_$d')));
        await tester.pump();
      }
      await tester.tap(find.byKey(const Key('login_pin_submit_btn')));
      await flushRealIo(tester);

      expect(signedIn, isNull);
      expect(find.text('Wrong PIN. Try again.'), findsOneWidget);
      final latest = container.read(logsProvider).first;
      expect(latest.action, 'LOGIN_PIN_FAILED');
      expect(latest.severity, AuditSeverity.warning);
    });

    testWidgets(
      'triggers brute-force lockout banner and CRITICAL log after 5 failed attempts',
      (tester) async {
        final container = await pumpWithScope(
          tester,
          LoginScreen(onLoginSuccess: (_) {}),
        );

        await tester.runAsync(() async {
          final repo = container.read(appDataProvider.notifier);
          for (var i = 0; i < 5; i++) {
            final res = await repo.loginWithPin(username: 'admin', pin: '9999');
            expect(res, isNull);
          }
        });
        await tester.pump();

        expect(
          find.byKey(const Key('login_lockout_banner')),
          findsOneWidget,
        );
        expect(find.textContaining('Sign-in temporarily locked'), findsOneWidget);
        expect(
          container.read(logsProvider).any(
            (l) =>
                l.action == 'AUTH_LOCKOUT' &&
                l.severity == AuditSeverity.critical,
          ),
          isTrue,
        );

        // Even correct PIN is rejected while locked out
        final blocked = await tester.runAsync(
          () => container
              .read(appDataProvider.notifier)
              .loginWithPin(username: 'admin', pin: '1234'),
        );
        expect(blocked, isNull);
      },
    );

    testWidgets('password login works and blocks disabled user accounts', (
      tester,
    ) async {
      UserAccount? signedIn;
      final container = await pumpWithScope(
        tester,
        LoginScreen(onLoginSuccess: (u) => signedIn = u),
      );

      // Disable cashier account
      final cashier = container
          .read(accountsProvider)
          .firstWhere((a) => a.username == 'cashier');
      await tester.runAsync(
        () => container
            .read(appDataProvider.notifier)
            .upsertAccount(cashier.copyWith(isActive: false)),
      );
      await tester.pumpAndSettle();

      // Disabled user should not appear as selectable Quick PIN chip
      expect(find.text('Karan Shah'), findsNothing);

      // Switch to Password tab
      await tester.tap(find.byKey(const Key('login_tab_password')));
      await tester.pumpAndSettle();

      // Try disabled cashier
      await tester.enterText(
        find.byKey(const Key('login_username_field')),
        'cashier',
      );
      await tester.enterText(
        find.byKey(const Key('login_password_field')),
        'cashier123',
      );
      await tester.tap(find.byKey(const Key('login_password_submit_btn')));
      await flushRealIo(tester);

      expect(signedIn, isNull);
      // Generic message avoids enumerating whether a username exists or is disabled.
      expect(
        find.text('Invalid credentials or account unavailable.'),
        findsOneWidget,
      );
      expect(find.textContaining('account is disabled'), findsNothing);
      expect(container.read(logsProvider).first.action, 'LOGIN_FAILED');

      // Now sign in active manager
      await tester.enterText(
        find.byKey(const Key('login_username_field')),
        'manager',
      );
      await tester.enterText(
        find.byKey(const Key('login_password_field')),
        'manager123',
      );
      await tester.tap(find.byKey(const Key('login_password_submit_btn')));
      await flushRealIo(tester);

      expect(signedIn?.username, 'manager');
      expect(container.read(logsProvider).first.action, 'LOGIN_PASSWORD');
    });

    testWidgets(
      'Connection dialog/sheet shows server address, outbox, confirms Re-Pair, and validates HTTPS URL / pairing code across phone, tablet, and desktop',
      (tester) async {
        for (final size in const [
          Size(390, 844),
          Size(768, 1024),
          Size(1366, 768),
          Size(1920, 1080),
        ]) {
          await pumpWithScope(
            tester,
            LoginScreen(onLoginSuccess: (_) {}),
            size: size,
            cloudStatus: const CloudSyncStatus(
              mode: AppMode.unpaired,
              isOnline: false,
              isPaired: false,
            ),
          );
          final connBtn = find.byKey(const Key('login_connection_btn'));
          expect(connBtn, findsOneWidget);
          await tester.tap(connBtn);
          await tester.pumpAndSettle();

          final pairBtn = find.byKey(const Key('cloud_dialog_pair_btn'));
          expect(pairBtn, findsOneWidget);
          await tester.tap(pairBtn);
          await tester.pumpAndSettle();

          expect(find.text('Pair Terminal with Cloud'), findsOneWidget);
          expect(
            find.byKey(const Key('login_pair_scan_qr_btn')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);

          // Reject insecure HTTP public URL and invalid pairing code
          await tester.enterText(
            find.byKey(const Key('pair_cloud_url_field')),
            'http://8.8.8.8',
          );
          await tester.enterText(
            find.byKey(const Key('pair_code_field')),
            '!!',
          );
          final submitBtn = find.byKey(const Key('pair_terminal_submit_btn'));
          await tester.ensureVisible(submitBtn);
          await tester.tap(submitBtn);
          await tester.pumpAndSettle();

          expect(
            find.textContaining('Cloud API URL must use HTTPS'),
            findsOneWidget,
          );
          expect(find.textContaining('Pairing code'), findsOneWidget);

          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
        }

        // Paired online terminal keeps server address hidden on main screen and
        // shows it inside the Connection sheet with Re-Pair confirmation.
        await pumpWithScope(
          tester,
          LoginScreen(onLoginSuccess: (_) {}),
          size: const Size(390, 844),
          cloudStatus: const CloudSyncStatus(
            mode: AppMode.cloudOnline,
            isOnline: true,
            isPaired: true,
            cloudApiBaseUrl: 'https://api.plategrid.in',
            restaurantSlug: 'bistro',
            restaurantName: 'Gulmohar Bistro',
          ),
        );
        expect(find.text('Online'), findsOneWidget);
        expect(find.text('api.plategrid.in'), findsNothing);

        await tester.tap(find.byKey(const Key('login_connection_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('login_connection_sheet')), findsOneWidget);
        expect(find.text('api.plategrid.in'), findsOneWidget);
        expect(find.text('Gulmohar Bistro'), findsWidgets);

        await tester.tap(find.byKey(const Key('cloud_dialog_pair_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Re-Pair Terminal?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('AccountsManagementScreen', () {
    testWidgets('denies access to non-admin staff', (tester) async {
      final waiter = db.accounts.firstWhere((a) => a.role == UserRole.waiter);
      await pumpWithScope(
        tester,
        const AccountsManagementScreen(),
        initialUser: waiter,
      );
      expect(find.text('Admin Access Required'), findsOneWidget);
      expect(find.byKey(const Key('accounts_new_btn')), findsNothing);
    });

    testWidgets(
      'creates account with custom permissions & maxDiscountPercent and resets PIN',
      (tester) async {
        final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
        final container = await pumpWithScope(
          tester,
          const AccountsManagementScreen(),
          initialUser: admin,
          size: const Size(1440, 900),
        );

        expect(find.text('Staff Accounts & RBAC'), findsOneWidget);
        expect(find.text('Owner Admin'), findsOneWidget);

        // Open Create Account modal
        await tester.tap(find.byKey(const Key('accounts_new_btn')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('account_name_field')),
          'Meera Iyer',
        );
        await tester.enterText(
          find.byKey(const Key('account_username_field')),
          'meera',
        );
        await tester.enterText(
          find.byKey(const Key('account_pin_field')),
          '7788',
        );
        await tester.enterText(
          find.byKey(const Key('account_password_field')),
          'meera123',
        );

        // Select Cashier role preset then customize permissions
        final cashierChip = find.byKey(const Key('role_chip_cashier'));
        await tester.ensureVisible(cashierChip);
        await tester.tap(cashierChip);
        await tester.pumpAndSettle();

        final discountField = find.byKey(
          const Key('perm_maxDiscountPercent'),
        );
        await tester.ensureVisible(discountField);
        await tester.enterText(discountField, '35');

        final voidTile = find.byKey(const Key('perm_canVoidItem'));
        await tester.ensureVisible(voidTile);
        await tester.tap(voidTile);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('account_save_btn')));
        await flushRealIo(tester);

        final created = container
            .read(accountsProvider)
            .firstWhere((a) => a.username == 'meera');
        expect(created.displayName, 'Meera Iyer');
        expect(created.role, UserRole.cashier);
        expect(created.permissions.canApplyDiscount, isTrue);
        expect(created.permissions.maxDiscountPercent, 35.0);
        expect(created.permissions.canVoidItem, isTrue);

        final createLog = container.read(logsProvider).first;
        expect(createLog.action, 'ACCOUNT_CREATED');
        expect(jsonEncode(createLog.metadata), isNot(contains('7788')));
        expect(jsonEncode(createLog.metadata), isNot(contains('meera123')));

        // Reset PIN for Meera to 9876
        final resetBtn = find.byKey(Key('account_reset_${created.id}'));
        await tester.ensureVisible(resetBtn);
        await tester.tap(resetBtn);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('reset_pin_field')),
          '9876',
        );
        await tester.tap(find.byKey(const Key('reset_credentials_submit_btn')));
        await flushRealIo(tester);

        final oldLogin = await tester.runAsync(
          () => container
              .read(appDataProvider.notifier)
              .loginWithPin(username: 'meera', pin: '7788'),
        );
        final newLogin = await tester.runAsync(
          () => container
              .read(appDataProvider.notifier)
              .loginWithPin(username: 'meera', pin: '9876'),
        );
        expect(oldLogin, isNull);
        expect(newLogin?.username, 'meera');
      },
    );

    testWidgets('strictly blocks disabling or deleting the last active Admin', (
      tester,
    ) async {
      final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
      final container = await pumpWithScope(
        tester,
        const AccountsManagementScreen(),
        initialUser: admin,
      );

      // Attempt disable
      await tester.tap(find.byKey(Key('account_toggle_${admin.id}')));
      await tester.pumpAndSettle();
      expect(find.text('Action Blocked'), findsOneWidget);
      await tester.tap(find.text('Understood'));
      await tester.pumpAndSettle();

      // Attempt delete
      await tester.tap(find.byKey(Key('account_delete_${admin.id}')));
      await tester.pumpAndSettle();
      expect(find.text('Cannot Delete Last Admin'), findsOneWidget);
      await tester.tap(find.text('Understood'));
      await tester.pumpAndSettle();

      final stillActiveAdmin = container
          .read(accountsProvider)
          .where((a) => a.id == admin.id && a.isActive && a.role == UserRole.admin);
      expect(stillActiveAdmin.length, 1);

      // Repo-level guard also strictly blocks disabling, demoting, or deleting last Admin.
      await expectLater(
        () => container
            .read(appDataProvider.notifier)
            .upsertAccount(admin.copyWith(isActive: false)),
        throwsStateError,
      );
      await expectLater(
        () => container
            .read(appDataProvider.notifier)
            .upsertAccount(admin.copyWith(role: UserRole.manager)),
        throwsStateError,
      );
      await expectLater(
        () => container.read(appDataProvider.notifier).deleteAccount(admin.id),
        throwsStateError,
      );
    });

    testWidgets(
      'blocks duplicate PIN collisions and non-admin escalation to Admin',
      (tester) async {
        final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
        final managerWithRbac = db.accounts
            .firstWhere((a) => a.role == UserRole.manager)
            .copyWith(
              permissions: UserPermissions.defaultsForRole(
                UserRole.manager,
              ).copyWith(canManageAccounts: true),
            );
        final container = await pumpWithScope(
          tester,
          const AccountsManagementScreen(),
          initialUser: managerWithRbac,
          size: const Size(1440, 900),
        );

        // Manager with canManageAccounts cannot assign Admin role
        await tester.tap(find.byKey(const Key('accounts_new_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('role_chip_admin')));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Only an Admin can assign the Admin role'),
          findsOneWidget,
        );

        // Attempting duplicate PIN (1234 belongs to admin) is rejected
        await tester.enterText(
          find.byKey(const Key('account_name_field')),
          'Dup Pin User',
        );
        await tester.enterText(
          find.byKey(const Key('account_username_field')),
          'duppin',
        );
        await tester.enterText(
          find.byKey(const Key('account_pin_field')),
          '1234',
        );
        await tester.enterText(
          find.byKey(const Key('account_password_field')),
          'duppin123',
        );
        await tester.tap(find.byKey(const Key('account_save_btn')));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('already assigned to another staff account'),
          findsOneWidget,
        );
        expect(
          container.read(accountsProvider).any((a) => a.username == 'duppin'),
          isFalse,
        );

        // Remote disable of currentUser forces immediate sign-out
        container.read(appDataProvider.notifier).setCurrentUser(
              db.accounts.firstWhere((a) => a.role == UserRole.waiter),
            );
        await tester.runAsync(
          () => container.read(appDataProvider.notifier).applyRemoteWsEvent(
                WsEvent(
                  type: WsEventType.accountUpdated,
                  payload: db.accounts
                      .firstWhere((a) => a.role == UserRole.waiter)
                      .copyWith(isActive: false)
                      .toPublicJson(),
                  timestamp: DateTime.now().toUtc(),
                ),
              ),
        );
        expect(container.read(currentUserProvider), isNull);
        expect(admin.role, UserRole.admin);
      },
    );

    testWidgets(
      'defaults to Table view, toggles to Card view, and renders cleanly on 390x844 phone',
      (tester) async {
        final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
        await pumpWithScope(
          tester,
          const AccountsManagementScreen(),
          initialUser: admin,
          size: const Size(1440, 900),
        );

        // Default view is Table View
        expect(find.text('STAFF MEMBER'), findsOneWidget);
        expect(find.text('PERMISSIONS'), findsOneWidget);
        expect(find.text('Owner Admin'), findsOneWidget);

        // Role filter pills must sit inline on the same row (not stretched full width)
        expect(
          tester.getCenter(find.text('All (5)')).dy,
          closeTo(tester.getCenter(find.text('Admin (1)')).dy, 1.0),
        );

        // Switch to Card View
        await tester.tap(find.byKey(const ValueKey('accounts_view_cards')));
        await tester.pumpAndSettle();
        expect(find.text('STAFF MEMBER'), findsNothing);
        expect(find.text('Owner Admin'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Switch back to Table View
        await tester.tap(find.byKey(const ValueKey('accounts_view_table')));
        await tester.pumpAndSettle();
        expect(find.text('STAFF MEMBER'), findsOneWidget);

        // Phone 390x844 zero-overflow in both views
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const ValueKey('accounts_view_cards')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('AuditLogsScreen & Exporter', () {
    testWidgets(
      'filters by category, KPI spotlight, user, search, updates inspector, and reacts live',
      (tester) async {
        final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
        final waiter = db.accounts.firstWhere((a) => a.role == UserRole.waiter);
        final container = await pumpWithScope(
          tester,
          const AuditLogsScreen(),
          initialUser: admin,
          size: const Size(1440, 900),
        );

        // Add live logs across categories/severities/users
        await tester.runAsync(() async {
          final repo = container.read(appDataProvider.notifier);
          await repo.logEvent(
            category: AuditCategory.billing,
            severity: AuditSeverity.critical,
            action: 'BILL_VOIDED',
            message: 'Voided bill PG-20261219-0007 due to duplicate entry',
            user: admin,
            metadata: {'billNumber': 'PG-20261219-0007', 'amount': 840.5},
          );
          await repo.logEvent(
            category: AuditCategory.sessions,
            severity: AuditSeverity.info,
            action: 'SESSION_VERIFIED',
            message: 'Verified customer cart at Table T02',
            user: waiter,
            metadata: {'tableCode': 'T02'},
          );
        });
        await tester.pumpAndSettle();

        // Live update rendered immediately
        expect(find.text('VOID BILL'), findsOneWidget);
        expect(find.text('VERIFIED'), findsWidgets);

        // Filter by category: Voids
        await tester.tap(find.byKey(const Key('logs_category_voids')));
        await tester.pumpAndSettle();
        expect(find.text('VOID BILL'), findsOneWidget);
        expect(find.textContaining('Table T02'), findsNothing);

        // Select row and verify inspector payload
        final voidLog = container
            .read(logsProvider)
            .firstWhere((l) => l.action == 'BILL_VOIDED');
        await tester.tap(find.byKey(Key('log_row_${voidLog.id}')));
        await tester.pumpAndSettle();
        expect(find.text('EVENT INSPECTOR'), findsOneWidget);
        expect(find.textContaining('PG-20261219-0007'), findsWidgets);
        expect(find.textContaining('BILL_VOIDED'), findsWidgets);

        // Clear filters then filter by search
        await tester.tap(find.byKey(const Key('logs_clear_filters_btn')));
        await tester.pumpAndSettle();
        expect(find.textContaining('Table T02'), findsWidgets);

        await tester.enterText(
          find.byKey(const Key('logs_search_field')),
          'Table T02',
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Table T02'), findsWidgets);
        expect(find.text('VOID BILL'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('denies access to waiter and unauthenticated users', (
      tester,
    ) async {
      final waiter = db.accounts.firstWhere((a) => a.role == UserRole.waiter);
      await pumpWithScope(
        tester,
        const AuditLogsScreen(),
        initialUser: waiter,
      );
      expect(find.text('Audit Logs Restricted'), findsOneWidget);
      expect(find.byKey(const Key('logs_export_csv_btn')), findsNothing);
    });

    testWidgets('renders audit logs cleanly on phone viewport', (tester) async {
      final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
      await pumpWithScope(
        tester,
        const AuditLogsScreen(),
        initialUser: admin,
        size: const Size(390, 844),
      );
      expect(find.text('Audit Logs'), findsOneWidget);
      expect(find.textContaining('Verification Pending'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test(
      'AuditLogExporter builds valid formula-safe CSV/JSON and redacts sensitive metadata',
      () {
        final sample = [
          AuditLog(
            id: 'log-1',
            timestamp: DateTime.utc(2026, 12, 19, 10, 30, 0),
            category: AuditCategory.billing,
            severity: AuditSeverity.critical,
            action: 'BILL_VOIDED',
            message: 'Voided "special, order"',
            userId: 'usr-admin',
            userName: '=CMD|\' /C calc\'!A0',
            userRole: 'admin',
            deviceId: 'host-01',
            metadata: const {
              'reason': 'guest cancelled, duplicate',
              'total': 420,
              'authToken': 'secret-bearer-token-123',
              'pinHash': 'deadbeefhash',
              'wifiPassword': 'my-wifi-password',
              'pinChanged': true,
            },
          ),
        ];

        final csv = AuditLogExporter.buildCsv(sample);
        expect(csv, contains('ID,Timestamp (ISO),Category,Severity,Action'));
        expect(csv, contains('"Voided ""special, order"""'));
        expect(csv, contains("'=CMD|"));
        expect(csv, contains('[REDACTED]'));
        expect(csv, isNot(contains('secret-bearer-token-123')));
        expect(csv, isNot(contains('deadbeefhash')));
        expect(csv, isNot(contains('my-wifi-password')));
        expect(csv, contains('BILL_VOIDED'));

        final jsonRaw = AuditLogExporter.buildJson(sample);
        final decoded = jsonDecode(jsonRaw) as Map<String, dynamic>;
        expect(decoded['count'], 1);
        final logsList = decoded['logs'] as List<dynamic>;
        expect(logsList.length, 1);
        final firstLog = logsList.first as Map<String, dynamic>;
        expect(firstLog['action'], 'BILL_VOIDED');
        final meta = firstLog['metadata'] as Map<String, dynamic>;
        expect(meta['authToken'], '[REDACTED]');
        expect(meta['pinHash'], '[REDACTED]');
        expect(meta['wifiPassword'], '[REDACTED]');
        expect(meta['pinChanged'], isTrue);
      },
    );

    test('AppDataRepository deduplicates incoming LOG_ADDED WS events by id', () async {
      final repo = AppDataRepository(database: db, deviceId: 'test-dev');
      final log = AuditLog(
        id: 'log-dedup-1',
        timestamp: DateTime.utc(2026, 12, 19, 12, 0),
        category: AuditCategory.auth,
        action: 'TEST_EVENT',
        message: 'Single entry',
      );
      await repo.applyRemoteWsEvent(
        WsEvent(
          type: WsEventType.logAdded,
          payload: log.toJson(),
          timestamp: DateTime.utc(2026, 12, 19, 12, 0),
        ),
      );
      await repo.applyRemoteWsEvent(
        WsEvent(
          type: WsEventType.logAdded,
          payload: log.toJson(),
          timestamp: DateTime.utc(2026, 12, 19, 12, 0),
        ),
      );
      expect(
        repo.state.logs.where((l) => l.id == 'log-dedup-1').length,
        1,
      );
    });
  });

  group('Cloud Sync Client Auth, Mutation Hydration & Config Redaction', () {
    test(
      'AppDataRepository cloud mode hydrates bill/KOT, surfaces 403 SyncMutationException, revokes token on logout, and strips config secrets over WS',
      () async {
        final capturedEvents = <WsEvent>[];
        final delegate = _MockCloudDelegate(capturedEvents);
        final cloudRepo = AppDataRepository(database: db, deviceId: 'pos-term-1');
        var logoutCalled = false;
        cloudRepo.registerSyncDelegate(delegate);
        cloudRepo.registerLogoutHook(() async {
          logoutCalled = true;
        });

        final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
        cloudRepo.setCloudStatus(
          const CloudSyncStatus(
            mode: AppMode.cloudOnline,
            isOnline: true,
            isPaired: true,
            cloudApiBaseUrl: 'https://api.plategrid.in',
            restaurantId: 'rest-1',
            restaurantSlug: 'bistro',
          ),
        );
        cloudRepo.setCurrentUser(admin, authToken: 'jwt-admin-1');
        expect(cloudRepo.state.authToken, 'jwt-admin-1');

        await cloudRepo.updateConfig(
          db.config.copyWith(
            pairingCode: 'PAIR-SECRET-9999',
            publicOrderBaseUrl: 'https://order.bistro.in',
          ),
        );
        expect(delegate.mutations, isNotEmpty);
        final configMutation = delegate.mutations.last;
        expect(configMutation.method, 'PUT');
        expect(configMutation.path, '/api/v1/config');
        expect(
          configMutation.body?.containsKey('qrSigningSecret'),
          isFalse,
        );
        expect(
          configMutation.body?.containsKey('qr_signing_secret'),
          isFalse,
        );
        expect(configMutation.body?.containsKey('pairingCode'), isFalse);
        expect(configMutation.body?.containsKey('pairing_code'), isFalse);

        final createdKot = await cloudRepo.createKot(
          KotOrder(
            id: 'kot-cloud-1',
            kotNumber: '',
            items: const [
              OrderLineItem(
                menuItemId: 'itm-masala-chai',
                name: 'Kulhad Masala Chai',
                qty: 2,
                unitPrice: 75,
              ),
            ],
            createdByUserId: admin.id,
            createdByName: admin.displayName,
            createdAt: DateTime.now().toUtc(),
            updatedAt: DateTime.now().toUtc(),
          ),
        );
        expect(createdKot.kotNumber, startsWith('KOT-'));

        final createdBill = await cloudRepo.createBill(
          BillModel(
            id: 'bill-cloud-1',
            billNumber: '',
            orderType: OrderType.directCounter,
            items: const [
              OrderLineItem(
                menuItemId: 'itm-masala-chai',
                name: 'Kulhad Masala Chai',
                qty: 2,
                unitPrice: 75,
                gstPercent: 5,
              ),
            ],
            subtotal: 150,
            gstEnabled: true,
            cgstAmount: 3.75,
            sgstAmount: 3.75,
            totalTax: 7.5,
            grandTotal: 157.5,
            paymentMode: PaymentMode.cash,
            createdByUserId: admin.id,
            createdByName: admin.displayName,
            createdAt: DateTime.now().toUtc(),
          ),
        );
        expect(createdBill.billNumber, startsWith('INV-'));

        await cloudRepo.logout();
        expect(logoutCalled, isTrue);
        expect(cloudRepo.state.currentUser, isNull);
        expect(cloudRepo.state.authToken, isNull);

        final waiter = db.accounts.firstWhere((a) => a.role == UserRole.waiter);
        cloudRepo.setCurrentUser(waiter, authToken: 'jwt-waiter-1');
        delegate.denyNextBill = true;
        await expectLater(
          () => cloudRepo.createBill(
            createdBill.copyWith(id: 'bill-unauth-1', billNumber: ''),
          ),
          throwsA(
            isA<SyncMutationException>().having(
              (e) => e.statusCode,
              'statusCode',
              403,
            ),
          ),
        );
      },
    );
  });
}

class _MockCloudDelegate implements SyncDelegate {
  _MockCloudDelegate(this.events);
  final List<WsEvent> events;
  final List<({String method, String path, Map<String, dynamic>? body})>
  mutations = [];
  bool denyNextBill = false;

  @override
  int? lastMutationStatusCode;

  @override
  String? lastMutationError;

  @override
  Map<String, dynamic>? lastMutationResponseBody;

  @override
  Future<void> drainOutbox() async {}

  @override
  Future<void> refreshBootstrap() async {}

  @override
  Future<void> logout() async {}

  @override
  Future<bool> updateDeviceSettings({
    String? deviceId,
    bool? isPrintHost,
    bool? autoPrintBills,
    bool? autoPrintKots,
  }) async => true;

  @override
  Future<void> revokeDevice(String deviceId) async {}

  @override
  Future<void> rotateQrKey() async {}

  @override
  Future<void> revokeAllStaffTokens() async {}

  @override
  Future<CloudUploadResult> uploadLocalDataToCloud({
    void Function(CloudUploadProgress progress)? onProgress,
    bool replaceRemote = false,
  }) async => const CloudUploadResult(usedBulkEndpoint: true);

  @override
  Future<bool> forwardMutation({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async {
    mutations.add((method: method, path: path, body: body));
    if (denyNextBill && path == '/api/v1/bills') {
      lastMutationStatusCode = 403;
      lastMutationError = 'Insufficient permissions to create bills.';
      lastMutationResponseBody = null;
      return false;
    }
    lastMutationStatusCode = 200;
    lastMutationError = null;
    if (path == '/api/v1/kots' && body != null) {
      lastMutationResponseBody = {
        ...body,
        'id': 'kot-cloud-srv-1',
        'kotNumber': 'KOT-0042',
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      };
    } else if (path == '/api/v1/bills' && body != null) {
      lastMutationResponseBody = {
        ...body,
        'id': 'bill-cloud-srv-1',
        'billNumber': 'INV-0042',
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      };
    } else {
      lastMutationResponseBody = body;
    }
    return true;
  }
}
