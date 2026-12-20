import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/utils/utils.dart';
import 'package:plategrid_local/features/accounts/accounts.dart';
import 'package:plategrid_local/features/billing/billing.dart';
import 'package:plategrid_local/features/customer_qr/customer_qr.dart';
import 'package:plategrid_local/features/lan_server/lan_server.dart';
import 'package:plategrid_local/features/reports/reports.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

void main() {
  test(
    'Full PlateGrid Local end-to-end hardened restaurant lifecycle (LAN, Signed QR, Token Rotation, KDS, Billing, RBAC, Logs, Backup, Reports)',
    () async {
      HttpOverrides.global = null;
      final tempDir = await Directory.systemTemp.createTemp('plategrid_e2e_');
      final db = JsonDatabase(rootDirectory: tempDir);
      await db.init();

      final registry = CustomerWebAppRegistry();
      CustomerWebAppBundle.register(registry);

      final repo = AppDataRepository(
        database: db,
        deviceId: 'e2e-host-terminal',
        customerWebRegistry: registry,
      );

      final server = LanHostServer(
        database: db,
        repository: repo,
        customerWebRegistry: registry,
        hostDeviceId: 'e2e-host-terminal',
      );
      repo.registerLanSyncDelegate(server);

      WebSocketChannel? staffWsChannel;
      StreamSubscription<dynamic>? staffWsSub;
      final staffWsEvents = <WsEvent>[];

      WebSocketChannel? custWsChannel;
      StreamSubscription<dynamic>? custWsSub;
      final custWsEvents = <WsEvent>[];

      final client = http.Client();

      Future<void> waitForEvent(
        List<WsEvent> sink,
        bool Function(WsEvent e) predicate, {
        String label = 'WS',
        Duration timeout = const Duration(seconds: 5),
      }) async {
        final deadline = DateTime.now().add(timeout);
        while (DateTime.now().isBefore(deadline)) {
          if (sink.any(predicate)) return;
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        fail(
          'Timed out waiting for $label event. Received: ${sink.map((e) => e.type).toList()}',
        );
      }

      try {
        // 1. Start LAN server on ephemeral port 0
        final status = await server.start(
          port: 0,
          bindAddress: '127.0.0.1',
          advertisedIp: '127.0.0.1',
          wifiSsid: 'PlateGrid_E2E_LAN',
        );
        expect(status.isOnline, isTrue);
        final baseUrl = 'http://127.0.0.1:${status.port}';

        // Minimal unauthenticated health check (zero LAN IP / SSID leak)
        final pubHealthRes = await client.get(
          Uri.parse('$baseUrl/api/v1/health'),
        );
        expect(pubHealthRes.statusCode, 200);
        final pubHealthJson =
            jsonDecode(pubHealthRes.body) as Map<String, dynamic>;
        expect(pubHealthJson['ok'], isTrue);
        expect(pubHealthJson['authRequired'], isTrue);
        expect(pubHealthJson.containsKey('lanIp'), isFalse);
        expect(pubHealthJson.containsKey('ssid'), isFalse);

        // Staff PIN authentication via REST -> Bearer tokens
        Future<String> loginBearer(String username, String pin) async {
          final res = await client.post(
            Uri.parse('$baseUrl/api/v1/auth/pin'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'username': username, 'pin': pin}),
          );
          expect(res.statusCode, 200, reason: 'Auth failed for $username');
          final map = jsonDecode(res.body) as Map<String, dynamic>;
          final tok = map['token'] as String?;
          expect(tok, isNotNull);
          expect(tok, isNotEmpty);
          return tok!;
        }

        final adminBearer = await loginBearer('admin', '1234');
        final kitchenBearer = await loginBearer('kitchen', '4444');

        // Authenticated health returns full telemetry
        final authHealthRes = await client.get(
          Uri.parse('$baseUrl/api/v1/health'),
          headers: {'Authorization': 'Bearer $adminBearer'},
        );
        expect(authHealthRes.statusCode, 200);
        final authHealthJson =
            jsonDecode(authHealthRes.body) as Map<String, dynamic>;
        expect(authHealthJson['lanIp'], '127.0.0.1');
        expect(authHealthJson['ssid'], 'PlateGrid_E2E_LAN');

        // Unsigned table URL is rejected (403); signed table URL succeeds (200)
        final unsignedPageRes = await client.get(
          Uri.parse('$baseUrl/order/T01'),
        );
        expect(unsignedPageRes.statusCode, 403);

        final t01 = db.tables.firstWhere((t) => t.code == 'T01');
        final signedOrderUrl = LanNetworkUtils.buildSignedTableOrderUrl(
          host: '127.0.0.1',
          port: status.port,
          table: t01,
          config: db.config,
        );
        final signedUri = Uri.parse(signedOrderUrl);
        final tableSig = signedUri.queryParameters['sig'] ?? '';
        expect(tableSig, isNotEmpty);

        final orderPageRes = await client.get(signedUri);
        expect(orderPageRes.statusCode, 200);
        expect(orderPageRes.headers['referrer-policy'], 'no-referrer');
        expect(orderPageRes.headers['set-cookie'], contains('pg_tbl_sig='));
        expect(orderPageRes.headers['set-cookie'], contains('HttpOnly'));
        expect(orderPageRes.headers['set-cookie'], contains('SameSite=Strict'));
        expect(orderPageRes.body, contains('PlateGrid'));
        expect(
          orderPageRes.body,
          contains('<meta name="referrer" content="no-referrer">'),
        );
        expect(orderPageRes.body, contains('history.replaceState'));
        expect(orderPageRes.body, contains('/order/assets/qr.js'));
        expect(orderPageRes.body, isNot(contains('127.0.0.1')));
        expect(orderPageRes.body, isNot(contains('fonts.googleapis.com')));
        expect(orderPageRes.body, isNot(contains('unpkg.com')));
        expect(orderPageRes.body, isNot(contains('jsdelivr')));
        expect(orderPageRes.body, isNot(contains('cdnjs')));

        final qrJsRes = await client.get(
          Uri.parse('$baseUrl/order/assets/qr.js'),
        );
        expect(qrJsRes.statusCode, 200);
        expect(qrJsRes.body, contains('PlateGridQR'));

        // Connect authenticated Staff WebSocket (Kitchen Bearer token)
        staffWsChannel = WebSocketChannel.connect(
          Uri.parse('ws://127.0.0.1:${status.port}/ws'),
        );
        await staffWsChannel.ready;
        staffWsSub = staffWsChannel.stream.listen((raw) {
          final map = CsvJsonUtils.tryDecodeMap(raw.toString());
          if (map != null && map['type'] != null) {
            staffWsEvents.add(WsEvent.fromJson(map));
          }
        });
        staffWsChannel.sink.add(
          jsonEncode({
            'type': 'REGISTER',
            'deviceId': 'e2e-kds-listener',
            'name': 'E2E KDS',
            'role': 'kitchen',
            'token': kitchenBearer,
          }),
        );
        await waitForEvent(
          staffWsEvents,
          (e) => e.type == 'REGISTERED',
          label: 'staff WS REGISTER',
        );

        // Connect scoped Customer WebSocket (signed tableSig + clientFp)
        const customerFp = 'e2e_customer_device_fp_0123456789';
        custWsChannel = WebSocketChannel.connect(
          Uri.parse('ws://127.0.0.1:${status.port}/ws'),
        );
        await custWsChannel.ready;
        custWsSub = custWsChannel.stream.listen((raw) {
          final map = CsvJsonUtils.tryDecodeMap(raw.toString());
          if (map != null && map['type'] != null) {
            custWsEvents.add(WsEvent.fromJson(map));
          }
        });
        custWsChannel.sink.add(
          jsonEncode({
            'type': 'REGISTER',
            'role': 'customer',
            'tableId': t01.id,
            'tableSig': tableSig,
            'clientFp': customerFp,
          }),
        );
        await waitForEvent(
          custWsEvents,
          (e) => e.type == 'REGISTERED',
          label: 'customer WS REGISTER',
        );

        // Authenticate Admin locally on Host terminal
        final admin = await repo.loginWithPin(username: 'admin', pin: '1234');
        expect(admin, isNotNull);
        final waiter = db.accounts.firstWhere((a) => a.role == UserRole.waiter);

        // Pick two seeded menu items
        final item1 = db.menuItems.first;
        final item2 = db.menuItems[1];

        // 2. Customer QR Draft Cart (signed X-Table-Sig + X-Client-Fp)
        final draftRes = await client.post(
          Uri.parse('$baseUrl/api/v1/public/session/draft'),
          headers: {
            'Content-Type': 'application/json',
            'X-Table-Sig': tableSig,
            'X-Client-Fp': customerFp,
          },
          body: jsonEncode({
            'tableId': 'T01',
            'items': [
              {
                'menuItemId': item1.id,
                'name': item1.name,
                'qty': 2,
                'unitPrice': 0.01, // Host must enforce authoritative menu price!
              },
            ],
            'customerNote': 'Less spicy',
          }),
        );
        expect(draftRes.statusCode, 201);
        final draftBody = jsonDecode(draftRes.body) as Map<String, dynamic>;
        final sessionId = draftBody['sessionId'] as String;
        final draftToken = draftBody['token'] as String;
        final qrPayload = draftBody['qrPayload'] as String;
        expect(draftBody['status'], SessionStatus.draftQr.wireValue);
        expect((draftBody['subtotal'] as num).toDouble(), item1.price * 2);

        final parsedQr = parseCartQrPayload(qrPayload);
        expect(parsedQr, isNotNull);
        expect(parsedQr!.sessionId, sessionId);
        expect(parsedQr.tableId, 'tbl-t01');

        final t1AfterDraft =
            repo.state.tables.firstWhere((t) => t.code == 'T01');
        expect(t1AfterDraft.status, TableStatus.draftCart);
        await waitForEvent(
          staffWsEvents,
          (e) => e.type == WsEventType.sessionDraftReady,
          label: 'staff SESSION_DRAFT_READY',
        );

        // Customer WS binds to draft session so it receives live SESSION_VERIFIED & KOT updates
        custWsChannel.sink.add(
          jsonEncode({
            'type': 'REGISTER',
            'role': 'customer',
            'tableId': t01.id,
            'tableSig': tableSig,
            'sessionId': sessionId,
            'sessionToken': draftToken,
            'clientFp': customerFp,
          }),
        );
        await waitForEvent(
          custWsEvents,
          (e) => e.type == 'REGISTERED' && e.payload['sessionId'] == sessionId ||
              (e.type == 'REGISTERED' && custWsEvents.where((x) => x.type == 'REGISTERED').length >= 2),
          label: 'customer WS session re-REGISTER',
        );

        // 3. Reject Self-Order Before Verify -> 409 Conflict
        final preVerifyRes = await client.post(
          Uri.parse('$baseUrl/api/v1/public/session/$sessionId/self-order'),
          headers: {
            'Content-Type': 'application/json',
            'X-Session-Token': draftToken,
            'X-Client-Fp': customerFp,
          },
          body: jsonEncode({
            'items': [
              {'menuItemId': item2.id, 'qty': 1},
            ],
          }),
        );
        expect(preVerifyRes.statusCode, 409);

        // 4. Waiter Scan & Confirm -> waiterVerified + KOT #1 + activeSession + token rotation
        final draftSession = repo.state.sessions.firstWhere(
          (s) => s.sessionId == sessionId,
        );
        final verifyResult = await CustomerQrService.verifySessionAndCreateKot(
          repository: repo,
          sessionId: sessionId,
          items: draftSession.draftItems,
          customerNote: draftSession.customerNote,
          suppliedToken: draftToken,
          expectedTableId: t01.id,
          actor: waiter,
          lanStatus: repo.state.lanStatus,
        );
        expect(verifyResult.session.status, SessionStatus.waiterVerified);
        expect(verifyResult.table?.status, TableStatus.activeSession);
        expect(verifyResult.kot.kotNumber, startsWith('KOT-'));
        expect(verifyResult.session.token, isNot(equals(draftToken)));
        final kot1Id = verifyResult.kot.id;

        await waitForEvent(
          staffWsEvents,
          (e) => e.type == WsEventType.sessionVerified,
          label: 'staff SESSION_VERIFIED',
        );
        await waitForEvent(
          staffWsEvents,
          (e) => e.type == WsEventType.kotCreated,
          label: 'staff KOT_CREATED',
        );
        await waitForEvent(
          custWsEvents,
          (e) => e.type == WsEventType.sessionVerified,
          label: 'customer SESSION_VERIFIED',
        );

        // Customer phone claims rotatedToken once via GET /api/v1/public/session/<id>
        final staleSelfOrderRes = await client.post(
          Uri.parse('$baseUrl/api/v1/public/session/$sessionId/self-order'),
          headers: {
            'Content-Type': 'application/json',
            'X-Session-Token': draftToken,
            'X-Client-Fp': customerFp,
          },
          body: jsonEncode({
            'items': [
              {'menuItemId': item2.id, 'qty': 1},
            ],
          }),
        );
        expect(staleSelfOrderRes.statusCode, 403);
        expect(
          (jsonDecode(staleSelfOrderRes.body) as Map)['tokenRotated'],
          isTrue,
        );

        final claimRes = await client.get(
          Uri.parse('$baseUrl/api/v1/public/session/$sessionId'),
          headers: {
            'X-Session-Token': draftToken,
            'X-Client-Fp': customerFp,
          },
        );
        expect(claimRes.statusCode, 200);
        final rotatedToken =
            (jsonDecode(claimRes.body) as Map)['rotatedToken'] as String?;
        expect(rotatedToken, isNotNull);
        expect(rotatedToken, isNotEmpty);
        expect(rotatedToken, isNot(equals(draftToken)));

        // 5. Kitchen KDS Ready: newOrder -> preparing -> ready
        await repo.updateKotStatus(kot1Id, KotStatus.preparing);
        await repo.updateKotStatus(kot1Id, KotStatus.ready);
        await waitForEvent(
          staffWsEvents,
          (e) =>
              e.type == WsEventType.kotUpdated &&
              e.payload['status'] == KotStatus.ready.wireValue,
          label: 'staff KOT_UPDATED ready',
        );
        await waitForEvent(
          custWsEvents,
          (e) =>
              e.type == WsEventType.kotUpdated &&
              e.payload['status'] == KotStatus.ready.wireValue,
          label: 'customer KOT_UPDATED ready',
        );

        // 6. Customer Self-Order Add-On -> HTTP 201, KOT #2 (customerSelfOrder)
        final addOnRes = await client.post(
          Uri.parse('$baseUrl/api/v1/public/session/$sessionId/self-order'),
          headers: {
            'Content-Type': 'application/json',
            'X-Session-Token': rotatedToken!,
            'X-Client-Fp': customerFp,
          },
          body: jsonEncode({
            'items': [
              {'menuItemId': item2.id, 'qty': 1},
            ],
            'note': 'Extra hot',
          }),
        );
        expect(addOnRes.statusCode, 201);
        final addOnBody = jsonDecode(addOnRes.body) as Map<String, dynamic>;
        final kot2Map = addOnBody['kot'] as Map<String, dynamic>;
        expect(kot2Map['source'], KotSource.customerSelfOrder.wireValue);

        final sessionAfterAddOn = repo.state.sessions.firstWhere(
          (s) => s.sessionId == sessionId,
        );
        expect(sessionAfterAddOn.kotIds.length, 2);

        // 7. Table Bill Settlement & Auto-Free Table
        final sessionKots = repo.state.kots
            .where((k) => k.sessionId == sessionId)
            .toList();
        expect(sessionKots.length, 2);
        final mergedItems = BillCalculator.mergeKots(sessionKots);
        final tableComp = BillCalculator.compute(
          items: mergedItems,
          gstEnabled: true,
          discountType: DiscountType.none,
          paymentMode: PaymentMode.upi,
        );
        final tableBillNo = await repo.allocateNextBillNumber();
        final tableBill = BillCalculator.buildBill(
          id: 'bill-table-1',
          billNumber: tableBillNo,
          orderType: OrderType.table,
          computation: tableComp,
          createdByUserId: admin!.id,
          createdByName: admin.displayName,
          sessionId: sessionId,
          tableId: 'tbl-t01',
          tableCode: 'T01',
        );
        await repo.createBill(tableBill);
        await repo.logEvent(
          category: AuditCategory.billing,
          action: 'BILL_CREATED',
          message: 'Settled table T01 bill ${tableBill.billNumber}.',
          user: admin,
        );

        final closeRes = await CustomerQrService.closeCustomerSession(
          repository: repo,
          sessionId: sessionId,
          actor: admin,
          reason: 'Settled via ${tableBill.billNumber}',
          lanStatus: repo.state.lanStatus,
        );
        expect(closeRes.session.status, SessionStatus.closed);
        expect(closeRes.session.token, startsWith('REVOKED_'));
        expect(closeRes.table?.status, TableStatus.free);
        expect(closeRes.table?.currentSessionId, isNull);

        await waitForEvent(
          custWsEvents,
          (e) => e.type == WsEventType.sessionClosed,
          label: 'customer SESSION_CLOSED',
        );
        // Customer WS must NEVER have received BILL_CREATED or LOG_ADDED
        expect(
          custWsEvents.any((e) => e.type == WsEventType.billCreated),
          isFalse,
        );
        expect(
          custWsEvents.any((e) => e.type == WsEventType.logAdded),
          isFalse,
        );

        // Post-close self-order rejected with 403
        final postCloseRes = await client.post(
          Uri.parse('$baseUrl/api/v1/public/session/$sessionId/self-order'),
          headers: {
            'Content-Type': 'application/json',
            'X-Session-Token': rotatedToken,
            'X-Client-Fp': customerFp,
          },
          body: jsonEncode({
            'items': [
              {'menuItemId': item1.id, 'qty': 1},
            ],
          }),
        );
        expect(postCloseRes.statusCode, 403);

        // 8. Direct Bills: With GST (% within cap) + Without GST (₹ Flat) + PDF bytes
        final cashierLine = OrderLineItem(
          menuItemId: item1.id,
          name: item1.name,
          qty: 2,
          unitPrice: item1.price,
          gstPercent: item1.gstPercent,
        );
        // Verify maxDiscountPercent clamping (requests 50%, capped at 10%)
        final directGstComp = BillCalculator.compute(
          items: [cashierLine],
          gstEnabled: true,
          discountType: DiscountType.percent,
          discountValue: 50,
          canApplyDiscount: true,
          maxDiscountPercent: 10,
          paymentMode: PaymentMode.cash,
          cashReceived: 1000,
        );
        expect(directGstComp.wasDiscountClamped, isTrue);
        expect(directGstComp.effectiveDiscountValue, 10);

        final directGstBill = BillCalculator.buildBill(
          id: 'bill-direct-gst',
          billNumber: await repo.allocateNextBillNumber(),
          orderType: OrderType.directCounter,
          computation: directGstComp,
          createdByUserId: admin.id,
          createdByName: admin.displayName,
        );
        await repo.createBill(directGstBill);

        final directNonGstComp = BillCalculator.compute(
          items: [cashierLine],
          gstEnabled: false,
          discountType: DiscountType.flatInr,
          discountValue: 20,
          canApplyDiscount: true,
          maxDiscountPercent: 100,
          paymentMode: PaymentMode.split,
          splitCash: 100,
          splitUpi: (cashierLine.lineSubtotal - 20) - 100,
        );
        expect(directNonGstComp.totalTax, 0);
        final directNonGstBill = BillCalculator.buildBill(
          id: 'bill-direct-nongst',
          billNumber: await repo.allocateNextBillNumber(),
          orderType: OrderType.takeaway,
          computation: directNonGstComp,
          createdByUserId: admin.id,
          createdByName: admin.displayName,
        );
        await repo.createBill(directNonGstBill);

        for (final size in PrinterPaperSize.values) {
          final pdfBytes = await BillPrinterService.buildReceiptPdf(
            directGstBill,
            repo.state.config,
            paperSize: size,
          );
          expect(utf8.decode(pdfBytes.take(5).toList()), '%PDF-');
        }

        // 9. Admin Account CRUD + PIN Reset + Last Active Admin Guard
        expect(isLastActiveAdmin(repo.state.accounts, admin), isTrue);

        final pinSalt = SecurityUtils.generateSalt();
        final pwdSalt = SecurityUtils.generateSalt();
        final staff = UserAccount(
          id: 'u-e2e-cashier',
          username: 'riya',
          displayName: 'Riya Counter',
          role: UserRole.cashier,
          permissions: UserPermissions.defaultsForRole(UserRole.cashier)
              .copyWith(canApplyDiscount: true, maxDiscountPercent: 15),
          pinSalt: pinSalt,
          pinHash: SecurityUtils.hashSecret('7788', pinSalt),
          passwordSalt: pwdSalt,
          passwordHash: SecurityUtils.hashSecret('riya@2026', pwdSalt),
          isActive: true,
          createdAt: DateTime.now().toUtc(),
          updatedAt: DateTime.now().toUtc(),
        );
        await repo.upsertAccount(staff);
        await repo.logEvent(
          category: AuditCategory.accounts,
          action: 'ACCOUNT_CREATED',
          message: 'Created cashier account riya.',
          user: admin,
        );

        // Reset PIN -> 9900
        final newSalt = SecurityUtils.generateSalt();
        await repo.upsertAccount(
          staff.copyWith(
            pinSalt: newSalt,
            pinHash: SecurityUtils.hashSecret('9900', newSalt),
          ),
        );
        expect(
          await repo.loginWithPin(username: 'riya', pin: '7788'),
          isNull,
        );
        final riyaLoggedIn = await repo.loginWithPin(
          username: 'riya',
          pin: '9900',
        );
        expect(riyaLoggedIn?.id, staff.id);
        expect(riyaLoggedIn?.permissions.maxDiscountPercent, 15);
        await repo.loginWithPin(username: 'admin', pin: '1234');

        // Last-admin HTTP DELETE guard -> 409 Conflict (with Admin Bearer token)
        final delAdminRes = await client.delete(
          Uri.parse('$baseUrl/api/v1/accounts/${admin.id}'),
          headers: {'Authorization': 'Bearer $adminBearer'},
        );
        expect(delAdminRes.statusCode, 409);

        // Add daily expense (for P&L + backup restore test)
        final exp = ExpenseItem(
          id: 'exp-e2e-1',
          title: 'Gas Cylinder',
          category: 'Utilities',
          amount: 100,
          paymentMode: PaymentMode.cash,
          date: DateTime.now().toUtc(),
          createdByUserId: admin.id,
          createdByName: admin.displayName,
          createdAt: DateTime.now().toUtc(),
        );
        await repo.upsertExpense(exp);

        // 10. Audit Logs Verification
        final logDisk = await File(
          '${tempDir.path}${Platform.pathSeparator}logs.json',
        ).readAsString();
        expect(logDisk, isNot(contains('pinHash')));
        expect(logDisk, isNot(contains('passwordHash')));
        expect(logDisk, isNot(contains(db.config.qrSigningSecret)));
        final diskLogs = (jsonDecode(logDisk) as List)
            .whereType<Map>()
            .map((m) => AuditLog.fromJson(Map<String, dynamic>.from(m)))
            .toList();
        final actions = diskLogs.map((l) => l.action).toSet();
        expect(actions, contains('LOGIN_PIN'));
        expect(actions, contains('SESSION_DRAFT_CREATED'));
        expect(actions, contains('SESSION_VERIFIED'));
        expect(actions, contains('SESSION_CLOSED'));
        expect(actions, contains('CUSTOMER_SELF_ORDER'));
        expect(actions, contains('BILL_CREATED'));
        expect(actions, contains('ACCOUNT_CREATED'));

        // 11. Full .json Backup & Restore (incl. HMAC passphrase tamper rejection + safety snapshot)
        final expectedBillCount = repo.state.bills.length;
        final expectedMenuCount = repo.state.menuItems.length;
        final validBackupJson = await repo.database.exportFullBackupJson(
          reason: 'e2e',
          passphrase: 'plategrid-e2e-passphrase',
        );

        // Mutate live DB (add extra expense + delete a menu item)
        await repo.upsertExpense(
          exp.copyWith(id: 'exp-extra', title: 'Extra Noise', amount: 999),
        );
        await repo.deleteMenuItem(db.menuItems.last.id);
        expect(repo.state.expenses.length, 2);
        expect(repo.state.menuItems.length, expectedMenuCount - 1);

        // Wrong passphrase rejected
        expect(
          () => repo.database.restoreFromBackupJson(
            validBackupJson,
            passphrase: 'wrong-passphrase',
          ),
          throwsA(isA<BackupValidationException>()),
        );

        // Tampered checksum rejected
        final tamperedMap = jsonDecode(validBackupJson) as Map<String, dynamic>;
        ((tamperedMap['collections'] as Map)['expenses'] as List).add({
          'id': 'evil',
          'title': 'Tampered',
          'category': 'General',
          'amount': 1,
          'paymentMode': 'cash',
          'date': DateTime.now().toUtc().toIso8601String(),
          'createdByUserId': 'x',
          'createdAt': DateTime.now().toUtc().toIso8601String(),
        });
        expect(
          () => repo.database.restoreFromBackupJson(
            jsonEncode(tamperedMap),
            passphrase: 'plategrid-e2e-passphrase',
          ),
          throwsA(isA<BackupValidationException>()),
        );

        // Valid restore writes pre-restore safety snapshot and restores exact state
        final safety = await repo.database.restoreFromBackupJson(
          validBackupJson,
          passphrase: 'plategrid-e2e-passphrase',
        );
        await repo.reloadFromDatabase();
        expect(safety.reason, contains('pre_restore'));
        expect(await File(safety.path).exists(), isTrue);
        expect(repo.state.bills.length, expectedBillCount);
        expect(repo.state.expenses.length, 1);
        expect(repo.state.menuItems.length, expectedMenuCount);

        // 12. Reports Reconciliation
        final summary = ReportsCalculator.calculate(
          bills: repo.state.bills,
          kots: repo.state.kots,
          expenses: repo.state.expenses,
          logs: repo.state.logs,
          preset: ReportDatePreset.today,
        );
        final expectedNet = PgFormatters.roundMoney(
          tableBill.grandTotal +
              directGstBill.grandTotal +
              directNonGstBill.grandTotal,
        );
        expect(summary.activeBillCount, 3);
        expect(summary.netSales, expectedNet);
        expect(summary.gstSplit.gstBillCount, 2);
        expect(summary.gstSplit.nonGstBillCount, 1);
        expect(summary.totalExpenses, 100);
        expect(
          summary.netProfit,
          PgFormatters.roundMoney(expectedNet - 100),
        );
      } finally {
        await staffWsSub?.cancel();
        await staffWsChannel?.sink.close();
        await custWsSub?.cancel();
        await custWsChannel?.sink.close();
        client.close();
        await server.stop();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    },
  );
}
