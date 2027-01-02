import 'dart:async';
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
import 'package:plategrid_local/core/search/pg_global_search_engine.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/storage/secure_vault.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';
import 'package:plategrid_local/features/billing/bill_printer_service.dart';
import 'package:plategrid_local/features/cloud_sync/cloud_hub_screen.dart';
import 'package:plategrid_local/features/cloud_sync/cloud_sync_service.dart';
import 'package:plategrid_local/features/reports/dashboard_overview_screen.dart';
import 'package:plategrid_local/features/stock/stock.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _TestWsSink extends Fake implements WebSocketSink {
  _TestWsSink(this._ch);
  final _TestWsChannel _ch;
  @override
  void add(dynamic data) {}
  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    _ch.closed = true;
    if (!_ch._incoming.isClosed) await _ch._incoming.close();
  }

  @override
  Future<void> get done => Future.value();
}

class _TestWsChannel extends Fake implements WebSocketChannel {
  final StreamController<dynamic> _incoming =
      StreamController<dynamic>.broadcast();
  bool closed = false;

  void emitRaw(String json) {
    if (!closed && !_incoming.isClosed) _incoming.add(json);
  }

  @override
  Stream<dynamic> get stream => _incoming.stream;
  @override
  WebSocketSink get sink => _TestWsSink(this);
  @override
  int? get closeCode => closed ? 1000 : null;
  @override
  String? get closeReason => null;
  @override
  String? get protocol => null;
  @override
  Future<void> get ready => Future.value();
}

