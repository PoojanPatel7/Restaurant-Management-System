import 'dart:io';

import 'package:flutter/gestures.dart';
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
        expect(snap.liveOpenTablesValue, 294.0);
        expect(snap.weeklyTrend.length, 7);
        expect(snap.weeklyTrend.last.isToday, isTrue);
        expect(snap.weeklyTrend.last.netSales, 1500.0);
        expect(snap.busyHourBuckets, isNotEmpty);
        expect(snap.busiestWindowLabel, '1 PM – 3 PM');
        expect(snap.busiestPeriodLabel, 'Lunch Rush');
        expect(snap.serviceSlots.length, 4);
      },
    );

    test(
      'computes expenses, net profit, menu availability, and top dishes fallback cleanly',
      () {
        final now = DateTime(2026, 12, 23, 19, 10);
        final bills = [
          BillModel(
            id: 'b-d1',
            billNumber: 'PG-D1',
            orderType: OrderType.takeaway,
            items: const [
              OrderLineItem(
                menuItemId: 'm-1',
                name: 'Paneer Butter Masala',
                qty: 3,
                unitPrice: 300,
              ),
            ],
            subtotal: 900,
            grandTotal: 900,
            paymentMode: PaymentMode.upi,
            createdByUserId: 'u1',
            createdByName: 'Admin',
            createdAt: DateTime(2026, 12, 23, 18, 15),
          ),
        ];
        final expenses = [
          ExpenseItem(
            id: 'e-1',
            title: 'Fresh Dairy',
            category: 'Dairy & Produce',
            amount: 250,
            date: now,
            paymentMode: PaymentMode.cash,
            createdByUserId: 'u1',
            createdByName: 'Admin',
            createdAt: now,
          ),
        ];
        const menu = [
          MenuItem(
            id: 'm-1',
            categoryId: 'c1',
            name: 'Paneer Butter Masala',
            price: 300,
            isAvailable: true,
          ),
          MenuItem(
            id: 'm-2',
            categoryId: 'c1',
            name: 'Garlic Naan',
            price: 80,
            isAvailable: false,
          ),
        ];

        final snap = ReportsCalculator.calculateDashboardSnapshot(
          bills: bills,
          tables: const [],
          sessions: const [],
          kots: const [],
          expenses: expenses,
          menuItems: menu,
          now: now,
        );

        expect(snap.todayExpenses, 250.0);
        expect(snap.todayNetProfit, 650.0);
        expect(snap.todayItemsSoldCount, 3);
        expect(snap.totalMenuItems, 2);
        expect(snap.unavailableMenuItems, 1);
        expect(snap.topDishes.length, 1);
        expect(snap.topDishes.first.name, 'Paneer Butter Masala');
        expect(snap.topDishesIsWeeklyFallback, isFalse);
        expect(snap.channelBreakdown.takeawayCount, 1);
        expect(snap.paymentBreakdown.upi, 900.0);
      },
    );

    test(
      'computes range-filtered sales curve, busy hours, momentum, and mix/dishes helpers accurately',
      () {
        final now = DateTime(2026, 12, 23, 15, 0);
        final bills = [
          BillModel(
            id: 'r-today',
            billNumber: 'PG-R1',
            orderType: OrderType.directCounter,
            items: const [
              OrderLineItem(
                menuItemId: 'm1',
                name: 'Cold Coffee',
                qty: 2,
                unitPrice: 120,
              ),
            ],
            subtotal: 240,
            grandTotal: 240,
            paymentMode: PaymentMode.cash,
            createdByUserId: 'u1',
            createdByName: 'Admin',
            createdAt: DateTime(2026, 12, 23, 11, 30),
          ),
          BillModel(
            id: 'r-d5',
            billNumber: 'PG-R2',
            orderType: OrderType.table,
            items: const [
              OrderLineItem(
                menuItemId: 'm2',
                name: 'Butter Paneer',
                qty: 1,
                unitPrice: 360,
              ),
            ],
            subtotal: 360,
            grandTotal: 360,
            paymentMode: PaymentMode.upi,
            createdByUserId: 'u1',
            createdByName: 'Admin',
            createdAt: DateTime(2026, 12, 19, 13, 15),
          ),
        ];

        final todayRange = ReportDateRange.resolve(
          ReportDatePreset.today,
          now: now,
        );
        final weekRange = ReportDateRange.resolve(
          ReportDatePreset.last7Days,
          now: now,
        );
        final custom30 = ReportDateRange(
          start: DateTime(2026, 11, 24),
          end: DateTime(2026, 12, 23, 23, 59, 59, 999),
        );

        final curveToday = ReportsCalculator.calculateSalesCurveForRange(
          bills: bills,
          range: todayRange,
          now: now,
        );
        expect(curveToday.isMultiDay, isFalse);
        expect(curveToday.totalSales, 240.0);

        final curveWeek = ReportsCalculator.calculateSalesCurveForRange(
          bills: bills,
          range: weekRange,
          now: now,
        );
        expect(curveWeek.isMultiDay, isTrue);
        expect(curveWeek.buckets.length, 7);
        expect(curveWeek.totalSales, 600.0);

        final busyWeek = ReportsCalculator.calculateBusyHoursForRange(
          bills: bills,
          range: weekRange,
        );
        expect(busyWeek.totalOrders, 2);
        expect(busyWeek.serviceSlots.length, 4);

        final momToday = ReportsCalculator.calculateMomentumForRange(
          bills: bills,
          range: todayRange,
          now: now,
        );
        expect(momToday.isSingleDay, isTrue);
        expect(momToday.points.length, 8);
        expect(momToday.totalSales, 240.0);

        final mom30 = ReportsCalculator.calculateMomentumForRange(
          bills: bills,
          range: custom30,
          now: now,
        );
        expect(mom30.isSingleDay, isFalse);
        expect(mom30.points.length, 30);
        expect(mom30.totalSales, 600.0);

        final mix = ReportsCalculator.calculateMixAndDishesForRange(
          bills: bills,
          range: weekRange,
          now: now,
        );
        expect(mix.activeBillCount, 2);
        expect(mix.topDishes.first.name, 'Butter Paneer');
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
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<String> pumpCommandCenter(
      WidgetTester tester, {
      required Size size,
      required void Function(String) onNavigate,
      ThemeData? theme,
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
            theme: theme ?? PlateGridTheme.dark(),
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
        expect(find.text('Most Busy Times & Rush Hours'), findsOneWidget);
        expect(find.text('7-Day Sales Momentum'), findsOneWidget);
        expect(find.text('Payment & Order Channel Mix'), findsOneWidget);
        expect(find.text('Top Selling Dishes'), findsOneWidget);
        expect(find.text('Live Kitchen Queue'), findsOneWidget);
        expect(find.text('Recent Settled Bills'), findsOneWidget);
        expect(find.text('Recent Audit Activity'), findsOneWidget);
        // Pulse strip was removed per user request.
        expect(find.text('Open Floor Value'), findsNothing);
        expect(
          find.text('Sales curve will populate as bills are settled today'),
          findsOneWidget,
        );

        // Hover over first table tile -> animated live status popover appears.
        final tableCenter = tester.getCenter(find.text(firstTableCode).first);
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        await gesture.moveTo(tableCenter);
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey('table_hover_popover_$firstTableCode')),
          findsOneWidget,
        );
        expect(find.text('Tap table to open Floor Plan →'), findsOneWidget);
        await gesture.moveTo(Offset.zero);
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey('table_hover_popover_$firstTableCode')),
          findsNothing,
        );
        await gesture.removePointer();

        // Independent per-graph range switching settles smoothly.
        await tester.ensureVisible(find.byKey(const ValueKey('sales_range_days7')));
        await tester.tap(find.byKey(const ValueKey('sales_range_days7')));
        await tester.pumpAndSettle();
        expect(find.text('Sales Trend · Last 7 Days'), findsOneWidget);

        await tester.ensureVisible(find.byKey(const ValueKey('busy_range_today')));
        await tester.tap(find.byKey(const ValueKey('busy_range_today')));
        await tester.pumpAndSettle();
        expect(find.text('No bills settled yet today'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const ValueKey('momentum_range_days30')),
        );
        await tester.tap(find.byKey(const ValueKey('momentum_range_days30')));
        await tester.pumpAndSettle();
        expect(find.text('30-Day Sales Momentum'), findsOneWidget);

        await tester.ensureVisible(find.byKey(const ValueKey('mix_range_days7')));
        await tester.tap(find.byKey(const ValueKey('mix_range_days7')));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const ValueKey('dishes_range_days30')),
        );
        await tester.tap(find.byKey(const ValueKey('dishes_range_days30')));
        await tester.pumpAndSettle();
        expect(find.text('No dish sales in last 30 days'), findsOneWidget);

        // Tap Active Tables KPI card -> navigates to /tables.
        await tester.ensureVisible(find.text('Active Tables'));
        await tester.tap(find.text('Active Tables'));
        await tester.pumpAndSettle();
        expect(navigated, contains(AppRoutes.tables));

        // Tap Open KOTs KPI card -> navigates to /kds.
        await tester.ensureVisible(find.text('Open KOTs (Kitchen)'));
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

    testWidgets(
      'renders tablet 820x1180 and mobile 390x844 layouts in Light & Dark mode with zero overflows',
      (tester) async {
        for (final size in [const Size(820, 1180), const Size(390, 844)]) {
          for (final theme in [PlateGridTheme.light(), PlateGridTheme.dark()]) {
            await pumpCommandCenter(
              tester,
              size: size,
              onNavigate: (_) {},
              theme: theme,
            );

            expect(
              tester.takeException(),
              isNull,
              reason:
                  'Unexpected exception at ${size.width}x${size.height} (${theme.brightness})',
            );
            expect(find.text('Live Table Floor Plan Mini-Map'), findsOneWidget);
            expect(find.text('Most Busy Times & Rush Hours'), findsOneWidget);
            expect(find.text('7-Day Sales Momentum'), findsOneWidget);
            expect(find.text('Payment & Order Channel Mix'), findsOneWidget);
            expect(find.text('Top Selling Dishes'), findsOneWidget);
            expect(find.text('Live Kitchen Queue'), findsOneWidget);
            expect(find.text('Recent Settled Bills'), findsOneWidget);
            expect(find.text('Recent Audit Activity'), findsOneWidget);
            expect(find.text('Open Floor Value'), findsNothing);
          }
        }
      },
    );
  });
}
