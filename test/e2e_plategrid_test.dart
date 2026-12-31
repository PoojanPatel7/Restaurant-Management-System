import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'dart:async';

import 'package:plategrid_local/app.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/storage/secure_vault.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/utils/utils.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';
import 'package:plategrid_local/features/billing/billing.dart';
import 'package:plategrid_local/features/cloud_sync/cloud_sync.dart';
import 'package:plategrid_local/features/customer_qr/customer_qr.dart';
import 'package:plategrid_local/features/reports/reports.dart';
import 'package:plategrid_local/features/tables/tables.dart';
import 'package:plategrid_local/features/web_menu_backups/web_menu_backups.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _FakeWebSocketSink extends Fake implements WebSocketSink {
  _FakeWebSocketSink(this._channel);
  final _FakeWebSocketChannel _channel;

  @override
  void add(dynamic data) => _channel._outgoing.add(data);

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    _channel.closed = true;
    await _channel._incoming.close();
    await _channel._outgoing.close();
  }

  @override
  Future<void> get done => _channel._outgoing.done;
}

class _FakeWebSocketChannel extends Fake implements WebSocketChannel {
  _FakeWebSocketChannel();

  final StreamController<dynamic> _incoming =
      StreamController<dynamic>.broadcast();
  final StreamController<dynamic> _outgoing =
      StreamController<dynamic>.broadcast();
  bool closed = false;

  @override
  Stream<dynamic> get stream => _incoming.stream;

