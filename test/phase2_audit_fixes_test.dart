import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/navigation/app_router.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/utils/utils.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';
import 'package:plategrid_local/features/billing/bill_calculator.dart';
import 'package:plategrid_local/features/customer_qr/customer_qr.dart';
import 'package:plategrid_local/features/menu/menu_item_dialog.dart';
import 'package:plategrid_local/features/waiter_orders/waiter_orders_screen.dart';

class _StubSyncDelegate implements SyncDelegate {
  final List<({String method, String path, Map<String, dynamic>? body})> calls =
      [];
  final Map<String, Map<String, dynamic>?> cannedByMethodPath = {};
  Map<String, dynamic>? nextResponse;

  @override
  int? get lastMutationStatusCode => 200;

  @override
  Map<String, dynamic>? get lastMutationResponseBody => _lastResponse;

  Map<String, dynamic>? _lastResponse;

  @override
  String? get lastMutationError => null;

  @override
  Future<bool> forwardMutation({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async {
    calls.add((method: method, path: path, body: body));
    final key = '$method $path';
    if (cannedByMethodPath.containsKey(key)) {
      _lastResponse = cannedByMethodPath[key];
    } else {
      _lastResponse = nextResponse;
    }
    return true;
  }

  @override
  Future<void> logout() async {}

  @override
  Future<void> drainOutbox() async {}

  @override
  Future<void> refreshBootstrap() async {}

  @override
  Future<bool> updateDeviceSettings({
    String? deviceId,
    bool? isPrintHost,
    bool? autoPrintBills,
    bool? autoPrintKots,
  }) async => true;

  @override
  Future<void> revokeDevice(String deviceId) async {}

  @override
  Future<CloudUploadResult> uploadLocalDataToCloud({
    void Function(CloudUploadProgress progress)? onProgress,
    bool replaceRemote = false,
  }) async => const CloudUploadResult(usedBulkEndpoint: true);

  @override
  Future<void> rotateQrKey() async {}

  @override
  Future<void> revokeAllStaffTokens() async {}
}

void main() {
  late Directory tempDir;
  late JsonDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dawatos_phase2_audit_');
    db = JsonDatabase(rootDirectory: tempDir);
    await db.init();
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  void pairOnline(AppDataRepository repo, _StubSyncDelegate delegate) {
    repo.registerSyncDelegate(delegate);
    repo.setCloudStatus(
      const CloudSyncStatus(
        mode: AppMode.cloudOnline,
        isPaired: true,
        isOnline: true,
        cloudApiBaseUrl: 'https://api.plategrid.in',
      ),
    );
  }

  test('RestaurantConfig stores enableCustomerSelfOrder independently of hideMenuWhenClosed', () {
    final base = RestaurantConfig(
      name: 'Bistro',
      address: 'Road 1',
      phone: '+919999999999',
      updatedAt: DateTime.utc(2026, 12, 31),
    );
    expect(base.enableCustomerSelfOrder, isTrue);

    final menuHidden = base.copyWith(hideMenuWhenClosed: true);
    expect(menuHidden.enableCustomerSelfOrder, isTrue);

    final selfOrderDisabled = RestaurantConfig.mergeServerResponse(base, {
      'enable_customer_self_order': false,
      'hide_menu_when_closed': false,
    });
    expect(selfOrderDisabled.enableCustomerSelfOrder, isFalse);
    expect(selfOrderDisabled.hideMenuWhenClosed, isFalse);

    final roundtripped = RestaurantConfig.fromJson(selfOrderDisabled.toJson());
    expect(roundtripped.enableCustomerSelfOrder, isFalse);
  });

  test('Menu, Expense, MarkBillPrinted, VoidKotItem, CreateKot, and CreateBill Cloud HTTP contracts', () async {
    final container = ProviderContainer(
      overrides: [jsonDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    final repo = container.read(appDataProvider.notifier);
    final delegate = _StubSyncDelegate();
    pairOnline(repo, delegate);
    final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
    repo.setCurrentUser(admin);

    final catId = db.menuCategories.first.id;
    const itemId = '11111111-1111-4111-8111-111111111111';
    final menuItem = MenuItem(
      id: itemId,
      categoryId: catId,
      name: 'Smoked Dal',
      price: 240,
      gstPercent: 5,
    );

    // 1. Canonical /api/v1/menu POST on create, PUT on edit, DELETE on delete
    delegate.nextResponse = {...menuItem.toJson(), 'id': itemId};
    await repo.upsertMenuItem(menuItem);
    expect(delegate.calls.last.method, 'POST');
    expect(delegate.calls.last.path, '/api/v1/menu');

    await repo.upsertMenuItem(menuItem.copyWith(price: 260));
    expect(delegate.calls.last.method, 'PUT');
    expect(delegate.calls.last.path, '/api/v1/menu/$itemId');

    await repo.deleteMenuItem(itemId);
    expect(delegate.calls.last.method, 'DELETE');
    expect(delegate.calls.last.path, '/api/v1/menu/$itemId');

    // 2. Expenses PUT on edit, POST on create, preserving idempotencyKey
    const expId = '22222222-2222-4222-8222-222222222222';
    final exp = ExpenseItem(
      id: expId,
      title: 'Milk Cans',
      category: 'Supplies',
      amount: 500,
      date: DateTime.utc(2026, 12, 31),
      createdByUserId: admin.id,
      createdAt: DateTime.utc(2026, 12, 31),
      idempotencyKey: '33333333-3333-4333-8333-333333333333',
    );
    delegate.nextResponse = {...exp.toJson(), 'id': expId};
    await repo.upsertExpense(exp);
    expect(delegate.calls.last.method, 'POST');
    expect(delegate.calls.last.path, '/api/v1/expenses');

    await repo.upsertExpense(exp.copyWith(amount: 650));
    expect(delegate.calls.last.method, 'PUT');
    expect(delegate.calls.last.path, '/api/v1/expenses/$expId');
    expect(
      delegate.calls.last.body?['idempotency_key'],
      '33333333-3333-4333-8333-333333333333',
    );

    // 3. markTableBillPrinted calls POST /api/v1/tables/{id}/mark-bill-printed
    final t01 = db.tables.firstWhere((t) => t.code == 'T01');
    const sessId = '44444444-4444-4444-8444-444444444444';
    delegate.cannedByMethodPath['POST /api/v1/tables/${t01.id}/mark-bill-printed'] = {
      'table': {...t01.toJson(), 'status': 'billPrinted', 'current_session_id': sessId},
      'session': {
        'session_id': sessId,
        'table_id': t01.id,
        'table_code': t01.code,
        'status': 'billing',
        'kot_ids': <String>[],
        'created_at': DateTime.utc(2026, 12, 31).toIso8601String(),
      },
    };
    await repo.markTableBillPrinted(tableId: t01.id, sessionId: sessId);
    expect(
      delegate.calls.any((c) => c.path == '/api/v1/tables/${t01.id}/mark-bill-printed'),
      isTrue,
    );
    expect(
      repo.tablesSnapshot.firstWhere((t) => t.id == t01.id).status,
      TableStatus.billPrinted,
    );
    expect(
      repo.sessionsSnapshot.firstWhere((s) => s.sessionId == sessId).status,
      SessionStatus.billing,
    );

    // 4. createKot includes prep_tags & reopens billing session -> activeSession
    const kotId = '55555555-5555-4555-8555-555555555555';
    final menuSample = db.menuItems.first;
    final kotInput = KotOrder(
      id: kotId,
      kotNumber: '',
      sessionId: sessId,
      tableId: t01.id,
      tableCode: t01.code,
      source: KotSource.table,
      status: KotStatus.newOrder,
      items: [
        OrderLineItem(
          menuItemId: menuSample.id,
          name: menuSample.name,
          qty: 1,
          unitPrice: menuSample.price,
          gstPercent: menuSample.gstPercent,
          prepTags: const ['Jain', 'No Onion'],
        ),
        const OrderLineItem(
          menuItemId: 'custom-cake',
          name: 'Birthday Cake',
          qty: 1,
          unitPrice: 750,
          gstPercent: 5,
        ),
      ],
      createdByUserId: admin.id,
      createdByName: admin.displayName,
      createdAt: DateTime.utc(2026, 12, 31),
      updatedAt: DateTime.utc(2026, 12, 31),
    );
    delegate.cannedByMethodPath['POST /api/v1/kots'] = {
      ...kotInput.toJson(),
      'id': kotId,
      'kot_number': 'KOT-0010',
    };
    await repo.createKot(kotInput);
    final kotReqItems = delegate.calls.last.body?['items'] as List;
    expect(kotReqItems[0]['prep_tags'], ['Jain', 'No Onion']);
    expect(kotReqItems[0].containsKey('unit_price'), isFalse);
    expect(kotReqItems[1]['unit_price'], 750.0);
    expect(kotReqItems[1]['name'], 'Birthday Cake');
    expect(
      repo.sessionsSnapshot.firstWhere((s) => s.sessionId == sessId).status,
      SessionStatus.waiterVerified,
    );
    expect(
      repo.tablesSnapshot.firstWhere((t) => t.id == t01.id).status,
      TableStatus.activeSession,
    );

    // 5. voidKotItem calls POST /api/v1/kots/{id}/items/{idx}/void
    delegate.cannedByMethodPath['POST /api/v1/kots/$kotId/items/0/void'] = {
      ...kotInput.toJson(),
      'id': kotId,
      'kot_number': 'KOT-0010',
      'items': [
        {...kotInput.items[0].toJson(), 'isVoided': true, 'voidReason': 'Guest changed'},
        kotInput.items[1].toJson(),
      ],
    };
    await repo.voidKotItem(kotId: kotId, itemIndex: 0, reason: 'Guest changed');
    expect(delegate.calls.last.path, '/api/v1/kots/$kotId/items/0/void');
    expect(delegate.calls.last.body, {'reason': 'Guest changed'});

    // 6. _billApiPayload sends prep_tags & dietary_type
    final billInput = BillCalculator.buildBill(
      id: '66666666-6666-4666-8666-666666666666',
      billNumber: '',
      orderType: OrderType.directCounter,
      computation: BillCalculator.compute(
        items: [kotInput.items[0]],
        gstEnabled: true,
      ),
      createdByUserId: admin.id,
      createdByName: admin.displayName,
    );
    delegate.cannedByMethodPath['POST /api/v1/bills'] = {
      'bill': {...billInput.toJson(), 'bill_number': 'INV-0001'},
    };
    await repo.createBill(billInput);
    final billCall = delegate.calls.lastWhere((c) => c.path == '/api/v1/bills');
    final billItems = billCall.body?['items'] as List;
    expect(billItems.first['prep_tags'], ['Jain', 'No Onion']);
    expect(billItems.first['dietary_type'], 'veg');
  });

  test('applyRemoteWsEvent handles SESSION_UPDATED and preserves local fields on CONFIG_UPDATED', () async {
    final container = ProviderContainer(
      overrides: [jsonDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    final repo = container.read(appDataProvider.notifier);
    await repo.updateConfig(
      container.read(restaurantConfigProvider).copyWith(
        terminalName: 'Counter PC Alpha',
        cloudApiBaseUrl: 'https://api.plategrid.in',
      ),
    );

    const sessId = '77777777-7777-4777-8777-777777777777';
    await repo.applyRemoteWsEvent(
      WsEvent(
        type: WsEventType.sessionUpdated,
        payload: {
          'session_id': sessId,
          'table_id': db.tables.first.id,
          'table_code': db.tables.first.code,
          'status': 'billing',
          'kot_ids': <String>[],
          'created_at': DateTime.utc(2026, 12, 31).toIso8601String(),
        },
        timestamp: DateTime.now().toUtc(),
        originDeviceId: 'cloud',
      ),
    );
    expect(
      repo.sessionsSnapshot.firstWhere((s) => s.sessionId == sessId).status,
      SessionStatus.billing,
    );

    await repo.applyRemoteWsEvent(
      WsEvent(
        type: WsEventType.configUpdated,
        payload: {
          'name': 'Renamed Bistro',
          'enable_customer_self_order': false,
        },
        timestamp: DateTime.now().toUtc(),
        originDeviceId: 'cloud',
      ),
    );
    final cfg = container.read(restaurantConfigProvider);
    expect(cfg.name, 'Renamed Bistro');
    expect(cfg.enableCustomerSelfOrder, isFalse);
    expect(cfg.terminalName, 'Counter PC Alpha');
    expect(cfg.cloudApiBaseUrl, 'https://api.plategrid.in');
  });

  test('CustomerQrService.confirmScannedOrderAndCreateKot opens Cloud session and creates KOT without upsertTable', () async {
    final container = ProviderContainer(
      overrides: [jsonDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    final repo = container.read(appDataProvider.notifier);
    final delegate = _StubSyncDelegate();
    pairOnline(repo, delegate);
    final waiter = db.accounts.firstWhere((a) => a.role == UserRole.waiter);
    repo.setCurrentUser(waiter);

    final t02 = db.tables.firstWhere((t) => t.code == 'T02');
    const sessId = '88888888-8888-4888-8888-888888888888';
    const kotId = '99999999-9999-4999-8999-999999999999';
    final dish = db.menuItems.first;

    delegate.cannedByMethodPath['POST /api/v1/tables/${t02.id}/open'] = {
      'session': {
        'session_id': sessId,
        'table_id': t02.id,
        'table_code': t02.code,
        'status': 'open',
        'table_pin': '1234',
        'kot_ids': <String>[],
        'created_at': DateTime.utc(2026, 12, 31).toIso8601String(),
      },
      'table': {
        ...t02.toJson(),
        'status': 'activeSession',
        'current_session_id': sessId,
      },
    };
    delegate.cannedByMethodPath['POST /api/v1/kots'] = {
      'id': kotId,
      'kot_number': 'KOT-0022',
      'session_id': sessId,
      'table_id': t02.id,
      'table_code': t02.code,
      'source': 'customerSelfOrder',
      'status': 'newOrder',
      'items': [
        {
          'menuItemId': dish.id,
          'name': dish.name,
          'qty': 2,
          'unitPrice': dish.price,
          'gstPercent': dish.gstPercent,
        },
      ],
      'created_at': DateTime.utc(2026, 12, 31).toIso8601String(),
      'updated_at': DateTime.utc(2026, 12, 31).toIso8601String(),
    };

    final res = await CustomerQrService.confirmScannedOrderAndCreateKot(
      repository: repo,
      table: t02,
      items: [
        OrderLineItem(
          menuItemId: dish.id,
          name: dish.name,
          qty: 2,
          unitPrice: dish.price,
          gstPercent: dish.gstPercent,
        ),
      ],
      actor: waiter,
    );

    expect(res.session.sessionId, sessId);
    expect(res.kot.kotNumber, 'KOT-0022');
    expect(
      delegate.calls.any((c) => c.method == 'PUT' && c.path == '/api/v1/tables/${t02.id}'),
      isFalse,
    );
    expect(
      delegate.calls.any((c) => c.path == '/api/v1/tables/${t02.id}/open'),
      isTrue,
    );
    expect(
      delegate.calls.any((c) => c.path == '/api/v1/kots'),
      isTrue,
    );
  });

  testWidgets('WaiterOrdersScreen renders Pending Guest QR Orders and approves into KOT', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [jsonDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    final repo = container.read(appDataProvider.notifier);
    final delegate = _StubSyncDelegate();
    pairOnline(repo, delegate);
    final waiter = db.accounts.firstWhere((a) => a.role == UserRole.waiter);
    repo.setCurrentUser(waiter);

    final pending = PendingQrOrder(
      id: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
      idempotencyKey: 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
      sessionId: 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
      tableId: db.tables.first.id,
      tableCode: db.tables.first.code,
      items: const [
        OrderLineItem(
          menuItemId: 'item-1',
          name: 'Charcoal Paneer Tikka',
          qty: 3,
          unitPrice: 280,
        ),
      ],
      estimatedTotal: 840,
      customerNote: 'Less spicy',
      status: 'pending',
      expiresAt: DateTime.utc(2026, 12, 31, 10, 30),
      createdAt: DateTime.utc(2026, 12, 31, 10, 0),
    );
    repo.setPendingQrOrders([pending]);

    delegate.cannedByMethodPath['POST /api/v1/pending-qr-orders/${pending.id}/approve'] = {
      'pending_order': {...pending.toJson(), 'status': 'approved'},
      'kot': {
        'id': 'dddddddd-dddd-4ddd-8ddd-dddddddddddd',
        'kot_number': 'KOT-0055',
        'session_id': pending.sessionId,
        'table_id': pending.tableId,
        'table_code': pending.tableCode,
        'source': 'customerSelfOrder',
        'status': 'newOrder',
        'items': [pending.items.first.toJson()],
        'created_at': DateTime.utc(2026, 12, 31, 10, 1).toIso8601String(),
        'updated_at': DateTime.utc(2026, 12, 31, 10, 1).toIso8601String(),
      },
    };

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: PlateGridTheme.light(),
          builder: (_, child) => PgToastScope(child: child ?? const SizedBox.shrink()),
          home: const WaiterOrdersScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byKey(const ValueKey('waiter_pending_qr_strip')), findsOneWidget);
    expect(find.textContaining('Pending Guest QR Orders (1)'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('pending_qr_approve_${pending.id}')));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump(const Duration(milliseconds: 200));

    expect(
      delegate.calls.any((c) => c.path == '/api/v1/pending-qr-orders/${pending.id}/approve'),
      isTrue,
    );
    expect(container.read(pendingQrOrdersProvider), isEmpty);
  });

  testWidgets('MenuItemDialog shows validation error visibly above footer when empty fields submitted', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [jsonDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    container
        .read(appDataProvider.notifier)
        .setCurrentUser(db.accounts.firstWhere((a) => a.role == UserRole.admin));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: PlateGridTheme.light(),
          builder: (_, child) => PgToastScope(child: child ?? const SizedBox.shrink()),
          home: const Scaffold(body: MenuItemDialog()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create Item'));
    await tester.pumpAndSettle();

    expect(
      find.text('Please fix the highlighted fields above before saving.'),
      findsOneWidget,
    );
  });

  test('KotWorkflow.applyVoidItem recalculates ticket status locally', () {
    final now = DateTime.utc(2026, 12, 31, 12, 0);
    final kot = KotOrder(
      id: 'kot-local-1',
      kotNumber: 'KOT-0001',
      sessionId: 'ses-1',
      tableId: 'tbl-1',
      tableCode: 'T01',
      source: KotSource.table,
      status: KotStatus.preparing,
      items: const [
        OrderLineItem(
          menuItemId: 'm1',
          name: 'Paneer Tikka',
          qty: 1,
          unitPrice: 280,
          isServed: false,
        ),
        OrderLineItem(
          menuItemId: 'm2',
          name: 'Mint Chutney',
          qty: 1,
          unitPrice: 50,
          isServed: true,
        ),
      ],
      createdByUserId: 'u1',
      createdByName: 'Priya',
      createdAt: now,
      updatedAt: now,
    );

    final partial = KotWorkflow.applyVoidItem(
      kot,
      0,
      'Out of stock',
      now.add(const Duration(minutes: 1)),
      sessions: const [],
      bills: const [],
    );
    expect(partial.isOk, isTrue);
    expect(partial.kot!.items[0].isVoided, isTrue);
    expect(partial.kot!.status, KotStatus.served);

    final allVoided = KotWorkflow.applyVoidItem(
      partial.kot!,
      1,
      'Cancelled table',
      now.add(const Duration(minutes: 2)),
      sessions: const [],
      bills: const [],
    );
    expect(allVoided.isOk, isTrue);
    expect(allVoided.kot!.status, KotStatus.voided);
  });

  test('AppDataRepository.applyRemoteWsEvent stores TABLE_QR_SCANNED alert without opening free table', () async {
    final container = ProviderContainer(
      overrides: [jsonDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    final repo = container.read(appDataProvider.notifier);
    final t01 = db.tables.first;
    expect(t01.status, TableStatus.free);

    await repo.applyRemoteWsEvent(
      WsEvent(
        type: WsEventType.tableQrScanned,
        payload: {
          'table_id': t01.id,
          'table_code': t01.code,
          'table_name': t01.name,
          'zone': t01.zone,
          'table_state': 'free',
          'scanned_at': '2026-12-31T12:30:00Z',
        },
        timestamp: DateTime.utc(2026, 12, 31, 12, 30),
      ),
    );

    final alert = container.read(appDataProvider).latestQrScanAlert;
    expect(alert, isNotNull);
    expect(alert!.tableId, t01.id);
    expect(alert.tableCode, t01.code);
    expect(alert.tableName, t01.name);
    expect(alert.tableState, 'free');
    final latestTable = container
        .read(tablesProvider)
        .firstWhere((t) => t.id == t01.id);
    expect(latestTable.status, TableStatus.free);
  });

  testWidgets('Shell shows Guest scanned QR toast with Open Table action for Waiter and opens table on tap', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [jsonDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    final repo = container.read(appDataProvider.notifier);
    final delegate = _StubSyncDelegate();
    pairOnline(repo, delegate);
    final waiter = db.accounts.firstWhere((a) => a.role == UserRole.waiter);
    repo.setCurrentUser(waiter);

    final t01 = db.tables.first;
    const sessId = 'abababab-abab-4bab-8bab-abababababab';
    delegate.cannedByMethodPath['POST /api/v1/tables/${t01.id}/open'] = {
      'session': {
        'session_id': sessId,
        'table_id': t01.id,
        'table_code': t01.code,
        'status': 'open',
        'table_pin': '5678',
        'kot_ids': <String>[],
        'created_at': DateTime.utc(2026, 12, 31, 12, 31).toIso8601String(),
      },
      'table': {
        ...t01.toJson(),
        'status': 'activeSession',
        'current_session_id': sessId,
      },
    };

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: PlateGridTheme.light(),
          builder: (_, child) => PgToastScope(child: child ?? const SizedBox.shrink()),
          routerConfig: container.read(appRouterProvider),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    await repo.applyRemoteWsEvent(
      WsEvent(
        type: WsEventType.tableQrScanned,
        payload: {
          'table_id': t01.id,
          'table_code': t01.code,
          'table_name': t01.name,
          'zone': t01.zone,
          'table_state': 'free',
          'scanned_at': '2026-12-31T12:30:00Z',
        },
        timestamp: DateTime.utc(2026, 12, 31, 12, 30),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.textContaining('Guest scanned QR'), findsOneWidget);
    expect(find.textContaining(t01.code), findsWidgets);
    expect(find.text('Open Table'), findsOneWidget);

    await tester.tap(find.text('Open Table'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump(const Duration(milliseconds: 250));

    expect(
      delegate.calls.any(
        (c) => c.method == 'POST' && c.path == '/api/v1/tables/${t01.id}/open',
      ),
      isTrue,
    );

    // Flush toast auto-dismiss timers before teardown.
    await tester.pump(const Duration(seconds: 12));
  });

  testWidgets('Shell suppresses Guest scanned QR toast for Kitchen staff', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [jsonDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    final repo = container.read(appDataProvider.notifier);
    final kitchen = db.accounts.firstWhere((a) => a.role == UserRole.kitchen);
    repo.setCurrentUser(kitchen);
    final t01 = db.tables.first;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: PlateGridTheme.light(),
          builder: (_, child) => PgToastScope(child: child ?? const SizedBox.shrink()),
          routerConfig: container.read(appRouterProvider),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    await repo.applyRemoteWsEvent(
      WsEvent(
        type: WsEventType.tableQrScanned,
        payload: {
          'table_id': t01.id,
          'table_code': t01.code,
          'table_name': t01.name,
          'zone': t01.zone,
          'table_state': 'free',
          'scanned_at': '2026-12-31T12:30:00Z',
        },
        timestamp: DateTime.utc(2026, 12, 31, 12, 30),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.textContaining('Guest scanned QR'), findsNothing);
    expect(find.text('Open Table'), findsNothing);
  });
}
