import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/navigation/app_router.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';
import 'package:plategrid_local/features/customer_qr/customer_qr.dart';
import 'package:plategrid_local/features/profile/profile.dart';
import 'package:plategrid_local/features/tables/tables.dart';
import 'package:plategrid_local/features/web_menu_backups/web_menu_backups.dart';

void main() {
  group('Dawatos Upgrade Suite (Mobile Center QR, All-in-One Scanner, Pre-Booked Tables, Resto Profile)', () {
    late Directory tempDir;
    late JsonDatabase db;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('dawatos_features_');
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

    test('parseTableQrPayload recognizes hosted table URLs, prefixed codes, and bare table codes while ignoring PGO JSON', () {
      final tables = db.tables;
      final t01 = tables.firstWhere((t) => t.code == 'T01');
      final t02 = tables.firstWhere((t) => t.code == 'T02');

      expect(
        parseTableQrPayload(
          'https://plategrid-live-menu-2026.web.app/?table=T01',
          tables: tables,
        )?.id,
        t01.id,
      );
      expect(
        parseTableQrPayload('https://example.com/table/t02', tables: tables)?.id,
        t02.id,
      );
      expect(parseTableQrPayload('TABLE:T01', tables: tables)?.id, t01.id);
      expect(parseTableQrPayload('T02', tables: tables)?.id, t02.id);

      // Must NOT misclassify a Customer Cart Order QR JSON as a table QR
      expect(
        parseTableQrPayload(
          jsonEncode({'t': 'PGO', 'v': 2, 'id': 'ORD-1001', 'tb': 'T01', 'i': []}),
          tables: tables,
        ),
        isNull,
      );
    });

    test('setTablePreBookedLive updates local table status and pushes isPreBooked live to Firebase Firestore', () async {
      Map<String, dynamic>? pushedMenuFields;
      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final writes = body['writes'] as List;
        pushedMenuFields =
            ((writes[1] as Map)['update'] as Map)['fields']
                as Map<String, dynamic>;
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

      final waiter = db.accounts.firstWhere((a) => a.role == UserRole.waiter);
      container.read(appDataProvider.notifier).setCurrentUser(waiter);

      final t01 = container.read(tablesProvider).firstWhere((t) => t.code == 'T01');
      final ctrl = container.read(webMenuBackupsControllerProvider.notifier);

      final (booked, pushed) = await ctrl.setTablePreBookedLive(
        tableId: t01.id,
        preBooked: true,
        guestName: 'Aarav Patel',
        bookingTime: '8:30 PM',
        note: 'Window table',
        actor: waiter,
      );

      expect(booked.status, TableStatus.preBooked);
      expect(booked.isPreBooked, isTrue);
      expect(booked.preBookedGuestName, 'Aarav Patel');
      expect(booked.preBookedTime, '8:30 PM');
      expect(pushed, isTrue);
      expect(pushedMenuFields, isNotNull);

      final decodedLive = CloudMenuSyncService.fromFirestoreFields(
        pushedMenuFields!,
      );
      final liveTables = (decodedLive['tables'] as List)
          .cast<Map<String, dynamic>>();
      final liveT01 = liveTables.firstWhere((m) => m['code'] == 'T01');
      expect(liveT01['isPreBooked'], isTrue);
      expect(liveT01['status'], 'preBooked');
      expect(liveT01['preBookedTime'], '8:30 PM');
      expect(liveT01['preBookedNote'], 'Window table');

      // Visual state on floor plan reflects Pre-Booked
      final snap = TableLiveSnapshot.compute(
        table: booked,
        sessions: const [],
        kots: const [],
        now: DateTime.now(),
      );
      expect(snap.visualState, FloorVisualState.preBooked);

      // Release pre-booking cleanly
      final (freed, pushed2) = await ctrl.setTablePreBookedLive(
        tableId: t01.id,
        preBooked: false,
        actor: waiter,
      );
      expect(freed.status, TableStatus.free);
      expect(freed.isPreBooked, isFalse);
      expect(freed.preBookedGuestName, isEmpty);
      expect(pushed2, isTrue);
    });

    testWidgets('Mobile footer places Scan QR icon button in the exact middle for Waiter users', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        overrides: [jsonDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      final waiter = db.accounts.firstWhere((a) => a.role == UserRole.waiter);
      container.read(appDataProvider.notifier).setCurrentUser(waiter);
      final navItems = buildPlateGridNavItems(container.read(appDataProvider));

      String navigatedRoute = AppRoutes.waiter;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PlateGridTheme.light(),
            home: StatefulBuilder(
              builder: (context, setState) => AdaptiveShell(
                currentRoute: navigatedRoute,
                navItems: navItems,
                currentUser: waiter,
                restaurantName: db.config.name,
                onNavigate: (r) => setState(() => navigatedRoute = r),
                onLogout: () async {},
                child: const Center(child: Text('Body')),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final centerScanBtn = find.byKey(const Key('mobile_center_scan_qr_btn'));
      expect(centerScanBtn, findsOneWidget);

      // Verify button is centered horizontally on the 390px phone screen
      final center = tester.getCenter(centerScanBtn);
      expect((center.dx - 195).abs(), lessThan(24));

      await tester.tap(centerScanBtn);
      await tester.pumpAndSettle();
      expect(navigatedRoute, AppRoutes.waiterVerify);
      expect(tester.takeException(), isNull);
    });

    testWidgets('All-in-One Waiter Scan & Start Order handles both Table QR and Guest Cart QR seamlessly', (tester) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        overrides: [jsonDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      final waiter = db.accounts.firstWhere((a) => a.role == UserRole.waiter);
      container.read(appDataProvider.notifier).setCurrentUser(waiter);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PlateGridTheme.light(),
            builder: (_, inner) =>
                PgToastScope(child: inner ?? const SizedBox.shrink()),
            home: const WaiterVerificationScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Scan & Start Order'), findsOneWidget);
      expect(find.byKey(const Key('waiter_manual_table_card')), findsOneWidget);

      // 1. Scan a Table QR URL -> selects Table T02 & shows Start Order + Pre-Book actions
      await tester.enterText(
        find.byKey(const Key('waiter_qr_input_field')),
        'https://plategrid-live-menu-2026.web.app/?table=T02',
      );
      await tester.tap(find.byKey(const Key('waiter_load_order_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('waiter_selected_table_banner')), findsOneWidget);
      expect(find.textContaining('Start Order on T02'), findsOneWidget);
      expect(find.byKey(const Key('waiter_toggle_prebook_btn')), findsOneWidget);

      // 2. Now scan a Customer Cart Order QR (`PGO` v2) in the SAME scanner!
      final dish = db.menuItems.first;
      final pgoPayload = jsonEncode({
        't': 'PGO',
        'v': 2,
        'id': 'ORD-7788',
        'tb': 'T01',
        'i': [
          [dish.id, 2],
        ],
      });
      await tester.enterText(
        find.byKey(const Key('waiter_qr_input_field')),
        pgoPayload,
      );
      await tester.tap(find.byKey(const Key('waiter_load_order_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Order ORD-7788'), findsOneWidget);
      expect(find.text(dish.name), findsOneWidget);
      expect(find.byKey(const Key('waiter_confirm_kot_btn')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('RestaurantProfileScreen saves name, tagline, mobile, GSTIN, and updates RestaurantConfig', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        overrides: [jsonDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
      container.read(appDataProvider.notifier).setCurrentUser(admin);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PlateGridTheme.light(),
            builder: (_, inner) =>
                PgToastScope(child: inner ?? const SizedBox.shrink()),
            home: const RestaurantProfileScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Restaurant Profile'), findsOneWidget);
      expect(find.byKey(const Key('profile_upload_logo_btn')), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('profile_name_field')),
        'Dawatos Grand Kitchen',
      );
      await tester.enterText(
        find.byKey(const Key('profile_tagline_field')),
        'Artisan Cafe & Bistro',
      );
      await tester.enterText(
        find.byKey(const Key('profile_phone_field')),
        '+91 98765 11223',
      );
      await tester.enterText(
        find.byKey(const Key('profile_gstin_field')),
        '24ABCDE1234F1Z5',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('profile_save_btn')));
      await tester.pump();
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
        if (container.read(restaurantConfigProvider).name ==
                'Dawatos Grand Kitchen' &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty) {
          break;
        }
      }
      await tester.pumpAndSettle();

      final saved = container.read(restaurantConfigProvider);
      expect(saved.name, 'Dawatos Grand Kitchen');
      expect(saved.tagline, 'Artisan Cafe & Bistro');
      expect(saved.phone, '+91 98765 11223');
      expect(saved.gstin, '24ABCDE1234F1Z5');
      expect(saved.hasPendingMenuChanges, isTrue);

      final payload = CloudMenuSyncService.buildLiveMenuPayload(
        config: saved,
        categories: db.menuCategories,
        items: db.menuItems,
        tables: db.tables,
        nextVersion: 1,
        pushedAt: DateTime.utc(2026, 12, 29),
        pushedBy: 'Owner',
        syncNonce: 'nonce-abc',
      );
      final restMap = payload['restaurant'] as Map<String, dynamic>;
      expect(restMap['name'], 'Dawatos Grand Kitchen');
      expect(restMap['tagline'], 'Artisan Cafe & Bistro');
      expect(restMap['gstin'], '24ABCDE1234F1Z5');
      expect(tester.takeException(), isNull);
    });
  });
}