  @override
  WebSocketSink get sink => _FakeWebSocketSink(this);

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
  test(
    'Phase 3 Cloud-First Hybrid E2E: Pairing, JWT Mutex, Outbox Offline->Online Drain, Table PIN, Auto-Print & WS Revocation',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final tempDir = await Directory.systemTemp.createTemp('plategrid_e2e_');
      var db = JsonDatabase(rootDirectory: tempDir);
      await db.init();

      final vault = SecureVault(store: MemorySecureKeyValueStore());
      var outboxOffline = false;
      var rejectAcc1 = false;
      var refreshCalls = 0;
      var bootstrapCalls = 0;
      var accessSeq = 0;
      var refreshTokenVal = 'ref-tok-1';
      var outboxBatchCount = 0;
      final printedKotIds = <String>[];
      final printedBillIds = <String>[];
      var tokenExpiry = DateTime.now().toUtc().add(const Duration(minutes: 15));

      final adminAccount =
          db.accounts.firstWhere((a) => a.role == UserRole.admin);
      final t01 = db.tables.firstWhere((t) => t.code == 'T01');
      final item1 = db.menuItems.first;

      try {
        // 1. Persisted Held Bills in SQLite across DB close & reopen
        final heldNotifier1 = HeldDirectBillsNotifier(database: db);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await heldNotifier1.holdBill(
          HeldDirectBill(
            id: 'held-e2e-1',
            createdAt: DateTime.utc(2026, 12, 25, 11, 0),
            channel: DirectBillOrderChannel.takeaway,
            items: [
              OrderLineItem(
                menuItemId: item1.id,
                name: item1.name,
                qty: 2,
                unitPrice: item1.price,
                gstPercent: item1.gstPercent,
              ),
            ],
            customerName: 'Aarav Mehta',
            notes: 'Extra chutney',
          ),
        );
        heldNotifier1.dispose();

        await db.close();
        db = JsonDatabase(rootDirectory: tempDir);
        await db.init();

        final heldNotifier2 = HeldDirectBillsNotifier(database: db);
        await heldNotifier2.reload();
        expect(heldNotifier2.state, hasLength(1));
        expect(heldNotifier2.state.first.id, 'held-e2e-1');
        expect(heldNotifier2.state.first.customerName, 'Aarav Mehta');
        expect(heldNotifier2.state.first.channel, DirectBillOrderChannel.takeaway);
        heldNotifier2.dispose();

        // 2. Wire CloudSyncService with MockClient & fake WebSocket channel
        final repo = AppDataRepository(
          database: db,
          deviceId: 'e2e-counter-pc',
        );

        http.Response jsonRes(Object? body, [int status = 200]) =>
            http.Response.bytes(
              utf8.encode(jsonEncode(body)),
              status,
              headers: const {
                'content-type': 'application/json; charset=utf-8',
              },
            );

        final mockHttp = MockClient((req) async {
          final path = req.url.path;
          final method = req.method.toUpperCase();

          if (method == 'POST' && path == '/api/v1/pair') {
            return jsonRes({
              'restaurant_id': 'rest-spice-01',
              'slug': 'spice-bistro',
              'name': 'Spice Bistro Cloud',
              'device_id': 'dev-counter-01',
              'restaurant': db.config
                  .copyWith(
                    restaurantId: 'rest-spice-01',
                    slug: 'spice-bistro',
                    name: 'Spice Bistro Cloud',
                    publicOrderBaseUrl: 'https://order.plategrid.in',
                  )
                  .toJson(),
              'staff_directory': [
                {
                  'id': adminAccount.id,
                  'username': adminAccount.username,
                  'display_name': adminAccount.displayName,
                  'role': 'admin',
                },
              ],
            });
          }

          if (method == 'POST' && path == '/api/v1/auth/pin') {
            accessSeq++;
            tokenExpiry = DateTime.now().toUtc().add(const Duration(minutes: 15));
            return jsonRes({
              'access_token': 'acc-$accessSeq',
              'refresh_token': refreshTokenVal,
              'expires_at': tokenExpiry.toIso8601String(),
              'user': adminAccount.toPublicJson(),
            });
          }

          if (method == 'POST' && path == '/api/v1/auth/refresh') {
            await Future<void>.delayed(const Duration(milliseconds: 25));
            refreshCalls++;
            accessSeq++;
            refreshTokenVal = 'ref-tok-${refreshCalls + 1}';
            tokenExpiry = DateTime.now().toUtc().add(const Duration(minutes: 15));
            return jsonRes({
              'access_token': 'acc-$accessSeq',
              'refresh_token': refreshTokenVal,
              'expires_at': tokenExpiry.toIso8601String(),
            });
          }

          if (rejectAcc1 && req.headers['Authorization'] == 'Bearer acc-1') {
            return jsonRes({'detail': 'Token expired'}, 401);
          }

          if (method == 'GET' && path == '/api/v1/sync/bootstrap') {
            bootstrapCalls++;
            return jsonRes({
              'latest_event_seq': 42,
              ...db.exportCollectionsMap(),
              'connectedDevices': [
                {
                  'deviceId': 'dev-counter-01',
                  'deviceName': 'Counter PC',
                  'platform': 'windows',
                  'isPrintHost': true,
                  'autoPrintBills': true,
                  'autoPrintKots': true,
                },
              ],
            });
          }

          if (method == 'POST' && path == '/api/v1/tables/${t01.id}/open') {
            final now = DateTime.now().toUtc();
            return jsonRes({
              'session': TableSession(
                sessionId: 'sess-cloud-t01',
                tableId: t01.id,
                tableCode: t01.code,
                status: SessionStatus.waiterVerified,
                token: 'guest-tok-1',
                tablePin: '5829',
                pinVersion: 1,
                pinRotatedAt: now,
                tokenVersion: 1,
                createdAt: now,
                verifiedAt: now,
                guestCount: 3,
              ).toJson(),
              'table': t01
                  .copyWith(
                    status: TableStatus.activeSession,
                    currentSessionId: 'sess-cloud-t01',
                    updatedAt: now,
                  )
                  .toJson(),
            });
          }

          if (method == 'POST' && path == '/api/v1/tables/${t01.id}/rotate-pin') {
            final payload = jsonDecode(req.body) as Map<String, dynamic>;
            final disconnect = payload['disconnect_existing_guests'] == true;
            final now = DateTime.now().toUtc();
            return jsonRes(
              TableSession(
                sessionId: 'sess-cloud-t01',
                tableId: t01.id,
                tableCode: t01.code,
                status: SessionStatus.waiterVerified,
                token: 'guest-tok-2',
                tablePin: disconnect ? '8492' : '7319',
                pinVersion: disconnect ? 3 : 2,
                pinRotatedAt: now,
                tokenVersion: disconnect ? 2 : 1,
                createdAt: now,
                verifiedAt: now,
                guestCount: 3,
              ).toJson(),
            );
          }

          if (method == 'POST' && path == '/api/v1/bills') {
            if (outboxOffline) {
              return jsonRes({'detail': 'Network down'}, 503);
            }
            return jsonRes({}, 503);
          }

          if (method == 'POST' && path == '/api/v1/sync/outbox') {
            outboxBatchCount++;
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final items = (body['items'] as List).cast<Map<String, dynamic>>();
            final results = <Map<String, dynamic>>[];
            for (var i = 0; i < items.length; i++) {
              final key = items[i]['idempotency_key'] as String;
              results.add(
                i == 0
                    ? {'idempotency_key': key, 'status': 'synced'}
                    : {
                        'idempotency_key': key,
                        'status': 'conflict',
                        'reason': 'Session already settled from Counter-2',
                      },
              );
            }
            return jsonRes({'results': results});
          }

          if (method == 'POST' && path == '/api/v1/auth/logout') {
            return jsonRes({});
          }

          return jsonRes({});
        });

        final fakeWsChannels = <_FakeWebSocketChannel>[];
        final sync = CloudSyncService(
          repository: repo,
          secureVault: vault,
          httpClient: mockHttp,
          wsConnector: (_, {required accessToken}) async {
            final ch = _FakeWebSocketChannel();
            fakeWsChannels.add(ch);
            return ch;
          },
          autoPrintKotHandler: (kot, _, _) async => printedKotIds.add(kot.id),
          autoPrintBillHandler: (bill, _) async => printedBillIds.add(bill.id),
        );
        await sync.initialize();

        expect(repo.snapshot.cloudStatus.isPaired, isFalse);
        expect(repo.snapshot.cloudStatus.mode, AppMode.unpaired);

        // Pair terminal -> persisted in SecureVault
        final pairing = await sync.pairTerminal(
          cloudApiBaseUrl: 'https://api.plategrid.test',
          pairingCode: 'PAIR-2026',
          deviceName: 'Counter PC',
        );
        expect(pairing.restaurantId, 'rest-spice-01');
        expect(pairing.restaurantSlug, 'spice-bistro');
        expect(sync.loginStaffDirectory, hasLength(1));

        // Sign in -> sets JWT, bootstraps, connects WS
        final loggedIn = await sync.signIn(username: 'admin', pin: '1234');
        expect(loggedIn?.id, adminAccount.id);
        expect(repo.snapshot.cloudStatus.isOnline, isTrue);
        expect(repo.snapshot.cloudStatus.mode, AppMode.cloudOnline);
        expect(bootstrapCalls, 1);
        expect(fakeWsChannels, hasLength(1));

        // Single-flight refresh mutex deduplicates concurrent 401 refreshes
        rejectAcc1 = true;
        final concurrentResults = await Future.wait([
          sync.forwardMutation(method: 'POST', path: '/api/v1/concurrent-a'),
          sync.forwardMutation(method: 'POST', path: '/api/v1/concurrent-b'),
        ]);
        expect(concurrentResults, [true, true]);
        expect(refreshCalls, 1);
        expect(sync.authToken, 'acc-2');

        // 3. Seat / Open Table with 4-digit PIN + Rotate PIN (keep vs disconnect)
        final opened = await repo.openTableSession(t01.id, guestCount: 3);
        expect(opened.tablePin, '5829');
        expect(opened.pinVersion, 1);
        expect(opened.tokenVersion, 1);

        final rotatedKeep = await repo.rotateTablePin(
          t01.id,
          disconnectExistingGuests: false,
        );
        expect(rotatedKeep.tablePin, '7319');
        expect(rotatedKeep.pinVersion, 2);
        expect(rotatedKeep.tokenVersion, 1);

        final rotatedKick = await repo.rotateTablePin(
          t01.id,
          disconnectExistingGuests: true,
        );
        expect(rotatedKick.tablePin, '8492');
        expect(rotatedKick.pinVersion, 3);
        expect(rotatedKick.tokenVersion, 2);

        // 4. Counter PC Offline Outbox Fallback (OFF-YYYYMMDD-NNNN) -> FIFO Drain + Conflict Reconciliation
        outboxOffline = true;
        final directComp = BillCalculator.compute(
          items: [
            OrderLineItem(
              menuItemId: item1.id,
              name: item1.name,
              qty: 1,
              unitPrice: item1.price,
              gstPercent: item1.gstPercent,
            ),
          ],
          gstEnabled: true,
        );

        final offBill1 = await repo.createBill(
          BillCalculator.buildBill(
            id: 'bill-off-1',
            billNumber: '',
            orderType: OrderType.directCounter,
            computation: directComp,
            createdByUserId: adminAccount.id,
            createdByName: adminAccount.displayName,
          ).copyWith(idempotencyKey: 'idem-off-bill-1'),
        );
        expect(offBill1.isOfflineSeries, isTrue);
        expect(offBill1.billNumber, matches(RegExp(r'^OFF-\d{8}-0001$')));
        expect(repo.snapshot.cloudStatus.mode, AppMode.offlineCounter);

        final offBill2 = await repo.createBill(
          BillCalculator.buildBill(
            id: 'bill-off-2',
            billNumber: '',
            orderType: OrderType.table,
            sessionId: rotatedKick.sessionId,
            tableId: t01.id,
            tableCode: t01.code,
            computation: directComp,
            createdByUserId: adminAccount.id,
            createdByName: adminAccount.displayName,
          ).copyWith(idempotencyKey: 'idem-off-bill-2'),
        );
        expect(offBill2.billNumber, matches(RegExp(r'^OFF-\d{8}-0002$')));
        expect(await db.countPendingOutbox(), 2);

        // Settling offline clears local PIN and frees cached table immediately
        final localClosedTable =
            repo.snapshot.tables.firstWhere((t) => t.id == t01.id);
        expect(localClosedTable.status, TableStatus.free);

        // Reconnect -> drain outbox in FIFO batch
        outboxOffline = false;
        await sync.drainOutbox();
        expect(outboxBatchCount, 1);
        expect(await db.countPendingOutbox(), 0);
        expect(repo.snapshot.reconciliationConflicts, hasLength(1));
        expect(
          repo.snapshot.reconciliationConflicts.first.reason,
          'Session already settled from Counter-2',
        );

        // 5. Auto-Print deduplication + Empty FULL_RELOAD + WS 4001 vs 4003 close handling
        await sync.updateDeviceSettings(
          autoPrintBills: true,
          autoPrintKots: true,
        );
        final wsKotPayload = KotOrder(
          id: 'kot-autoprint-1',
          kotNumber: 'KOT-0099',
          tableId: t01.id,
          tableCode: t01.code,
          source: KotSource.table,
          status: KotStatus.newOrder,
          items: [
            OrderLineItem(
              menuItemId: item1.id,
              name: item1.name,
              qty: 1,
              unitPrice: item1.price,
            ),
          ],
          createdByUserId: adminAccount.id,
          createdByName: adminAccount.displayName,
          createdAt: DateTime.utc(2026, 12, 25, 11, 30),
          updatedAt: DateTime.utc(2026, 12, 25, 11, 30),
        ).toJson();
        final wsFrame = jsonEncode({
          'type': WsEventType.kotCreated,
          'eventSeq': 45,
          'payload': wsKotPayload,
        });
        await sync.handleWsMessageForTest(wsFrame);
        await sync.handleWsMessageForTest(wsFrame);
        expect(printedKotIds, ['kot-autoprint-1']);

        final beforeReload = bootstrapCalls;
        await sync.handleWsMessageForTest(
          jsonEncode({'type': WsEventType.fullReload, 'payload': <String, dynamic>{}}),
        );
        expect(bootstrapCalls, beforeReload + 1);

        // WS close 4001 triggers refresh ONCE and keeps session alive
        final before4001Refresh = refreshCalls;
        await sync.handleWsCloseCodeForTest(4001);
        expect(refreshCalls, before4001Refresh + 1);
        expect(repo.snapshot.isAuthenticated, isTrue);

        // WS close 4003 revokes session cleanly and locks UI without reconnecting
        await sync.handleWsCloseCodeForTest(4003);
        expect(repo.snapshot.isAuthenticated, isFalse);
        expect(sync.authToken, isNull);

        await sync.dispose();
      } finally {
        await db.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    },
  );