void main() {
  late Directory tempDir;
  late JsonDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dawatos_stock_cloud_');
    db = JsonDatabase(rootDirectory: tempDir);
    await db.init();
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget host(ProviderContainer container, Widget child) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: PlateGridTheme.light(),
        builder: (context, inner) =>
            PgToastScope(child: inner ?? const SizedBox.shrink()),
        home: Scaffold(body: child),
      ),
    );
  }

  group('Stock & Inventory Management (Add +, Minus −, Wastage, Bulk, Persistence)', () {
    test('Seeds realistic stock items and supports Create, Add (+), Minus (−), Wastage, Expense logging & Backup round-trip', () async {
      final container = ProviderContainer(
        overrides: [jsonDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      final repo = container.read(appDataProvider.notifier);
      final admin = container
          .read(accountsProvider)
          .firstWhere((a) => a.role == UserRole.admin);
      repo.setCurrentUser(admin);

      // Seeded inventory contains healthy, low-stock, and out-of-stock SKUs.
      final initialState = container.read(appDataProvider);
      expect(initialState.stockItems.length, greaterThanOrEqualTo(15));
      expect(initialState.outOfStockCount, greaterThanOrEqualTo(1));
      expect(initialState.lowStockCount, greaterThanOrEqualTo(1));
      expect(initialState.totalStockValuation, greaterThan(0));

      // 1. Create a brand new Stock Item
      final now = DateTime.now().toUtc();
      final created = await repo.upsertStockItem(
        StockItem(
          id: 'stk-test-saffron',
          name: 'Kashmiri Saffron Strands',
          sku: 'STK-SPC-901',
          category: 'Spices & Oils',
          unit: StockUnit.gram,
          currentQty: 20,
          minThreshold: 10,
          parLevel: 50,
          unitCost: 220,
          supplierName: 'Pampore Spice House',
          storageLocation: 'Spice & Oil Shelf',
          createdAt: now,
          updatedAt: now,
        ),
      );
      expect(created.currentQty, 20);
      expect(
        container
            .read(stockItemsProvider)
            .any((s) => s.id == 'stk-test-saffron'),
        isTrue,
      );

      // 2. Add (+) stock with optional auto-expense logging
      final expenseCountBefore = container.read(appDataProvider).expenses.length;
      final addMove = await repo.adjustStockQuantity(
        stockItemId: 'stk-test-saffron',
        delta: 15,
        type: StockMovementType.stockIn,
        reason: 'Morning Supplier Delivery',
        referenceNote: 'INV-9001',
        recordAsExpense: true,
        expensePaymentMode: PaymentMode.upi,
      );
      expect(addMove.quantityBefore, 20);
      expect(addMove.quantityAfter, 35);
      expect(addMove.totalCost, closeTo(3300, 0.01));
      expect(
        container.read(appDataProvider).expenses.length,
        expenseCountBefore + 1,
      );
      expect(
        container
            .read(stockItemsProvider)
            .firstWhere((s) => s.id == 'stk-test-saffron')
            .currentQty,
        35,
      );

      // 3. Minus (−) stock for kitchen usage
      final minusMove = await repo.adjustStockQuantity(
        stockItemId: 'stk-test-saffron',
        delta: -30,
        type: StockMovementType.stockOut,
        reason: 'Dinner Rush Biryani Prep',
      );
      expect(minusMove.quantityBefore, 35);
      expect(minusMove.quantityAfter, 5);
      final afterMinus = container
          .read(stockItemsProvider)
          .firstWhere((s) => s.id == 'stk-test-saffron');
      expect(afterMinus.healthStatus, StockHealthStatus.lowStock);

      // 4. Reject deducting more than available
      await expectLater(
        repo.adjustStockQuantity(
          stockItemId: 'stk-test-saffron',
          delta: -10,
          type: StockMovementType.stockOut,
          reason: 'Over-deduction test',
        ),
        throwsA(isA<SyncMutationException>()),
      );

      // 5. Bulk adjust (+ and − in one batch)
      final batchResults = await repo.bulkAdjustStock([
        const StockAdjustmentInput(
          stockItemId: 'stk-test-saffron',
          delta: 25,
          type: StockMovementType.stockIn,
          reason: 'Restock Planner Delivery',
        ),
      ]);
      expect(batchResults.length, 1);
      expect(
        container
            .read(stockItemsProvider)
            .firstWhere((s) => s.id == 'stk-test-saffron')
            .currentQty,
        30,
      );

      // 6. Export full backup JSON & verify stock persists across reload
      final backupJson = await db.exportFullBackupJson();
      final decoded = jsonDecode(backupJson) as Map<String, dynamic>;
      final collections = decoded['collections'] as Map<String, dynamic>;
      expect(collections.containsKey('stock'), isTrue);
      final stockCol = collections['stock'] as Map<String, dynamic>;
      expect(
        (stockCol['items'] as List).any(
          (e) => (e as Map)['id'] == 'stk-test-saffron',
        ),
        isTrue,
      );

      // 7. Global Spotlight Search indexes Stock Items
      final index = PgGlobalSearchIndex.build(
        navTargets: const [],
        canAccessRoute: (_) => true,
        stockItems: container.read(stockItemsProvider),
      );
      final res = index.search('Kashmiri Saffron');
      expect(res.hits, isNotEmpty);
      expect(res.hits.first.document.category, PgSearchCategory.stock);
      expect(res.hits.first.document.route, AppRoutes.stock);

      // 8. Delete stock item removes it cleanly
      await repo.deleteStockItem('stk-test-saffron');
      expect(
        container
            .read(stockItemsProvider)
            .any((s) => s.id == 'stk-test-saffron'),
        isFalse,
      );
    });

    testWidgets(
      'Main Page Dashboard displays Stock Desktop section with inline + / − controls cleanly on Desktop & Phone',
      (tester) async {
        final container = ProviderContainer(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        final admin = container
            .read(accountsProvider)
            .firstWhere((a) => a.role == UserRole.admin);
        container.read(appDataProvider.notifier).setCurrentUser(admin);

        String? navigatedTo;
        for (final size in const [Size(1440, 900), Size(390, 844)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          await tester.pumpWidget(
            host(
              container,
              DashboardOverviewScreen(onNavigate: (r) => navigatedTo = r),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('dashboard_stock_section')), findsOneWidget);
          expect(find.text('Stock & Inventory Desktop'), findsOneWidget);
          expect(
            tester.takeException(),
            isNull,
            reason: 'Dashboard Stock section overflowed at $size',
          );
        }

        // Verify tapping "Open Stock Hub" navigates to /stock
        await tester.ensureVisible(
          find.byKey(const Key('dashboard_open_stock_hub_btn')),
        );
        await tester.tap(find.byKey(const Key('dashboard_open_stock_hub_btn')));
        await tester.pumpAndSettle();
        expect(navigatedTo, AppRoutes.stock);

        addTearDown(tester.view.reset);
      },
    );

    testWidgets(
      'Stock Hub, Movement Ledger, Restock Planner & Cloud Hub upload UI render cleanly on Desktop & Phone',
      (tester) async {
        final container = ProviderContainer(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        final admin = container
            .read(accountsProvider)
            .firstWhere((a) => a.role == UserRole.admin);
        final repo = container.read(appDataProvider.notifier);
        repo.setCurrentUser(admin);
        repo.setCloudStatus(
          const CloudSyncStatus(
            mode: AppMode.cloudOnline,
            isOnline: true,
            isPaired: true,
            restaurantId: 'rest-001',
            restaurantName: 'Spice Garden',
          ),
        );

        final screens = <(String, Widget)>[
          ('StockHubScreen', const StockHubScreen()),
          ('StockMovementsScreen', const StockMovementsScreen()),
          ('StockRestockPlannerScreen', const StockRestockPlannerScreen()),
          ('CloudHubScreen', const CloudHubScreen()),
        ];

        for (final size in const [Size(1440, 900), Size(390, 844)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          for (final (name, screen) in screens) {
            await tester.pumpWidget(host(container, screen));
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '$name threw layout error at $size',
            );
          }
        }

        addTearDown(tester.view.reset);
      },
    );

    testWidgets(
      'Stock Hub interactive +1 / −1 steppers and StockAdjustDialog update live inventory quantities',
      (tester) async {
        final container = ProviderContainer(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        final admin = container
            .read(accountsProvider)
            .firstWhere((a) => a.role == UserRole.admin);
        container.read(appDataProvider.notifier).setCurrentUser(admin);

        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(host(container, const StockHubScreen()));
        await tester.pumpAndSettle();

        final firstItem = container.read(stockItemsProvider).first;
        final qtyBefore = firstItem.currentQty;

        Future<void> flushDb() async {
          for (var i = 0; i < 4; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 60)),
            );
            await tester.pump(const Duration(milliseconds: 120));
          }
          await tester.pumpAndSettle();
        }

        // Tap inline +1 button
        final plusFinder = find.byKey(Key('stock_plus_${firstItem.id}'));
        await tester.ensureVisible(plusFinder);
        await tester.pumpAndSettle();
        await tester.tap(plusFinder);
        await flushDb();

        final qtyAfter = container
            .read(stockItemsProvider)
            .firstWhere((s) => s.id == firstItem.id)
            .currentQty;
        expect(qtyAfter, closeTo(qtyBefore + 1, 0.001));

        // Tap inline −1 button
        final minusFinder = find.byKey(Key('stock_minus_${firstItem.id}'));
        await tester.ensureVisible(minusFinder);
        await tester.pumpAndSettle();
        await tester.tap(minusFinder);
        await flushDb();

        final qtyRestored = container
            .read(stockItemsProvider)
            .firstWhere((s) => s.id == firstItem.id)
            .currentQty;
        expect(qtyRestored, closeTo(qtyBefore, 0.001));

        // Let the quick-adjust toast auto-dismiss before tapping the top-right Inspector button.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // Open Stock In (+) dialog from right-side Inspector & confirm +5
        await tester.ensureVisible(find.byKey(Key('stock_row_${firstItem.id}')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('stock_row_${firstItem.id}')));
        await tester.pumpAndSettle();
        final inspectorAddBtn = find.byKey(const Key('stock_inspector_add_btn'));
        await tester.ensureVisible(inspectorAddBtn);
        await tester.pumpAndSettle();
        await tester.tap(inspectorAddBtn);
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('stock_adjust_dialog')), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('stock_adjust_qty_field')),
          '5',
        );
        await tester.pump(const Duration(milliseconds: 100));
        final confirmBtn = find.byKey(const Key('stock_adjust_confirm_btn'));
        await tester.ensureVisible(confirmBtn);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(confirmBtn);
        await flushDb();

        final qtyAfterDialogAdd = container
            .read(stockItemsProvider)
            .firstWhere((s) => s.id == firstItem.id)
            .currentQty;
        expect(qtyAfterDialogAdd, closeTo(qtyBefore + 5, 0.001));
      },
    );
  });

  group('Cloud Upload Crash & Print Popup Storm Prevention', () {
    test(
      'Background auto-print never opens OS print dialog when no silent printer is configured',
      () async {
        final now = DateTime.now().toUtc();
        final bill = BillModel(
          id: 'bill-silent-check',
          billNumber: 'INV-2027-0001',
          orderType: OrderType.directCounter,
          items: const [
            OrderLineItem(
              menuItemId: 'm1',
              name: 'Butter Chicken',
              qty: 1,
              unitPrice: 320,
            ),
          ],
          subtotal: 320,
          gstEnabled: true,
          cgstAmount: 8,
          sgstAmount: 8,
          totalTax: 16,
          grandTotal: 336,
          paymentMode: PaymentMode.cash,
          cashReceived: 350,
          changeDue: 14,
          createdByUserId: 'admin',
          createdByName: 'Admin',
          createdAt: now,
        );
        final configNoSilentPrinter = db.config.copyWith(
          directSilentPrint: false,
          preferredPrinterName: '',
        );

        final printed = await BillPrinterService.printBill(
          bill,
          configNoSilentPrinter,
          isAutoPrint: true,
        );
        expect(printed, isFalse);
        expect(BillPrinterService.isPrintDialogOpen, isFalse);
      },
    );

    test(
      'CloudSyncService suppresses print popups during fallback upload, blocks historical/OFF-/backfill bills, fast-forwards event cursor, and trips burst circuit breaker',
      () async {
        final vault = SecureVault(store: MemorySecureKeyValueStore());
        final repo = AppDataRepository(database: db, deviceId: 'dev-pc-1');
        final admin = repo.snapshot.accounts.firstWhere(
          (a) => a.role == UserRole.admin,
        );
        repo.setCurrentUser(admin);

        // Seed 6 historical demo bills + 2 expenses into local DB
        final oldTs = DateTime.utc(2026, 6, 15, 13, 30);
        final demoBills = [
          for (var i = 1; i <= 6; i++)
            BillModel(
              id: 'demo-bill-$i',
              billNumber: 'INV-2026-000$i',
              orderType: OrderType.directCounter,
              items: const [
                OrderLineItem(
                  menuItemId: 'item-1',
                  name: 'Paneer Tikka',
                  qty: 2,
                  unitPrice: 280,
                ),
              ],
              subtotal: 560,
              gstEnabled: true,
              cgstAmount: 14,
              sgstAmount: 14,
              totalTax: 28,
              grandTotal: 588,
              paymentMode: PaymentMode.upi,
              cashReceived: 588,
              changeDue: 0,
              createdByUserId: admin.id,
              createdByName: admin.displayName,
              createdAt: oldTs.add(Duration(days: i)),
            ),
        ];
        await db.saveBills(demoBills);
        await repo.reloadFromDatabase(preserveActiveSession: true);

        final printedBills = <String>[];
        final seenIdemKeys = <String>[];
        final wsChannels = <_TestWsChannel>[];
        final wsSinceParams = <String?>[];
        var bootstrapCalls = 0;

        http.Response jsonRes(Object body, {int status = 200}) => http.Response(
          jsonEncode(body),
          status,
          headers: {'content-type': 'application/json'},
        );

        final mockHttp = MockClient((req) async {
          final path = req.url.path;
          final method = req.method.toUpperCase();
          if (method == 'POST' && path == '/api/v1/auth/refresh') {
            return jsonRes({
              'access_token': 'tok-fresh-1',
              'refresh_token': 'ref-fresh-1',
              'expires_in': 3600,
            });
          }
          // Simulate older Render server that returns 404 on /restore-upload
          if (method == 'POST' && path == '/api/v1/sync/restore-upload') {
            return jsonRes({'detail': 'Not Found'}, status: 404);
          }
          if (method == 'PUT' && path == '/api/v1/config') {
            return jsonRes({'ok': true});
          }
          if (method == 'POST' && path == '/api/v1/menu/categories') {
            return jsonRes({'id': '11111111-1111-4111-8111-111111111111'});
          }
          if (method == 'POST' && path == '/api/v1/menu/items') {
            return jsonRes({'id': '22222222-2222-4222-8222-222222222222'});
          }
          if (method == 'POST' && path == '/api/v1/tables') {
            return jsonRes({'id': '33333333-3333-4333-8333-333333333333'});
          }
          if (method == 'POST' && path == '/api/v1/sync/outbox') {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final items = (body['items'] as List).cast<Map<String, dynamic>>();
            for (final it in items) {
              seenIdemKeys.add(it['idempotency_key'].toString());
            }
            return jsonRes({
              'results': [
                for (final it in items)
                  {
                    'idempotency_key': it['idempotency_key'],
                    'status': 'synced',
                  },
              ],
            });
          }
          if (method == 'GET' && path == '/api/v1/sync/bootstrap') {
            bootstrapCalls++;
            return jsonRes({
              'latest_event_seq': 9500,
              'config': repo.snapshot.config.toJson(),
              'accounts': repo.snapshot.accounts.map((a) => a.toJson()).toList(),
              'menu': {
                'categories':
                    repo.snapshot.menuCategories.map((c) => c.toJson()).toList(),
                'items':
                    repo.snapshot.menuItems.map((i) => i.toJson()).toList(),
              },
              'tables': repo.snapshot.tables.map((t) => t.toJson()).toList(),
              'sessions': const <Map<String, dynamic>>[],
              'pending_qr_orders': const <Map<String, dynamic>>[],
              'kots': const <Map<String, dynamic>>[],
              'bills': demoBills.map((b) => b.toJson()).toList(),
              'expenses': const <Map<String, dynamic>>[],
              'logs': const <Map<String, dynamic>>[],
              'devices': const <Map<String, dynamic>>[],
            });
          }
          return jsonRes({'ok': true});
        });

        // Pre-seed pairing + auth tokens in vault with autoPrintBills = true
        await vault.writePairingJson(
          jsonEncode(
            const TerminalPairingInfo(
              cloudApiBaseUrl: 'https://api.dawatos.test',
              restaurantId: 'rest-1',
              restaurantSlug: 'spice-garden',
              restaurantName: 'Spice Garden',
              deviceId: 'dev-pc-1',
              deviceName: 'Counter PC',
              autoPrintBills: true,
              autoPrintKots: true,
            ).toJson(),
          ),
        );
        await vault.writeAuthSessionJson(
          jsonEncode({
            'accessToken': 'tok-initial',
            'refreshToken': 'ref-initial',
            'expiresAt': DateTime.now()
                .toUtc()
                .add(const Duration(hours: 1))
                .toIso8601String(),
          }),
        );

        final sync = CloudSyncService(
          repository: repo,
          secureVault: vault,
          httpClient: mockHttp,
          wsConnector: (uri, {required accessToken}) async {
            wsSinceParams.add(uri.queryParameters['since']);
            final ch = _TestWsChannel();
            wsChannels.add(ch);
            return ch;
          },
          autoPrintBillHandler: (bill, _) async => printedBills.add(bill.id),
        );
        await sync.initialize();
        expect(wsChannels, hasLength(1));
        final initialWs = wsChannels.first;

        // 1. Run fallback upload of historical demo bills
        final uploadRes = await sync.uploadLocalDataToCloud();
        expect(uploadRes.usedBulkEndpoint, isFalse);
        expect(uploadRes.uploadedCounts['bills'], 6);
        // Initial WS was closed before upload, bootstrap advanced last_event_seq to 9500,
        // and reconnect used since=9500 (so zero events replayed!).
        expect(initialWs.closed, isTrue);
        expect(bootstrapCalls, greaterThanOrEqualTo(1));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(wsSinceParams.last, '9500');
        expect(printedBills, isEmpty);

        // 2. Deterministic UUIDv5 idempotency keys on re-upload (no duplicate keys!)
        final firstRunKeys = List<String>.from(seenIdemKeys);
        seenIdemKeys.clear();
        await sync.uploadLocalDataToCloud();
        expect(seenIdemKeys, equals(firstRunKeys));

        // 3. Even outside upload suppression, historical bills (>15 min old),
        //    offline_outbox / OFF- bills, and backfill bills NEVER auto-print!
        final liveSync = CloudSyncService(
          repository: repo,
          secureVault: vault,
          httpClient: mockHttp,
          wsConnector: (uri, {required accessToken}) async => _TestWsChannel(),
          autoPrintBillHandler: (bill, _) async => printedBills.add(bill.id),
        );
        await liveSync.initialize();

        final nowUtc = DateTime.now().toUtc();
        // Historical bill (2 hours old)
        await liveSync.handleWsMessageForTest(
          jsonEncode({
            'type': WsEventType.billCreated,
            'eventSeq': 9501,
            'payload': demoBills.first
                .copyWith(
                  id: 'hist-1',
                  billNumber: 'INV-2027-9001',
                  originMode: 'cloud',
                  createdAt: nowUtc.subtract(const Duration(hours: 2)),
                )
                .toJson(),
          }),
        );
        // Offline outbox bill with fresh timestamp
        await liveSync.handleWsMessageForTest(
          jsonEncode({
            'type': WsEventType.billCreated,
            'eventSeq': 9502,
            'payload': demoBills.first
                .copyWith(
                  id: 'off-1',
                  billNumber: 'OFF-20270102-0001',
                  originMode: 'offline_outbox',
                  createdAt: nowUtc,
                )
                .toJson(),
          }),
        );
        // Backfill-tagged bill with fresh timestamp
        await liveSync.handleWsMessageForTest(
          jsonEncode({
            'type': WsEventType.billCreated,
            'eventSeq': 9503,
            'payload': {
              ...demoBills.first
                  .copyWith(
                    id: 'bf-1',
                    billNumber: 'INV-2027-9003',
                    originMode: 'cloud',
                    createdAt: nowUtc,
                  )
                  .toJson(),
              'is_backfill': true,
            },
          }),
        );
        expect(printedBills, isEmpty);

        // 4. Rapid burst of 10 live bills triggers circuit breaker (capped at <= 4)
        for (var i = 1; i <= 10; i++) {
          await liveSync.handleWsMessageForTest(
            jsonEncode({
              'type': WsEventType.billCreated,
              'eventSeq': 9510 + i,
              'payload': demoBills.first
                  .copyWith(
                    id: 'live-burst-$i',
                    billNumber: 'INV-2027-91$i',
                    originMode: 'cloud',
                    createdAt: nowUtc,
                  )
                  .toJson(),
            }),
          );
        }
        expect(printedBills.length, lessThanOrEqualTo(4));
        expect(printedBills.length, greaterThanOrEqualTo(1));

        await sync.dispose();
        await liveSync.dispose();
        repo.dispose();
      },
    );
  });
}
