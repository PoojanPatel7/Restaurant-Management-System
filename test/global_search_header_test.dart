import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/navigation/app_router.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/search/search.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';
import 'package:plategrid_local/features/accounts/accounts.dart';
import 'package:plategrid_local/features/customer_qr/waiter_verification_screen.dart';

UserAccount _makeAdmin() {
  final now = DateTime.utc(2027, 1, 1);
  return UserAccount(
    id: 'u-admin',
    username: 'admin',
    displayName: 'Owner Admin',
    role: UserRole.admin,
    pinSalt: 's',
    pinHash: 'h',
    passwordSalt: 's',
    passwordHash: 'h',
    permissions: UserPermissions.defaultsForRole(UserRole.admin),
    createdAt: now,
    updatedAt: now,
  );
}

UserAccount _makeWaiter() {
  final now = DateTime.utc(2027, 1, 1);
  return UserAccount(
    id: 'u-waiter',
    username: 'waiter',
    displayName: 'Priya Nair',
    role: UserRole.waiter,
    pinSalt: 's',
    pinHash: 'h',
    passwordSalt: 's',
    passwordHash: 'h',
    permissions: UserPermissions.defaultsForRole(UserRole.waiter),
    createdAt: now,
    updatedAt: now,
  );
}

List<PgSearchNavTarget> _sampleNavTargets() => const [
  PgSearchNavTarget(
    route: AppRoutes.dashboard,
    label: 'Dashboard',
    icon: LucideIcons.layoutDashboard,
    isPrimary: true,
  ),
  PgSearchNavTarget(
    route: AppRoutes.tables,
    label: 'Tables',
    icon: LucideIcons.grid,
    isPrimary: true,
  ),
  PgSearchNavTarget(
    route: AppRoutes.kds,
    label: 'Kitchen KDS',
    icon: LucideIcons.chefHat,
    isPrimary: true,
  ),
  PgSearchNavTarget(
    route: AppRoutes.directBill,
    label: 'Direct Bill',
    icon: LucideIcons.receipt,
    shortcutHint: 'F2',
    isPrimary: true,
  ),
  PgSearchNavTarget(
    route: AppRoutes.menu,
    label: 'Menu',
    icon: LucideIcons.utensils,
  ),
  PgSearchNavTarget(
    route: AppRoutes.bills,
    label: 'Bills',
    icon: LucideIcons.fileText,
  ),
];

PgGlobalSearchIndex _buildRichIndex({UserAccount? user}) {
  final activeUser = user ?? _makeAdmin();
  final now = DateTime.utc(2027, 1, 1, 10, 0);
  final categories = const [
    MenuCategory(id: 'c1', name: 'Tandoor Starters'),
    MenuCategory(id: 'c2', name: 'Biryani & Rice'),
  ];
  final items = const [
    MenuItem(
      id: 'm1',
      categoryId: 'c1',
      name: 'Paneer Tikka',
      description: 'Chargrilled cottage cheese with smoky spices',
      price: 280,
      isBestSeller: true,
    ),
    MenuItem(
      id: 'm2',
      categoryId: 'c2',
      name: 'Hyderabadi Biryani',
      description: 'Aromatic basmati dum biryani with saffron',
      price: 360,
      dietaryType: DietaryType.nonVeg,
    ),
    MenuItem(
      id: 'm3',
      categoryId: 'c1',
      name: 'Butter Masala Dosa',
      description: 'Crispy crepe with spiced potato filling',
      price: 180,
    ),
  ];
  final tables = [
    TableModel(
      id: 't1',
      code: 'T1',
      name: 'Window Booth',
      zone: 'Main Hall',
      status: TableStatus.activeSession,
      updatedAt: now,
    ),
    TableModel(
      id: 't4',
      code: 'T4',
      name: 'Garden Patio',
      zone: 'Terrace',
      status: TableStatus.free,
      updatedAt: now,
    ),
  ];
  final kots = [
    KotOrder(
      id: 'k1',
      kotNumber: 'KOT-0042',
      tableId: 't1',
      tableCode: 'T1',
      status: KotStatus.preparing,
      items: const [
        OrderLineItem(
          menuItemId: 'm1',
          name: 'Paneer Tikka',
          qty: 2,
          unitPrice: 280,
        ),
      ],
      createdByUserId: 'u-waiter',
      createdByName: 'Priya Nair',
      createdAt: now,
      updatedAt: now,
    ),
  ];
  final bills = [
    BillModel(
      id: 'b1',
      billNumber: 'INV-2027-0109',
      tableCode: 'T4',
      customerName: 'Aarav Sharma',
      customerPhone: '9876543210',
      items: const [
        OrderLineItem(
          menuItemId: 'm2',
          name: 'Hyderabadi Biryani',
          qty: 1,
          unitPrice: 360,
        ),
      ],
      subtotal: 360,
      grandTotal: 378,
      paymentMode: PaymentMode.upi,
      createdByUserId: 'u-admin',
      createdByName: 'Owner Admin',
      createdAt: now,
    ),
  ];
  final expenses = [
    ExpenseItem(
      id: 'e1',
      title: 'Fresh Vegetables Wholesale',
      category: 'Kitchen Supplies',
      amount: 4200,
      date: now,
      createdByUserId: 'u-admin',
      createdAt: now,
    ),
  ];
  final logs = [
    AuditLog(
      id: 'l1',
      timestamp: now,
      category: AuditCategory.billing,
      action: 'BILL_SETTLED',
      message: 'Settled invoice INV-2027-0109 via UPI',
      userName: 'Owner Admin',
    ),
  ];

  return PgGlobalSearchIndex.build(
    navTargets: _sampleNavTargets()
        .where((n) => canAccessRoute(activeUser, n.route))
        .toList(),
    canAccessRoute: (route) => canAccessRoute(activeUser, route),
    menuCategories: categories,
    menuItems: items,
    tables: tables,
    kots: kots,
    bills: bills,
    accounts: [_makeAdmin(), _makeWaiter()],
    expenses: expenses,
    logs: logs,
  );
}