  test(
    'Full PlateGrid Local end-to-end lifecycle (Live Web Menu Push, Customer Order QR -> Waiter Confirm -> KOT -> KDS -> Settlement -> Backup -> Reports)',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('plategrid_e2e_local_');
      final db = JsonDatabase(rootDirectory: tempDir);
      await db.init();
      final repo = AppDataRepository(
        database: db,
        deviceId: 'e2e-counter-pc',
      );

      try {
        // 1. Admin signs in via PIN & configures hosted web menu test target
        final admin = await repo.loginWithPin(username: 'admin', pin: '1234');
        expect(admin, isNotNull);
        expect(admin!.role, UserRole.admin);
        await repo.updateConfig(
          repo.state.config.copyWith(
            hostedMenuUrl: 'https://test-menu.example',
            firebaseProjectId: 'test-proj',
            cloudSyncKey: 'test-key-123',
          ),
        );

        // 2. Admin edits a menu item's availability & adds a seasonal dish -> queues pending changes
        final firstDish = repo.state.menuItems.first;
        await repo.upsertMenuItem(
          firstDish.copyWith(price: firstDish.price + 20),
        );
        expect(repo.state.config.hasPendingMenuChanges, isTrue);

        // 3. Admin pushes ALL changes to Live Web Hosting (mocked Firestore documents:commit)
        Map<String, dynamic>? pushedDocFields;
        final mockHttp = MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final writes = body['writes'] as List;
          pushedDocFields =
              ((writes[1] as Map)['update']['fields']) as Map<String, dynamic>;
          return http.Response(jsonEncode({'writeResults': [{}, {}]}), 200);
        });

