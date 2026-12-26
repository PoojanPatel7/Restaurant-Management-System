import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';
import 'package:plategrid_local/features/tables/tables.dart';

ProviderContainer _createAdminContainer(JsonDatabase db) {
  final container = ProviderContainer(
    overrides: [jsonDatabaseProvider.overrideWithValue(db)],
  );
  final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
  container.read(appDataProvider.notifier).setCurrentUser(admin);
  return container;
}

Widget _wrapDark(ProviderContainer container, Widget child) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: PlateGridTheme.dark(),
      builder: (_, c) => PgToastScope(child: c ?? const SizedBox.shrink()),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  late Directory tempDir;
  late JsonDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('plategrid_floor_min_');
    db = JsonDatabase(rootDirectory: tempDir);
    await db.init();
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Minimalist Live Floor Plan', () {
    testWidgets(
      'Default 8-table layout renders with zero overflows on Desktop (1440x900) and Mobile (390x844)',
      (tester) async {
        final container = _createAdminContainer(db);
        addTearDown(container.dispose);

        // Desktop 1440x900
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _wrapDark(container, const FloorPlanScreen()),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('0 of 8 Tables Active • 0 Guests'), findsOneWidget);
        expect(find.text('Select a Table'), findsOneWidget);
        for (final code in ['T01', 'T02', 'T03', 'T04', 'T05', 'T06', 'T07', 'T08']) {
          expect(find.text(code), findsOneWidget);
        }

        // Mobile 390x844
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('T01'), findsOneWidget);
      },
    );

    testWidgets(
      'Scalability: 36 tables across 4 zones scroll cleanly without overlap or layout exceptions',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = _createAdminContainer(db);
        addTearDown(container.dispose);

        await tester.runAsync(() async {
          final repo = container.read(appDataProvider.notifier);
          final now = DateTime.now().toUtc();
          const zones = ['Main Hall', 'Outdoor', 'AC Lounge', 'Rooftop'];
          const caps = [2, 4, 6, 8, 4, 10];
          for (var i = 9; i <= 36; i++) {
            final code = 'T${i.toString().padLeft(2, '0')}';
            await repo.upsertTable(
              TableModel(
                id: 'tbl-scale-$i',
                code: code,
                name: 'Table $code',
                zone: zones[i % zones.length],
                capacity: caps[i % caps.length],
                updatedAt: now,
              ),
            );
          }
        });

        await tester.pumpWidget(
          _wrapDark(container, const FloorPlanScreen()),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('0 of 36 Tables Active • 0 Guests'), findsOneWidget);
        // Zone section headers appear for large multi-zone floor plans
        expect(find.text('MAIN HALL'), findsOneWidget);
        expect(find.text('ROOFTOP'), findsOneWidget);

        // Scroll down smoothly inside the dot canvas
        await tester.drag(
          find.byType(SingleChildScrollView).last,
          const Offset(0, -450),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Status dot filtering (Free, Seated, Dining, Billing, Rush) and search with Clear Filters',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = _createAdminContainer(db);
        addTearDown(container.dispose);

        await tester.runAsync(() async {
          final repo = container.read(appDataProvider.notifier);
          final now = DateTime.now().toUtc();

          // T01 -> Seated (activeSession, no KOTs yet)
          await repo.upsertTable(
            container
                .read(tablesProvider)
                .firstWhere((t) => t.id == 'tbl-t01')
                .copyWith(status: TableStatus.activeSession),
          );

          // T02 -> Dining (activeSession + fresh KOT)
          final s2 = TableSession(
            sessionId: 'sess-t02',
            tableId: 'tbl-t02',
            tableCode: 'T02',
            status: SessionStatus.waiterVerified,
            token: 'tok-2',
            createdAt: now.subtract(const Duration(minutes: 10)),
          );
          await repo.upsertSession(s2);
          await repo.createKot(
            KotOrder(
              id: 'kot-t02',
              kotNumber: 'KOT-0101',
              sessionId: s2.sessionId,
              tableId: 'tbl-t02',
              tableCode: 'T02',
              status: KotStatus.preparing,
              items: const [
                OrderLineItem(
                  menuItemId: 'itm-1',
                  name: 'Paneer Tikka',
                  qty: 1,
                  unitPrice: 280,
                ),
              ],
              createdByUserId: 'usr-admin',
              createdByName: 'Admin',
              createdAt: now.subtract(const Duration(minutes: 8)),
              updatedAt: now.subtract(const Duration(minutes: 8)),
            ),
          );
          await repo.upsertTable(
            container
                .read(tablesProvider)
                .firstWhere((t) => t.id == 'tbl-t02')
                .copyWith(
                  status: TableStatus.activeSession,
                  currentSessionId: s2.sessionId,
                ),
          );

          // T03 -> Billing
          await repo.upsertTable(
            container
                .read(tablesProvider)
                .firstWhere((t) => t.id == 'tbl-t03')
                .copyWith(status: TableStatus.billPrinted),
          );

          // T04 -> Rush (overdue KOT >= 25m)
          final s4 = TableSession(
            sessionId: 'sess-t04',
            tableId: 'tbl-t04',
            tableCode: 'T04',
            status: SessionStatus.waiterVerified,
            token: 'tok-4',
            createdAt: now.subtract(const Duration(minutes: 32)),
          );
          await repo.upsertSession(s4);
          final createdKot4 = await repo.createKot(
            KotOrder(
              id: 'kot-t04',
              kotNumber: 'KOT-0102',
              sessionId: s4.sessionId,
              tableId: 'tbl-t04',
              tableCode: 'T04',
              status: KotStatus.newOrder,
              items: const [
                OrderLineItem(
                  menuItemId: 'itm-2',
                  name: 'Butter Chicken',
                  qty: 1,
                  unitPrice: 420,
                ),
              ],
              createdByUserId: 'usr-admin',
              createdByName: 'Admin',
              createdAt: now.subtract(const Duration(minutes: 30)),
              updatedAt: now.subtract(const Duration(minutes: 30)),
            ),
          );
          await repo.upsertKot(
            createdKot4.copyWith(
              createdAt: now.subtract(const Duration(minutes: 30)),
            ),
          );
          await repo.upsertTable(
            container
                .read(tablesProvider)
                .firstWhere((t) => t.id == 'tbl-t04')
                .copyWith(
                  status: TableStatus.activeSession,
                  currentSessionId: s4.sessionId,
                ),
          );
        });

        await tester.pumpWidget(
          _wrapDark(container, const FloorPlanScreen()),
        );
        await tester.pumpAndSettle();

        expect(find.text('T01 • Seated'), findsOneWidget);
        expect(find.text('T02 • Dining'), findsOneWidget);
        expect(find.text('T03 • Billing'), findsOneWidget);
        expect(find.text('T04 • Rush'), findsOneWidget);

        // Toggle Rush spotlight on and off
        await tester.tap(find.text('Rush'));
        await tester.pumpAndSettle();
        final t02Opacity = tester.widget<AnimatedOpacity>(
          find
              .ancestor(
                of: find.text('T02 • Dining'),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        );
        expect(t02Opacity.opacity, 0.25);

        await tester.tap(find.text('Rush'));
        await tester.pumpAndSettle();

        // Search with no match -> Clear Filters button restores all tables
        await tester.enterText(
          find.widgetWithText(TextField, 'Search table...'),
          'NONEXISTENT_999',
        );
        await tester.pumpAndSettle();
        expect(find.text('No matching tables'), findsOneWidget);
        await tester.tap(find.text('Clear Filters'));
        await tester.pumpAndSettle();
        expect(find.text('T02 • Dining'), findsOneWidget);
      },
    );

    testWidgets(
      'Inspector actions: Vacant seating, Active + Add Items, Print KOT toast, PAY & SETTLE, and ••• menu',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = _createAdminContainer(db);
        addTearDown(container.dispose);

        await tester.runAsync(() async {
          final repo = container.read(appDataProvider.notifier);
          final now = DateTime.now().toUtc();
          final s2 = TableSession(
            sessionId: 'sess-act-2',
            tableId: 'tbl-t02',
            tableCode: 'T02',
            status: SessionStatus.waiterVerified,
            token: 'tok-act-2',
            guestCount: 3,
            createdAt: now.subtract(const Duration(minutes: 12)),
          );
          await repo.upsertSession(s2);
          await repo.createKot(
            KotOrder(
              id: 'kot-act-2',
              kotNumber: 'KOT-0200',
              sessionId: s2.sessionId,
              tableId: 'tbl-t02',
              tableCode: 'T02',
              status: KotStatus.preparing,
              items: const [
                OrderLineItem(
                  menuItemId: 'itm-butter-chicken',
                  name: 'Old Delhi Butter Chicken',
                  qty: 2,
                  unitPrice: 420,
                ),
              ],
              createdByUserId: 'usr-admin',
              createdByName: 'Admin',
              createdAt: now.subtract(const Duration(minutes: 10)),
              updatedAt: now.subtract(const Duration(minutes: 10)),
            ),
          );
          await repo.upsertTable(
            container
                .read(tablesProvider)
                .firstWhere((t) => t.id == 'tbl-t02')
                .copyWith(
                  status: TableStatus.activeSession,
                  currentSessionId: s2.sessionId,
                ),
          );
        });

        TableModel? settledTable;
        TableModel? addedOrderTable;

        await tester.pumpWidget(
          _wrapDark(
            container,
            FloorPlanScreen(
              onOpenWaiterOrder: (t) => addedOrderTable = t,
              onOpenSettlement: (t, _) => settledTable = t,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // T02 is auto-selected as first active table
        expect(find.text('Table T02'), findsOneWidget);
        expect(find.text('2x Old Delhi Butter Chicken'), findsOneWidget);

        // + Add Items
        await tester.tap(find.text('+ Add Items'));
        await tester.pumpAndSettle();
        expect(addedOrderTable?.code, 'T02');

        // Print KOT shows PgToast feedback (run inside runAsync so logs.json write finishes cleanly)
        await tester.runAsync(() async {
          await tester.tap(find.text('Print KOT'));
          await Future<void>.delayed(const Duration(milliseconds: 120));
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Printed KOT for Table T02'), findsOneWidget);

        // Drain toast timer cleanly
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();

        // PAY & SETTLE is LOCKED while KOT is still preparing
        expect(find.textContaining('PAY & SETTLE'), findsNothing);
        expect(
          find.byKey(const ValueKey('table_settle_locked_tbl-t02')),
          findsOneWidget,
        );

        // Serve the item directly from Table Inspector -> unlocks PAY & SETTLE!
        await tester.runAsync(() async {
          await tester.tap(find.textContaining('Tap to Serve'));
          for (var i = 0; i < 40; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
            final kot = container
                .read(kotsProvider)
                .where((k) => k.id == 'kot-act-2')
                .firstOrNull;
            if (kot != null && kot.areAllItemsServed) break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 120));
        });
        await tester.pumpAndSettle();
        expect(find.text('Served ✓'), findsOneWidget);
        expect(find.textContaining('PAY & SETTLE'), findsOneWidget);
        await tester.tap(find.textContaining('PAY & SETTLE'));
        await tester.pumpAndSettle();
        expect(settledTable?.code, 'T02');

        // ••• secondary actions menu on active table
        await tester.tap(find.byTooltip('More table actions'));
        await tester.pumpAndSettle();
        expect(find.text('Print Interim Bill'), findsOneWidget);
        expect(find.text('View KOTs (1)'), findsOneWidget);
        expect(find.text('Transfer Table'), findsOneWidget);
        expect(find.text('Table QR Code'), findsOneWidget);
        expect(find.text('Edit Table'), findsOneWidget);
        expect(find.text('Clear / Free Table'), findsOneWidget);

        // Dismiss menu by tapping outside
        await tester.tapAt(const Offset(100, 100));
        await tester.pumpAndSettle();

        // Select Vacant table T06 and test Seat Guests & Start Order
        await tester.tap(find.text('T06'));
        await tester.pumpAndSettle();
        expect(find.text('Table T06'), findsOneWidget);
        expect(find.text('Seat Guests & Start Order'), findsOneWidget);
        await tester.tap(find.text('Seat Guests & Start Order'));
        await tester.pumpAndSettle();
        expect(addedOrderTable?.code, 'T06');
      },
    );
  });
}
