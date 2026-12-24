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
import 'package:plategrid_local/features/lan_server/lan_server.dart';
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
    LanStatus? lanStatus,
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
    if (lanStatus != null) {
      container.read(appDataProvider.notifier).setLanStatus(lanStatus);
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
          lanStatus: const LanStatus(
            mode: AppMode.host,
            isOnline: true,
            hostIp: '192.168.1.42',
            port: 8080,
          ),
        );
        expect(find.text(db.config.name), findsWidgets);
        expect(find.textContaining('192.168.1.42'), findsNothing);
        expect(find.textContaining('admin · PIN 1234'), findsNothing);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('signs in via selected staff chip + PIN keypad and logs once', (
      tester,
    ) async {
      UserAccount? signedIn;
      final container = await pumpWithScope(
        tester,
        LoginScreen(onLoginSuccess: (u) => signedIn = u),
      );
      final initialLogCount = container.read(logsProvider).length;

      // Select Owner Admin chip
      await tester.tap(find.text('Owner Admin'));
      await tester.pumpAndSettle();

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
      expect(logs.first.action, 'LOGIN_PIN');
      expect(logs.first.category, AuditCategory.auth);
    });

    testWidgets('quick PIN-only match signs in waiter without selecting chip', (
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

    testWidgets('wrong PIN displays error banner and logs failure', (
      tester,
    ) async {
      UserAccount? signedIn;
      final container = await pumpWithScope(
        tester,
        LoginScreen(onLoginSuccess: (u) => signedIn = u),
      );

      await tester.tap(find.text('Owner Admin'));
      await tester.pumpAndSettle();
      for (final d in ['9', '9', '9', '9']) {
        await tester.tap(find.byKey(Key('pin_key_$d')));
        await tester.pump();
      }
      await tester.tap(find.byKey(const Key('login_pin_submit_btn')));
      await flushRealIo(tester);

      expect(signedIn, isNull);
      expect(
        find.text('Invalid credentials or account unavailable.'),
        findsOneWidget,
      );
      final latest = container.read(logsProvider).first;
      expect(latest.action, 'LOGIN_FAILED');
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
        expect(find.text('Sign-in temporarily locked'), findsOneWidget);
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
      'pre-login Connect to Counter Host modal validates private LAN IP/port and renders cleanly on phone, tablet, and desktop',
      (tester) async {
        for (final size in const [
          Size(390, 844),
          Size(820, 1180),
          Size(1440, 900),
        ]) {
          await pumpWithScope(
            tester,
            LoginScreen(onLoginSuccess: (_) {}),
            size: size,
            lanStatus: const LanStatus(
              mode: AppMode.offline,
              isOnline: false,
            ),
          );
          final connectBtn = find.byKey(const Key('login_connect_host_btn'));
          expect(connectBtn, findsOneWidget);
          await tester.ensureVisible(connectBtn);
          await tester.tap(connectBtn);
          await tester.pumpAndSettle();

          expect(find.text('Connect to Counter Host'), findsOneWidget);
          expect(
            find.byKey(const Key('connect_host_scan_qr_btn')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);

          // Reject public IP and privileged port (<1024)
          await tester.enterText(
            find.byKey(const Key('connect_host_ip_field')),
            '8.8.8.8',
          );
          await tester.enterText(
            find.byKey(const Key('connect_host_port_field')),
            '80',
          );
          final submitBtn = find.byKey(const Key('connect_host_submit_btn'));
          await tester.ensureVisible(submitBtn);
          await tester.tap(submitBtn);
          await tester.pumpAndSettle();

          expect(find.textContaining('Port must be between 1024'), findsOneWidget);
          expect(find.textContaining('private LAN'), findsOneWidget);

          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
        }

        // Connected Client Mode displays Deep Teal banner with masked endpoint (never raw IP)
        await pumpWithScope(
          tester,
          LoginScreen(onLoginSuccess: (_) {}),
          size: const Size(390, 844),
          lanStatus: const LanStatus(
            mode: AppMode.client,
            isOnline: true,
            hostIp: '192.168.1.42',
            port: 8080,
            maskHostIp: true,
          ),
        );
        expect(
          find.byKey(const Key('login_host_connected_banner')),
          findsOneWidget,
        );
        expect(find.text('Connected to Counter Host'), findsOneWidget);
        expect(find.text('•••.•••.•••.42:8080'), findsWidgets);
        expect(find.textContaining('192.168.1.42'), findsNothing);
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
      'filters by category, severity, user, search, expands metadata, and updates live',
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
        expect(find.text('BILL_VOIDED'), findsOneWidget);
        expect(find.text('SESSION_VERIFIED'), findsOneWidget);

        // Filter by category: Billing
        await tester.tap(find.byKey(const Key('logs_category_billing')));
        await tester.pumpAndSettle();
        expect(find.text('BILL_VOIDED'), findsOneWidget);
        expect(find.text('SESSION_VERIFIED'), findsNothing);

        // Filter by severity: Critical
        await tester.tap(find.byKey(const Key('logs_severity_critical')));
        await tester.pumpAndSettle();
        expect(find.text('BILL_VOIDED'), findsOneWidget);

        // Expand metadata panel
        final voidLog = container
            .read(logsProvider)
            .firstWhere((l) => l.action == 'BILL_VOIDED');
        await tester.tap(find.byKey(Key('log_row_${voidLog.id}')));
        await tester.pumpAndSettle();
        expect(find.textContaining('PG-20261219-0007'), findsWidgets);
        expect(find.textContaining('METADATA'), findsOneWidget);
        expect(find.textContaining('usr-admin'), findsWidgets);

        // Clear filters then filter by search
        await tester.tap(find.byKey(const Key('logs_clear_filters_btn')));
        await tester.pumpAndSettle();
        expect(find.text('SESSION_VERIFIED'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('logs_search_field')),
          'Table T02',
        );
        await tester.pumpAndSettle();
        expect(find.text('SESSION_VERIFIED'), findsOneWidget);
        expect(find.text('BILL_VOIDED'), findsNothing);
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
      expect(find.text('System Audit Logs'), findsOneWidget);
      expect(find.text('LIVE'), findsOneWidget);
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

  group('Wave 2B LAN Client Auth, Mutation Hydration & Config Redaction', () {
    test(
      'AppDataRepository client mode hydrates Host bill/KOT, surfaces 403 LanMutationException, revokes token on logout, and strips config secrets over WS',
      () async {
        // Restore real loopback sockets after earlier testWidgets() installed TestWidgetsFlutterBinding.
        final prevHttpOverrides = HttpOverrides.current;
        HttpOverrides.global = null;
        try {
          final hostRepo = AppDataRepository(database: db, deviceId: 'host-dev');
          final hostServer = LanHostServer(
            database: db,
            repository: hostRepo,
            hostDeviceId: 'host-dev',
          );
          hostRepo.registerLanSyncDelegate(hostServer);

          // Capture WS events broadcasted by updateConfig
          final capturedEvents = <WsEvent>[];
          final spyHostRepo = AppDataRepository(database: db, deviceId: 'spy-host');
          spyHostRepo.registerLanSyncDelegate(_SpyDelegate(capturedEvents));
          await spyHostRepo.updateConfig(
            db.config.copyWith(
              wifiPassword: 'super-secret-wifi-pass',
              hostAlias: 'bistro.local',
            ),
          );
          expect(capturedEvents, isNotEmpty);
          expect(capturedEvents.last.type, WsEventType.configUpdated);
          expect(capturedEvents.last.payload.containsKey('qrSigningSecret'), isFalse);
          expect(capturedEvents.last.payload.containsKey('wifiPassword'), isFalse);
          expect(capturedEvents.last.payload['hostAlias'], 'bistro.local');

          final status = await hostServer.start(port: 0, advertisedIp: '127.0.0.1');
          final clientDir = await Directory.systemTemp.createTemp(
            'plategrid_client_db_',
          );
          final clientDb = JsonDatabase(rootDirectory: clientDir);
          await clientDb.init();
          final clientRepo = AppDataRepository(
            database: clientDb,
            deviceId: 'client-term-1',
          );
          final clientService = LanClientService(
            repository: clientRepo,
            deviceId: 'client-term-1',
          );
          clientRepo.registerLanSyncDelegate(clientService);
          clientRepo.registerLogoutHook(clientService.logout);

          try {
            final connected = await clientService.connect(
              host: '127.0.0.1',
              port: status.port,
            );
            expect(connected, isTrue);
            expect(clientService.loginStaffDirectory, isNotEmpty);

            // Authenticate as Admin via detailed PIN auth
            final authRes = await clientService.authenticatePinDetailed(
              username: 'admin',
              pin: '1234',
            );
            expect(authRes.isSuccess, isTrue);
            expect(authRes.token, isNotNull);
            clientRepo.setCurrentUser(authRes.user, authToken: authRes.token);
            expect(clientRepo.state.authToken, authRes.token);

            // Authoritative KOT & Bill hydration from Host
            final createdKot = await clientRepo.createKot(
              KotOrder(
                id: 'kot-client-1',
                kotNumber: '',
                items: const [
                  OrderLineItem(
                    menuItemId: 'itm-masala-chai',
                    name: 'Kulhad Masala Chai',
                    qty: 2,
                    unitPrice: 75,
                  ),
                ],
                createdByUserId: authRes.user!.id,
                createdByName: authRes.user!.displayName,
                createdAt: DateTime.now().toUtc(),
                updatedAt: DateTime.now().toUtc(),
              ),
            );
            expect(createdKot.kotNumber, startsWith('KOT-'));

            final createdBill = await clientRepo.createBill(
              BillModel(
                id: 'bill-client-1',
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
                createdByUserId: authRes.user!.id,
                createdByName: authRes.user!.displayName,
                createdAt: DateTime.now().toUtc(),
              ),
            );
            expect(createdBill.billNumber, startsWith('PG-'));

            // Logout revokes token on Host and clears state
            await clientRepo.logout();
            expect(clientRepo.state.currentUser, isNull);
            expect(clientRepo.state.authToken, isNull);
            expect(clientService.hasAuthToken, isFalse);

            // Sign in as Waiter -> Host rejects bill creation with HTTP 403 -> LanMutationException
            final waiterAuth = await clientService.authenticatePinDetailed(
              username: 'waiter',
              pin: '3333',
            );
            expect(waiterAuth.isSuccess, isTrue);
            clientRepo.setCurrentUser(
              waiterAuth.user,
              authToken: waiterAuth.token,
            );
            await expectLater(
              () => clientRepo.createBill(
                createdBill.copyWith(id: 'bill-unauth-1', billNumber: ''),
              ),
              throwsA(
                isA<LanMutationException>().having(
                  (e) => e.statusCode,
                  'statusCode',
                  403,
                ),
              ),
            );
          } finally {
            await clientService.dispose();
            await hostServer.stop();
            if (await clientDir.exists()) {
              await clientDir.delete(recursive: true);
            }
          }
        } finally {
          HttpOverrides.global = prevHttpOverrides;
        }
      },
    );
  });
}

class _SpyDelegate implements LanSyncDelegate {
  _SpyDelegate(this.events);
  final List<WsEvent> events;

  @override
  Future<void> broadcastEvent(WsEvent event) async {
    events.add(event);
  }

  @override
  Future<bool> forwardMutation({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async => true;
}