        final syncService = CloudMenuSyncService(httpClient: mockHttp);
        final pushRes = await syncService.pushLiveMenu(
          config: repo.state.config,
          categories: repo.state.menuCategories,
          items: repo.state.menuItems,
          tables: repo.state.tables,
          pushedBy: admin.displayName,
        );
        await repo.markMenuSynced(
          version: pushRes.menuVersion,
          pushedAt: pushRes.pushedAt,
        );
        expect(repo.state.config.hasPendingMenuChanges, isFalse);
        expect(repo.state.config.liveMenuVersion, 1);
        expect(pushedDocFields, isNotNull);

        // 4. Table QR points to Live Hosted Web Menu URL (zero LAN IP)
        final table1 = repo.state.tables.first;
        final tableUrl = QrPdfService.buildHostedTableMenuUrl(
          baseUrl: repo.state.config.normalizedHostedMenuUrl,
          table: table1,
        );
        expect(tableUrl, startsWith('https://'));
        expect(tableUrl, endsWith('/?table=${table1.code}'));

        // 5. Guest scans table QR, builds cart on web menu, calls waiter, shows Order QR (PGO v2)
        final secondDish = repo.state.menuItems[1];
        final guestOrderQr = jsonEncode({
          't': 'PGO',
          'v': 2,
          'id': 'ORD-9012',
          'tb': table1.code,
          'n': 'Less spicy please',
          'i': [
            [firstDish.id, 2],
            [secondDish.id, 1],
          ],
        });

