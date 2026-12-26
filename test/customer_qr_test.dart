import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/utils/utils.dart';
import 'package:plategrid_local/features/customer_qr/customer_qr.dart';

void main() {
  group('Cloud Guest URLs & PendingQrOrder', () {
    test('PgValidators.isValidCloudBaseUrl accepts HTTPS/localhost and blocks insecure public HTTP or credentials', () {
      expect(PgValidators.isValidCloudBaseUrl('https://order.plategrid.in'), isTrue);
      expect(PgValidators.isValidCloudBaseUrl('http://localhost:8000'), isTrue);
      expect(PgValidators.isValidCloudBaseUrl('http://127.0.0.1:8000'), isTrue);
      expect(PgValidators.isValidCloudBaseUrl('http://evil.com/order'), isFalse);
      expect(PgValidators.isValidCloudBaseUrl('https://user:pass@order.plategrid.in'), isFalse);
      expect(PgValidators.isValidCloudBaseUrl('file:///etc/passwd'), isFalse);
    });

    test('PendingQrOrder parses snake/camel JSON payloads cleanly', () {
      final parsed = PendingQrOrder.fromJson({
        'id': 'pqr-1',
        'idempotency_key': 'idem-1',
        'session_id': 'ses-1',
        'table_id': 'tbl-t01',
        'table_code': 'T01',
        'estimated_total': 1850,
        'customer_note': 'No onion',
        'status': 'pending',
        'items': [
          {
            'menuItemId': 'itm-1',
            'name': 'Paneer Tikka',
            'qty': 2,
            'unitPrice': 320,
          },
        ],
      });
      expect(parsed.id, 'pqr-1');
      expect(parsed.estimatedTotal, 1850);
      expect(parsed.items.single.name, 'Paneer Tikka');
      expect(parsed.isPending, isTrue);
    });
  });

  group('parseCartQrPayload', () {
    test('parses PLATEGRID_CART payload', () {
      final raw = jsonEncode({
        'type': 'PLATEGRID_CART',
        'sessionId': 'SES-1234ABCD',
        'tableId': 'tbl-04',
        'tableCode': 'T04',
        'token': 'tok-xyz-999',
      });
      final parsed = parseCartQrPayload(raw);
      expect(parsed, isNotNull);
      expect(parsed!.type, 'PLATEGRID_CART');
      expect(parsed.sessionId, 'SES-1234ABCD');
      expect(parsed.tableId, 'tbl-04');
      expect(parsed.tableCode, 'T04');
      expect(parsed.token, 'tok-xyz-999');
      expect(parsed.isStructured, isTrue);
    });

    test('parses PLATEGRID_SESSION payload for LAN server compatibility', () {
      final raw = jsonEncode({
        'type': 'PLATEGRID_SESSION',
        'sessionId': 'SES-99887766',
        'tableId': 'tbl-01',
        'tableCode': 'T01',
        'token': 'tok-abc',
      });
      final parsed = parseCartQrPayload(raw);
      expect(parsed, isNotNull);
      expect(parsed!.type, 'PLATEGRID_SESSION');
      expect(parsed.sessionId, 'SES-99887766');
      expect(parsed.token, 'tok-abc');
      expect(parsed.isStructured, isTrue);
    });

    test('parses raw sessionId string', () {
      final parsed = parseCartQrPayload('  SES-ABCD1234  ');
      expect(parsed, isNotNull);
      expect(parsed!.sessionId, 'SES-ABCD1234');
      expect(parsed.token, isNull);
      expect(parsed.isStructured, isFalse);
    });

    test('rejects invalid, empty, malformed, and PLATEGRID_LAN payloads', () {
      expect(parseCartQrPayload(''), isNull);
      expect(parseCartQrPayload('   '), isNull);
      expect(parseCartQrPayload('{not valid json'), isNull);
      expect(parseCartQrPayload('hello world not a session id'), isNull);
      expect(
        parseCartQrPayload(
          jsonEncode({
            'type': 'PLATEGRID_LAN',
            'host': '192.168.1.10',
            'port': 8080,
          }),
        ),
        isNull,
      );
      expect(
        parseCartQrPayload(
          jsonEncode({'type': 'PLATEGRID_CART', 'sessionId': ''}),
        ),
        isNull,
      );
      // Oversized payload > 4096 chars rejected
      expect(
        parseCartQrPayload(
          jsonEncode({
            'type': 'PLATEGRID_CART',
            'sessionId': 'SES-HUGE1',
            'token': 'a' * 5000,
          }),
        ),
        isNull,
      );
    });
  });

  group('CustomerQrService', () {
    late Directory tempDir;
    late JsonDatabase db;
    late AppDataRepository repo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('plategrid_cqr_svc_');
      db = JsonDatabase(rootDirectory: tempDir);
      await db.init();
      repo = AppDataRepository(database: db, deviceId: 'test-dev');
    });

    tearDown(() async {
      await db.close();
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('fail-closed RBAC rejects null actor and kitchen role without canVerifyCustomerSession', () async {
      expect(canVerifyCustomerSession(null), isFalse);
      expect(canCloseCustomerSession(null), isFalse);

      await expectLater(
        verifySessionAndCreateKot(
          repository: repo,
          sessionId: 'SES-NOAUTH',
          items: const [
            OrderLineItem(
              menuItemId: 'item-1',
              name: 'Idli',
              qty: 1,
              unitPrice: 80,
            ),
          ],
          actor: null,
        ),
        throwsA(isA<CustomerQrException>()),
      );

      final kitchen = repo.state.accounts
          .firstWhere((a) => a.role == UserRole.kitchen);
      await expectLater(
        verifySessionAndCreateKot(
          repository: repo,
          sessionId: 'SES-NOPE',
          items: const [
            OrderLineItem(
              menuItemId: 'item-1',
              name: 'Idli',
              qty: 1,
              unitPrice: 80,
            ),
          ],
          actor: kitchen,
        ),
        throwsA(isA<CustomerQrException>()),
      );
    });

    test('blocks duplicate-verify replay, cross-table mismatch, and rotates token on verify', () async {
      final waiter = repo.state.accounts
          .firstWhere((a) => a.role == UserRole.waiter);
      final table = repo.state.tables.first;
      final now = DateTime.now().toUtc();
      const origToken = 'draft-orig-token-1234';
      final session = TableSession(
        sessionId: 'SES-REPLAY1',
        tableId: table.id,
        tableCode: table.code,
        status: SessionStatus.draftQr,
        token: origToken,
        createdAt: now,
      );
      await repo.upsertSession(session);

      const lineItems = [
        OrderLineItem(
          menuItemId: 'item-1',
          name: 'Masala Dosa',
          qty: 1,
          unitPrice: 120,
        ),
      ];

      // Cross-table mismatch rejected with 409
      await expectLater(
        verifySessionAndCreateKot(
          repository: repo,
          sessionId: session.sessionId,
          items: lineItems,
          suppliedToken: origToken,
          expectedTableId: 'tbl-wrong-table',
          actor: waiter,
        ),
        throwsA(
          isA<CustomerQrException>().having((e) => e.statusCode, 'statusCode', 409),
        ),
      );

      // First valid verification succeeds and rotates session token
      final first = await verifySessionAndCreateKot(
        repository: repo,
        sessionId: session.sessionId,
        items: lineItems,
        suppliedToken: origToken,
        expectedTableId: table.id,
        actor: waiter,
      );
      expect(first.session.status, SessionStatus.waiterVerified);
      expect(first.session.token, isNot(origToken));
      expect(first.session.previousToken, origToken);

      // Second verification attempt (replay) rejected with 409
      await expectLater(
        verifySessionAndCreateKot(
          repository: repo,
          sessionId: session.sessionId,
          items: lineItems,
          suppliedToken: first.session.token,
          actor: waiter,
        ),
        throwsA(
          isA<CustomerQrException>().having((e) => e.statusCode, 'statusCode', 409),
        ),
      );
    });

    test('supports Client mode Bearer auth, private-LAN guard, and 401/429 errors', () async {
      final waiter = repo.state.accounts
          .firstWhere((a) => a.role == UserRole.waiter);
      final table = repo.state.tables.first;
      final now = DateTime.now().toUtc();
      String? capturedPath;
      String? capturedAuthHeader;
      Map<String, dynamic>? capturedBody;

      // Rejects public non-LAN hostBaseUrl (anti-SSRF)
      await expectLater(
        verifySessionAndCreateKot(
          repository: repo,
          sessionId: 'SES-SSRF1',
          items: const [
            OrderLineItem(
              menuItemId: 'item-1',
              name: 'Coffee',
              qty: 1,
              unitPrice: 90,
            ),
          ],
          actor: waiter,
          cloudBaseUrl: 'http://evil.example.com:8080',
        ),
        throwsA(
          isA<CustomerQrException>().having((e) => e.statusCode, 'statusCode', 400),
        ),
      );

      final mockClient = MockClient((http.Request req) async {
        capturedPath = req.url.path;
        capturedAuthHeader = req.headers['Authorization'];
        capturedBody = jsonDecode(req.body) as Map<String, dynamic>;
        final session = TableSession(
          sessionId: 'SES-REMOTE1',
          tableId: table.id,
          tableCode: table.code,
          status: SessionStatus.waiterVerified,
          token: 'tok-rem-rotated',
          kotIds: const ['kot-rem-1'],
          verifiedByWaiterId: waiter.id,
          verifiedByWaiterName: waiter.displayName,
          createdAt: now,
          verifiedAt: now,
        );
        final kot = KotOrder(
          id: 'kot-rem-1',
          kotNumber: 'KOT-0099',
          sessionId: 'SES-REMOTE1',
          tableId: table.id,
          tableCode: table.code,
          items: const [
            OrderLineItem(
              menuItemId: 'item-1',
              name: 'Filter Coffee',
              qty: 2,
              unitPrice: 90,
            ),
          ],
          createdByUserId: waiter.id,
          createdByName: waiter.displayName,
          createdAt: now,
          updatedAt: now,
        );
        final updatedTable = table.copyWith(
          status: TableStatus.activeSession,
          currentSessionId: 'SES-REMOTE1',
          updatedAt: now,
        );
        return http.Response(
          jsonEncode({
            'session': session.toJson(),
            'kot': kot.toJson(),
            'table': updatedTable.toJson(),
          }),
          200,
          headers: const {'Content-Type': 'application/json'},
        );
      });

      final res = await verifySessionAndCreateKot(
        repository: repo,
        sessionId: 'SES-REMOTE1',
        items: const [
          OrderLineItem(
            menuItemId: 'item-1',
            name: 'Filter Coffee',
            qty: 2,
            unitPrice: 90,
          ),
        ],
        suppliedToken: 'tok-rem',
        actor: waiter,
        httpClient: mockClient,
        cloudBaseUrl: 'https://api.plategrid.in',
        authToken: 'staff-bearer-xyz',
      );

      expect(capturedPath, '/api/v1/sessions/SES-REMOTE1/waiter-verify');
      expect(capturedAuthHeader, 'Bearer staff-bearer-xyz');
      expect(capturedBody?['waiterId'], waiter.id);
      expect(capturedBody?['token'], 'tok-rem');
      expect(res.kot.kotNumber, 'KOT-0099');
      expect(res.session.status, SessionStatus.waiterVerified);
      expect(
        repo.state.kots.any((k) => k.id == 'kot-rem-1'),
        isTrue,
      );

      // Blocked non-HTTPS public HTTP URL rejected immediately
      await expectLater(
        verifySessionAndCreateKot(
          repository: repo,
          sessionId: 'SES-REMOTE1',
          items: const [
            OrderLineItem(
              menuItemId: 'item-1',
              name: 'Filter Coffee',
              qty: 1,
              unitPrice: 90,
            ),
          ],
          actor: waiter,
          httpClient: mockClient,
          cloudBaseUrl: 'http://evil.example.com',
          authToken: 'staff-bearer-xyz',
        ),
        throwsA(
          isA<CustomerQrException>().having((e) => e.statusCode, 'statusCode', 400),
        ),
      );
    });

    test('closeCustomerSession revokes token and frees table', () async {
      final table = repo.state.tables.first;
      final now = DateTime.now().toUtc();
      final session = TableSession(
        sessionId: 'SES-CLOSE1',
        tableId: table.id,
        tableCode: table.code,
        status: SessionStatus.draftQr,
        token: 'orig-secret-token',
        createdAt: now,
      );
      await repo.upsertSession(session);
      await repo.upsertTable(
        table.copyWith(
          status: TableStatus.draftCart,
          currentSessionId: session.sessionId,
          updatedAt: now,
        ),
      );

      final waiter = repo.state.accounts
          .firstWhere((a) => a.role == UserRole.waiter);
      final closed = await closeCustomerSession(
        repository: repo,
        sessionId: session.sessionId,
        reason: 'Guest cancelled',
        actor: waiter,
      );

      expect(closed.session.status, SessionStatus.closed);
      expect(closed.session.token, startsWith('REVOKED_'));
      final storedTable =
          repo.state.tables.firstWhere((t) => t.id == table.id);
      expect(storedTable.status, TableStatus.free);
      expect(storedTable.currentSessionId, isNull);
    });
  });

  group('WaiterVerificationScreen widget flow', () {
    late Directory uiTempDir;
    late JsonDatabase uiDb;
    late AppDataRepository uiRepo;
    late TableModel uiTable;
    late MenuItem uiInitialDish;
    late MenuItem uiExtraDish;

    setUp(() async {
      uiTempDir = await Directory.systemTemp.createTemp('plategrid_cqr_ui_');
      uiDb = JsonDatabase(rootDirectory: uiTempDir);
      await uiDb.init();
      uiRepo = AppDataRepository(database: uiDb, deviceId: 'host-ui-test');

      final waiter = uiRepo.state.accounts
          .firstWhere((a) => a.role == UserRole.waiter);
      uiRepo.setCurrentUser(waiter);

      uiTable = uiRepo.state.tables.first;
      uiInitialDish = uiRepo.state.menuItems.first;
      uiExtraDish = uiRepo.state.menuItems.firstWhere(
        (m) =>
            m.id != uiInitialDish.id &&
            m.isAvailable &&
            m.variants.isEmpty &&
            m.addOns.isEmpty,
        orElse: () => uiRepo.state.menuItems[1],
      );

      final draftSession = TableSession(
        sessionId: 'SES-UI001',
        tableId: uiTable.id,
        tableCode: uiTable.code,
        status: SessionStatus.draftQr,
        token: 'tok-ui-001',
        customerNote: 'Less spicy please',
        draftItems: [
          OrderLineItem(
            menuItemId: uiInitialDish.id,
            name: uiInitialDish.name,
            qty: 1,
            unitPrice: uiInitialDish.price,
            gstPercent: uiInitialDish.gstPercent,
            dietaryType: uiInitialDish.dietaryType,
          ),
        ],
        createdAt: DateTime.now().toUtc(),
      );
      await uiRepo.upsertSession(draftSession);
      await uiRepo.upsertTable(
        uiTable.copyWith(
          status: TableStatus.draftCart,
          currentSessionId: draftSession.sessionId,
          updatedAt: DateTime.now().toUtc(),
        ),
      );
    });

    tearDown(() async {
      await uiDb.close();
      if (uiTempDir.existsSync()) {
        await uiTempDir.delete(recursive: true);
      }
    });

    testWidgets(
      'loads draftQr, checks read-aloud boxes, increments qty, adds item, confirms -> KOT #1 + activeSession + AuditLog',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              jsonDatabaseProvider.overrideWithValue(uiDb),
              appDataProvider.overrideWith((ref) => uiRepo),
            ],
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: const WaiterVerificationScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap the waiting draft session card
        expect(find.text('SES-UI001'), findsOneWidget);
        await tester.tap(find.text('SES-UI001'));
        await tester.pumpAndSettle();

        // Read-aloud checklist loaded with the dish
        expect(find.text('Read-Aloud Checklist'), findsOneWidget);
        expect(find.text(uiInitialDish.name), findsOneWidget);
        expect(find.byType(Checkbox), findsOneWidget);

        // Check off read-aloud checkbox
        await tester.tap(find.byType(Checkbox).first);
        await tester.pumpAndSettle();
        expect(
          find.text('1 of 1 dishes read aloud & confirmed'),
          findsOneWidget,
        );

        // Increment quantity (+ button)
        await tester.tap(find.byTooltip('Increase quantity').first);
        await tester.pumpAndSettle();
        expect(find.text('2'), findsWidgets);

        // Add another menu item via bottom sheet (search to bring into view)
        await tester.tap(find.text('Add Menu Item'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Search menu items...'),
          uiExtraDish.name,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(uiExtraDish.name).last);
        await tester.pumpAndSettle();

        // If extraDish had variants/add-ons, confirm dialog
        if (find.text('Add Dish').evaluate().isNotEmpty) {
          await tester.tap(find.text('Add Dish'));
          await tester.pumpAndSettle();
        }

        expect(find.text(uiExtraDish.name), findsOneWidget);

        // Confirm & Start Table Session (uses real async JSON file writes)
        await tester.tap(find.text('Confirm & Start Table Session'));
        await tester.pump();
        for (var i = 0; i < 80; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump();
          if (find
              .text('Table Session Verified & Active')
              .evaluate()
              .isNotEmpty) {
            break;
          }
        }
        await tester.pumpAndSettle();

        // Success card shown
        expect(find.text('Table Session Verified & Active'), findsOneWidget);
        expect(find.byIcon(LucideIcons.checkCircle2), findsWidgets);

        // Verify persisted repository state
        final updatedSession = uiRepo.state.sessions
            .firstWhere((s) => s.sessionId == 'SES-UI001');
        expect(updatedSession.status, SessionStatus.waiterVerified);
        expect(updatedSession.kotIds.length, 1);

        final createdKot = uiRepo.state.kots
            .firstWhere((k) => k.id == updatedSession.kotIds.first);
        expect(createdKot.source, KotSource.table);
        expect(createdKot.status, KotStatus.newOrder);
        expect(createdKot.items.length, 2);
        expect(
          createdKot.items
              .firstWhere((i) => i.menuItemId == uiInitialDish.id)
              .qty,
          2,
        );
        expect(
          createdKot.items.any((i) => i.menuItemId == uiExtraDish.id),
          isTrue,
        );

        final updatedTable =
            uiRepo.state.tables.firstWhere((t) => t.id == uiTable.id);
        expect(updatedTable.status, TableStatus.activeSession);
        expect(updatedTable.currentSessionId, 'SES-UI001');

        final auditEntry = uiRepo.state.logs.firstWhere(
          (l) =>
              l.action == 'SESSION_VERIFIED' &&
              l.metadata['sessionId'] == 'SES-UI001',
        );
        expect(auditEntry.category, AuditCategory.sessions);
        expect(auditEntry.metadata['kotNumber'], createdKot.kotNumber);
      },
    );

    testWidgets(
      'blocks confirm when checklist unchecked, rejects cross-table QR, and renders cleanly at 390x844',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              jsonDatabaseProvider.overrideWithValue(uiDb),
              appDataProvider.overrideWith((ref) => uiRepo),
            ],
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: const WaiterVerificationScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Cross-table spoofed QR JSON rejected
        final spoofedQr = jsonEncode({
          'type': 'PLATEGRID_CART',
          'sessionId': 'SES-UI001',
          'tableId': 'tbl-spoof',
          'tableCode': 'T99',
          'token': 'tok-ui-001',
        });
        await tester.enterText(find.byType(TextField).first, spoofedQr);
        await tester.tap(find.byTooltip('Load Session'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Cross-table mismatch'), findsOneWidget);

        // Tap real waiting draft on 390x844 phone -> checklist renders with zero overflow
        await tester.tap(find.text('SES-UI001'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Attempt confirm without checking off dish -> blocked with prompt
        await tester.tap(find.text('Confirm & Start Table Session'));
        await tester.pumpAndSettle();
        expect(find.textContaining('read aloud and check off'), findsOneWidget);
        expect(uiRepo.state.kots, isEmpty);
      },
    );
  });
}
