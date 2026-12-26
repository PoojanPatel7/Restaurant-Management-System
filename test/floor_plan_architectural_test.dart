import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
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
      home: Scaffold(body: child),
    ),
  );
}

List<TableModel> _generateTables(int count, {int zoneCount = 1}) {
  const zones = ['Main Hall', 'Outdoor', 'AC Lounge', 'Garden Terrace'];
  final now = DateTime.utc(2026, 12, 23);
  return List<TableModel>.generate(count, (i) {
    final code = 'T${(i + 1).toString().padLeft(2, '0')}';
    final zone = zones[i % zoneCount.clamp(1, zones.length)];
    final cap = switch (i % 5) {
      0 => 2,
      1 => 4,
      2 => 6,
      3 => 8,
      _ => 4,
    };
    return TableModel(
      id: 'tbl-stress-$i',
      code: code,
      name: 'Table $code',
      zone: zone,
      capacity: cap,
      updatedAt: now,
    );
  });
}

void _assertZeroOverlaps(List<PositionedTable> items) {
  for (var i = 0; i < items.length; i++) {
    for (var j = i + 1; j < items.length; j++) {
      final a = items[i].rect;
      final b = items[j].rect;
      expect(
        a.overlaps(b),
        isFalse,
        reason:
            'Overlap detected between ${items[i].table.code} ($a) and ${items[j].table.code} ($b)',
      );
    }
  }
}

