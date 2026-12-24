import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/app.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/navigation/app_router.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';
import 'package:plategrid_local/features/reports/reports.dart';

void main() {
  final fixedNow = DateTime(2026, 12, 19, 15, 0);

  BillModel makeBill({
    required String id,
    required String billNumber,
    required OrderType orderType,
    required double subtotal,
    required double cgst,
    required double sgst,
    required double discount,
    required double grandTotal,
    required DateTime createdAt,
    bool gstEnabled = true,
    bool isVoided = false,
    PaymentMode paymentMode = PaymentMode.cash,
    Map<String, double> paymentBreakdown = const {},
    List<OrderLineItem> items = const [],
  }) {
    return BillModel(
      id: id,
      billNumber: billNumber,
      orderType: orderType,
      items: items,
      subtotal: subtotal,
      gstEnabled: gstEnabled,
      cgstAmount: cgst,
      sgstAmount: sgst,
      totalTax: cgst + sgst,
      discountType: discount > 0 ? DiscountType.flatInr : DiscountType.none,
      discountValue: discount,
      discountAmount: discount,
      grandTotal: grandTotal,
      paymentMode: paymentMode,
      paymentBreakdown: paymentBreakdown,
      createdByUserId: 'u-admin',
      createdByName: 'Admin',
      createdAt: createdAt,
      isVoided: isVoided,
      voidReason: isVoided ? 'Duplicate punch' : '',
    );
  }

  group('ReportsCalculator unit tests', () {
    test(
      'computes date presets, channels, GST split, Top 10 dishes, split drawer math, and P&L',
      () {
        final dishItems = List<OrderLineItem>.generate(
          12,
          (i) => OrderLineItem(
            menuItemId: 'm-$i',
            name: 'Dish $i',
            qty: i + 1,
            unitPrice: 100.0 + i * 10,
            gstPercent: 5,
          ),
        );
        final bills = <BillModel>[
          // Today Dine-In Table (GST, Split Cash+UPI)
          makeBill(
            id: 'b-1',
            billNumber: 'PG-001',
            orderType: OrderType.table,
            subtotal: 1000,
            cgst: 22.5,
            sgst: 22.5,
            discount: 100,
            grandTotal: 945,
            createdAt: DateTime(2026, 12, 19, 12, 0),
            gstEnabled: true,
            paymentMode: PaymentMode.split,
            paymentBreakdown: const {'cash': 445, 'upi': 500, 'card': 0},
            items: [
              ...dishItems,
              const OrderLineItem(
                menuItemId: 'm-void',
                name: 'Voided Soup',
                qty: 5,
                unitPrice: 999,
                isVoided: true,
              ),
            ],
          ),
          // Today Direct Counter (Non-GST, Cash)
          makeBill(
            id: 'b-2',
            billNumber: 'PG-002',
            orderType: OrderType.directCounter,
            subtotal: 400,
            cgst: 0,
            sgst: 0,
            discount: 40,
            grandTotal: 360,
            createdAt: DateTime(2026, 12, 19, 13, 0),
            gstEnabled: false,
            paymentMode: PaymentMode.cash,
            items: const [
              OrderLineItem(
                menuItemId: 'm-11',
                name: 'Dish 11',
                qty: 2,
                unitPrice: 210,
                gstPercent: 0,
              ),
            ],
          ),
          // Today Takeaway (GST, Card)
          makeBill(
            id: 'b-3',
            billNumber: 'PG-003',
            orderType: OrderType.takeaway,
            subtotal: 200,
            cgst: 5,
            sgst: 5,
            discount: 0,
            grandTotal: 210,
            createdAt: DateTime(2026, 12, 19, 14, 0),
            gstEnabled: true,
            paymentMode: PaymentMode.card,
          ),
          // Today Voided Bill
          makeBill(
            id: 'b-4',
            billNumber: 'PG-004',
            orderType: OrderType.table,
            subtotal: 500,
            cgst: 12.5,
            sgst: 12.5,
            discount: 0,
            grandTotal: 525,
            createdAt: DateTime(2026, 12, 19, 14, 30),
            isVoided: true,
            paymentMode: PaymentMode.cash,
          ),
          // Yesterday Bill
          makeBill(
            id: 'b-yest',
            billNumber: 'PG-000',
            orderType: OrderType.directCounter,
            subtotal: 300,
            cgst: 7.5,
            sgst: 7.5,
            discount: 0,
            grandTotal: 315,
            createdAt: DateTime(2026, 12, 18, 18, 0),
            paymentMode: PaymentMode.upi,
          ),
          // 5 days ago Bill
          makeBill(
            id: 'b-week',
            billNumber: 'PG-W1',
            orderType: OrderType.table,
            subtotal: 600,
            cgst: 15,
            sgst: 15,
            discount: 0,
            grandTotal: 630,
            createdAt: DateTime(2026, 12, 14, 18, 0),
            paymentMode: PaymentMode.card,
          ),
          // Earlier this month (10 days ago)
          makeBill(
            id: 'b-month',
            billNumber: 'PG-M1',
            orderType: OrderType.table,
            subtotal: 800,
            cgst: 20,
            sgst: 20,
            discount: 0,
            grandTotal: 840,
            createdAt: DateTime(2026, 12, 5, 18, 0),
            paymentMode: PaymentMode.cash,
          ),
        ];

        final expenses = <ExpenseItem>[
          ExpenseItem(
            id: 'e-1',
            title: 'Milk & Paneer',
            category: 'Dairy & Produce',
            amount: 200,
            paymentMode: PaymentMode.cash,
            date: DateTime(2026, 12, 19, 9, 0),
            createdByUserId: 'u-admin',
            createdAt: DateTime(2026, 12, 19, 9, 0),
          ),
          ExpenseItem(
            id: 'e-2',
            title: 'Electricity Bill',
            category: 'Utilities',
            amount: 150,
            paymentMode: PaymentMode.upi,
            date: DateTime(2026, 12, 19, 10, 0),
            createdByUserId: 'u-admin',
            createdAt: DateTime(2026, 12, 19, 10, 0),
          ),
        ];

        final today = ReportsCalculator.calculate(
          bills: bills,
          expenses: expenses,
          preset: ReportDatePreset.today,
          now: fixedNow,
          openingCashFloat: 500,
        );

        // Gross = 945 + 360 + 210 + 525 = 2040; Net = 1515; Voided = 525
        expect(today.grossSales, 2040);
        expect(today.netSales, 1515);
        expect(today.voidedBillCount, 1);
        expect(today.voidedAmount, 525);
        expect(today.activeBillCount, 3);
        expect(today.aov, 505);
        expect(today.totalDiscounts, 140);
        expect(today.totalCgst, 27.5);
        expect(today.totalSgst, 27.5);
        expect(today.totalTax, 55);

        // Channels
        expect(today.channels.tableCount, 1);
        expect(today.channels.tableTotal, 945);
        expect(today.channels.directCounterCount, 1);
        expect(today.channels.directCounterTotal, 360);
        expect(today.channels.takeawayCount, 1);
        expect(today.channels.takeawayTotal, 210);

        // GST vs Non-GST
        expect(today.gstSplit.gstBillCount, 2);
        expect(today.gstSplit.gstGrandTotal, 1155);
        expect(today.gstSplit.nonGstBillCount, 1);
        expect(today.gstSplit.nonGstGrandTotal, 360);

        // Top 10 Dishes (capped at 10, excludes voided soup)
        expect(today.topDishes.length, 10);
        expect(
          today.topDishes.any((d) => d.name == 'Voided Soup'),
          isFalse,
        );
        expect(today.topDishes.first.menuItemId, 'm-11');
        // 12 * 210 + 2 * 210 = 2940
        expect(today.topDishes.first.revenue, 2940);
        expect(today.topDishes.first.qty, 14);

        // Split payment decomposition + drawer reconciliation
        expect(today.paymentBreakdown.cash, 805); // 445 split + 360 direct
        expect(today.paymentBreakdown.upi, 500);
        expect(today.paymentBreakdown.card, 210);
        expect(today.paymentBreakdown.splitBillCount, 1);
        expect(today.paymentBreakdown.cashExpenses, 200);
        // 500 opening float + 805 cash sales - 200 cash expenses = 1105
        expect(today.paymentBreakdown.expectedCashInDrawer, 1105);

        // Expenses & Net Profit
        expect(today.totalExpenses, 350);
        expect(today.netProfit, 1165); // 1515 - 350

        // Presets
        final yesterday = ReportsCalculator.calculate(
          bills: bills,
          preset: ReportDatePreset.yesterday,
          now: fixedNow,
        );
        expect(yesterday.activeBillCount, 1);
        expect(yesterday.netSales, 315);

        final week = ReportsCalculator.calculate(
          bills: bills,
          preset: ReportDatePreset.last7Days,
          now: fixedNow,
        );
        expect(week.activeBillCount, 5);

        final month = ReportsCalculator.calculate(
          bills: bills,
          preset: ReportDatePreset.thisMonth,
          now: fixedNow,
        );
        expect(month.activeBillCount, 6);

        final custom = ReportsCalculator.calculate(
          bills: bills,
          preset: ReportDatePreset.custom,
          customRange: DateTimeRange(
            start: DateTime(2026, 12, 18),
            end: DateTime(2026, 12, 19),
          ),
          now: fixedNow,
        );
        expect(custom.activeBillCount, 4);

        // CA Exports
        final cfg = RestaurantConfig(
          name: 'PlateGrid Bistro, Indiranagar',
          address: '100 Feet Road, Indiranagar, Bengaluru',
          phone: '+91 80 4000 1234',
          gstin: '29ABCDE1234F1Z5',
          updatedAt: fixedNow,
        );
        final caCsv = ReportsCalculator.buildGstCaCsv(today, config: cfg);
        expect(caCsv, contains('Bill Number,Date,Time'));
        expect(caCsv, contains('PG-001'));
        expect(caCsv, contains('GST'));
        expect(caCsv, contains('NON-GST'));
        expect(caCsv, contains('VOIDED'));

        final caJson = ReportsCalculator.buildGstCaJson(today, config: cfg);
        final parsed = jsonDecode(caJson) as Map<String, dynamic>;
        expect(parsed['reportType'], 'PLATEGRID_CA_GST_EXPORT');
        expect((parsed['gstBills'] as List).length, 3); // incl. voided GST bill
        expect((parsed['nonGstBills'] as List).length, 1);

        final pnlCsv = ReportsCalculator.buildSalesSummaryCsv(
          today,
          config: cfg,
        );
        expect(pnlCsv, contains('"PlateGrid Bistro, Indiranagar"'));
        expect(pnlCsv, contains('Expected Cash in Drawer'));
        expect(pnlCsv, contains('1105.00'));

        // Formula injection neutralization on untrusted string fields
        final formulaBill = makeBill(
          id: 'b-formula',
          billNumber: 'PG-999',
          orderType: OrderType.directCounter,
          subtotal: 100,
          cgst: 0,
          sgst: 0,
          discount: 0,
          grandTotal: 100,
          createdAt: fixedNow,
          gstEnabled: false,
          paymentMode: PaymentMode.split,
          paymentBreakdown: const {},
        ).copyWith(customerName: '=HYPERLINK("http://evil.local")');
        final formulaCsv = ReportsCalculator.buildGstCaCsv(
          today,
          config: cfg,
          bills: [formulaBill],
        );
        expect(formulaCsv, contains("'=HYPERLINK("));
        // Empty split breakdown falls back consistently to cash tender
        expect(formulaCsv, contains(',100.00,0.00,0.00,'));

        // Period-over-period delta, profit margin, and adaptive trend buckets
        expect(today.previousPeriodNetSales, 315);
        expect(today.previousPeriodLabel, 'yesterday');
        // ((1515 - 315) / 315) * 100 = 380.95
        expect(today.netSalesDeltaPercent, closeTo(380.95, 0.05));
        // (1165 / 1515) * 100 = 76.90
        expect(today.profitMarginPercent, closeTo(76.9, 0.05));
        expect(today.trendBuckets.length, 15); // 8:00 AM .. 10:00 PM
        expect(today.trendBuckets.first.label, '8:00 AM');
        expect(today.trendBuckets.last.label, '10:00 PM');
        expect(week.trendBuckets.length, 7); // 7 daily buckets

        // Expenses CSV & P&L PDF bytes
        final expCsv = ReportsCalculator.buildExpensesCsv(today, config: cfg);
        expect(expCsv, contains('Milk & Paneer'));
        expect(expCsv, contains('Dairy & Produce'));
      },
    );

    test(
      'handles zero-data periods safely without NaN, Infinity, or negative failures',
      () async {
        final empty = ReportsCalculator.calculate(
          bills: const [],
          expenses: const [],
          preset: ReportDatePreset.today,
          now: fixedNow,
        );
        expect(empty.grossSales, 0);
        expect(empty.netSales, 0);
        expect(empty.netProfit, 0);
        expect(empty.aov, 0);
        expect(empty.profitMarginPercent, isNull);
        expect(empty.netSalesDeltaPercent, isNull);
        expect(empty.channels.tableSharePercent, 0);
        expect(empty.paymentBreakdown.upiSharePercent, 0);
        expect(empty.trendBuckets.length, 15);
        expect(
          empty.trendBuckets.every(
            (b) => !b.netSales.isNaN && !b.netProfit.isNaN && !b.expenses.isNaN,
          ),
          isTrue,
        );

        final cfg = RestaurantConfig(
          name: 'Empty Kitchen',
          address: '123 Main St',
          phone: '+91 80 0000 0000',
          updatedAt: fixedNow,
        );
        final pdfBytes = await ReportsPdfService.buildPnlReportPdf(
          empty,
          config: cfg,
        );
        expect(pdfBytes, isNotEmpty);
      },
    );
  });

  group('ReportsScreen, DashboardOverviewScreen & all-screen responsive audit',
      () {
    late Directory tempDir;
    late JsonDatabase db;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('plategrid_resp_');
      db = JsonDatabase(rootDirectory: tempDir);
      await db.init();
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets(
      'ReportsScreen restricts non-admin and supports expense CRUD for admin',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = ProviderContainer(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        final waiter = container
            .read(accountsProvider)
            .firstWhere((a) => a.role == UserRole.waiter);
        container.read(appDataProvider.notifier).setCurrentUser(waiter);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: Scaffold(body: ReportsScreen(clock: () => fixedNow)),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Reports Access Restricted'), findsOneWidget);

        // Switch to Admin
        final admin = container
            .read(accountsProvider)
            .firstWhere((a) => a.role == UserRole.admin);
        container.read(appDataProvider.notifier).setCurrentUser(admin);
        await tester.pump();

        expect(find.text('Local Analytics & P&L'), findsOneWidget);
        expect(find.text('Cash Drawer Reconciliation'), findsOneWidget);
        expect(find.text('GST vs Non-GST CA Export'), findsOneWidget);

        // Switch preset chip to 7 Days
        await tester.tap(find.text('7 Days'));
        await tester.pump();

        // Add Expense
        await tester.ensureVisible(find.text('Add Expense'));
        await tester.tap(find.text('Add Expense'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Expense Title'),
          'Fresh Tomatoes',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Amount (₹)'),
          '250',
        );
        await tester.ensureVisible(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.widgetWithText(ElevatedButton, 'Add Expense'),
          ),
        );
        await tester.tap(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.widgetWithText(ElevatedButton, 'Add Expense'),
          ),
        );
        await tester.pumpAndSettle();
        for (var i = 0; i < 40 && container.read(expensesProvider).isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(
          container.read(expensesProvider).length,
          1,
          reason:
              'Dialog still open: ${find.byType(Dialog).evaluate().isNotEmpty}, '
              'logs: ${container.read(logsProvider).map((l) => l.action).toList()}',
        );
        expect(find.text('Fresh Tomatoes'), findsOneWidget);

        // Edit Expense
        await tester.ensureVisible(find.byTooltip('Edit expense'));
        await tester.tap(find.byTooltip('Edit expense'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Expense Title'),
          'Organic Tomatoes',
        );
        await tester.ensureVisible(find.text('Save Changes'));
        await tester.tap(find.text('Save Changes'));
        await tester.pumpAndSettle();
        for (var i = 0;
            i < 40 &&
                container.read(expensesProvider).firstOrNull?.title !=
                    'Organic Tomatoes';
            i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(find.text('Organic Tomatoes'), findsOneWidget);

        // Delete Expense
        await tester.ensureVisible(find.byTooltip('Delete expense'));
        await tester.tap(find.byTooltip('Delete expense'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        for (var i = 0;
            i < 40 && container.read(expensesProvider).isNotEmpty;
            i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        for (var i = 0;
            i < 60 &&
                !container
                    .read(logsProvider)
                    .any((l) => l.action == 'EXPENSE_DELETED');
            i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(container.read(expensesProvider), isEmpty);
        final actions = container.read(logsProvider).map((l) => l.action);
        expect(actions, contains('EXPENSE_ADDED'));
        expect(actions, contains('EXPENSE_UPDATED'));
        expect(actions, contains('EXPENSE_DELETED'));
      },
    );

    testWidgets(
      'DashboardOverviewScreen renders hero banner, live KPIs, alerts, and recent logs',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = ProviderContainer(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        final repo = container.read(appDataProvider.notifier);
        final admin = container
            .read(accountsProvider)
            .firstWhere((a) => a.role == UserRole.admin);
        repo.setCurrentUser(admin);

        await tester.runAsync(() async {
          await repo.upsertSession(
            TableSession(
              sessionId: 'sess-dash-1',
              tableId: 'T01',
              tableCode: 'T01',
              token: 'tok-dash',
              status: SessionStatus.draftQr,
              draftItems: const [
                OrderLineItem(
                  menuItemId: 'm1',
                  name: 'Masala Chai',
                  qty: 2,
                  unitPrice: 60,
                ),
              ],
              createdAt: fixedNow,
            ),
          );
          await repo.createKot(
            KotOrder(
              id: 'kot-dash-1',
              kotNumber: 'KOT-0099',
              tableId: 'T02',
              tableCode: 'T02',
              items: const [
                OrderLineItem(
                  menuItemId: 'm2',
                  name: 'Butter Naan',
                  qty: 2,
                  unitPrice: 70,
                ),
              ],
              status: KotStatus.ready,
              createdByUserId: admin.id,
              createdByName: admin.displayName,
              createdAt: fixedNow,
              updatedAt: fixedNow,
            ),
          );
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: Scaffold(
                body: DashboardOverviewScreen(clock: () => fixedNow),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text("Today's Net Sales"), findsOneWidget);
        expect(find.text('1 Customer Draft Cart Waiting'), findsOneWidget);
        expect(find.text('1 KOT Ready to Serve'), findsOneWidget);
        expect(find.text('Recent Audit Activity'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ALL 14 routes render cleanly with zero overflows across 390x844, 820x1180, and 1440x900',
      (tester) async {
        final viewports = <Size>[
          const Size(390, 844),
          const Size(820, 1180),
          const Size(1440, 900),
        ];

        final authenticatedRoutes = <String>[
          AppRoutes.dashboard,
          AppRoutes.tables,
          AppRoutes.menu,
          AppRoutes.qrStudio,
          AppRoutes.waiter,
          AppRoutes.waiterVerify,
          AppRoutes.kds,
          AppRoutes.directBill,
          AppRoutes.bills,
          AppRoutes.accounts,
          AppRoutes.logs,
          AppRoutes.lan,
          AppRoutes.reports,
        ];

        final container = ProviderContainer(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const PlateGridApp(),
          ),
        );
        addTearDown(tester.view.reset);

        final router = container.read(appRouterProvider);

        // Verify unauthenticated redirect guard -> /login
        router.go(AppRoutes.reports);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          AppRoutes.login,
        );

        // 1. Check /login across all 3 viewports
        for (final size in viewports) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));
          final err = tester.takeException();
          expect(
            err,
            isNull,
            reason: 'Overflow/error on /login at ${size.width}x${size.height}: $err',
          );
        }

        // Authenticate as Admin
        final admin = container
            .read(accountsProvider)
            .firstWhere((a) => a.role == UserRole.admin);
        container.read(appDataProvider.notifier).setCurrentUser(admin);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));

        // 2. Check all 13 authenticated routes across all 3 viewports
        final failures = <String>[];
        for (final route in authenticatedRoutes) {
          router.go(route);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));

          for (final size in viewports) {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));
            final err = tester.takeException();
            if (err != null) {
              failures.add(
                '$route @ ${size.width.toInt()}x${size.height.toInt()}: $err',
              );
            }
          }
        }
        expect(failures, isEmpty, reason: failures.join('\n'));

        // Verify logout/sign-out redirects cleanly back to /login
        // (uses setCurrentUser(null) to avoid FakeAsync/runAsync contention on
        // JsonDatabase._mutex with LanController's background listSnapshots()).
        container.read(appDataProvider.notifier).setCurrentUser(null);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          AppRoutes.login,
        );
      },
    );

    testWidgets(
      'Router RBAC guards block unauthorized deep links for Waiter, Kitchen, and Cashier',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = ProviderContainer(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const PlateGridApp(),
          ),
        );
        final router = container.read(appRouterProvider);

        // Waiter trying to navigate directly to /accounts, /logs, /reports, /lan, /menu -> redirected to /waiter
        final waiter = container
            .read(accountsProvider)
            .firstWhere((a) => a.role == UserRole.waiter);
        container.read(appDataProvider.notifier).setCurrentUser(waiter);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        for (final blockedRoute in [
          AppRoutes.accounts,
          AppRoutes.logs,
          AppRoutes.reports,
          AppRoutes.lan,
          AppRoutes.menu,
          AppRoutes.directBill,
          AppRoutes.kds,
        ]) {
          router.go(blockedRoute);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          expect(
            router.routerDelegate.currentConfiguration.uri.path,
            AppRoutes.waiter,
            reason: 'Waiter must not bypass RBAC on $blockedRoute',
          );
        }

        // Kitchen trying to open /tables or /bills -> redirected to /kds
        final kitchen = container
            .read(accountsProvider)
            .firstWhere((a) => a.role == UserRole.kitchen);
        container.read(appDataProvider.notifier).setCurrentUser(kitchen);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        router.go(AppRoutes.tables);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          AppRoutes.kds,
        );

        // Cashier on /dashboard must not see Recent Audit Activity or raw LAN IP
        final cashier = container
            .read(accountsProvider)
            .firstWhere((a) => a.role == UserRole.cashier);
        container.read(appDataProvider.notifier).setLanStatus(
              const LanStatus(
                mode: AppMode.host,
                isOnline: true,
                hostIp: '192.168.1.99',
                port: 8080,
                maskHostIp: true,
              ),
            );
        container.read(appDataProvider.notifier).setCurrentUser(cashier);
        await tester.pump();
        router.go(AppRoutes.dashboard);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.text('Recent Audit Activity'), findsNothing);
        expect(find.textContaining('192.168.1.99'), findsNothing);
        expect(find.textContaining('•••.•••.•••.99:8080'), findsWidgets);

        // Configuring a .local host alias displays the alias cleanly across shell & dashboard
        await tester.runAsync(
          () => container.read(appDataProvider.notifier).updateConfig(
                container.read(restaurantConfigProvider).copyWith(
                      hostAlias: 'plategrid.local',
                    ),
              ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.text('plategrid.local:8080'), findsWidgets);
        expect(find.textContaining('192.168.1.99'), findsNothing);
      },
    );

    test('PlateGridShortcutBus dispatches LIFO search and print handlers', () {
      final calls = <String>[];
      final d1 = PlateGridShortcutBus.registerSearch(() => calls.add('s1'));
      final d2 = PlateGridShortcutBus.registerSearch(() => calls.add('s2'));
      final p1 = PlateGridShortcutBus.registerPrint(() => calls.add('p1'));

      expect(PlateGridShortcutBus.triggerSearch(), isTrue);
      expect(calls, ['s2']);
      d2();
      expect(PlateGridShortcutBus.triggerSearch(), isTrue);
      expect(calls, ['s2', 's1']);
      d1();
      expect(PlateGridShortcutBus.triggerSearch(), isFalse);

      expect(PlateGridShortcutBus.triggerPrint(), isTrue);
      expect(calls, ['s2', 's1', 'p1']);
      p1();
      expect(PlateGridShortcutBus.triggerPrint(), isFalse);
    });

    testWidgets(
      'ReportsScreen renders cleanly with zero overflows across 1440x900, 900x700, and 390x844, handles presets and cash drawer dialog',
      (tester) async {
        final container = ProviderContainer(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        final repo = container.read(appDataProvider.notifier);
        final admin = container
            .read(accountsProvider)
            .firstWhere((a) => a.role == UserRole.admin);
        repo.setCurrentUser(admin);

        // Seed bills across Today & 7 Days + 7 distinct dishes so Show All appears
        await tester.runAsync(() async {
          await repo.createBill(
            makeBill(
              id: 'b-r1',
              billNumber: 'PG-R1',
              orderType: OrderType.table,
              subtotal: 1400,
              cgst: 35,
              sgst: 35,
              discount: 0,
              grandTotal: 1470,
              createdAt: fixedNow,
              paymentMode: PaymentMode.upi,
              items: [
                for (var i = 0; i < 7; i++)
                  OrderLineItem(
                    menuItemId: 'dish-$i',
                    name: 'Signature Dish $i',
                    qty: i + 1,
                    unitPrice: 120 + i * 20,
                  ),
              ],
            ),
          );
          await repo.createBill(
            makeBill(
              id: 'b-r2',
              billNumber: 'PG-R2',
              orderType: OrderType.directCounter,
              subtotal: 300,
              cgst: 7.5,
              sgst: 7.5,
              discount: 0,
              grandTotal: 315,
              createdAt: fixedNow.subtract(const Duration(days: 3)),
              paymentMode: PaymentMode.cash,
              items: const [
                OrderLineItem(
                  menuItemId: 'dish-cash-1',
                  name: 'Masala Chai',
                  qty: 2,
                  unitPrice: 150,
                ),
              ],
            ),
          );
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.dark(),
              home: Scaffold(body: ReportsScreen(clock: () => fixedNow)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Net Profit (P&L)'), findsOneWidget);
        expect(find.text('Gross & Net Sales'), findsOneWidget);
        expect(find.text('GST Tax & Avg Order'), findsOneWidget);
        expect(find.text('Cash Drawer Reconciliation'), findsOneWidget);
        expect(find.text('Revenue, Profit & Expense Trend'), findsOneWidget);
        expect(find.text('Channel & Payment Mix'), findsOneWidget);
        expect(find.text('Top Performing Dishes'), findsOneWidget);
        expect(find.text('Daily Expenses Ledger'), findsOneWidget);

        // Responsive checks at Desktop (1440x900), Tablet (900x700), Mobile (390x844)
        for (final size in const [
          Size(1440, 900),
          Size(900, 700),
          Size(390, 844),
        ]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow/error at ${size.width}x${size.height}',
          );
        }
        addTearDown(tester.view.reset);

        // Reset to desktop & test preset switching Today -> 7 Days -> Month
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        await tester.pumpAndSettle();

        await tester.tap(find.text('7 Days'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Month'));
        await tester.pumpAndSettle();

        // Toggle Show All on Top Performing Dishes
        await tester.ensureVisible(find.text('Show All'));
        await tester.tap(find.text('Show All'));
        await tester.pumpAndSettle();
        expect(find.text('Show Top 5'), findsOneWidget);

        // Open Cash Drawer Reconciliation dialog & apply float
        await tester.ensureVisible(find.text('Cash Drawer Reconciliation'));
        await tester.tap(find.text('Cash Drawer Reconciliation'));
        await tester.pumpAndSettle();
        expect(find.text('Opening Drawer Float (₹)'), findsOneWidget);
        await tester.enterText(
          find.widgetWithText(TextField, 'Opening Drawer Float (₹)'),
          '1000',
        );
        await tester.tap(find.text('Apply Float'));
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
      },
    );
  });
}
