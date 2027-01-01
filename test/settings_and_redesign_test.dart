import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/navigation/app_router.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';
import 'package:plategrid_local/features/accounts/accounts.dart';
import 'package:plategrid_local/features/billing/widgets/direct_bill_header.dart';
import 'package:plategrid_local/features/cloud_sync/cloud_sync.dart';
import 'package:plategrid_local/features/logs/widgets/audit_filter_toolbar.dart';
import 'package:plategrid_local/features/logs/widgets/audit_log_classifier.dart';
import 'package:plategrid_local/features/logs/widgets/audit_logs_header.dart';
import 'package:plategrid_local/features/profile/profile.dart';
import 'package:plategrid_local/features/settings/settings.dart';
import 'package:plategrid_local/features/tables/widgets/qr_studio_header.dart';
import 'package:plategrid_local/features/web_menu_backups/web_menu_backups.dart';

void main() {
  late Directory tempDir;
  late JsonDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dawatos_settings_hub_');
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

  UserAccount makeUser(UserRole role) {
    final now = DateTime.utc(2027, 1, 1);
    return UserAccount(
      id: 'u-${role.name}',
      username: role.name,
      displayName: 'Test ${role.label}',
      role: role,
      permissions: UserPermissions.defaultsForRole(role),
      pinSalt: 'salt',
      pinHash: 'hash',
      passwordSalt: 'salt',
      passwordHash: 'hash',
      isActive: true,
      createdAt: now,
      updatedAt: now,
    );
  }

  Widget hostWithContainer(ProviderContainer container, Widget child) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: PlateGridTheme.light(),
        darkTheme: PlateGridTheme.dark(),
        themeMode: ThemeMode.light,
        home: PgToastScope(child: child),
      ),
    );
  }

  ProviderContainer createContainerFor(UserAccount user) {
    final container = ProviderContainer(
      overrides: [
        jsonDatabaseProvider.overrideWithValue(db),
        appDataProvider.overrideWith((ref) {
          final repo = AppDataRepository(database: db, deviceId: 'test-dev');
          repo.setCurrentUser(user);
          return repo;
        }),
      ],
    );
    return container;
  }

  group('Apple Settings Directory & Separate Page Links', () {
    testWidgets(
      'Admin sees all 9 separate page links, unmarked legal banner, live search, and tapping opens each route separately',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = createContainerFor(makeUser(UserRole.admin));
        addTearDown(container.dispose);

        final navigated = <String>[];
        await tester.pumpWidget(
          hostWithContainer(
            container,
            SettingsHubScreen(onNavigate: navigated.add),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('settings_hub_screen')), findsOneWidget);
        // Unmarked user sees legal pending banner + amber Not Accepted pills
        expect(
          find.byKey(const Key('settings_legal_pending_banner')),
          findsOneWidget,
        );
        expect(find.text('Not Accepted'), findsNWidgets(2));

        // All 9 dedicated page links exist
        for (final id in const [
          'general',
          'printers',
          'cloud',
          'backups',
          'staff',
          'logs',
          'account',
          'privacy',
          'terms',
        ]) {
          expect(find.byKey(Key('settings_link_$id')), findsOneWidget);
        }

        // Tapping Printers opens separate /printers route
        await tester.tap(find.byKey(const Key('settings_link_printers')));
        await tester.pumpAndSettle();
        expect(navigated.last, AppRoutes.printers);

        // Search filters down to Privacy cleanly
        await tester.enterText(
          find.byKey(const Key('settings_search_input')),
          'privacy',
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('settings_link_privacy')), findsOneWidget);
        expect(find.byKey(const Key('settings_link_printers')), findsNothing);

        await tester.tap(find.byKey(const Key('settings_link_privacy')));
        await tester.pumpAndSettle();
        expect(navigated.last, AppRoutes.privacy);
        expect(find.byType(PgThemeToggleButton), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Waiter sees personal account + Privacy & Terms links only on mobile',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = createContainerFor(makeUser(UserRole.waiter));
        addTearDown(container.dispose);

        await tester.pumpWidget(
          hostWithContainer(container, const SettingsHubScreen()),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('settings_link_account')), findsOneWidget);
        expect(find.byKey(const Key('settings_link_privacy')), findsOneWidget);
        expect(find.byKey(const Key('settings_link_terms')), findsOneWidget);
        expect(find.byKey(const Key('settings_link_general')), findsNothing);
        expect(find.byKey(const Key('settings_link_staff')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Privacy Policy & Terms Acceptance Marking', () {
    testWidgets(
      'Unmarked user can review Privacy Policy, accept both policies, persist status, and clear pending banner',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = createContainerFor(makeUser(UserRole.waiter));
        addTearDown(container.dispose);

        await tester.pumpWidget(
          hostWithContainer(container, const PrivacyPolicyScreen()),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('privacy_policy_screen')), findsOneWidget);
        expect(find.byKey(const Key('legal_unmarked_notice')), findsOneWidget);

        // Scroll to acceptance card, check checkbox, accept both Privacy & Terms
        final checkbox = find.byKey(const Key('privacy_accept_checkbox'));
        await tester.ensureVisible(checkbox);
        await tester.tap(checkbox);
        await tester.pumpAndSettle();

        final acceptBoth = find.byKey(const Key('privacy_accept_both_btn'));
        await tester.ensureVisible(acceptBoth);
        await tester.tap(acceptBoth);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        final updatedUser = container.read(currentUserProvider);
        expect(updatedUser?.hasAcceptedPrivacy, isTrue);
        expect(updatedUser?.hasAcceptedTerms, isTrue);
        expect(updatedUser?.hasAcceptedAllLegal, isTrue);
        expect(find.text('Accepted & Verified'), findsOneWidget);
        expect(find.byKey(const Key('legal_unmarked_notice')), findsNothing);

        // Settings Hub now clears the pending banner & shows Accepted badges
        await tester.pumpWidget(
          hostWithContainer(container, const SettingsHubScreen()),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('settings_legal_pending_banner')),
          findsNothing,
        );
        expect(find.text('Accepted'), findsNWidgets(2));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'TermsConditionsScreen renders cleanly on phone and marks Terms accepted',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = createContainerFor(makeUser(UserRole.admin));
        addTearDown(container.dispose);

        await tester.pumpWidget(
          hostWithContainer(container, const TermsConditionsScreen()),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('terms_conditions_screen')),
          findsOneWidget,
        );
        final checkbox = find.byKey(const Key('terms_accept_checkbox'));
        await tester.ensureVisible(checkbox);
        await tester.tap(checkbox);
        await tester.pumpAndSettle();

        final acceptBtn = find.byKey(const Key('terms_accept_btn'));
        await tester.ensureVisible(acceptBtn);
        await tester.tap(acceptBtn);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(container.read(currentUserProvider)?.hasAcceptedTerms, isTrue);
        expect(container.read(currentUserProvider)?.hasAcceptedPrivacy, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Dedicated Printers, Cloud, Backups, Resto & Account Pages', () {
    testWidgets(
      'PrintersSetupScreen, CloudHubScreen, WebMenuBackupsScreen, UserProfileScreen & RestaurantProfileScreen render with zero overflow and no duplicate theme toggle',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = createContainerFor(makeUser(UserRole.admin));
        addTearDown(container.dispose);

        // 1. Dedicated Printers Setup page
        await tester.pumpWidget(
          hostWithContainer(container, const PrintersSetupScreen()),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('printers_setup_screen')), findsOneWidget);
        final mm58Card = find.byKey(const Key('printer_paper_mm58'));
        expect(mm58Card, findsOneWidget);
        expect(find.byType(PgThemeToggleButton), findsNothing);

        await tester.ensureVisible(mm58Card);
        await tester.pumpAndSettle();
        await tester.tap(mm58Card);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(
          container.read(restaurantConfigProvider).printerPaperSize,
          PrinterPaperSize.mm58,
        );

        // 2. Dedicated Cloud & Sync page (separated from Printers)
        await tester.pumpWidget(
          hostWithContainer(container, const CloudHubScreen()),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('cloud_hub_screen')), findsOneWidget);
        expect(
          find.byKey(const Key('cloud_goto_printers_link')),
          findsOneWidget,
        );
        expect(find.byType(PgThemeToggleButton), findsNothing);

        // 3. Redesigned Backups & Data Safety page
        await tester.pumpWidget(
          hostWithContainer(container, const WebMenuBackupsScreen()),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('backups_screen')), findsOneWidget);
        expect(find.byType(PgThemeToggleButton), findsNothing);

        // 4. Redesigned My Account page
        await tester.pumpWidget(
          hostWithContainer(container, const UserProfileScreen()),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('user_profile_screen')), findsOneWidget);
        expect(find.byKey(const Key('account_privacy_link')), findsOneWidget);
        expect(find.byKey(const Key('account_terms_link')), findsOneWidget);
        expect(find.byType(PgThemeToggleButton), findsNothing);

        // 5. Redesigned Restaurant & Billing page
        await tester.pumpWidget(
          hostWithContainer(container, const RestaurantProfileScreen()),
        );
        await tester.pumpAndSettle();
        expect(find.text('Restaurant Profile'), findsOneWidget);
        expect(find.byKey(const Key('profile_fssai_field')), findsOneWidget);
        expect(find.byKey(const Key('profile_bill_prefix_field')), findsOneWidget);
        expect(find.byType(PgThemeToggleButton), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'DirectBillHeader, AuditLogsHeader, and QrStudioHeader have no duplicate PgThemeToggleButton',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [jsonDatabaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    children: [
                      DirectBillHeader(
                        nextBillNumber: '101',
                        channel: DirectBillOrderChannel.takeaway,
                        heldCount: 0,
                        isBusy: false,
                        onChannelChanged: (_) {},
                        onOpenHeldBills: () {},
                      ),
                      AuditLogsHeader(
                        integrityStatus: AuditIntegrityStatus.verified,
                        integritySummary: null,
                        filteredCount: 0,
                        onVerifyIntegrity: () {},
                        onExportCsv: () {},
                      ),
                      QrStudioHeader(
                        isCloudOnline: true,
                        onPreviewWebMenu: () {},
                        onRegenerateAll: () {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(PgThemeToggleButton), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Apple Polish: Audit Pills, Notifications, Divider, Sync Persistence & Confirm Popups', () {
    testWidgets(
      'AuditFilterToolbar renders category pills compactly on one horizontal row (not stacked full-width)',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final searchCtrl = TextEditingController();
        final searchFocus = FocusNode();
        addTearDown(searchCtrl.dispose);
        addTearDown(searchFocus.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: PlateGridTheme.light(),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(20),
                child: AuditFilterToolbar(
                  availableWidth: 1240,
                  searchController: searchCtrl,
                  searchFocusNode: searchFocus,
                  activeCategory: AuditEventCategory.all,
                  activeDatePreset: AuditDatePreset.values.first,
                  activeUserId: null,
                  staffOptions: const [
                    AuditStaffOption(id: 'u-1', label: 'Kishan'),
                  ],
                  hasActiveFilters: false,
                  onSearchChanged: (_) {},
                  onCategorySelected: (_) {},
                  onDatePresetChanged: (_) {},
                  onUserChanged: (_) {},
                  onClearFilters: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final allRect = tester.getRect(find.byKey(const Key('logs_category_all')));
        final billingRect = tester.getRect(
          find.byKey(const Key('logs_category_billing')),
        );
        final securityRect = tester.getRect(
          find.byKey(const Key('logs_category_security')),
        );

        // All pills stay compact (< 140px wide) and aligned on the exact same row.
        expect(allRect.width, lessThan(140));
        expect(billingRect.width, lessThan(140));
        expect(securityRect.width, lessThan(140));
        expect((allRect.center.dy - billingRect.center.dy).abs(), lessThan(2.0));
        expect(
          (allRect.center.dy - securityRect.center.dy).abs(),
          lessThan(2.0),
        );
        expect(billingRect.left, greaterThan(allRect.right - 2));
        expect(tester.takeException(), isNull);
      },
    );

    test(
      'Cloud sync (setCurrentUser & applyFullSyncState) preserves local legal acceptance and local printer preferences',
      () async {
        final admin = makeUser(UserRole.admin);
        final repo = AppDataRepository(database: db, deviceId: 'test-dev');
        addTearDown(repo.dispose);
        repo.setCurrentUser(admin);

        // Accept Privacy & Terms locally.
        await repo.acceptLegalPolicy(privacy: true, terms: true);
        expect(repo.state.currentUser?.hasAcceptedAllLegal, isTrue);

        // Update local printer & receipt settings.
        await repo.updateLocalPrinterConfig(
          repo.state.config.copyWith(
            printerPaperSize: PrinterPaperSize.mm58,
            kotPrintCopies: 3,
            billPrintCopies: 2,
            printLogoOnReceipt: false,
            preferredPrinterName: 'Counter Thermal 58',
          ),
        );
        expect(repo.state.config.printerPaperSize, PrinterPaperSize.mm58);
        expect(repo.state.config.kotPrintCopies, 3);
        expect(repo.state.config.preferredPrinterName, 'Counter Thermal 58');

        // Simulate Cloud Live login / hydration sending a server user & config
        // that omits local legal timestamps and local printer fields.
        final serverUserWithoutLegal = UserAccount.fromJson({
          ...admin.toJson(),
          'acceptedPrivacyVersion': null,
          'acceptedPrivacyAt': null,
          'acceptedTermsVersion': null,
          'acceptedTermsAt': null,
        });
        repo.setCurrentUser(serverUserWithoutLegal);
        expect(repo.state.currentUser?.hasAcceptedPrivacy, isTrue);
        expect(repo.state.currentUser?.hasAcceptedTerms, isTrue);

        await repo.applyFullSyncState({
          'config': {
            'name': 'Gulmohar Bistro',
            'address': 'Main Rd',
            'phone': '9999999999',
            'gstEnabled': true,
            'gstRate': 5.0,
            'printerPaperSize': 'mm58',
            'updatedAt': DateTime.utc(2027, 1, 2).toIso8601String(),
          },
          'users': [serverUserWithoutLegal.toJson()],
        });

        // Both legal acceptance AND local printer settings survive cloud sync!
        expect(repo.state.currentUser?.hasAcceptedAllLegal, isTrue);
        expect(repo.state.config.kotPrintCopies, 3);
        expect(repo.state.config.billPrintCopies, 2);
        expect(repo.state.config.printLogoOnReceipt, isFalse);
        expect(repo.state.config.preferredPrinterName, 'Counter Thermal 58');
      },
    );

    testWidgets(
      'Desktop & Mobile headers show unified Notification Center, sidebar divider, and Apple confirmation dialogs',
      (tester) async {
        final admin = makeUser(UserRole.admin);
        final items = [
          PgNotificationItem(
            id: 'kot-ready-1',
            kind: PgNotificationKind.readyPickup,
            title: 'T02 Ready to Serve',
            subtitle: 'KOT-0014 · 2 dishes ready at pass',
            timestamp: DateTime.now(),
            actionLabel: 'Mark Served',
            onAction: () {},
          ),
        ];
        var cleared = false;

        // 1. Desktop: sidebar vertical divider, notification bell + popover, Apple confirm dialog.
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            theme: PlateGridTheme.light(),
            home: AdaptiveShell(
              currentRoute: AppRoutes.dashboard,
              navItems: const [
                PgNavItem(
                  route: AppRoutes.dashboard,
                  label: 'Dashboard',
                  icon: Icons.dashboard,
                ),
                PgNavItem(
                  route: AppRoutes.tables,
                  label: 'Tables',
                  icon: Icons.table_restaurant,
                ),
              ],
              currentUser: admin,
              restaurantName: 'Gulmohar Bistro',
              notificationItems: items,
              onClearNotifications: () => cleared = true,
              onNavigate: (_) {},
              onLogout: () {},
              onLockTerminal: () {},
              onToggleTheme: () {},
              child: const Center(child: Text('Body')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('sidebar_right_divider')), findsOneWidget);
        expect(
          find.byKey(const Key('header_notifications_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('header_notifications_badge')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('header_notifications_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('header_notifications_panel')),
          findsOneWidget,
        );
        expect(find.text('T02 Ready to Serve'), findsOneWidget);
        await tester.tap(find.byKey(const Key('notifications_clear_all_btn')));
        await tester.pumpAndSettle();
        expect(cleared, isTrue);

        // Tap Lock -> Apple confirmation dialog renders cleanly.
        await tester.tap(find.byKey(const Key('header_quick_lock_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('pg_apple_confirm_dialog')),
          findsOneWidget,
        );
        expect(find.text('Lock Terminal?'), findsOneWidget);
        await tester.tap(find.text('Stay Active'));
        await tester.pumpAndSettle();

        // 2. Phone: mobile notification bell opens bottom sheet with zero overflow.
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('mobile_header_notifications_btn')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('mobile_header_notifications_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('header_notifications_panel')),
          findsOneWidget,
        );
        expect(find.text('T02 Ready to Serve'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