Future<void> _waitUntil(
  WidgetTester tester,
  bool Function() predicate, {
  int maxAttempts = 60,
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
  group('TableModel backward compatibility', () {
    test('deserializes legacy table JSON without layoutX, layoutY, shape, or zone', () {
      final legacyJson = <String, dynamic>{
        'id': 'tbl-legacy-1',
        'code': 'L01',
        'name': 'Legacy Lounge Booth',
        'capacity': 4,
        'status': 'activeSession',
        'currentSessionId': 'sess-1',
        'updatedAt': '2026-12-01T10:00:00.000Z',
      };

      final parsed = TableModel.fromJson(legacyJson);
      expect(parsed.id, 'tbl-legacy-1');
      expect(parsed.code, 'L01');
      expect(parsed.zone, 'Main Hall');
      expect(parsed.status, TableStatus.activeSession);
      expect(parsed.shape, isNull);
      expect(parsed.layoutX, isNull);
      expect(parsed.layoutY, isNull);
      expect(parsed.layoutRotationDeg, 0.0);
      expect(parsed.hasExplicitLayout, isFalse);
      // Infers booth from "Lounge Booth" in name
      expect(parsed.effectiveShape, PgTableShape.booth);

      // Legacy round-trip omits optional unset layout keys cleanly
      final reEncoded = parsed.toJson();
      expect(reEncoded.containsKey('layoutX'), isFalse);
      expect(reEncoded.containsKey('layoutY'), isFalse);
      expect(reEncoded.containsKey('shape'), isFalse);

      // Explicit layout fields serialize & deserialize accurately
      final positioned = parsed.copyWith(
        shape: PgTableShape.diamond,
        layoutX: 240.0,
        layoutY: 160.0,
        layoutRotationDeg: 45.0,
      );
      final roundTrip = TableModel.fromJson(positioned.toJson());
      expect(roundTrip.shape, PgTableShape.diamond);
      expect(roundTrip.effectiveShape, PgTableShape.diamond);
      expect(roundTrip.layoutX, 240.0);
      expect(roundTrip.layoutY, 160.0);
      expect(roundTrip.layoutRotationDeg, 45.0);
      expect(roundTrip.hasExplicitLayout, isTrue);
    });
  });

  group('FloorLayoutEngine scalability stress tests', () {
    for (final count in [8, 25, 60, 80]) {
      test('lays out $count tables in single zone with zero overlaps', () {
        final tables = _generateTables(count, zoneCount: 1);
        final layout = FloorLayoutEngine.computeLayout(tables);

        expect(layout.tables.length, count);
        _assertZeroOverlaps(layout.tables);

        expect(layout.canvasSize.width, greaterThanOrEqualTo(1040));
        expect(layout.canvasSize.height, greaterThanOrEqualTo(680));
        for (final item in layout.tables) {
          expect(item.rect.left, greaterThanOrEqualTo(0));
          expect(item.rect.top, greaterThanOrEqualTo(0));
          expect(item.rect.right, lessThanOrEqualTo(layout.canvasSize.width));
          expect(item.rect.bottom, lessThanOrEqualTo(layout.canvasSize.height));
        }
      });

      test('lays out $count tables across 4 zones in All-Zones mode with zero overlaps', () {
        final tables = _generateTables(count, zoneCount: 4);
        final layout = FloorLayoutEngine.computeLayout(
          tables,
          groupByZone: true,
        );

        expect(layout.tables.length, count);
        expect(layout.zoneWings.length, 4);
        _assertZeroOverlaps(layout.tables);
      });
    }

    test('places new unpositioned tables without overlapping manually positioned tables', () {
      final now = DateTime.utc(2026, 12, 23);
      final tables = [
        TableModel(
          id: 'tbl-1',
          code: 'T01',
          name: 'Table 01',
          zone: 'Main Hall',
          capacity: 6,
          layoutX: 60,
          layoutY: 60,
          updatedAt: now,
        ),
        for (var i = 2; i <= 12; i++)
          TableModel(
            id: 'tbl-$i',
            code: 'T${i.toString().padLeft(2, '0')}',
            name: 'Table $i',
            zone: 'Main Hall',
            capacity: 4,
            updatedAt: now,
          ),
      ];

      final layout = FloorLayoutEngine.computeLayout(tables);
      expect(layout.tables.length, 12);
      _assertZeroOverlaps(layout.tables);
      final t1 = layout.tables.firstWhere((e) => e.table.id == 'tbl-1');
      expect(t1.rect.left, 60);
      expect(t1.rect.top, 60);
    });

    test('snaps coordinates to 20px architectural grid', () {
      expect(FloorLayoutEngine.snapCoordinate(29), 20);
      expect(FloorLayoutEngine.snapCoordinate(31), 40);
      expect(FloorLayoutEngine.snapCoordinate(-15), 20);
    });
  });

  group('Architectural FloorPlanScreen UI & Interactions', () {
    late Directory tempDir;
    late JsonDatabase db;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('plategrid_floor_arch_');
      db = JsonDatabase(rootDirectory: tempDir);
      await db.init();
    });

    tearDown(() async {
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets(
      'Desktop (1440x900): auto-selects first active table, selects Vacant & Active tables, filters status dots',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = _createAdminContainer(db);
        addTearDown(container.dispose);

        // Seed one active table (T01) with a KOT so we test both Vacant & Active
        await tester.runAsync(() async {
          final repo = container.read(appDataProvider.notifier);
          final now = DateTime.now().toUtc();
          final session = TableSession(
            sessionId: 'sess-arch-1',
            tableId: 'tbl-t01',
            tableCode: 'T01',
            status: SessionStatus.waiterVerified,
            token: 'tok-arch',
            verifiedByWaiterId: 'usr-waiter',
            verifiedByWaiterName: 'Priya Nair',
            guestCount: 4,
            createdAt: now.subtract(const Duration(minutes: 15)),
            verifiedAt: now.subtract(const Duration(minutes: 14)),
          );
          await repo.upsertSession(session);
          await repo.createKot(
            KotOrder(
              id: 'kot-arch-1',
              kotNumber: 'KOT-0077',
              sessionId: session.sessionId,
              tableId: 'tbl-t01',
              tableCode: 'T01',
              status: KotStatus.preparing,
              items: const [
                OrderLineItem(
                  menuItemId: 'itm-paneer-tikka',
                  name: 'Charcoal Paneer Tikka',
                  qty: 2,
                  unitPrice: 280,
                  gstPercent: 5,
                ),
              ],
              createdByUserId: 'usr-waiter',
              createdByName: 'Priya Nair',
              createdAt: now.subtract(const Duration(minutes: 12)),
              updatedAt: now.subtract(const Duration(minutes: 12)),
            ),
          );
          await repo.upsertTable(
            container
                .read(tablesProvider)
                .firstWhere((t) => t.id == 'tbl-t01')
                .copyWith(
                  status: TableStatus.activeSession,
                  currentSessionId: session.sessionId,
                ),
          );
        });

        await tester.pumpWidget(
          _wrapDark(container, const FloorPlanScreen()),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // First active table (T01) is auto-selected on open
        expect(find.text('Table T01'), findsOneWidget);
        expect(find.text('2x Charcoal Paneer Tikka'), findsOneWidget);
        expect(find.text('+ Add Items'), findsOneWidget);
        expect(find.text('Print KOT'), findsOneWidget);
        // Locked while KOT is preparing
        expect(find.textContaining('PAY & SETTLE'), findsNothing);
        expect(
          find.byKey(const ValueKey('table_settle_locked_tbl-t01')),
          findsOneWidget,
        );

        // Select Vacant table T03
        await tester.tap(find.text('T03'));
        await tester.pumpAndSettle();
        expect(find.text('Table T03'), findsOneWidget);
        expect(find.text('Seat Guests & Start Order'), findsOneWidget);

        // Select Active table T01 again
        await tester.tap(find.text('T01 • Dining'));
        await tester.pumpAndSettle();
        expect(find.text('Table T01'), findsOneWidget);

        // Status spotlight filter toggle
        await tester.tap(find.text('Dining').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dining').first);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Mobile (390x844): renders cleanly with zero overflows and opens Inspector bottom sheet on tap',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = _createAdminContainer(db);
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _wrapDark(container, const FloorPlanScreen()),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Tap T01 -> opens modal inspector bottom sheet
        await tester.tap(find.text('T01'));
        await tester.pumpAndSettle();
        expect(find.text('Table T01'), findsOneWidget);
        expect(find.text('Seat Guests & Start Order'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'TableFormDialog picks Furniture Style & Seat preset with live preview and saves shape',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = _createAdminContainer(db);
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _wrapDark(container, const TableFormDialog()),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Table Code *'),
          'B12',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Display Name *'),
          'VIP Lounge Booth',
        );
        await tester.tap(find.text('8p'));
        await tester.tap(find.text('Booth'));
        await tester.pumpAndSettle();
        expect(find.textContaining('8 seats'), findsOneWidget);

        await tester.tap(find.text('Create Table'));
        await _waitUntil(
          tester,
          () =>
              container.read(tablesProvider).any((t) => t.code == 'B12') &&
              container
                  .read(logsProvider)
                  .any((l) => l.action == 'TABLE_CREATED'),
        );
        await _flushIo(tester);

        final created = container
            .read(tablesProvider)
            .firstWhere((t) => t.code == 'B12');
        expect(created.capacity, 8);
        expect(created.shape, PgTableShape.booth);
      },
    );
  });
}
