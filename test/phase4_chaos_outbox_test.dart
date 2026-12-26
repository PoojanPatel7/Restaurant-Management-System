import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/storage/secure_vault.dart';
import 'package:plategrid_local/core/utils/utils.dart';
import 'package:plategrid_local/features/billing/billing.dart';
import 'package:plategrid_local/features/cloud_sync/cloud_sync.dart';
import 'package:plategrid_local/features/reports/reports.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _SilentWsSink extends Fake implements WebSocketSink {
  _SilentWsSink(this._channel);
  final _SilentWsChannel _channel;

  @override
  void add(dynamic data) {}

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    _channel._closed = true;
    await _channel._incoming.close();
  }

  @override
  Future<void> get done => _channel._incoming.done;
}

class _SilentWsChannel extends Fake implements WebSocketChannel {
  final StreamController<dynamic> _incoming =
      StreamController<dynamic>.broadcast();
  bool _closed = false;

  @override
  Stream<dynamic> get stream => _incoming.stream;

  @override
  WebSocketSink get sink => _SilentWsSink(this);

  @override
  int? get closeCode => _closed ? 1000 : null;

  @override
  String? get closeReason => null;

  @override
  String? get protocol => null;

  @override
  Future<void> get ready => Future.value();
}

void main() {
  test(
    'Phase 4 Counter PC Chaos Drill: Mid-Bill Outage -> 5 OFF- Bills + 1 Held Bill -> App Restart -> Reconnect Drain -> Zero Duplicates & Exact P&L/GST Match',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final tempDir = await Directory.systemTemp.createTemp('plategrid_p4_chaos_');
      var db = JsonDatabase(rootDirectory: tempDir);
      await db.init();

      final vault = SecureVault(store: MemorySecureKeyValueStore());
      var networkUp = true;
      var outboxCalls = 0;
      var billPostAttemptsDuringOutage = 0;
      final serverBillsByIdem = <String, Map<String, dynamic>>{};
      final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
      final menuItem = db.menuItems.first;

      http.Response jsonRes(Object? body, [int status = 200]) =>
          http.Response.bytes(
            utf8.encode(jsonEncode(body)),
            status,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );

      final mockHttp = MockClient((req) async {
        final path = req.url.path;
        final method = req.method.toUpperCase();

        if (!networkUp) {
          if (method == 'POST' && path == '/api/v1/bills') {
            billPostAttemptsDuringOutage++;
          }
          throw const SocketException('Simulated ISP fiber outage');
        }

        if (method == 'POST' && path == '/api/v1/pair') {
          return jsonRes({
            'restaurant_id': 'rest-chaos-1',
            'slug': 'chaos-bistro',
            'name': 'Chaos Bistro',
            'device_id': 'counter-chaos-1',
            'restaurant': db.config
                .copyWith(
                  restaurantId: 'rest-chaos-1',
                  slug: 'chaos-bistro',
                  name: 'Chaos Bistro',
                  publicOrderBaseUrl: 'https://order.plategrid.in',
                )
                .toJson(),
            'staff_directory': [admin.toPublicJson()],
          });
        }

        if (method == 'POST' && path == '/api/v1/auth/pin') {
          return jsonRes({
            'access_token': 'acc-chaos-1',
            'refresh_token': 'ref-chaos-1',
            'expires_at':
                DateTime.now().toUtc().add(const Duration(minutes: 15)).toIso8601String(),
            'user': admin.toPublicJson(),
          });
        }

        if (method == 'GET' && path == '/api/v1/sync/bootstrap') {
          return jsonRes({
            'latest_event_seq': 10,
            ...db.exportCollectionsMap(),
            'connectedDevices': const [],
          });
        }

        if (method == 'POST' && path == '/api/v1/sync/outbox') {
          outboxCalls++;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final items = (body['items'] as List).cast<Map<String, dynamic>>();
          final results = <Map<String, dynamic>>[];
          for (final item in items) {
            final idem = item['idempotency_key'] as String;
            if (serverBillsByIdem.containsKey(idem)) {
              results.add({
                'idempotency_key': idem,
                'status': 'duplicate',
                'bill_number': serverBillsByIdem[idem]!['bill_number'],
              });
            } else {
              final payload = item['payload'] as Map<String, dynamic>;
              serverBillsByIdem[idem] = payload;
              results.add({
                'idempotency_key': idem,
                'status': 'synced',
                'bill_number': payload['bill_number'],
              });
            }
          }
          return jsonRes({'results': results});
        }

        if (method == 'POST' && path == '/api/v1/auth/logout') {
          return jsonRes({});
        }

        return jsonRes({});
      });

      try {
        // 1. Online pair + sign in + bootstrap
        var repo = AppDataRepository(database: db, deviceId: 'counter-chaos-1');
        var sync = CloudSyncService(
          repository: repo,
          secureVault: vault,
          httpClient: mockHttp,
          wsConnector: (_, {required accessToken}) async => _SilentWsChannel(),
        );
        await sync.initialize();
        await sync.pairTerminal(
          cloudApiBaseUrl: 'https://api.plategrid.in',
          pairingCode: 'CHAOS-01',
          deviceName: 'Counter PC',
        );
        await sync.signIn(username: 'admin', pin: '1234');
        expect(repo.snapshot.cloudStatus.isOnline, isTrue);
        expect(repo.snapshot.cloudStatus.mode, AppMode.cloudOnline);

        // 2. Simulate sudden broadband outage mid-bill -> AppDataRepository automatically
        //    falls back to offlineCounter and mints OFF-YYYYMMDD-NNNN + enqueues outbox.
        networkUp = false;

        // Park 1 Held Bill while offline
        final held1 = HeldDirectBillsNotifier(database: db);
        await held1.reload();
        await held1.holdBill(
          HeldDirectBill(
            id: 'held-chaos-1',
            createdAt: DateTime.utc(2026, 12, 26, 9, 0),
            channel: DirectBillOrderChannel.takeaway,
            items: [
              OrderLineItem(
                menuItemId: menuItem.id,
                name: menuItem.name,
                qty: 1,
                unitPrice: menuItem.price,
                gstPercent: menuItem.gstPercent,
              ),
            ],
            customerName: 'Offline Guest',
          ),
        );
        held1.dispose();

        // Create 5 sequential OFF-YYYYMMDD-NNNN bills offline
        final createdOfflineBills = <BillModel>[];
        for (var i = 1; i <= 5; i++) {
          final calc = BillCalculator.compute(
            items: [
              OrderLineItem(
                menuItemId: menuItem.id,
                name: menuItem.name,
                qty: i,
                unitPrice: menuItem.price,
                gstPercent: menuItem.gstPercent,
              ),
            ],
            gstEnabled: true,
            paymentMode: i.isEven ? PaymentMode.upi : PaymentMode.cash,
          );
          final bill = BillCalculator.buildBill(
            id: 'bill-chaos-$i',
            billNumber: '',
            orderType: i.isEven ? OrderType.takeaway : OrderType.directCounter,
            computation: calc,
            createdByUserId: admin.id,
            createdByName: admin.displayName,
          ).copyWith(idempotencyKey: 'idem-chaos-$i');

          final saved = await repo.createBill(bill);
          expect(saved.isOfflineSeries, isTrue);
          expect(saved.billNumber, endsWith('000$i'));
          createdOfflineBills.add(saved);
        }

        expect(billPostAttemptsDuringOutage, 1);
        expect(repo.snapshot.cloudStatus.mode, AppMode.offlineCounter);
        expect(await db.countPendingOutbox(), 5);
        expect(repo.snapshot.reconciliationConflicts, isEmpty);

        // 3. Simulate Counter PC power loss / full app restart while still offline
        await sync.dispose();
        repo.dispose();
        await db.close();

        db = JsonDatabase(rootDirectory: tempDir);
        await db.init();
        expect(await db.countPendingOutbox(), 5);

        // Verify Held Bill survived Counter PC restart in encrypted SQLite
        final heldAfterRestart = HeldDirectBillsNotifier(database: db);
        await heldAfterRestart.reload();
        expect(heldAfterRestart.state, hasLength(1));
        expect(heldAfterRestart.state.first.id, 'held-chaos-1');
        expect(heldAfterRestart.state.first.customerName, 'Offline Guest');
        heldAfterRestart.dispose();

        // 4. Internet restores -> reconnect CloudSyncService -> drain FIFO outbox + verify zero duplicates
        networkUp = true;
        repo = AppDataRepository(database: db, deviceId: 'counter-chaos-1');
        sync = CloudSyncService(
          repository: repo,
          secureVault: vault,
          httpClient: mockHttp,
          wsConnector: (_, {required accessToken}) async => _SilentWsChannel(),
        );
        await sync.initialize();
        await sync.signIn(username: 'admin', pin: '1234');
        await sync.drainOutbox();

        expect(outboxCalls, greaterThanOrEqualTo(1));
        final drainCallsBeforeRetry = outboxCalls;
        expect(await db.countPendingOutbox(), 0);
        expect(repo.snapshot.reconciliationConflicts, isEmpty);
        expect(serverBillsByIdem.length, 5);

        // Re-running drainOutbox makes 0 redundant HTTP calls and keeps exact 5 bills
        await sync.drainOutbox();
        expect(outboxCalls, drainCallsBeforeRetry);
        expect(repo.snapshot.bills.length, 5);

        // 5. Verify exact P&L & CA GST CSV match against the 5 offline bills
        final summary = ReportsCalculator.calculate(
          bills: repo.snapshot.bills,
          now: DateTime.now(),
        );
        final expectedTotal = PgFormatters.roundMoney(
          createdOfflineBills.fold<double>(0, (s, b) => s + b.grandTotal),
        );
        final expectedTax = PgFormatters.roundMoney(
          createdOfflineBills.fold<double>(0, (s, b) => s + b.totalTax),
        );
        expect(summary.activeBillCount, 5);
        expect(summary.netSales, closeTo(expectedTotal, 0.01));
        expect(summary.totalTax, closeTo(expectedTax, 0.01));

        final caCsv = ReportsCalculator.buildGstCaCsv(
          summary,
          config: repo.snapshot.config,
        );
        for (final b in createdOfflineBills) {
          expect(caCsv, contains(b.billNumber));
        }

        await sync.dispose();
        repo.dispose();
      } finally {
        await db.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    },
  );
}
