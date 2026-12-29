import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/features/customer_qr/customer_qr.dart';

void main() {
  group('Hosted customer_web Static Bundle Verification', () {
    test('customer_web contains Call Waiter note, cart, and self-contained PGO QR generator with zero LAN references', () {
      final html = File('customer_web/index.html').readAsStringSync();
      final js = File('customer_web/app.js').readAsStringSync();
      final qr = File('customer_web/qr.js').readAsStringSync();

      expect(html, contains('Call Your Waiter to Confirm'));
      expect(html, contains('Generate Order QR for Waiter'));
      expect(html, contains('id="qr-svg-container"'));

      expect(js, contains("t: 'PGO'"));
      expect(js, contains('firestore.googleapis.com'));
      expect(js, isNot(contains('ws://')));
      expect(js, isNot(contains('192.168.')));

      expect(qr, contains('PlateGridQR'));
      expect(qr, contains('renderSvg'));
      expect(qr, contains('rsComputeRemainder'));
    });
  });

  group('parseCustomerOrderQrPayload (PGO v2 & PLATEGRID_ORDER)', () {
    final sampleTables = [
      TableModel(
        id: 'tbl-t01',
        code: 'T01',
        name: 'Window Table 1',
        zone: 'Main Hall',
        updatedAt: DateTime.utc(2026, 12, 29),
      ),
      TableModel(
        id: 'tbl-t02',
        code: 'T02',
        name: 'Garden Table 2',
        zone: 'Outdoor',
        updatedAt: DateTime.utc(2026, 12, 29),
      ),
    ];

    const sampleMenu = [
      MenuItem(
        id: 'itm-paneer',
        categoryId: 'cat-starters',
        name: 'Charcoal Paneer Tikka',
        price: 220,
        gstPercent: 5,
        dietaryType: DietaryType.veg,
        variants: [
          MenuVariant(name: 'Half', price: 180),
          MenuVariant(name: 'Full', price: 280),
        ],
        addOns: [
          MenuAddOn(name: 'Extra Cheese', price: 40),
        ],
        isAvailable: true,
      ),
      MenuItem(
        id: 'itm-soldout',
        categoryId: 'cat-drinks',
        name: 'Mango Lassi',
        price: 120,
        gstPercent: 5,
        dietaryType: DietaryType.veg,
        isAvailable: false,
      ),
    ];

    test('decodes compact PGO v2 payload with authoritative variant & add-on pricing and stock warnings', () {
      final raw = jsonEncode({
        't': 'PGO',
        'v': 2,
        'id': 'ORD-4821',
        'tb': 'T01',
        'n': 'Serve starters first',
        'i': [
          ['itm-paneer', 2, 'Full', ['Extra Cheese'], 'less spicy'],
          ['itm-soldout', 1],
          ['itm-custom-99', 1, '', <String>[], '', 'Chef Special Soup', 195],
        ],
      });

      final parsed = parseCustomerOrderQrPayload(
        raw,
        menuItems: sampleMenu,
        tables: sampleTables,
      );

      expect(parsed, isNotNull);
      expect(parsed!.orderRef, 'ORD-4821');
      expect(parsed.tableCode, 'T01');
      expect(parsed.matchedTable?.id, 'tbl-t01');
      expect(parsed.orderNote, 'Serve starters first');
      expect(parsed.items.length, 3);
      expect(parsed.hasUnavailableItems, isTrue);
      expect(parsed.hasUnrecognizedItems, isTrue);

      // Item 1: Full variant (280) + Extra Cheese add-on (40) = effectiveUnitPrice 320, qty 2 -> 640
      final first = parsed.items[0];
      expect(first.isUnavailableWarning, isFalse);
      expect(first.lineItem.name, 'Charcoal Paneer Tikka');
      expect(first.lineItem.variantName, 'Full');
      expect(first.lineItem.unitPrice, 280);
      expect(first.lineItem.addOnsUnitTotal, 40);
      expect(first.lineItem.effectiveUnitPrice, 320);
      expect(first.lineItem.lineSubtotal, 640);
      expect(first.lineItem.notes, 'less spicy');

      // Item 2: Out-of-stock flag raised
      expect(parsed.items[1].isUnavailableWarning, isTrue);
      expect(parsed.items[1].lineItem.name, 'Mango Lassi');

      // Item 3: Fallback metadata used cleanly
      expect(parsed.items[2].isUnrecognizedItem, isTrue);
      expect(parsed.items[2].lineItem.name, 'Chef Special Soup');
      expect(parsed.items[2].lineItem.unitPrice, 195);
    });

    test('rejects malformed, empty, unrelated, and oversized QR payloads', () {
      expect(
        parseCustomerOrderQrPayload('', menuItems: sampleMenu, tables: sampleTables),
        isNull,
      );
      expect(
        parseCustomerOrderQrPayload('{not json', menuItems: sampleMenu, tables: sampleTables),
        isNull,
      );
      expect(
        parseCustomerOrderQrPayload(
          jsonEncode({'t': 'OTHER', 'i': [['itm-paneer', 1]]}),
          menuItems: sampleMenu,
          tables: sampleTables,
        ),
        isNull,
      );
      expect(
        parseCustomerOrderQrPayload(
          '{"t":"PGO","id":"${'x' * 9000}","i":[["itm-paneer",1]]}',
          menuItems: sampleMenu,
          tables: sampleTables,
        ),
        isNull,
      );
    });
  });

  group('CustomerQrService & WaiterVerificationScreen Flow', () {
    late Directory tempDir;
    late JsonDatabase db;
    late AppDataRepository repo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('plategrid_cqr_new_');
      db = JsonDatabase(rootDirectory: tempDir);
      await db.init();
      repo = AppDataRepository(database: db, deviceId: 'test-pc');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('confirmScannedOrderAndCreateKot opens session on free table and appends add-on KOT on active table', () async {
      final waiter = repo.state.accounts.firstWhere((a) => a.role == UserRole.waiter);
      final kitchen = repo.state.accounts.firstWhere((a) => a.role == UserRole.kitchen);
      final table = repo.state.tables.first;
      final dish = repo.state.menuItems.first;

      // Kitchen role rejected (403)
      await expectLater(
        confirmScannedOrderAndCreateKot(
          repository: repo,
          table: table,
          items: [
            OrderLineItem(
              menuItemId: dish.id,
              name: dish.name,
              qty: 1,
              unitPrice: dish.price,
            ),
          ],
          actor: kitchen,
        ),
        throwsA(isA<CustomerQrException>().having((e) => e.statusCode, 'statusCode', 403)),
      );

      // 1st Order QR on Free Table -> opens verified session + KOT-0001
      final firstRes = await confirmScannedOrderAndCreateKot(
        repository: repo,
        currentState: repo.state,
        table: table,
        orderRef: 'ORD-1001',
        customerNote: 'Less spicy',
        items: [
          OrderLineItem(
            menuItemId: dish.id,
            name: dish.name,
            qty: 2,
            unitPrice: dish.price,
          ),
        ],
        actor: waiter,
      );

      expect(firstRes.isAddOnToExistingSession, isFalse);
      expect(firstRes.kot.kotNumber, 'KOT-0001');
      expect(firstRes.kot.source, KotSource.customerSelfOrder);
      expect(firstRes.session.status, SessionStatus.waiterVerified);
      expect(firstRes.table?.status, TableStatus.activeSession);
      expect(firstRes.table?.currentSessionId, firstRes.session.sessionId);

      // 2nd Order QR on same Active Table -> appends KOT-0002 to the SAME session!
      final secondRes = await confirmScannedOrderAndCreateKot(
        repository: repo,
        currentState: repo.state,
        table: firstRes.table!,
        orderRef: 'ORD-1002',
        items: [
          OrderLineItem(
            menuItemId: dish.id,
            name: dish.name,
            qty: 1,
            unitPrice: dish.price,
          ),
        ],
        actor: waiter,
      );

      expect(secondRes.isAddOnToExistingSession, isTrue);
      expect(secondRes.session.sessionId, firstRes.session.sessionId);
      expect(secondRes.session.kotIds.length, 2);
      expect(secondRes.kot.kotNumber, 'KOT-0002');
      expect(
        repo.state.logs.where((l) => l.action == 'CUSTOMER_QR_ORDER_CONFIRMED').length,
        2,
      );
    });

    testWidgets(
      'WaiterVerificationScreen scans PGO QR, enforces read-aloud check, and places KOT',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = ProviderContainer(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        final waiter = db.accounts.firstWhere((a) => a.role == UserRole.waiter);
        container.read(appDataProvider.notifier).setCurrentUser(waiter);

        final firstDish = db.menuItems.first;
        final qrPayload = jsonEncode({
          't': 'PGO',
          'v': 2,
          'id': 'ORD-7742',
          'tb': 'T01',
          'n': 'Extra hot',
          'i': [
            [firstDish.id, 2],
          ],
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: const WaiterVerificationScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter scanned QR payload into USB scanner input and tap Load Order
        await tester.enterText(
          find.byKey(const Key('waiter_qr_input_field')),
          qrPayload,
        );
        await tester.tap(find.byKey(const Key('waiter_load_order_btn')));
        await tester.pumpAndSettle();

        expect(find.text('Order ORD-7742'), findsOneWidget);
        expect(find.text(firstDish.name), findsOneWidget);

        // Attempting to confirm before checking items shows read-aloud reminder
        await tester.tap(find.byKey(const Key('waiter_confirm_kot_btn')));
        await tester.pumpAndSettle();
        expect(find.textContaining('read every dish aloud'), findsOneWidget);

        // Tap Check All and Confirm & Place Order to KOT
        await tester.tap(find.byKey(const Key('waiter_check_all_btn')));
        await tester.pumpAndSettle();

        await tester.runAsync(() async {
          await tester.tap(find.byKey(const Key('waiter_confirm_kot_btn')));
          await Future<void>.delayed(const Duration(milliseconds: 120));
        });
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('waiter_kot_success_card')), findsOneWidget);
        expect(find.text('Order Sent to Kitchen!'), findsOneWidget);
        expect(container.read(kotsProvider).length, 1);
        expect(container.read(kotsProvider).first.kotNumber, 'KOT-0001');
      },
    );
  });
}