        // 6. Waiter signs in, scans guest Order QR, reads aloud, confirms & places KOT
        final waiter = await repo.loginWithPin(username: 'waiter', pin: '3333');
        expect(waiter, isNotNull);

        final parsed = parseCustomerOrderQrPayload(
          guestOrderQr,
          menuItems: repo.state.menuItems,
          tables: repo.state.tables,
        );
        expect(parsed, isNotNull);
        expect(parsed!.matchedTable?.id, table1.id);
        expect(parsed.items.length, 2);

        final confirmRes = await confirmScannedOrderAndCreateKot(
          repository: repo,
          currentState: repo.state,
          table: parsed.matchedTable!,
          orderRef: parsed.orderRef,
          customerNote: parsed.orderNote,
          items: parsed.items.map((e) => e.lineItem).toList(),
          actor: waiter,
        );
        expect(confirmRes.kot.kotNumber, 'KOT-0001');
        expect(confirmRes.kot.source, KotSource.customerSelfOrder);
        expect(confirmRes.table?.status, TableStatus.activeSession);

        // 7. Kitchen progresses KOT: newOrder -> preparing -> ready -> served
        await repo.updateKotStatus(confirmRes.kot.id, KotStatus.preparing);
        await repo.updateKotStatus(confirmRes.kot.id, KotStatus.ready);
        await repo.updateKotStatus(confirmRes.kot.id, KotStatus.served);
        final servedKot = repo.state.kots.firstWhere(
          (k) => k.id == confirmRes.kot.id,
        );
        expect(servedKot.areAllItemsServed, isTrue);

