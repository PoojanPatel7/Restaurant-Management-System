import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';
import 'package:plategrid_local/features/menu/menu.dart';
import 'package:plategrid_local/features/web_menu_backups/web_menu_backups.dart';

void main() {
  group('CloudMenuSyncService & Firestore REST Encoding', () {
    test('toFirestoreFields and fromFirestoreFields round-trip nested menu data cleanly', () {
      final sample = <String, dynamic>{
        'menuVersion': 4,
        'hideUnavailable': false,
        'price': 249.5,
        'restaurant': {'name': 'PlateGrid Bistro', 'currencySymbol': '₹'},
        'items': [
          {
            'id': 'itm-1',
            'name': 'Paneer Tikka',
            'price': 280.0,
            'isAvailable': true,
            'variants': [
              {'name': 'Half', 'price': 160.0},
              {'name': 'Full', 'price': 280.0},
            ],
          },
        ],
      };

      final encoded = CloudMenuSyncService.toFirestoreFields(sample);
      final decoded = CloudMenuSyncService.fromFirestoreFields(encoded);

      expect(decoded['menuVersion'], 4);
      expect(decoded['hideUnavailable'], isFalse);
      expect(decoded['price'], 249.5);
      expect((decoded['restaurant'] as Map)['name'], 'PlateGrid Bistro');
      final items = decoded['items'] as List;
      expect(items.length, 1);
      expect((items.first as Map)['name'], 'Paneer Tikka');
      expect(((items.first as Map)['variants'] as List).length, 2);
    });

    test('pushLiveMenu sends atomic documents:commit with sync_auth/gate and menus/live', () async {
      Uri? capturedUri;
      Map<String, dynamic>? capturedBody;

      final mockClient = MockClient((request) async {
        capturedUri = request.url;
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'writeResults': [{}, {}]}), 200);
      });

      final service = CloudMenuSyncService(httpClient: mockClient);
      final config = RestaurantConfig(
        name: 'Test Cafe',
        address: '12 Main Road',
        phone: '+91 90000 00000',
        hostedMenuUrl: 'https://plategrid-live-menu-2026.web.app',
        firebaseProjectId: 'plategrid-live-menu-2026',
        cloudSyncKey: 'test-key-123',
        liveMenuVersion: 2,
        hideUnavailableOnWebMenu: true,
        updatedAt: DateTime.utc(2026, 12, 29),
      );
      const categories = [MenuCategory(id: 'cat-1', name: 'Starters')];
      const items = [
        MenuItem(
          id: 'itm-1',
          categoryId: 'cat-1',
          name: 'Available Dish',
          price: 150,
          isAvailable: true,
        ),
        MenuItem(
          id: 'itm-2',
          categoryId: 'cat-1',
          name: 'Sold Out Dish',
          price: 200,
          isAvailable: false,
        ),
      ];
      final tables = [
        TableModel(
          id: 'tbl-1',
          code: 'T01',
          name: 'Table 01',
          zone: 'Main Hall',
          updatedAt: DateTime.utc(2026, 12, 29),
        ),
      ];

      final res = await service.pushLiveMenu(
        config: config,
        categories: categories,
        items: items,
        tables: tables,
        pushedBy: 'Owner Admin',
      );

      expect(res.menuVersion, 3);
      expect(res.totalItemCount, 1); // hideUnavailableOnWebMenu filtered out Sold Out Dish
      expect(res.availableItemCount, 1);
      expect(
        capturedUri.toString(),
        contains('projects/plategrid-live-menu-2026/databases/(default)/documents:commit'),
      );
      final writes = capturedBody!['writes'] as List;
      expect(writes.length, 2);
      expect(
        (writes[0] as Map)['update']['name'],
        endsWith('/documents/sync_auth/gate'),
      );
      expect(
        (writes[1] as Map)['update']['name'],
        endsWith('/documents/menus/live'),
      );
    });

    test('pushLiveMenu surfaces friendly error on HTTP 403', () async {
      final mockClient = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'error': {'message': 'Missing or insufficient permissions.'},
          }),
          403,
        ),
      );
      final service = CloudMenuSyncService(httpClient: mockClient);
      final config = RestaurantConfig(
        name: 'Test Cafe',
        address: '12 Main Road',
        phone: '+91 90000 00000',
        hostedMenuUrl: 'https://test-menu.example',
        firebaseProjectId: 'test-proj',
        cloudSyncKey: 'test-key-123',
        updatedAt: DateTime.utc(2026, 12, 29),
      );

      await expectLater(
        service.pushLiveMenu(
          config: config,
          categories: const [],
          items: const [],
          tables: const [],
        ),
        throwsA(
          isA<CloudMenuSyncException>().having((e) => e.statusCode, 'statusCode', 403),
        ),
      );
    });
  });

  group('Pending Menu Changes Tracking & One-Click Push UI', () {
    late Directory tempDir;
    late JsonDatabase db;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('plategrid_cloud_sync_');
      db = JsonDatabase(rootDirectory: tempDir);
      await db.init();
      await db.saveConfig(
        db.config.copyWith(
          hostedMenuUrl: 'https://test-menu.example',
          firebaseProjectId: 'test-proj',
          cloudSyncKey: 'test-key-123',
        ),
      );
    });

    tearDown(() async {
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets(
      'changing menu availability queues pending change, displays Push All Changes button, and clears queue on push',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        var pushCalls = 0;
        final mockClient = MockClient((request) async {
          pushCalls++;
          return http.Response(jsonEncode({'writeResults': [{}, {}]}), 200);
        });

        final container = ProviderContainer(
          overrides: [
            jsonDatabaseProvider.overrideWithValue(db),
            cloudMenuSyncServiceProvider.overrideWithValue(
              CloudMenuSyncService(httpClient: mockClient),
            ),
          ],
        );
        addTearDown(container.dispose);

        final repo = container.read(appDataProvider.notifier);
        final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
        repo.setCurrentUser(admin);

        // Start from a synced state (v1, 0 pending changes)
        await tester.runAsync(
          () => repo.markMenuSynced(version: 1, pushedAt: DateTime.now().toUtc()),
        );
        expect(container.read(hasPendingMenuChangesProvider), isFalse);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              builder: (_, inner) =>
                  PgToastScope(child: inner ?? const SizedBox.shrink()),
              home: const Scaffold(body: MenuManagerScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Synced banner hidden initially
        expect(find.byKey(const Key('menu_live_sync_banner')), findsNothing);

        // Toggle stock of first menu item -> queues a pending change!
        final firstItem = container.read(menuItemsProvider).first;
        await tester.runAsync(
          () => repo.upsertMenuItem(
            firstItem.copyWith(isAvailable: !firstItem.isAvailable),
          ),
        );
        await tester.pumpAndSettle();

        expect(container.read(hasPendingMenuChangesProvider), isTrue);
        expect(find.byKey(const Key('menu_live_sync_banner')), findsOneWidget);
        expect(find.byKey(const Key('menu_push_live_web_btn')), findsOneWidget);

        // Tap "Push All Changes to Live Web (1)"
        await tester.tap(find.byKey(const Key('menu_push_live_web_btn')));
        await tester.pump();
        for (var i = 0; i < 80; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
          if (!container.read(webMenuBackupsControllerProvider).isPushingMenu &&
              pushCalls > 0 &&
              !container.read(hasPendingMenuChangesProvider)) {
            break;
          }
        }
        await tester.pumpAndSettle();

        expect(pushCalls, 1);
        expect(container.read(hasPendingMenuChangesProvider), isFalse);
        expect(container.read(restaurantConfigProvider).liveMenuVersion, 2);
        expect(find.byKey(const Key('menu_live_sync_banner')), findsNothing);
      },
    );
  });
}
