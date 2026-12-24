import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/utils/utils.dart';
import 'package:plategrid_local/features/menu/menu.dart';
import 'package:plategrid_local/features/tables/tables.dart';

// Minimal valid 1x1 PNG (transparent pixel) encoded in base64 for offline logo testing.
const String _sample1x1PngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

bool _startsWithPdfMagic(Uint8List bytes) {
  if (bytes.length < 5) return false;
  return String.fromCharCodes(bytes.sublist(0, 5)) == '%PDF-';
}

ProviderContainer _createSignedInContainer(
  JsonDatabase db, {
  UserRole role = UserRole.admin,
}) {
  final container = ProviderContainer(
    overrides: [jsonDatabaseProvider.overrideWithValue(db)],
  );
  final actor = db.accounts.firstWhere((a) => a.role == role);
  container.read(appDataProvider.notifier).setCurrentUser(actor);
  return container;
}

Widget _wrapScreen(ProviderContainer container, Widget child) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: PlateGridTheme.light(),
      home: Scaffold(body: child),
    ),
  );
}

Future<void> _waitUntil(
  WidgetTester tester,
  bool Function() predicate, {
  int maxAttempts = 50,
}) async {
  for (var i = 0; i < maxAttempts; i++) {
    if (predicate()) {
      await tester.pump(const Duration(milliseconds: 50));
      return;
    }
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
  }
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _flushIo(WidgetTester tester, {int rounds = 3}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.pump(const Duration(milliseconds: 30));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
  }
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  late Directory tempDir;
  late JsonDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('plategrid_menu_tables_');
    db = JsonDatabase(rootDirectory: tempDir);
    await db.init();
  });

  tearDown(() async {
    for (var attempt = 0; attempt < 6; attempt++) {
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

  group('MenuManagerScreen', () {
    testWidgets(
      'filters by category, dietary, search, and toggles availability instantly',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = _createSignedInContainer(db);
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _wrapScreen(container, const MenuManagerScreen()),
        );
        await tester.pumpAndSettle();

        // KPI counts from seeded database (16 items, 5 categories)
        expect(find.text('16'), findsWidgets);
        expect(find.text('Charcoal Paneer Tikka'), findsWidgets);
        expect(find.text('Murgh Malai Kebab'), findsOneWidget);

        // Dietary filter: Non-Veg
        await tester.tap(find.text('Non-Veg').first);
        await tester.pumpAndSettle();
        expect(find.text('Murgh Malai Kebab'), findsWidgets);
        expect(find.text('Charcoal Paneer Tikka'), findsNothing);

        // Reset dietary filter to All
        await tester.tap(find.text('All').first);
        await tester.pumpAndSettle();

        // Category filter: Beverages
        await tester.tap(find.text('Beverages').first);
        await tester.pumpAndSettle();
        expect(find.text('Madras Filter Coffee'), findsWidgets);
        expect(find.text('Charcoal Paneer Tikka'), findsNothing);

        // Reset category filter back to All Items
        await tester.tap(find.text('All Items'));
        await tester.pumpAndSettle();

        // Search filter
        await tester.enterText(find.byType(TextField).first, 'Peri-Peri');
        await tester.pumpAndSettle();
        expect(find.text('Peri-Peri Loaded Fries'), findsWidgets);
        expect(find.text('Madras Filter Coffee'), findsNothing);

        // Toggle stock off on the visible item (runs real JsonDatabase IO)
        final switchFinder = find.byType(Switch).first;
        await tester.ensureVisible(switchFinder);
        await tester.tap(switchFinder);
        await _waitUntil(
          tester,
          () => !container
              .read(menuItemsProvider)
              .firstWhere((i) => i.id == 'itm-truffle-fries')
              .isAvailable,
        );
        await _flushIo(tester);

        final updated = container
            .read(menuItemsProvider)
            .firstWhere((i) => i.id == 'itm-truffle-fries');
        expect(updated.isAvailable, isFalse);
      },
    );

    testWidgets('creates a new menu item with variant and add-on', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = _createSignedInContainer(db);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        _wrapScreen(container, const MenuManagerScreen()),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add Item'));
      await tester.pumpAndSettle();

      expect(find.text('Add Menu Item'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Item Name *'),
        'Smoked Tandoori Momos',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Base Price (₹) *'),
        '220',
      );

      // Add a variant
      final addVariantBtn = find.text('Add Variant');
      await tester.ensureVisible(addVariantBtn);
      await tester.tap(addVariantBtn);
      await tester.pumpAndSettle();

      final variantNameField = find.widgetWithText(TextField, 'Name').first;
      final variantPriceField = find.widgetWithText(TextField, 'Price (₹)');
      await tester.enterText(variantNameField, 'Plate (8 pcs)');
      await tester.enterText(variantPriceField, '260');

      // Add an add-on
      final addOnBtn = find.text('Add Add-On');
      await tester.ensureVisible(addOnBtn);
      await tester.tap(addOnBtn);
      await tester.pumpAndSettle();

      final addOnNameField = find.widgetWithText(TextField, 'Name').last;
      final addOnPriceField = find.widgetWithText(TextField, 'Extra (₹)');
      await tester.enterText(addOnNameField, 'Fiery Momo Chutney');
      await tester.enterText(addOnPriceField, '30');

      await tester.tap(find.text('Create Item'));
      await _waitUntil(
        tester,
        () => container
            .read(menuItemsProvider)
            .any((i) => i.name == 'Smoked Tandoori Momos'),
      );
      await _flushIo(tester);

      final items = container.read(menuItemsProvider);
      final created = items
          .where((i) => i.name == 'Smoked Tandoori Momos')
          .firstOrNull;
      expect(created, isNotNull);
      expect(created!.price, 220);
      expect(created.variants.length, 1);
      expect(created.variants.first.name, 'Plate (8 pcs)');
      expect(created.variants.first.price, 260);
      expect(created.addOns.length, 1);
      expect(created.addOns.first.name, 'Fiery Momo Chutney');
      expect(created.addOns.first.price, 30);
    });

    testWidgets('shows read-only state for waiter without edit permission', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = _createSignedInContainer(db, role: UserRole.waiter);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        _wrapScreen(container, const MenuManagerScreen()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Read Only'), findsOneWidget);
      expect(find.text('Add Item'), findsNothing);
    });
  });

  group('FloorPlanScreen', () {
    testWidgets(
      'renders live statuses with totals, zone filtering, search, and inspector actions',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = _createSignedInContainer(db);
        addTearDown(container.dispose);

        await tester.runAsync(() async {
          final repo = container.read(appDataProvider.notifier);
          final now = DateTime.now().toUtc();

          // Add custom Rooftop table (Free)
          await repo.upsertTable(
            TableModel(
              id: 'tbl-r01',
              code: 'R01',
              name: 'Rooftop 01',
              zone: 'Rooftop',
              capacity: 4,
              status: TableStatus.free,
              updatedAt: now,
            ),
          );

          // T01 -> Draft Cart Waiting (Seated, ₹560 + 5% GST = ₹588)
          final draftSession = TableSession(
            sessionId: 'sess-draft-1',
            tableId: 'tbl-t01',
            tableCode: 'T01',
            status: SessionStatus.draftQr,
            token: 'tok-draft',
            draftItems: const [
              OrderLineItem(
                menuItemId: 'itm-paneer-tikka',
                name: 'Charcoal Paneer Tikka',
                qty: 2,
                unitPrice: 280,
                gstPercent: 5,
              ),
            ],
            createdAt: now.subtract(const Duration(minutes: 3)),
          );
          await repo.upsertSession(draftSession);
          await repo.upsertTable(
            container
                .read(tablesProvider)
                .firstWhere((t) => t.id == 'tbl-t01')
                .copyWith(
                  status: TableStatus.draftCart,
                  currentSessionId: draftSession.sessionId,
                ),
          );

          // T02 -> Active Session with linked KOT (Dining, ₹610 + 5% GST = ₹640.50)
          final activeSession = TableSession(
            sessionId: 'sess-active-2',
            tableId: 'tbl-t02',
            tableCode: 'T02',
            status: SessionStatus.waiterVerified,
            token: 'tok-active',
            verifiedByWaiterId: 'usr-waiter',
            verifiedByWaiterName: 'Priya Nair',
            createdAt: now.subtract(const Duration(minutes: 25)),
            verifiedAt: now.subtract(const Duration(minutes: 24)),
          );
          await repo.upsertSession(activeSession);
          await repo.createKot(
            KotOrder(
              id: 'kot-live-1',
              kotNumber: 'KOT-0010',
              sessionId: activeSession.sessionId,
              tableId: 'tbl-t02',
              tableCode: 'T02',
              status: KotStatus.preparing,
              items: const [
                OrderLineItem(
                  menuItemId: 'itm-butter-chicken',
                  name: 'Old Delhi Butter Chicken',
                  qty: 1,
                  unitPrice: 420,
                  gstPercent: 5,
                ),
                OrderLineItem(
                  menuItemId: 'itm-filter-coffee',
                  name: 'Madras Filter Coffee',
                  qty: 2,
                  unitPrice: 95,
                  gstPercent: 5,
                ),
              ],
              createdByUserId: 'usr-waiter',
              createdByName: 'Priya Nair',
              createdAt: now.subtract(const Duration(minutes: 20)),
              updatedAt: now.subtract(const Duration(minutes: 20)),
            ),
          );
          await repo.upsertTable(
            container
                .read(tablesProvider)
                .firstWhere((t) => t.id == 'tbl-t02')
                .copyWith(
                  status: TableStatus.activeSession,
                  currentSessionId: activeSession.sessionId,
                ),
          );

          // T05 -> Bill Printed (Billing)
          await repo.upsertTable(
            container
                .read(tablesProvider)
                .firstWhere((t) => t.id == 'tbl-t05')
                .copyWith(status: TableStatus.billPrinted),
          );
        });

        TableModel? openedOrderTable;
        TableModel? openedQrTable;
        TableSession? verifiedSession;

        await tester.pumpWidget(
          _wrapScreen(
            container,
            FloorPlanScreen(
              onOpenWaiterOrder: (t) => openedOrderTable = t,
              onOpenWaiterVerify: (t, s) => verifiedSession = s,
              onOpenQrStudio: (t) => openedQrTable = t,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // All 5 minimalist status filter labels appear & live totals appear on nodes
        expect(find.text('Free'), findsOneWidget);
        expect(find.text('Seated'), findsOneWidget);
        expect(find.text('Dining'), findsOneWidget);
        expect(find.text('Billing'), findsOneWidget);
        expect(find.text('Rush'), findsOneWidget);
        expect(find.text('₹588'), findsOneWidget);
        expect(find.text('₹640.50'), findsWidgets);

        // Dynamic custom zone filter: Rooftop
        await tester.tap(find.text('Rooftop').first);
        await tester.pumpAndSettle();
        expect(find.text('R01'), findsOneWidget);
        expect(find.text('T02 • Dining'), findsNothing);

        // Back to All Zones
        await tester.tap(find.text('All Zones'));
        await tester.pumpAndSettle();
        expect(find.text('T01 • Seated'), findsOneWidget);

        // Tap T01 -> Inspector -> Verify Draft Cart callback
        await tester.tap(find.text('T01 • Seated'));
        await tester.pumpAndSettle();
        expect(find.text('Verify Draft Cart'), findsOneWidget);
        await tester.tap(find.text('Verify Draft Cart'));
        await tester.pumpAndSettle();
        expect(verifiedSession?.sessionId, 'sess-draft-1');

        // Tap T02 -> check running order items & + Add Items callback
        await tester.tap(find.text('T02 • Dining'));
        await tester.pumpAndSettle();
        expect(find.text('Table T02'), findsOneWidget);
        expect(find.text('1x Old Delhi Butter Chicken'), findsOneWidget);
        expect(find.text('2x Madras Filter Coffee'), findsOneWidget);
        await tester.tap(find.text('+ Add Items'));
        await tester.pumpAndSettle();
        expect(openedOrderTable?.code, 'T02');

        // Tap R01 -> ••• menu -> Table QR Code callback
        await tester.tap(find.text('R01'));
        await tester.pumpAndSettle();
        expect(find.text('Table R01'), findsOneWidget);
        await tester.tap(find.byTooltip('More table actions'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Table QR Code'));
        await tester.pumpAndSettle();
        expect(openedQrTable?.code, 'R01');
      },
    );
  });

  group('QrStudioScreen & QrPdfService', () {
    testWidgets(
      'generates signed LAN URL, masks raw IP on tent by default, reveals signed URL, and saves style',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = _createSignedInContainer(db);
        addTearDown(container.dispose);

        container
            .read(appDataProvider.notifier)
            .setLanStatus(
              const LanStatus(
                mode: AppMode.host,
                isOnline: true,
                hostIp: '192.168.1.42',
                port: 8080,
              ),
            );

        await tester.pumpWidget(
          _wrapScreen(container, const QrStudioScreen(initialTableId: 'tbl-t01')),
        );
        await tester.pumpAndSettle();

        final config = container.read(restaurantConfigProvider);
        final table1 = container
            .read(tablesProvider)
            .firstWhere((t) => t.id == 'tbl-t01');
        final expectedSignedUrl = QrPdfService.buildSignedOrderUrl(
          host: '192.168.1.42',
          port: 8080,
          table: table1,
          config: config,
        );
        expect(expectedSignedUrl, startsWith('http://192.168.1.42:8080/order/T01?sig='));
        final parsedUri = Uri.parse(expectedSignedUrl);
        expect(
          SecurityUtils.verifyTableQr(
            secret: config.qrSigningSecret,
            tableId: table1.id,
            keyVersion: config.qrKeyVersion,
            signature: parsedUri.queryParameters['sig'] ?? '',
          ),
          isTrue,
        );

        // Raw signed URL is NOT leaked on the customer-facing tent preview, while
        // the LAN status bar shows host:port + active table code.
        expect(find.text('TABLE T01'), findsOneWidget);
        expect(find.text('LAN 192.168.1.42:8080 • Table T01'), findsOneWidget);
        expect(find.text(expectedSignedUrl), findsNothing);

        // Switch format tabs (Table Tent -> Sticker -> A4 Standee)
        await tester.tap(find.text('Sticker'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('A4 Standee'));
        await tester.pumpAndSettle();
        expect(find.text('Digital Menu & Table Ordering'), findsOneWidget);

        // Switch card surface (Print White -> Dark Slate) & accent swatch (Antique Brass)
        await tester.tap(find.text('Dark Slate'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Antique Brass'));
        await tester.pumpAndSettle();

        // Toggle Show Guest Wi-Fi and enter custom SSID
        final wifiSwitch = find
            .descendant(
              of: find.ancestor(
                of: find.text('Show Guest Wi-Fi'),
                matching: find.byType(Row),
              ),
              matching: find.byType(Switch),
            )
            .first;
        await tester.ensureVisible(wifiSwitch);
        await tester.tap(wifiSwitch);
        await tester.pumpAndSettle();

        final ssidField = find.widgetWithText(TextField, 'Wi-Fi Network Name');
        await tester.ensureVisible(ssidField);
        await tester.enterText(ssidField, 'PlateGrid_5G');
        await tester.pumpAndSettle();
        expect(find.text('Wi-Fi: PlateGrid_5G'), findsOneWidget);

        // Toggle Waiter Approval Gate and verify persisted config mutation
        final initialGate = container
            .read(restaurantConfigProvider)
            .requireWaiterQrApproval;
        final gateSwitch = find
            .descendant(
              of: find.ancestor(
                of: find.text('Waiter Approval Gate'),
                matching: find.byType(Row),
              ),
              matching: find.byType(Switch),
            )
            .first;
        await tester.ensureVisible(gateSwitch);
        await tester.tap(gateSwitch);
        await _waitUntil(
          tester,
          () =>
              container
                  .read(restaurantConfigProvider)
                  .requireWaiterQrApproval ==
              !initialGate,
        );
        await _flushIo(tester);

        expect(
          container.read(restaurantConfigProvider).requireWaiterQrApproval,
          !initialGate,
        );
      },
    );

    test(
      'QrPdfService validates logos, blocks public hosts, masks IP on tents, supports .local alias, and builds %PDF-',
      () async {
        final config = RestaurantConfig(
          name: 'PlateGrid Bistro & Cafe',
          address: 'Indiranagar, Bengaluru',
          phone: '+91 80 4123 5678',
          wifiSsid: 'PlateGrid_LAN',
          wifiPassword: 'guest',
          qrSigningSecret: SecurityUtils.generateSecretKey(),
          qrKeyVersion: 2,
          requireSignedQrUrls: true,
          maskHostIpInUi: true,
          updatedAt: DateTime.utc(2026, 12, 19),
        );

        final t1 = TableModel(
          id: 'tbl-t01',
          code: 'T01',
          name: 'Table 01',
          zone: 'Main Hall',
          qrHeadline: 'Scan & Order · Fresh Coffee ₹95',
          qrAccentColorHex: '#C2511E',
          qrWifiNote: 'Wi-Fi: PlateGrid_LAN | Pass: guest',
          customLogoBase64: _sample1x1PngBase64,
          updatedAt: DateTime.utc(2026, 12, 19),
        );
        final t2 = t1.copyWith(id: 'tbl-t02', code: 'T02', name: 'Table 02');
        final t3 = t1.copyWith(
          id: 'tbl-t03',
          code: 'T03',
          name: 'Table 03',
          qrAccentColorHex: '#0F766E',
          clearCustomLogo: true,
        );

        // Host allowlist blocks public domains & cloud metadata IPs
        expect(QrPdfService.isAllowedQrHost('192.168.1.42'), isTrue);
        expect(QrPdfService.isAllowedQrHost('plategrid.local'), isTrue);
        expect(QrPdfService.isAllowedQrHost('evil.example.com'), isFalse);
        expect(QrPdfService.isAllowedQrHost('8.8.8.8'), isFalse);
        expect(QrPdfService.isAllowedQrHost('169.254.169.254'), isFalse);

        // Signed URL & IP-masked printed tent caption
        final signedUrl1 = QrPdfService.buildSignedOrderUrl(
          host: '192.168.1.42',
          port: 8080,
          table: t1,
          config: config,
        );
        expect(signedUrl1, startsWith('http://192.168.1.42:8080/order/T01?sig='));
        final maskedCaption = QrPdfService.buildPrintedCaption(
          table: t1,
          orderUrl: signedUrl1,
          config: config,
          maskRawIp: true,
        );
        expect(maskedCaption, isNot(contains('192.168.1.42')));
        expect(maskedCaption, isNot(contains('sig=')));
        expect(maskedCaption, contains('PlateGrid_LAN'));

        // Configured .local host alias used in QR and clean alias printed without ?sig=
        final aliasConfig = config.copyWith(hostAlias: 'plategrid.local');
        final aliasUrl = QrPdfService.buildSignedOrderUrl(
          host: '192.168.1.42',
          port: 8080,
          table: t1,
          config: aliasConfig,
        );
        expect(aliasUrl, startsWith('http://plategrid.local:8080/order/T01?sig='));
        final aliasCaption = QrPdfService.buildPrintedCaption(
          table: t1,
          orderUrl: aliasUrl,
          config: aliasConfig,
          maskRawIp: true,
        );
        expect(aliasCaption, 'http://plategrid.local:8080/order/T01');

        // Logo magic-byte validation: valid PNG accepted, spoofed HTML/text rejected
        expect(
          QrPdfService.decodeLogoBytes(_sample1x1PngBase64),
          equals(base64Decode(_sample1x1PngBase64)),
        );
        final fakeHtmlLogo = base64Encode(utf8.encode('<html><script>alert(1)</script></html>'));
        expect(QrPdfService.decodeLogoBytes(fakeHtmlLogo), isNull);

        final items = [
          QrTentPrintItem(
            table: t1,
            orderUrl: signedUrl1,
            maskUrlOnTent: true,
            displayUrlLabel: maskedCaption,
          ),
          QrTentPrintItem(
            table: t2,
            orderUrl: QrPdfService.buildSignedOrderUrl(
              host: '192.168.1.42',
              port: 8080,
              table: t2,
              config: config,
            ),
            maskUrlOnTent: true,
          ),
          QrTentPrintItem(
            table: t3,
            orderUrl: QrPdfService.buildSignedOrderUrl(
              host: '192.168.1.42',
              port: 8080,
              table: t3,
              config: config,
            ),
            maskUrlOnTent: true,
          ),
        ];

        final singleBytes = await QrPdfService.buildSingleTablePdf(
          item: items.first,
          config: config,
        );
        expect(singleBytes.length, greaterThan(500));
        expect(_startsWithPdfMagic(singleBytes), isTrue);

        final sheet4Bytes = await QrPdfService.buildAllTablesPdf(
          items: items,
          config: config,
          tentsPerPage: 4,
        );
        expect(sheet4Bytes.length, greaterThan(500));
        expect(_startsWithPdfMagic(sheet4Bytes), isTrue);

        final sheet2Bytes = await QrPdfService.buildAllTablesPdf(
          items: items,
          config: config,
          tentsPerPage: 2,
        );
        expect(sheet2Bytes.length, greaterThan(500));
        expect(_startsWithPdfMagic(sheet2Bytes), isTrue);
      },
    );
  });

  group('Responsive Viewport Smoke Tests', () {
    for (final size in const <Size>[
      Size(390, 844),
      Size(820, 1180),
      Size(1440, 900),
    ]) {
      testWidgets(
        'renders Menu, Floor Plan, and QR Studio cleanly at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final container = _createSignedInContainer(db);
          addTearDown(container.dispose);

          await tester.pumpWidget(
            _wrapScreen(container, const MenuManagerScreen()),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            _wrapScreen(container, const FloorPlanScreen()),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            _wrapScreen(container, const QrStudioScreen()),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'renders CategoryManagerDialog, MenuItemDialog, and TableFormDialog cleanly on 390x844 Phone',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = _createSignedInContainer(db);
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _wrapScreen(container, const CategoryManagerDialog()),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          _wrapScreen(container, const MenuItemDialog()),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          _wrapScreen(container, const TableFormDialog()),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