        // 8. Cashier settles Table 01 bill & closes session
        final cashier = await repo.loginWithPin(username: 'cashier', pin: '5555');
        expect(cashier, isNotNull);
        final billComp = BillCalculator.compute(
          items: BillCalculator.mergeKots([servedKot]),
          gstEnabled: true,
          discountType: DiscountType.none,
          paymentMode: PaymentMode.upi,
        );
        final billNo = await repo.allocateNextBillNumber();
        final bill = BillCalculator.buildBill(
          id: 'bill-e2e-1',
          billNumber: billNo,
          orderType: OrderType.table,
          computation: billComp,
          createdByUserId: cashier!.id,
          createdByName: cashier.displayName,
          sessionId: confirmRes.session.sessionId,
          tableId: table1.id,
          tableCode: table1.code,
        );
        final savedBill = await repo.createBill(bill);
        await repo.closeSession(confirmRes.session.sessionId);

        expect(savedBill.grandTotal, greaterThan(0));
        expect(
          repo.state.tables.firstWhere((t) => t.id == table1.id).status,
          TableStatus.free,
        );

        // 9. Reports calculator reflects settled revenue
        final dash = ReportsCalculator.calculateDashboardSnapshot(
          bills: repo.state.bills,
          tables: repo.state.tables,
          sessions: repo.state.sessions,
          kots: repo.state.kots,
          logs: repo.state.logs,
          expenses: repo.state.expenses,
          menuItems: repo.state.menuItems,
        );
        expect(dash.todaySettledBillsCount, 1);
        expect(dash.todayNetSales, closeTo(savedBill.grandTotal, 0.01));

