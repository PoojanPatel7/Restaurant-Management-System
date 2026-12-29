import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/features/billing/billing.dart';
import 'package:plategrid_local/features/customer_qr/customer_qr.dart';
import 'package:plategrid_local/features/reports/reports.dart';
import 'package:plategrid_local/features/tables/tables.dart';
import 'package:plategrid_local/features/web_menu_backups/web_menu_backups.dart';

void main() {
  test(
    'Full PlateGrid Local end-to-end lifecycle (Live Web Menu Push, Customer Order QR -> Waiter Confirm -> KOT -> KDS -> Settlement -> Backup -> Reports)',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('plategrid_e2e_');
      final db = JsonDatabase(rootDirectory: tempDir);
      await db.init();

      final repo = AppDataRepository(
        database: db,
        deviceId: 'e2e-counter-pc',
      );

      try {
        // 1. Admin signs in via PIN
        final admin = await repo.loginWithPin(username: 'admin', pin: '1234');
        expect(admin, isNotNull);
        expect(admin!.role, UserRole.admin);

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
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    },
  );
}
