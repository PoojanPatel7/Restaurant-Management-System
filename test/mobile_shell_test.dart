import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';

UserAccount _admin() => UserAccount(
  id: 'u1',
  username: 'admin',
  displayName: 'Asha Patel',
  role: UserRole.admin,
  pinSalt: '',
  pinHash: '',
  passwordSalt: '',
  passwordHash: '',
  permissions: const UserPermissions(),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

const _items = <PgNavItem>[
  PgNavItem(
    route: '/dashboard',
    label: 'Dashboard',
    icon: LucideIcons.layoutDashboard,
    isPrimary: true,
  ),
  PgNavItem(
    route: '/tables',
    label: 'Tables',
    icon: LucideIcons.grid,
    isPrimary: true,
  ),
  PgNavItem(
    route: '/waiter',
    label: 'Waiter POS',
    icon: LucideIcons.clipboardList,
    isPrimary: true,
    badgeCount: 3,
  ),
  PgNavItem(
    route: '/kds',
    label: 'Kitchen KDS',
    icon: LucideIcons.chefHat,
    isPrimary: true,
  ),
  PgNavItem(
    route: '/direct-bill',
    label: 'Direct Bill',
    icon: LucideIcons.receipt,
    isPrimary: true,
  ),
  PgNavItem(route: '/bills', label: 'Bills', icon: LucideIcons.fileText),
  PgNavItem(route: '/menu', label: 'Menu', icon: LucideIcons.utensils),
  PgNavItem(route: '/cloud', label: 'Cloud Sync', icon: LucideIcons.wifi),
];

Widget _host({
  required String route,
  required List<String> navigated,
  bool locked = false,
  ThemeMode mode = ThemeMode.light,
}) {
  return MaterialApp(
    theme: PlateGridTheme.light(),
    darkTheme: PlateGridTheme.dark(),
    themeMode: mode,
    home: AdaptiveShell(
      currentRoute: route,
      navItems: _items,
      currentUser: _admin(),
      cloudStatus: const CloudSyncStatus(
        mode: AppMode.cloudOnline,
        isOnline: true,
        isPaired: true,
        cloudApiBaseUrl: 'https://api.plategrid.in',
        restaurantSlug: 'bistro',
        restaurantName: 'Test Bistro',
      ),
      restaurantName: 'Test Bistro',
      themeMode: mode,
      onSelectThemeMode: (_) {},
      onNavigate: navigated.add,
      onLogout: () {},
      onLockTerminal: locked ? () {} : () {},
      child: const Center(child: Text('PAGE BODY')),
    ),
  );
}

void main() {
  group('Header-less mobile shell', () {
    testWidgets('phone: no app bar, floating dock, More sheet navigates', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final nav = <String>[];
      await tester.pumpWidget(_host(route: '/dashboard', navigated: nav));
      await tester.pumpAndSettle();

      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(Drawer), findsNothing);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('PAGE BODY'), findsOneWidget);

      // 4 primary tabs + More.
      for (final r in ['/dashboard', '/tables', '/waiter', '/kds']) {
        expect(find.byKey(ValueKey('shell_tab_$r')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('shell_tab_/direct-bill')), findsNothing);
      expect(find.byKey(const ValueKey('shell_tab_more')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('shell_tab_/tables')));
      await tester.pump();
      expect(nav, ['/tables']);

      // More sheet.
      await tester.tap(find.byKey(const ValueKey('shell_tab_more')));
      await tester.pumpAndSettle();
      expect(find.text('Asha Patel'), findsOneWidget);
      expect(find.text('Direct Bill'), findsOneWidget);
      expect(find.text('Bills'), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);
      expect(find.text('Cloud Sync Live'), findsOneWidget);

      await tester.tap(find.text('Menu'));
      await tester.pumpAndSettle();
      expect(nav.last, '/menu');
      expect(find.text('Sign out'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('phone: overflow route is reflected on the More tab', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _host(route: '/bills', navigated: [], mode: ThemeMode.dark),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('shell_tab_more')),
          matching: find.text('Bills'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('tablet: floating rail, no top bar', (tester) async {
      tester.view.physicalSize = const Size(820, 1180);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final nav = <String>[];
      await tester.pumpWidget(_host(route: '/kds', navigated: nav));
      await tester.pumpAndSettle();

      expect(find.byType(AppBar), findsNothing);
      expect(find.text('PAGE BODY'), findsOneWidget);
      for (final r in [
        '/dashboard',
        '/tables',
        '/waiter',
        '/kds',
        '/direct-bill',
      ]) {
        expect(find.byKey(ValueKey('shell_tab_$r')), findsOneWidget);
      }
      await tester.tap(find.byKey(const ValueKey('shell_tab_/dashboard')));
      await tester.pump();
      expect(nav, ['/dashboard']);

      await tester.tap(find.byKey(const ValueKey('shell_tab_more')));
      await tester.pumpAndSettle();
      expect(find.text('Bills'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('desktop keeps sidebar layout unchanged', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_host(route: '/dashboard', navigated: []));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shell_tab_more')), findsNothing);
      expect(find.byKey(const Key('sidebar_brand_logo')), findsOneWidget);
      expect(
        find.byKey(const Key('sidebar_restaurant_profile_btn')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('sidebar_restaurant_profile_btn')),
          matching: find.text('Test Bistro'),
        ),
        findsOneWidget,
      );
      expect(find.text('Test Bistro'), findsNWidgets(2));
    });
  });
}