        // 10. Full JSON backup & checksum-verified restore works end-to-end
        final backupJson = await db.exportFullBackupJson(reason: 'e2e_test');
        await repo.updateConfig(repo.state.config.copyWith(name: 'Temp Name'));
        final safety = await db.restoreFromBackupJson(
          backupJson,
          actorUserId: admin.id,
          actorUserName: admin.displayName,
          actorUserRole: admin.role.wireValue,
        );
        await repo.reloadFromDatabase();
        expect(await File(safety.path).exists(), isTrue);
        expect(repo.state.bills.length, 1);
        expect(repo.state.config.name, isNot('Temp Name'));
      } finally {
        await db.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    },
  );

  group('Phase 3 Widget & Bug-Fix Suite', () {
    late Directory tempDir;
    late JsonDatabase db;
    late AppDataRepository repo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('plategrid_ui_e2e_');
      db = JsonDatabase(rootDirectory: tempDir);
      await db.init();
      repo = AppDataRepository(database: db, deviceId: 'e2e-ui-term');
    });

    tearDown(() async {
      await db.close();
      for (var attempt = 0; attempt < 5; attempt++) {
        try {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
          break;
        } on PathAccessException {
          await Future<void>.delayed(const Duration(milliseconds: 80));
        }
      }
    });

    test('KotWorkflow rollback clears downstream timestamps', () {
      final t0 = DateTime.utc(2026, 12, 25, 10, 0);
      var kot = KotOrder(
        id: 'kot-rb-1',
        kotNumber: 'KOT-0010',
        status: KotStatus.newOrder,
        items: const [
          OrderLineItem(
            menuItemId: 'm1',
            name: 'Paneer Tikka',
            qty: 1,
            unitPrice: 280,
          ),
        ],
        createdByUserId: 'u-1',
        createdByName: 'Waiter',
        createdAt: t0,
        updatedAt: t0,
      );
      kot = KotWorkflow.applyStatusChange(
        kot,
        KotStatus.preparing,
        t0.add(const Duration(minutes: 2)),
        sessions: const [],
        bills: const [],
      ).kot!;
      expect(kot.preparedAt, isNotNull);

      kot = KotWorkflow.applyStatusChange(
        kot,
        KotStatus.ready,
        t0.add(const Duration(minutes: 5)),
        sessions: const [],
        bills: const [],
      ).kot!;
      expect(kot.readyAt, isNotNull);

      kot = KotWorkflow.applyStatusChange(
        kot,
        KotStatus.served,
        t0.add(const Duration(minutes: 7)),
        sessions: const [],
        bills: const [],
      ).kot!;
      expect(kot.servedAt, isNotNull);

      kot = KotWorkflow.applyStatusChange(
        kot,
        KotStatus.preparing,
        t0.add(const Duration(minutes: 8)),
        sessions: const [],
        bills: const [],
      ).kot!;
      expect(kot.servedAt, isNull);
      expect(kot.readyAt, isNull);
      expect(kot.preparedAt, isNotNull);

      kot = KotWorkflow.applyStatusChange(
        kot,
        KotStatus.newOrder,
        t0.add(const Duration(minutes: 9)),
        sessions: const [],
        bills: const [],
      ).kot!;
      expect(kot.preparedAt, isNull);
      expect(kot.readyAt, isNull);
      expect(kot.servedAt, isNull);
    });

    test('Voided bills cannot be updated or deleted in repository', () async {
      final admin = await repo.loginWithPin(username: 'admin', pin: '1234');
      expect(admin, isNotNull);
      final settled = await repo.createBill(
        BillCalculator.buildBill(
          id: 'bill-void-lock',
          billNumber: '',
          orderType: OrderType.directCounter,
          computation: BillCalculator.compute(
            items: const [
              OrderLineItem(
                menuItemId: 'm1',
                name: 'Masala Chai',
                qty: 2,
                unitPrice: 50,
              ),
            ],
          ),
          createdByUserId: admin!.id,
          createdByName: admin.displayName,
        ),
      );
      await repo.voidBill(settled.id, reason: 'Duplicate entry');
      final voidedBill = repo.state.bills.firstWhere((b) => b.id == settled.id);
      expect(voidedBill.isVoided, isTrue);

      await expectLater(
        repo.updateBill(voidedBill.copyWith(isVoided: false)),
        throwsA(
          isA<SyncMutationException>()
              .having((e) => e.statusCode, 'statusCode', 409),
        ),
      );
      await expectLater(
        repo.deleteBill(voidedBill.id),
        throwsA(
          isA<SyncMutationException>()
              .having((e) => e.statusCode, 'statusCode', 409),
        ),
      );
    });

    testWidgets(
      'BillFormDialog locks voided bills & TableOrderInspector renders 4-digit Table PIN',
      (tester) async {
        final voidedBill = BillCalculator.buildBill(
          id: 'bill-void-ui',
          billNumber: 'INV-20261225-0001',
          orderType: OrderType.directCounter,
          computation: BillCalculator.compute(
            items: const [
              OrderLineItem(
                menuItemId: 'm1',
                name: 'Masala Chai',
                qty: 2,
                unitPrice: 50,
              ),
            ],
          ),
          createdByUserId: 'usr-admin',
          createdByName: 'Owner Admin',
        ).copyWith(isVoided: true, voidReason: 'Duplicate entry');

        final vault = SecureVault(store: MemorySecureKeyValueStore());
        final container = ProviderContainer(
          overrides: [
            jsonDatabaseProvider.overrideWithValue(db),
            appDataProvider.overrideWith((_) => repo),
            cloudSyncServiceProvider.overrideWith(
              (ref) => CloudSyncService(
                repository: ref.watch(appDataProvider.notifier),
                secureVault: vault,
                httpClient: MockClient((_) async => http.Response('{}', 200)),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        tester.view.physicalSize = const Size(1280, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: Scaffold(
                body: BillFormDialog(existing: voidedBill),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Voided (Locked)'), findsOneWidget);
        final saveBtn = tester.widget<PgButton>(
          find.byKey(const ValueKey('bill_form_save_btn')),
        );
        expect(saveBtn.onPressed, isNull);

        final now = DateTime.now().toUtc();
        final t01 = db.tables.firstWhere((t) => t.code == 'T01').copyWith(
              status: TableStatus.activeSession,
              currentSessionId: 'sess-insp-1',
            );
        final snap = TableLiveSnapshot(
          table: t01,
          effectiveStatus: TableStatus.activeSession,
          session: TableSession(
            sessionId: 'sess-insp-1',
            tableId: t01.id,
            tableCode: t01.code,
            status: SessionStatus.waiterVerified,
            token: 'tok-insp',
            tablePin: '6942',
            pinVersion: 1,
            tokenVersion: 1,
            createdAt: now,
            verifiedAt: now,
            guestCount: 4,
          ),
          linkedKots: const [],
          subtotal: 0,
          tax: 0,
          total: 0,
          itemCount: 0,
          elapsed: Duration.zero,
        );
        var rotateTapped = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: PlateGridTheme.light(),
            home: Scaffold(
              body: SizedBox(
                width: 420,
                height: 760,
                child: TableOrderInspector(
                  snapshot: snap,
                  visibleSnapshots: [snap],
                  currencySymbol: '₹',
                  canManageTables: true,
                  canCloseSession: true,
                  canVerifyCustomerSession: true,
                  hasTransferTargets: true,
                  isModalSheet: false,
                  onSelectTable: (_) {},
                  onVerifyDraft: () {},
                  onAddOrder: (_) {},
                  onSeatOnly: (_) {},
                  onPrintKot: () {},
                  onPrintInterim: () {},
                  onViewKots: () {},
                  onTransferTable: () {},
                  onSettleBill: () {},
                  onViewQr: () {},
                  onFreeTable: () {},
                  onEditTable: () {},
                  onDeleteTable: () {},
                  onRotateTablePin: () => rotateTapped = true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('6942'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('inspector_rotate_pin_btn')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('inspector_rotate_pin_btn')));
        await tester.pumpAndSettle();
        expect(rotateTapped, isTrue);
      },
    );

    testWidgets(
      'CloudHubScreen displays Reconciliation Needed banner and clears conflict on Dismiss',
      (tester) async {
        await tester.runAsync(() async {
          await db.enqueueOutbox(
            idempotencyKey: 'conflict-idem-1',
            entity: 'bill',
            op: 'create',
            payload: const {'id': 'b1'},
          );
          await db.markOutboxConflict(
            'conflict-idem-1',
            'Table T02 already settled in cloud',
          );
          await repo.refreshOutboxAndConflicts();
        });
        expect(repo.state.reconciliationConflicts, hasLength(1));

        final vault = SecureVault(store: MemorySecureKeyValueStore());
        final container = ProviderContainer(
          overrides: [
            jsonDatabaseProvider.overrideWithValue(db),
            appDataProvider.overrideWith((_) => repo),
            cloudSyncServiceProvider.overrideWith(
              (ref) => CloudSyncService(
                repository: ref.watch(appDataProvider.notifier),
                secureVault: vault,
                httpClient: MockClient((_) async => http.Response('{}', 200)),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        tester.view.physicalSize = const Size(1280, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: const CloudHubScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.textContaining('Reconciliation Needed'),
          findsAtLeastNWidgets(1),
        );
        expect(
          find.textContaining('Table T02 already settled in cloud'),
          findsAtLeastNWidgets(1),
        );
        await tester.tap(find.text('Acknowledge'));
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          if (repo.state.reconciliationConflicts.isEmpty) break;
        }
        await tester.pump(const Duration(milliseconds: 50));
        expect(repo.state.reconciliationConflicts, isEmpty);
      },
    );

    testWidgets(
      'PlateGridApp resets inactivity auto-lock timer on HardwareKeyboard events',
      (tester) async {
        final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
        repo.setCurrentUser(admin);

        final vault = SecureVault(store: MemorySecureKeyValueStore());
        final container = ProviderContainer(
          overrides: [
            jsonDatabaseProvider.overrideWithValue(db),
            appDataProvider.overrideWith((_) => repo),
            cloudSyncServiceProvider.overrideWith(
              (ref) => CloudSyncService(
                repository: ref.watch(appDataProvider.notifier),
                secureVault: vault,
                httpClient: MockClient((_) async => http.Response('{}', 200)),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        tester.view.physicalSize = const Size(1280, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const PlateGridApp(
              idleLockTimeout: Duration(milliseconds: 220),
            ),
          ),
        );
        await tester.pump();

        expect(repo.state.isAuthenticated, isTrue);
        await tester.pump(const Duration(milliseconds: 120));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
        await tester.pump(const Duration(milliseconds: 120));
        expect(
          repo.state.isAuthenticated,
          isTrue,
          reason: 'Keyboard activity must keep the inactivity timer reset',
        );

        await tester.pump(const Duration(milliseconds: 260));
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          if (!repo.state.isAuthenticated) break;
        }
        expect(repo.state.isAuthenticated, isFalse);

        // Let lockSession's trailing audit log write settle before tearDown closes DB
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => db.runExclusive(() async {}),
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );
  });
}
