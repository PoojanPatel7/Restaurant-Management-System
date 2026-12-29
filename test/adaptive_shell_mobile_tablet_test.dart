import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/navigation/app_router.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';

void main() {
  UserAccount makeUser(UserRole role) {
    final now = DateTime.utc(2026, 12, 25);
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

  Widget buildShell({
    required String currentRoute,
    required UserAccount user,
    required ValueChanged<String> onNavigate,
    ThemeMode themeMode = ThemeMode.light,
  }) {
    final navItems = buildPlateGridNavItems(
      PlateGridState(
        config: RestaurantConfig(
          name: 'Dawat OS Test',
          address: '123 Main St',
          phone: '+91 99999 00000',
          updatedAt: DateTime.utc(2026, 12, 25),
        ),
      ),
    );
    return MaterialApp(
      theme: PlateGridTheme.light(),
      darkTheme: PlateGridTheme.dark(),
      themeMode: themeMode,
      home: AdaptiveShell(
        currentRoute: currentRoute,
        navItems: navItems,
        currentUser: user,
        cloudStatus: const CloudSyncStatus(
          mode: AppMode.cloudOnline,
          isOnline: true,
          isPaired: true,
          cloudApiBaseUrl: 'https://api.plategrid.in',
        ),
        themeMode: themeMode,
        onSelectThemeMode: (_) {},
        onToggleTheme: () {},
        onLockTerminal: () {},
        onNavigate: onNavigate,
        onLogout: () {},
        child: const Center(child: Text('Body Content')),
      ),
    );
  }

  testWidgets(
    'Mobile (320x568, 390x844) & Tablet (820x1180, 1024x768) show header-less Apple-style dock/rail with no AppBar or drawer',
    (tester) async {
      final admin = makeUser(UserRole.admin);
      const mobileSizes = <Size>[
        Size(320, 568),
        Size(390, 844),
      ];
      const tabletSizes = <Size>[
        Size(820, 1180),
        Size(1024, 768),
      ];

      for (final size in mobileSizes) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        String activeRoute = AppRoutes.dashboard;
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) => buildShell(
              currentRoute: activeRoute,
              user: admin,
              onNavigate: (r) => setState(() => activeRoute = r),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: 'Overflow at $size');
        expect(find.byKey(const ValueKey('shell_phone_bottom_bar')), findsOneWidget);
        expect(find.byKey(const ValueKey('shell_tab_more')), findsOneWidget);
        expect(find.byType(AppBar), findsNothing);
        expect(find.byType(Drawer), findsNothing);
        expect(find.byKey(const ValueKey('desktop_sidebar_expanded')), findsNothing);
        expect(find.byKey(const ValueKey('desktop_rail_compact')), findsNothing);
      }

      for (final size in tabletSizes) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        String activeRoute = AppRoutes.dashboard;
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) => buildShell(
              currentRoute: activeRoute,
              user: admin,
              onNavigate: (r) => setState(() => activeRoute = r),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: 'Overflow at $size');
        expect(find.byKey(const ValueKey('shell_tab_more')), findsOneWidget);
        expect(find.byType(AppBar), findsNothing);
        expect(find.byType(Drawer), findsNothing);
        expect(find.byKey(const ValueKey('desktop_sidebar_expanded')), findsNothing);
      }

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    },
  );

  testWidgets(
    'Tapping dock tabs navigates and More sheet shows Cloud status, theme mode selector, and routes',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final admin = makeUser(UserRole.admin);
      String activeRoute = AppRoutes.dashboard;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => buildShell(
            currentRoute: activeRoute,
            user: admin,
            onNavigate: (r) => setState(() => activeRoute = r),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('shell_tab_/tables')));
      await tester.pumpAndSettle();
      expect(activeRoute, AppRoutes.tables);

      await tester.tap(find.byKey(const ValueKey('shell_tab_more')));
      await tester.pumpAndSettle();
      expect(find.text('Cloud Sync Live'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('APPEARANCE'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.text('APPEARANCE'), findsOneWidget);
      expect(find.byKey(const Key('shell_theme_mode_selector')), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Kitchen KDS'),
        -200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kitchen KDS'));
      await tester.pumpAndSettle();
      expect(activeRoute, AppRoutes.kds);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Desktop (>= 1200px) keeps persistent Obsidian sidebar without mobile dock',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final admin = makeUser(UserRole.admin);
      await tester.pumpWidget(
        buildShell(
          currentRoute: AppRoutes.dashboard,
          user: admin,
          onNavigate: (_) {},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('desktop_sidebar_expanded')), findsOneWidget);
      expect(find.byKey(const ValueKey('shell_phone_bottom_bar')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