void main() {
  group('PgGlobalSearchIndex engine', () {
    test('returns live per-letter suggestions, inline completions, and matches across all modules', () {
      final index = _buildRichIndex();

      // Zero-state returns quick jump pages + live highlighted items.
      final empty = index.search('');
      expect(empty.hits, isNotEmpty);

      // Single-letter typing immediately suggests matching items.
      final p1 = index.search('p');
      expect(p1.hits.any((h) => h.document.title == 'Paneer Tikka'), isTrue);

      // Prefix typing gives inline ghost completion.
      final pan = index.search('Pan');
      expect(pan.hits.first.document.title, 'Paneer Tikka');
      expect(pan.inlineCompletion, 'eer Tikka');

      // Searches bills by customer name or invoice number.
      final bill = index.search('Aarav');
      expect(bill.hits.first.document.category, PgSearchCategory.bill);
      expect(bill.hits.first.document.title, contains('INV-2027-0109'));

      // Searches KOTs by ticket number.
      final kot = index.search('KOT-0042');
      expect(kot.hits.first.document.category, PgSearchCategory.kot);

      // Searches tables by code or zone.
      final tbl = index.search('Terrace');
      expect(tbl.hits.first.document.category, PgSearchCategory.table);
      expect(tbl.hits.first.document.title, contains('T4'));

      // Searches staff & expenses.
      expect(
        index.search('Priya').hits.any((h) => h.document.category == PgSearchCategory.staff),
        isTrue,
      );
      expect(
        index.search('Wholesale').hits.any((h) => h.document.category == PgSearchCategory.expense),
        isTrue,
      );
    });

    test('rescues spelling mistakes & typos via Damerau-Levenshtein + phonetic skeleton', () {
      final index = _buildRichIndex();

      for (final typo in const ['paner', 'panner', 'pneer', 'panere']) {
        final res = index.search(typo);
        expect(
          res.hits.any((h) => h.document.title == 'Paneer Tikka'),
          isTrue,
          reason: 'Typo "$typo" should rescue Paneer Tikka',
        );
      }

      final biryaniTypo = index.search('biriyni');
      expect(
        biryaniTypo.hits.any((h) => h.document.title == 'Hyderabadi Biryani'),
        isTrue,
      );

      final kitchenTypo = index.search('kitchan');
      expect(
        kitchenTypo.hits.any((h) => h.document.route == AppRoutes.kds),
        isTrue,
      );

      final dashTypo = index.search('dasbord');
      expect(
        dashTypo.hits.any((h) => h.document.route == AppRoutes.dashboard),
        isTrue,
      );

      final tableTypo = index.search('tbal 4');
      expect(
        tableTypo.hits.any((h) => h.document.title.contains('T4')),
        isTrue,
      );
    });

    test('enforces RBAC so Waiter cannot see Admin-only staff, bills, expenses, or logs', () {
      final waiterIndex = _buildRichIndex(user: _makeWaiter());
      expect(
        waiterIndex.search('Owner Admin').hits.where((h) => h.document.category == PgSearchCategory.staff),
        isEmpty,
      );
      expect(
        waiterIndex.search('Wholesale').hits.where((h) => h.document.category == PgSearchCategory.expense),
        isEmpty,
      );
      expect(
        waiterIndex.search('INV-2027-0109').hits.where((h) => h.document.category == PgSearchCategory.bill),
        isEmpty,
      );
      // Waiter CAN search tables and menu items.
      expect(
        waiterIndex.search('Paneer').hits.any((h) => h.document.title == 'Paneer Tikka'),
        isTrue,
      );
    });

    test('handles big datasets (3000+ bills & dishes) with O(1) cache hit and fast fuzzy search', () {
      final now = DateTime.utc(2027, 1, 1);
      final bigItems = List<MenuItem>.generate(
        500,
        (i) => MenuItem(
          id: 'item_$i',
          categoryId: 'c1',
          name: i == 342 ? 'Smoked Paneer Tikka Special' : 'House Dish Number $i',
          price: 150 + (i % 200).toDouble(),
        ),
      );
      final bigBills = List<BillModel>.generate(
        3000,
        (i) => BillModel(
          id: 'bill_$i',
          billNumber: 'INV-${10000 + i}',
          customerName: i == 2990 ? 'Rohan Kulkarni' : 'Guest $i',
          items: const [],
          subtotal: 500,
          grandTotal: 525,
          createdByUserId: 'u-admin',
          createdByName: 'Admin',
          createdAt: now.add(Duration(minutes: i)),
        ),
      );

      final cache = PgGlobalSearchIndexCache();
      final idx1 = cache.getOrBuild(
        userId: 'u-admin',
        currencySymbol: '₹',
        navTargets: _sampleNavTargets(),
        canAccessRoute: (_) => true,
        menuCategories: const [MenuCategory(id: 'c1', name: 'Main')],
        menuItems: bigItems,
        tables: const [],
        sessions: const [],
        kots: const [],
        bills: bigBills,
        accounts: const [],
        expenses: const [],
        logs: const [],
      );
      final idx2 = cache.getOrBuild(
        userId: 'u-admin',
        currencySymbol: '₹',
        navTargets: _sampleNavTargets(),
        canAccessRoute: (_) => true,
        menuCategories: const [MenuCategory(id: 'c1', name: 'Main')],
        menuItems: bigItems,
        tables: const [],
        sessions: const [],
        kots: const [],
        bills: bigBills,
        accounts: const [],
        expenses: const [],
        logs: const [],
      );
      expect(identical(idx1, idx2), isTrue);

      final res = idx1.search('paner tika');
      expect(
        res.hits.any((h) => h.document.title == 'Smoked Paneer Tikka Special'),
        isTrue,
      );
      expect(res.elapsedMicros, lessThan(80000)); // < 80ms even in unoptimized VM test

      final billRes = idx1.search('Rohan Kulkrni');
      expect(
        billRes.hits.any((h) => h.document.title.contains('Rohan Kulkarni')),
        isTrue,
      );
    });
  });

  group('AdaptiveShell Spotlight Search & Scroll-Morphing Floating Header', () {
    Widget buildTestShell({
      required List<String> navigated,
      required PgGlobalSearchIndex searchIndex,
      VoidCallback? onDirectBill,
      VoidCallback? onQuickTables,
      VoidCallback? onQuickKds,
      VoidCallback? onLockTerminal,
      VoidCallback? onLogout,
      String restaurantName = 'Spice Garden Bistro',
    }) {
      const navItems = <PgNavItem>[
        PgNavItem(
          route: AppRoutes.dashboard,
          label: 'Dashboard',
          icon: LucideIcons.layoutDashboard,
          isPrimary: true,
        ),
        PgNavItem(
          route: AppRoutes.tables,
          label: 'Tables',
          icon: LucideIcons.grid,
          isPrimary: true,
        ),
        PgNavItem(
          route: AppRoutes.kds,
          label: 'Kitchen KDS',
          icon: LucideIcons.chefHat,
          isPrimary: true,
        ),
        PgNavItem(
          route: AppRoutes.directBill,
          label: 'Direct Bill',
          icon: LucideIcons.receipt,
          isPrimary: true,
          shortcutHint: 'F2',
        ),
        PgNavItem(
          route: AppRoutes.menu,
          label: 'Menu',
          icon: LucideIcons.utensils,
        ),
      ];

      return MaterialApp(
        theme: PlateGridTheme.light(),
        darkTheme: PlateGridTheme.dark(),
        themeMode: ThemeMode.dark,
        home: AdaptiveShell(
          currentRoute: AppRoutes.dashboard,
          navItems: navItems,
          currentUser: _makeAdmin(),
          cloudStatus: const CloudSyncStatus(
            mode: AppMode.cloudOnline,
            isOnline: true,
            isPaired: true,
            cloudApiBaseUrl: 'https://api.plategrid.in',
          ),
          onNavigate: navigated.add,
          onLogout: onLogout ?? () {},
          onLockTerminal: onLockTerminal ?? () {},
          onToggleTheme: () {},
          restaurantName: restaurantName,
          onDirectBillShortcut: onDirectBill ?? () => navigated.add(AppRoutes.directBill),
          activeTablesCount: 3,
          totalTablesCount: 8,
          activeKotsCount: 2,
          onQuickTablesTap: onQuickTables ?? () => navigated.add(AppRoutes.tables),
          onQuickKdsTap: onQuickKds ?? () => navigated.add(AppRoutes.kds),
          onProfileTap: () => navigated.add(AppRoutes.userProfile),
          onRestaurantProfileTap: () => navigated.add(AppRoutes.profile),
          searchIndex: searchIndex,
          child: ListView.builder(
            key: const Key('test_scroll_list'),
            itemCount: 40,
            itemBuilder: (_, i) => ListTile(title: Text('Row $i')),
          ),
        ),
      );
    }

    testWidgets(
      'Desktop: live typo-tolerant Spotlight overlay, quick header actions, and full-to-floating header scroll morph',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final navigated = <String>[];
        final index = _buildRichIndex();

        await tester.pumpWidget(
          buildTestShell(navigated: navigated, searchIndex: index),
        );
        await tester.pumpAndSettle();

        // Quick header controls + User Profile pill present in PC header;
        // Sidebar footer omits Cloud/Theme/Profile duplication.
        expect(find.byKey(const Key('global_search_input')), findsOneWidget);
        expect(find.byKey(const Key('header_quick_bill_btn')), findsOneWidget);
        expect(find.byKey(const Key('header_quick_tables_btn')), findsOneWidget);
        expect(find.byKey(const Key('header_quick_kds_btn')), findsOneWidget);
        expect(find.byKey(const Key('header_quick_lock_btn')), findsOneWidget);
        expect(find.byKey(const Key('header_user_profile_btn')), findsOneWidget);
        expect(find.byKey(const Key('shell_theme_toggle_btn')), findsOneWidget);
        expect(find.byKey(const Key('shell_theme_mode_selector')), findsNothing);

        // Clicking Profile pill navigates to new Profile & Settings page.
        await tester.tap(find.byKey(const Key('header_user_profile_btn')));
        await tester.pumpAndSettle();
        expect(navigated.last, AppRoutes.userProfile);

        // Collapse sidebar & hover a compact rail icon -> displays ONLY that link's flyout pill!
        await tester.tap(find.byKey(const Key('sidebar_collapse_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('desktop_rail_compact')), findsOneWidget);

        final hoverGesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await hoverGesture.addPointer(location: Offset.zero);
        addTearDown(hoverGesture.removePointer);
        await hoverGesture.moveTo(
          tester.getCenter(find.byKey(const ValueKey('compact_rail_item_/tables'))),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('compact_rail_flyout_/tables')),
          findsOneWidget,
        );
        final flyoutSize = tester.getSize(
          find.byKey(const ValueKey('compact_rail_flyout_/tables')),
        );
        expect(
          flyoutSize.width,
          lessThan(260),
          reason:
              'Collapsed rail water-drop flyout must stay compact, never stretch full screen',
        );
        expect(
          find.byKey(const ValueKey('compact_rail_flyout_/kds')),
          findsNothing,
        );
        await hoverGesture.moveTo(const Offset(900, 500));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('sidebar_expand_btn')));
        await tester.pumpAndSettle();

        // At scroll top: full edge-to-edge header (no floating glass BackdropFilter in header).
        expect(
          find.descendant(
            of: find.byKey(const Key('shell_desktop_header_surface')),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );

        // Scroll page down -> header smoothly morphs into detached floating glass elements!
        await tester.drag(
          find.byKey(const Key('test_scroll_list')),
          const Offset(0, -280),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const Key('shell_desktop_header_surface')),
            matching: find.byType(BackdropFilter),
          ),
          findsWidgets,
        );

        // Quick Bill button navigates cleanly.
        await tester.tap(find.byKey(const Key('header_quick_bill_btn')));
        await tester.pumpAndSettle();
        expect(navigated.last, AppRoutes.directBill);

        // Type misspelled dish "paner" in global Spotlight search bar -> live suggestion appears!
        await tester.tap(find.byKey(const Key('global_search_input')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('global_search_input')),
          'paner',
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('global_search_dropdown')), findsOneWidget);
        expect(find.textContaining('Smart match'), findsOneWidget);

        // Press Enter to jump directly to Menu via top suggestion.
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(navigated.last, AppRoutes.menu);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Phone (390x844 & 320x568): scroll-morphing floating search header opens Spotlight sheet with zero AppBar and zero overflow',
      (tester) async {
        for (final size in const [Size(390, 844), Size(320, 568)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          final navigated = <String>[];
          final index = _buildRichIndex();

          await tester.pumpWidget(
            buildTestShell(navigated: navigated, searchIndex: index),
          );
          await tester.pumpAndSettle();

          expect(find.byType(AppBar), findsNothing);
          expect(
            find.byKey(const Key('mobile_header_profile_btn')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('mobile_shell_theme_toggle_btn')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('mobile_global_search_trigger')),
            findsOneWidget,
          );
          // Profile & Dark Mode buttons sit at top-left; Search button sits at top-right.
          final profileX = tester
              .getCenter(find.byKey(const Key('mobile_header_profile_btn')))
              .dx;
          final themeX = tester
              .getCenter(find.byKey(const Key('mobile_shell_theme_toggle_btn')))
              .dx;
          final searchX = tester
              .getCenter(find.byKey(const Key('mobile_global_search_trigger')))
              .dx;
          expect(profileX, lessThan(themeX));
          expect(themeX, lessThan(size.width * 0.45));
          expect(searchX, greaterThan(size.width * 0.75));
          expect(tester.takeException(), isNull, reason: 'No overflow at $size');

          // Scroll down -> mobile header detaches into floating frosted capsule.
          await tester.drag(
            find.byKey(const Key('test_scroll_list')),
            const Offset(0, -240),
          );
          await tester.pumpAndSettle();
          expect(
            find.ancestor(
              of: find.byKey(const Key('shell_mobile_header_surface')),
              matching: find.byType(BackdropFilter),
            ),
            findsOneWidget,
          );

          // Tap search pill -> Spotlight modal sheet opens with typo-tolerant suggestions.
          await tester.tap(find.byKey(const Key('mobile_global_search_trigger')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('mobile_global_search_sheet')),
            findsOneWidget,
          );

          await tester.enterText(
            find.byKey(const Key('mobile_global_search_input')),
            'biriyni',
          );
          await tester.pumpAndSettle();
          await tester.testTextInput.receiveAction(TextInputAction.search);
          await tester.pumpAndSettle();

          expect(navigated.last, AppRoutes.menu);
          expect(tester.takeException(), isNull);
        }
        tester.view.reset();
      },
    );

    testWidgets(
      'Phone floating bottom dock follows Dashboard · Tables · Scan QR · Bills · More order',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final admin = _makeAdmin();
        final fullNavItems = buildPlateGridNavItems(
          PlateGridState(
            config: RestaurantConfig(
              name: 'Dawat OS',
              address: 'Main Rd',
              phone: '9999999999',
              updatedAt: DateTime.utc(2027, 1, 1),
            ),
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: PlateGridTheme.light(),
            darkTheme: PlateGridTheme.dark(),
            themeMode: ThemeMode.dark,
            home: AdaptiveShell(
              currentRoute: AppRoutes.dashboard,
              navItems: fullNavItems,
              currentUser: admin,
              onNavigate: (_) {},
              onLogout: () {},
              child: const Center(child: Text('Body')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final dashX = tester.getCenter(find.byKey(const ValueKey('shell_tab_/dashboard'))).dx;
        final tablesX = tester.getCenter(find.byKey(const ValueKey('shell_tab_/tables'))).dx;
        final scanX = tester.getCenter(find.byKey(const ValueKey('shell_tab_/waiter/verify'))).dx;
        final billsX = tester.getCenter(find.byKey(const ValueKey('shell_tab_/bills'))).dx;
        final moreX = tester.getCenter(find.byKey(const ValueKey('shell_tab_more'))).dx;

        expect(dashX, lessThan(tablesX));
        expect(tablesX, lessThan(scanX));
        expect(scanX, lessThan(billsX));
        expect(billsX, lessThan(moreX));
        expect(find.text('Scan QR'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'UserProfileScreen renders identity, theme mode selector, permissions, and session controls',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        late Directory tempDir;
        late JsonDatabase db;
        await tester.runAsync(() async {
          tempDir = await Directory.systemTemp.createTemp(
            'plategrid_user_profile_',
          );
          db = JsonDatabase(rootDirectory: tempDir);
          await db.init();
        });
        addTearDown(() async {
          await tester.runAsync(() async {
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
        });

        final admin = _makeAdmin();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              jsonDatabaseProvider.overrideWithValue(db),
              appDataProvider.overrideWith((ref) {
                final repo = AppDataRepository(
                  database: db,
                  deviceId: 'test-dev',
                );
                repo.setCurrentUser(admin);
                return repo;
              }),
            ],
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              darkTheme: PlateGridTheme.dark(),
              themeMode: ThemeMode.dark,
              home: const Scaffold(body: UserProfileScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Owner Admin'), findsWidgets);
        // Duplicate theme controls removed from UserProfileScreen (header owns Dark/Light mode).
        expect(find.text('Appearance & Theme'), findsNothing);
        expect(find.byKey(const Key('profile_theme_mode_selector')), findsNothing);
        expect(find.byKey(const Key('profile_display_name_field')), findsOneWidget);
        expect(find.byKey(const Key('profile_lock_terminal_btn')), findsOneWidget);
        expect(find.byKey(const Key('profile_sign_out_btn')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Desktop: profile hover dropdown shows actions, confirms Lock Terminal & Sign Out, and sidebar displays transparent logo + bottom restaurant profile link',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final navigated = <String>[];
        var lockCount = 0;
        var logoutCount = 0;

        await tester.pumpWidget(
          buildTestShell(
            navigated: navigated,
            searchIndex: _buildRichIndex(),
            restaurantName: 'Royal Courtyard Kitchen',
            onLockTerminal: () => lockCount++,
            onLogout: () => logoutCount++,
          ),
        );
        await tester.pumpAndSettle();

        // Sidebar top shows transparent theme-adaptive Dawatos logo and
        // bottom shows clickable Restaurant Name opening Resto Profile.
        // Dashboard page header shows the Restaurant Name (not "Dashboard").
        expect(find.byKey(const Key('sidebar_brand_logo')), findsOneWidget);
        expect(
          find.byKey(const Key('sidebar_restaurant_profile_btn')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('shell_desktop_header_surface')),
            matching: find.text('Royal Courtyard Kitchen'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('shell_desktop_header_surface')),
            matching: find.text('Dashboard'),
          ),
          findsNothing,
        );
        expect(find.text('Royal Courtyard Kitchen'), findsWidgets);
        await tester.tap(find.byKey(const Key('sidebar_restaurant_profile_btn')));
        await tester.pumpAndSettle();
        expect(navigated.last, AppRoutes.profile);

        // Hover over PC header Profile pill -> dropdown opens with menu actions.
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);
        await mouse.moveTo(
          tester.getCenter(find.byKey(const Key('header_user_profile_btn'))),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('header_profile_dropdown')), findsOneWidget);
        expect(find.byKey(const Key('profile_menu_my_profile_btn')), findsOneWidget);
        expect(find.byKey(const Key('profile_menu_resto_profile_btn')), findsOneWidget);
        expect(find.byKey(const Key('profile_menu_lock_btn')), findsOneWidget);
        expect(find.byKey(const Key('profile_menu_logout_btn')), findsOneWidget);

        // Clicking Lock Terminal asks confirmation: Cancel preserves session.
        await tester.tap(find.byKey(const Key('profile_menu_lock_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Lock Terminal?'), findsOneWidget);
        await tester.tap(find.text('Stay Active'));
        await tester.pumpAndSettle();
        expect(lockCount, 0);

        // Confirming Lock Terminal executes callback.
        await tester.tap(find.byKey(const Key('header_quick_lock_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Lock Terminal?'), findsOneWidget);
        await tester.tap(find.text('Lock Terminal'));
        await tester.pumpAndSettle();
        expect(lockCount, 1);

        // Hover profile again -> Sign Out asks confirmation before executing.
        await mouse.moveTo(Offset.zero);
        await tester.pumpAndSettle();
        await mouse.moveTo(
          tester.getCenter(find.byKey(const Key('header_user_profile_btn'))),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('profile_menu_logout_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pg_apple_confirm_dialog')), findsOneWidget);
        expect(find.text('Sign Out of Dawatos?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(logoutCount, 0);

        await mouse.moveTo(Offset.zero);
        await tester.pumpAndSettle();
        await mouse.moveTo(
          tester.getCenter(find.byKey(const Key('header_user_profile_btn'))),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('profile_menu_logout_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sign Out'));
        await tester.pumpAndSettle();
        expect(logoutCount, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Desktop sidebar highlights ONLY Scan & Order on /waiter/verify (not Waiter POS) and omits duplicate Resto Profile in scroll list',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final admin = _makeAdmin();
        final fullNavItems = buildPlateGridNavItems(
          PlateGridState(
            config: RestaurantConfig(
              name: 'Gulmohar Bistro',
              address: 'Main Rd',
              phone: '9999999999',
              updatedAt: DateTime.utc(2027, 1, 1),
            ),
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: PlateGridTheme.light(),
            home: AdaptiveShell(
              currentRoute: AppRoutes.waiterVerify,
              navItems: fullNavItems,
              currentUser: admin,
              restaurantName: 'Gulmohar Bistro',
              onNavigate: (_) {},
              onLogout: () {},
              onRestaurantProfileTap: () {},
              child: const Center(child: Text('Body')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Non-dashboard page header shows "Resto Name - Page Name".
        expect(
          find.descendant(
            of: find.byKey(const Key('shell_desktop_header_surface')),
            matching: find.text('Gulmohar Bistro - Scan & Order'),
          ),
          findsOneWidget,
        );

        // Only Scan & Order should have Apple System Blue active tint (matching collapsed rail); Waiter POS must be transparent.
        final tokens = tester.element(find.byType(AdaptiveShell)).pgTokens;
        final accent = tokens.primary;
        final expectedActiveBg = accent.withValues(
          alpha: tokens.isDark ? 0.20 : 0.13,
        );
        final scanTileContainer = tester
            .widgetList<AnimatedContainer>(
              find.ancestor(
                of: find.text('Scan & Order').first,
                matching: find.byType(AnimatedContainer),
              ),
            )
            .first;
        final waiterTileContainer = tester
            .widgetList<AnimatedContainer>(
              find.ancestor(
                of: find.text('Waiter POS').first,
                matching: find.byType(AnimatedContainer),
              ),
            )
            .first;
        expect(
          (scanTileContainer.decoration as BoxDecoration?)?.color,
          expectedActiveBg,
        );
        expect(
          (waiterTileContainer.decoration as BoxDecoration?)?.color,
          Colors.transparent,
        );

        // Hovering a full-view sidebar tile applies the matching Agave liquid hover tint cleanly.
        final hover = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await hover.addPointer(location: Offset.zero);
        addTearDown(hover.removePointer);
        await hover.moveTo(
          tester.getCenter(find.byKey(const ValueKey('sidebar_tile_/waiter'))),
        );
        await tester.pumpAndSettle();
        final hoveredWaiterContainer = tester
            .widgetList<AnimatedContainer>(
              find.ancestor(
                of: find.text('Waiter POS').first,
                matching: find.byType(AnimatedContainer),
              ),
            )
            .first;
        expect(
          (hoveredWaiterContainer.decoration as BoxDecoration?)?.color,
          accent.withValues(alpha: tokens.isDark ? 0.14 : 0.09),
        );
        await hover.moveTo(const Offset(900, 500));
        await tester.pumpAndSettle();

        // Bottom restaurant card exists and Resto Profile is NOT duplicated inside ListView.
        expect(
          find.byKey(const Key('sidebar_restaurant_profile_btn')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(ListView),
            matching: find.text('Resto Profile'),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'QR Scan page opens in two-option full-page hub (Scan QR & Take Direct Order -> Select Table -> Start Order) and toggles full-screen camera cleanly (Desktop & Phone)',
      (tester) async {
        late Directory tempDir;
        late JsonDatabase db;
        await tester.runAsync(() async {
          tempDir = await Directory.systemTemp.createTemp(
            'plategrid_qr_fullscreen_',
          );
          db = JsonDatabase(rootDirectory: tempDir);
          await db.init();
        });
        addTearDown(() async {
          await tester.runAsync(() async {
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
        });

        final container = ProviderContainer(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        final waiter = db.accounts.firstWhere((a) => a.role == UserRole.waiter);
        container.read(appDataProvider.notifier).setCurrentUser(waiter);

        for (final vp in const [Size(1440, 900), Size(360, 740)]) {
          tester.view.physicalSize = vp;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                key: ValueKey(vp),
                theme: PlateGridTheme.dark(),
                builder: (_, inner) =>
                    PgToastScope(child: inner ?? const SizedBox.shrink()),
                home: WaiterVerificationScreen(
                  key: ValueKey(vp),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // 1. First full-page view presents 2 main options: Scan QR & Take Direct Order.
          expect(
            find.byKey(const ValueKey('qr_choose_stage')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('qr_option_scan_qr')), findsOneWidget);
          expect(
            find.byKey(const Key('qr_option_direct_order')),
            findsOneWidget,
          );
          expect(container.read(qrScannerFullscreenProvider), isFalse);
          expect(tester.takeException(), isNull, reason: 'No overflow at $vp');

          // 2. Tap Take Direct Order -> Step 1: Select Table -> Step 2: Start Order.
          await tester.ensureVisible(
            find.byKey(const Key('qr_option_direct_order')),
          );
          await tester.tap(find.byKey(const Key('qr_option_direct_order')));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey('qr_direct_order_stage')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('waiter_manual_table_card')),
            findsOneWidget,
          );
          await tester.tap(find.byKey(const ValueKey('waiter_table_tile_T01')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('waiter_selected_table_banner')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('waiter_start_table_order_btn')),
            findsOneWidget,
          );

          // Back returns cleanly to the two-option hub.
          await tester.tap(find.byKey(const Key('qr_back_to_options_btn')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('qr_choose_stage')),
            findsOneWidget,
          );

          // 3. Tap Scan QR -> launches full-screen camera mode cleanly.
          await tester.ensureVisible(
            find.byKey(const Key('qr_option_scan_qr')),
          );
          await tester.tap(find.byKey(const Key('qr_option_scan_qr')));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey('qr_fullscreen_camera_view')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('qr_close_camera_btn')), findsOneWidget);
          expect(container.read(qrScannerFullscreenProvider), isTrue);

          // Close Camera exits fullscreen back to the two-option hub.
          await tester.tap(find.byKey(const Key('qr_close_camera_btn')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('qr_choose_stage')),
            findsOneWidget,
          );
          expect(container.read(qrScannerFullscreenProvider), isFalse);

          // Re-open camera and scan T01 -> closes camera & selects T01 in Direct Order!
          await tester.tap(find.byKey(const Key('qr_option_scan_qr')));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const Key('qr_fullscreen_input_field')),
            'T01',
          );
          await tester.testTextInput.receiveAction(TextInputAction.go);
          await tester.pumpAndSettle();

          expect(container.read(qrScannerFullscreenProvider), isFalse);
          expect(
            find.byKey(const Key('waiter_selected_table_banner')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
        tester.view.reset();
      },
    );
  });
}
