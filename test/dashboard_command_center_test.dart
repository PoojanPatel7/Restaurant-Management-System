import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/navigation/app_router.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/features/reports/dashboard_overview_screen.dart';
import 'package:plategrid_local/features/reports/reports_calculator.dart';

void main() {
  group('DashboardSnapshot analytics calculator', () {
    test(
      'computes clean zero-data baseline without NaN or Infinity on empty day',
      () {
        final now = DateTime(2026, 12, 23, 10, 30);
        final snap = ReportsCalculator.calculateDashboardSnapshot(
          bills: const [],
          tables: const [],
          sessions: const [],
          kots: const [],
          logs: const [],
          now: now,
        );

        expect(snap.todayNetSales, 0.0);
        expect(snap.yesterdayNetSales, 0.0);
        expect(snap.salesDeltaPercent, isNull);
        expect(snap.todaySettledBillsCount, 0);
        expect(snap.averageTicketValue, 0.0);
        expect(snap.cashSalesToday, 0.0);
        expect(snap.digitalSalesToday, 0.0);
        expect(snap.hourlyBuckets.length, greaterThanOrEqualTo(6));
        expect(snap.peakHourLabel, '—');
        expect(snap.peakHourIndex, isNull);
        expect(snap.totalTables, 0);
        expect(snap.activeTables, 0);
        expect(snap.occupancyRatio, 0.0);
        expect(snap.occupancyRatio.isNaN, isFalse);
        expect(snap.pendingQrDraftsCount, 0);
        expect(snap.avgQrWaitMinutes, isNull);
        expect(snap.openKotsCount, 0);
        expect(snap.avgPrepMinutes, 0.0);
        expect(snap.shiftName, 'Breakfast Shift');
      },
    );

    test(
      'computes hourly buckets, payment split, occupancy, QR wait, and KDS queues accurately',
      () {
        final now = DateTime(2026, 12, 23, 14, 20);
        final yesterday = now.subtract(const Duration(days: 1));

        final bills = [
          BillModel(
            id: 'b-yest',
            billNumber: 'PG-Y1',
            items: const [],
            subtotal: 1000,
            grandTotal: 1000,
            paymentMode: PaymentMode.cash,
            createdByUserId: 'u1',
            createdByName: 'Admin',
            createdAt: yesterday,
          ),
          BillModel(
            id: 'b-1',
            billNumber: 'PG-T1',
            items: const [],
            subtotal: 500,
            grandTotal: 500,
            paymentMode: PaymentMode.cash,
            createdByUserId: 'u1',
            createdByName: 'Admin',
            createdAt: DateTime(2026, 12, 23, 11, 15),
          ),
          BillModel(
            id: 'b-2',
            billNumber: 'PG-T2',
            items: const [],
            subtotal: 1000,
            grandTotal: 1000,
            paymentMode: PaymentMode.upi,
            createdByUserId: 'u1',
            createdByName: 'Admin',
            createdAt: DateTime(2026, 12, 23, 13, 10),
          ),
          BillModel(
            id: 'b-void',
            billNumber: 'PG-TV',
            items: const [],
            subtotal: 999,
            grandTotal: 999,
            paymentMode: PaymentMode.card,
            isVoided: true,
            createdByUserId: 'u1',
            createdByName: 'Admin',
            createdAt: DateTime(2026, 12, 23, 13, 30),
          ),
        ];

        final tables = [
          TableModel(
            id: 't1',
            code: 'T1',
            name: 'Table 1',
            zone: 'Main Hall',
            status: TableStatus.activeSession,
            currentSessionId: 's-active',
            updatedAt: now,
          ),
          TableModel(
            id: 't2',
            code: 'T2',
            name: 'Table 2',
            zone: 'Main Hall',
            status: TableStatus.billPrinted,
            updatedAt: now,
          ),
          TableModel(
            id: 't3',
            code: 'T3',
            name: 'Table 3',
            zone: 'Main Hall',
            status: TableStatus.free,
            updatedAt: now,
          ),
          TableModel(
            id: 't4',
            code: 'T4',
            name: 'Table 4',
            zone: 'Outdoor',
            status: TableStatus.draftCart,
            currentSessionId: 's-draft',
            updatedAt: now,
          ),
        ];

        final sessions = [
          TableSession(
            sessionId: 's-active',
            tableId: 't1',
            tableCode: 'T1',
            token: 'tok1',
            status: SessionStatus.waiterVerified,
            createdAt: now.subtract(const Duration(minutes: 25)),
          ),
          TableSession(
            sessionId: 's-draft',
            tableId: 't4',
            tableCode: 'T4',
            token: 'tok2',
            status: SessionStatus.draftQr,
            createdAt: now.subtract(const Duration(minutes: 6)),
          ),
        ];

        final kots = [
          KotOrder(
            id: 'k1',
            kotNumber: 'KOT-001',
            sessionId: 's-active',
            tableId: 't1',
            tableCode: 'T1',
            status: KotStatus.preparing,
            items: const [
              OrderLineItem(
                menuItemId: 'm1',
                name: 'Paneer Tikka',
                qty: 1,
                unitPrice: 280,
              ),
            ],
            createdByUserId: 'u1',
            createdByName: 'Admin',
            createdAt: now.subtract(const Duration(minutes: 22)),
            updatedAt: now,
          ),
          KotOrder(
            id: 'k2',
            kotNumber: 'KOT-002',
            status: KotStatus.ready,
            items: const [
              OrderLineItem(
                menuItemId: 'm2',
                name: 'Masala Chai',
                qty: 2,
                unitPrice: 50,
              ),
            ],
            createdByUserId: 'u1',
            createdByName: 'Admin',
            createdAt: now.subtract(const Duration(minutes: 4)),
            updatedAt: now,
          ),
        ];

        final snap = ReportsCalculator.calculateDashboardSnapshot(
          bills: bills,
          tables: tables,
          sessions: sessions,
          kots: kots,
          now: now,
        );

        expect(snap.todayNetSales, 1500.0);
        expect(snap.yesterdayNetSales, 1000.0);
        expect(snap.salesDeltaPercent, 50.0);
        expect(snap.todaySettledBillsCount, 2);
        expect(snap.averageTicketValue, 750.0);
        expect(snap.cashSalesToday, 500.0);
        expect(snap.digitalSalesToday, 1000.0);
        expect(snap.peakHourLabel, '1:00 PM');
        expect(snap.totalTables, 4);
        expect(snap.activeTables, 3);
        expect(snap.vacantTables, 1);
        expect(snap.diningTables, 1);
        expect(snap.billingTables, 1);
        expect(snap.draftTables, 1);
        expect(snap.occupancyPercent, 75.0);
        expect(snap.tableEntries.firstWhere((e) => e.table.id == 't1').isOverdue, isTrue);
        expect(snap.pendingQrDraftsCount, 1);
        expect(snap.avgQrWaitMinutes, 6.0);
        expect(snap.openKotsCount, 2);
        expect(snap.prepCount, 1);
        expect(snap.readyCount, 1);
        expect(snap.overdueCount, 1);
        expect(snap.avgPrepMinutes, 13.0);
        expect(snap.shiftName, 'Lunch Shift');
      },
    );
  });

  group('DashboardOverviewScreen Command Center widget tests', () {
    late Directory tempDir;
    late JsonDatabase db;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('plategrid_cmd_');
      db = JsonDatabase(rootDirectory: tempDir);
      await db.init();
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<String> pumpCommandCenter(
      WidgetTester tester, {
      required Size size,
      required void Function(String) onNavigate,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        overrides: [jsonDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      final admin = container
          .read(accountsProvider)
          .firstWhere((a) => a.role == UserRole.admin);
      container.read(appDataProvider.notifier).setCurrentUser(admin);
      final firstTableCode = container.read(tablesProvider).first.code;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PlateGridTheme.dark(),
            home: Scaffold(
              body: DashboardOverviewScreen(
                clock: () => DateTime(2026, 12, 23, 13, 15),
                onNavigate: onNavigate,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return firstTableCode;
    }

    testWidgets(
      'renders desktop 1440x900 layout with zero overflows and wires KPI + mini-map navigation',
      (tester) async {
        final navigated = <String>[];
        final firstTableCode = await pumpCommandCenter(
          tester,
          size: const Size(1440, 900),
          onNavigate: navigated.add,
        );

        expect(tester.takeException(), isNull);
        expect(find.text("Today's Net Sales"), findsOneWidget);
        expect(find.text('Active Tables'), findsOneWidget);
        expect(find.text('Draft Carts Waiting'), findsOneWidget);
        expect(find.text('Open KOTs (Kitchen)'), findsOneWidget);
        expect(find.text('Hourly Sales & Lunch Shift Peak'), findsOneWidget);
        expect(find.text('Live Table Floor Plan Mini-Map'), findsOneWidget);
        expect(find.text('Recent Audit Activity'), findsOneWidget);
        expect(
          find.text('Sales curve will populate as bills are settled today'),
          findsOneWidget,
        );

        // Tap Active Tables KPI card -> navigates to /tables.
        await tester.tap(find.text('Active Tables'));
        await tester.pumpAndSettle();
        expect(navigated, contains(AppRoutes.tables));

        // Tap Open KOTs KPI card -> navigates to /kds.
        await tester.tap(find.text('Open KOTs (Kitchen)'));
        await tester.pumpAndSettle();
        expect(navigated, contains(AppRoutes.kds));

        // Tap first mini-map tile -> navigates to /tables.
        navigated.clear();
        await tester.ensureVisible(find.text(firstTableCode).first);
        await tester.tap(find.text(firstTableCode).first);
        await tester.pumpAndSettle();
        expect(navigated, [AppRoutes.tables]);
      },
    );

    testWidgets('renders mobile 390x844 layout with zero RenderFlex overflows', (
      tester,
    ) async {
      await pumpCommandCenter(
        tester,
        size: const Size(390, 844),
        onNavigate: (_) {},
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Live Table Floor Plan Mini-Map'), findsOneWidget);
      expect(find.text('Recent Audit Activity'), findsOneWidget);
    });
  });
}
