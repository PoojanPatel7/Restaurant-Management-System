import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/utils/utils.dart';
import 'package:plategrid_local/features/lan_server/lan_server.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

void main() {
  group('LanHostServer & LanClientService security hardening', () {
    late Directory tempDirHost;
    late Directory tempDirClient;
    late JsonDatabase hostDb;
    late JsonDatabase clientDb;
    late AppDataRepository hostRepo;
    late AppDataRepository clientRepo;
    late CustomerWebAppRegistry webRegistry;
    late LanHostServer server;
    late String baseUrl;
    late String wsUrl;

    setUp(() async {
      // Ensure real loopback dart:io sockets are used even when widget tests exist in this file.
      HttpOverrides.global = null;
      tempDirHost = await Directory.systemTemp.createTemp('plategrid_lan_host_');
      tempDirClient = await Directory.systemTemp.createTemp(
        'plategrid_lan_client_',
      );

      hostDb = JsonDatabase(rootDirectory: tempDirHost);
      await hostDb.init();
      clientDb = JsonDatabase(rootDirectory: tempDirClient);
      await clientDb.init();

      webRegistry = CustomerWebAppRegistry();
      hostRepo = AppDataRepository(
        database: hostDb,
        deviceId: 'host-test',
        customerWebRegistry: webRegistry,
      );
      clientRepo = AppDataRepository(
        database: clientDb,
        deviceId: 'client-test',
      );

      server = LanHostServer(
        database: hostDb,
        repository: hostRepo,
        customerWebRegistry: webRegistry,
        hostDeviceId: 'host-test',
        authMaxFailures: 5,
        authLockoutBase: const Duration(seconds: 60),
      );
      hostRepo.registerLanSyncDelegate(server);

      await server.start(
        port: 0,
        bindAddress: '127.0.0.1',
        advertisedIp: '127.0.0.1',
        wifiSsid: 'TestCafe_LAN',
      );
      baseUrl = 'http://127.0.0.1:${server.port}';
      wsUrl = 'ws://127.0.0.1:${server.port}/ws';
    });

    tearDown(() async {
      await server.stop();
      if (await tempDirHost.exists()) {
        await tempDirHost.delete(recursive: true);
      }
      if (await tempDirClient.exists()) {
        await tempDirClient.delete(recursive: true);
      }
    });

  Future<http.Response> postJson(
    String path,
    Map<String, dynamic> body, {
    String? bearerToken,
    Map<String, String>? extraHeaders,
  }) {
    return http.post(
      Uri.parse('$baseUrl$path'),
      headers: {
        'Content-Type': 'application/json',
        if (bearerToken != null) 'Authorization': 'Bearer $bearerToken',
        ...?extraHeaders,
      },
      body: jsonEncode(body),
    );
  }

  Future<http.Response> putJson(
    String path,
    Map<String, dynamic> body, {
    String? bearerToken,
  }) {
    return http.put(
      Uri.parse('$baseUrl$path'),
      headers: {
        'Content-Type': 'application/json',
        if (bearerToken != null) 'Authorization': 'Bearer $bearerToken',
      },
      body: jsonEncode(body),
    );
  }

  Future<http.Response> getWithHeaders(
    String path, {
    String? bearerToken,
    Map<String, String>? extraHeaders,
  }) {
    return http.get(
      Uri.parse('$baseUrl$path'),
      headers: {
        if (bearerToken != null) 'Authorization': 'Bearer $bearerToken',
        ...?extraHeaders,
      },
    );
  }

  Future<String> loginPinToken(String username, String pin) async {
    final res = await postJson('/api/v1/auth/pin', {
      'username': username,
      'pin': pin,
    });
    expect(res.statusCode, 200, reason: 'Login failed for $username: ${res.body}');
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final token = body['token'] as String?;
    expect(token, isNotNull);
    expect(token, isNotEmpty);
    return token!;
  }

  String signTable(String tableCodeOrId) {
    final table = hostDb.tables.firstWhere(
      (t) =>
          t.code.toLowerCase() == tableCodeOrId.toLowerCase() ||
          t.id.toLowerCase() == tableCodeOrId.toLowerCase(),
    );
    return SecurityUtils.signTableQr(
      secret: hostDb.config.qrSigningSecret,
      tableId: table.id,
      keyVersion: hostDb.config.qrKeyVersion,
    );
  }

  test(
    'security headers, minimal unauthenticated health, Bearer auth, logout revocation & sanitized bootstrap',
    () async {
      // Unauthenticated health exposes minimal status ONLY (zero IP/SSID/device leak)
      final pubHealthRes = await getWithHeaders('/api/v1/health');
      expect(pubHealthRes.statusCode, 200);
      expect(pubHealthRes.headers['referrer-policy'], 'no-referrer');
      expect(pubHealthRes.headers['x-content-type-options'], 'nosniff');
      expect(pubHealthRes.headers['x-frame-options'], 'DENY');
      expect(pubHealthRes.headers['cache-control'], contains('no-store'));
      expect(pubHealthRes.headers['content-security-policy'], contains("default-src 'none'"));
      expect(pubHealthRes.headers['server'], isNull);
      expect(pubHealthRes.headers['x-powered-by'], isNull);
      expect(pubHealthRes.headers['access-control-allow-origin'], isNull);

      final pubHealth = jsonDecode(pubHealthRes.body) as Map<String, dynamic>;
      expect(pubHealth['ok'], isTrue);
      expect(pubHealth['authRequired'], isTrue);
      expect(pubHealth.containsKey('lanIp'), isFalse);
      expect(pubHealth.containsKey('ssid'), isFalse);

      // Pre-login staff directory exposes safe non-sensitive staff list only
      final loginInfoRes = await getWithHeaders('/api/v1/auth/login-info');
      expect(loginInfoRes.statusCode, 200);
      expect(loginInfoRes.body, isNot(contains('pinHash')));
      expect(loginInfoRes.body, isNot(contains('qrSigningSecret')));
      expect((jsonDecode(loginInfoRes.body)['staff'] as List).length, 5);

      // Unauthenticated bootstrap is rejected (401)
      final unauthBoot = await getWithHeaders('/api/v1/bootstrap');
      expect(unauthBoot.statusCode, 401);

      // Valid PIN auth returns Bearer token + public user (zero hashes/salts)
      final pinOkRes = await postJson('/api/v1/auth/pin', {
        'username': 'admin',
        'pin': '1234',
      });
      expect(pinOkRes.statusCode, 200);
      expect(pinOkRes.body.contains('pinHash'), isFalse);
      expect(pinOkRes.body.contains('passwordHash'), isFalse);
      expect(pinOkRes.body.contains('pinSalt'), isFalse);
      expect(pinOkRes.body.contains('passwordSalt'), isFalse);
      final pinOk = jsonDecode(pinOkRes.body) as Map<String, dynamic>;
      final adminToken = pinOk['token'] as String;
      expect((pinOk['user'] as Map)['username'], 'admin');

      // Authenticated health returns full telemetry
      final authHealthRes = await getWithHeaders(
        '/api/v1/health',
        bearerToken: adminToken,
      );
      expect(authHealthRes.statusCode, 200);
      final authHealth = jsonDecode(authHealthRes.body) as Map<String, dynamic>;
      expect(authHealth['port'], server.port);
      expect(authHealth['lanIp'], '127.0.0.1');
      expect(authHealth['ssid'], 'TestCafe_LAN');
      expect(authHealth['activeDevices'], 1);

      // Quick PIN-only auth & password auth
      final quickPinRes = await postJson('/api/v1/auth/pin', {'pin': '3333'});
      expect(quickPinRes.statusCode, 200);
      expect((jsonDecode(quickPinRes.body)['user'] as Map)['role'], 'waiter');

      final loginOkRes = await postJson('/api/v1/auth/login', {
        'username': 'manager',
        'password': 'manager123',
      });
      expect(loginOkRes.statusCode, 200);
      final managerToken = (jsonDecode(loginOkRes.body) as Map)['token'] as String;

      // Authenticated bootstrap leaks ZERO hashes/salts/qrSigningSecret
      final bootRes = await getWithHeaders(
        '/api/v1/bootstrap',
        bearerToken: adminToken,
      );
      expect(bootRes.statusCode, 200);
      expect(bootRes.body.contains('pinHash'), isFalse);
      expect(bootRes.body.contains('passwordHash'), isFalse);
      expect(bootRes.body.contains('qrSigningSecret'), isFalse);
      final boot = jsonDecode(bootRes.body) as Map<String, dynamic>;
      expect((boot['accounts'] as List).length, 5);
      expect((boot['tables'] as List).length, 8);

      // Logout immediately revokes manager Bearer token
      final logoutRes = await postJson(
        '/api/v1/auth/logout',
        {},
        bearerToken: managerToken,
      );
      expect(logoutRes.statusCode, 200);
      final afterLogoutRes = await getWithHeaders(
        '/api/v1/bootstrap',
        bearerToken: managerToken,
      );
      expect(afterLogoutRes.statusCode, 401);
    },
  );

  test(
    'server-side RBAC, bill discount caps, account disable revocation, and brute-force lockout',
    () async {
      final adminToken = await loginPinToken('admin', '1234');
      final waiterToken = await loginPinToken('waiter', '3333');
      final kitchenToken = await loginPinToken('kitchen', '4444');
      final cashierToken = await loginPinToken('cashier', '5555');

      // Unauthenticated protected writes are rejected with 401
      expect((await postJson('/api/v1/menu', {'name': 'Hack'})).statusCode, 401);
      expect((await getWithHeaders('/api/v1/logs')).statusCode, 401);
      expect((await getWithHeaders('/api/v1/bills')).statusCode, 401);

      // Kitchen & Waiter cannot edit menu, read expenses/logs, or manage accounts -> 403
      expect(
        (await postJson(
          '/api/v1/menu',
          {'categoryId': 'cat-starters', 'name': 'Hack Dish', 'price': 10},
          bearerToken: kitchenToken,
        )).statusCode,
        403,
      );
      expect(
        (await getWithHeaders('/api/v1/logs', bearerToken: waiterToken)).statusCode,
        403,
      );
      expect(
        (await getWithHeaders('/api/v1/expenses', bearerToken: waiterToken)).statusCode,
        403,
      );
      expect(
        (await postJson(
          '/api/v1/accounts',
          {'username': 'evil', 'role': 'admin', 'pin': '9999', 'password': 'password123'},
          bearerToken: waiterToken,
        )).statusCode,
        403,
      );

      // Cashier maxDiscountPercent (10%) enforced server-side
      final overCapBill = await postJson(
        '/api/v1/bills',
        {
          'orderType': 'directCounter',
          'subtotal': 500.0,
          'discountType': 'percent',
          'discountValue': 50.0,
          'discountAmount': 250.0,
          'grandTotal': 250.0,
          'items': const [],
        },
        bearerToken: cashierToken,
      );
      expect(overCapBill.statusCode, 403);

      final validBill = await postJson(
        '/api/v1/bills',
        {
          'orderType': 'directCounter',
          'subtotal': 500.0,
          'discountType': 'percent',
          'discountValue': 10.0,
          'discountAmount': 50.0,
          'grandTotal': 450.0,
          'items': const [],
        },
        bearerToken: cashierToken,
      );
      expect(validBill.statusCode, 201);
      final billId = (jsonDecode(validBill.body) as Map)['id'] as String;

      // Cashier lacks canVoidItem -> 403; Admin can void -> 200
      expect(
        (await postJson(
          '/api/v1/bills/$billId/void',
          {'reason': 'Test'},
          bearerToken: cashierToken,
        )).statusCode,
        403,
      );
      expect(
        (await postJson(
          '/api/v1/bills/$billId/void',
          {'reason': 'Admin void'},
          bearerToken: adminToken,
        )).statusCode,
        200,
      );

      // Disabling cashier immediately revokes cashier's active Bearer token
      final disableRes = await putJson(
        '/api/v1/accounts/usr-cashier',
        {'isActive': false},
        bearerToken: adminToken,
      );
      expect(disableRes.statusCode, 200);
      expect(
        (await getWithHeaders('/api/v1/bills', bearerToken: cashierToken))
            .statusCode,
        401,
      );

      // Brute-force lockout: 5 failed PIN attempts -> 429 Retry-After + CRITICAL audit log
      for (var i = 0; i < 4; i++) {
        final bad = await postJson('/api/v1/auth/pin', {
          'username': 'admin',
          'pin': '9999',
        });
        expect(bad.statusCode, 401);
      }
      final fifthFail = await postJson('/api/v1/auth/pin', {
        'username': 'admin',
        'pin': '9999',
      });
      expect(fifthFail.statusCode, 429);
      expect(fifthFail.headers['retry-after'], isNotNull);
      expect(
        hostDb.logs.any(
          (l) =>
              l.action == 'AUTH_LOCKOUT_TRIGGERED' &&
              l.severity == AuditSeverity.critical,
        ),
        isTrue,
      );
    },
  );

  test(
    'Host header anti-DNS-rebinding and cross-origin CSRF protection',
    () async {
      // Malicious Host header rejected (403)
      final badHostRes = await getWithHeaders(
        '/api/v1/health',
        extraHeaders: {'Host': 'evil.com:${server.port}'},
      );
      expect(badHostRes.statusCode, 403);

      // Cross-origin POST from external website rejected (403) with zero ACAO header
      final csrfRes = await postJson(
        '/api/v1/auth/pin',
        {'username': 'admin', 'pin': '1234'},
        extraHeaders: {'Origin': 'https://evil.example'},
      );
      expect(csrfRes.statusCode, 403);
      expect(csrfRes.headers['access-control-allow-origin'], isNull);

      // Configured .local host alias is accepted in Host header
      await hostDb.saveConfig(
        hostDb.config.copyWith(hostAlias: 'plategrid.local'),
      );
      final aliasRes = await getWithHeaders(
        '/api/v1/health',
        extraHeaders: {'Host': 'plategrid.local:${server.port}'},
      );
      expect(aliasRes.statusCode, 200);
    },
  );

  test(
    'HMAC-signed table QR URLs, cookie issuance, cross-table rejection & key rotation',
    () async {
      final sigT01 = signTable('T01');

      // Unsigned table page & public menu rejected with 403
      expect((await getWithHeaders('/order/T01')).statusCode, 403);
      expect((await getWithHeaders('/api/v1/public/table/T01')).statusCode, 403);

      // Signature for T01 cannot be reused for T02 (prevents table enumeration)
      expect((await getWithHeaders('/order/T02?sig=$sigT01')).statusCode, 403);
      expect(
        (await getWithHeaders(
          '/api/v1/public/table/T02',
          extraHeaders: {'X-Table-Sig': sigT01},
        )).statusCode,
        403,
      );

      // Signed /order/T01 succeeds, sets HttpOnly SameSite=Strict cookie, zero external URLs
      final pageRes = await getWithHeaders('/order/T01?sig=$sigT01');
      expect(pageRes.statusCode, 200);
      expect(pageRes.headers['set-cookie'], contains('pg_tbl_sig='));
      expect(pageRes.headers['set-cookie'], contains('HttpOnly'));
      expect(pageRes.headers['set-cookie'], contains('SameSite=Strict'));
      expect(pageRes.headers['referrer-policy'], 'no-referrer');
      expect(pageRes.body, contains('T01'));
      expect(pageRes.body.contains('https://'), isFalse);
      expect(pageRes.body.contains('http://'), isFalse);

      // Registered CustomerWebAppRegistry receives relative '/ws' (NEVER raw IP!)
      String? capturedWsUrl;
      webRegistry.registerOrderPageBuilder(({
        required table,
        required config,
        required categories,
        required items,
        activeSession,
        wsUrl,
      }) {
        capturedWsUrl = wsUrl;
        return '<html><body>CUSTOM_${table.code}</body></html>';
      });
      final customRes = await getWithHeaders('/order/T01?sig=$sigT01');
      expect(customRes.statusCode, 200);
      expect(capturedWsUrl, '/ws');

      // Signed public table endpoint returns safe menu projection only
      final pubTableRes = await getWithHeaders(
        '/api/v1/public/table/t01',
        extraHeaders: {'X-Table-Sig': sigT01},
      );
      expect(pubTableRes.statusCode, 200);
      final data = jsonDecode(pubTableRes.body) as Map<String, dynamic>;
      expect((data['table'] as Map)['code'], 'T01');
      expect(data.containsKey('accounts'), isFalse);
      expect(pubTableRes.body.contains('qrSigningSecret'), isFalse);
      expect(pubTableRes.body.contains('token'), isFalse);

      // Rotating QR signing key immediately invalidates previous signature
      await server.rotateQrSigningKey();
      expect((await getWithHeaders('/order/T01?sig=$sigT01')).statusCode, 403);
      final newSigT01 = signTable('T01');
      expect((await getWithHeaders('/order/T01?sig=$newSigT01')).statusCode, 200);
    },
  );

  test(
    'full customer QR lifecycle: signed draft, device-fp binding, token rotation on verify, active-session lock & close revoke',
    () async {
      final firstItem = hostDb.menuItems.first;
      final secondItem = hostDb.menuItems[1];
      final sigT01 = signTable('T01');
      final waiterToken = await loginPinToken('waiter', '3333');
      final cashierToken = await loginPinToken('cashier', '5555');
      const fpHeader = 'device-fp-abc123';

      // Unsigned draft cart rejected (403)
      final unsignedDraft = await postJson('/api/v1/public/session/draft', {
        'tableId': 'T01',
        'items': [
          {'menuItemId': firstItem.id, 'qty': 1},
        ],
      });
      expect(unsignedDraft.statusCode, 403);

      // 1. Signed draft cart with authoritative server price & device fingerprint
      final draftRes = await postJson(
        '/api/v1/public/session/draft',
        {
          'tableId': 'T01',
          'customerNote': 'Less spicy please',
          'items': [
            {'menuItemId': firstItem.id, 'qty': 2, 'unitPrice': 1.0},
          ],
        },
        extraHeaders: {
          'X-Table-Sig': sigT01,
          'X-Client-Fp': fpHeader,
        },
      );
      expect(draftRes.statusCode, 201);
      final draft = jsonDecode(draftRes.body) as Map<String, dynamic>;
      final sessionId = draft['sessionId'] as String;
      final draftToken = draft['token'] as String;
      expect(draft['status'], 'draftQr');
      expect(
        (draft['subtotal'] as num).toDouble(),
        closeTo(firstItem.price * 2, 0.01),
      );

      // 2. Public session GET rejects ?token= in URL query and rejects wrong device fp
      final queryParamAttempt = await getWithHeaders(
        '/api/v1/public/session/$sessionId?token=$draftToken',
        extraHeaders: {'X-Client-Fp': fpHeader},
      );
      expect(queryParamAttempt.statusCode, 403);

      final wrongFpAttempt = await getWithHeaders(
        '/api/v1/public/session/$sessionId',
        extraHeaders: {
          'X-Session-Token': draftToken,
          'X-Client-Fp': 'attacker-other-device',
        },
      );
      expect(wrongFpAttempt.statusCode, 403);

      final okGet = await getWithHeaders(
        '/api/v1/public/session/$sessionId',
        extraHeaders: {
          'X-Session-Token': draftToken,
          'X-Client-Fp': fpHeader,
        },
      );
      expect(okGet.statusCode, 200);
      expect((jsonDecode(okGet.body)['status']), 'draftQr');

      // 3. Self-order BEFORE waiter verify -> 409 Conflict
      final prematureOrder = await postJson(
        '/api/v1/public/session/$sessionId/self-order',
        {
          'items': [
            {'menuItemId': secondItem.id, 'qty': 1},
          ],
        },
        extraHeaders: {
          'X-Session-Token': draftToken,
          'X-Client-Fp': fpHeader,
        },
      );
      expect(prematureOrder.statusCode, 409);

      // 4. Authenticated Waiter verifies session -> waiterVerified + KOT #1 + token rotated!
      final verifyRes = await postJson(
        '/api/v1/sessions/$sessionId/waiter-verify',
        {'token': draftToken},
        bearerToken: waiterToken,
      );
      expect(verifyRes.statusCode, 200);
      final verifyBody = jsonDecode(verifyRes.body) as Map<String, dynamic>;
      expect((verifyBody['session'] as Map)['status'], 'waiterVerified');
      expect((verifyBody['kot'] as Map)['source'], 'table');
      expect((verifyBody['table'] as Map)['status'], 'activeSession');

      // Duplicate verify rejected (409) & clobbering active table with new draft rejected (409)
      expect(
        (await postJson(
          '/api/v1/sessions/$sessionId/waiter-verify',
          {},
          bearerToken: waiterToken,
        )).statusCode,
        409,
      );
      expect(
        (await postJson(
          '/api/v1/public/session/draft',
          {
            'tableId': 'T01',
            'items': [
              {'menuItemId': firstItem.id, 'qty': 1},
            ],
          },
          extraHeaders: {'X-Table-Sig': sigT01, 'X-Client-Fp': 'other-fp'},
        )).statusCode,
        409,
      );

      // 5. Old draftToken rejected on self-order (tokenRotated: true); same-device GET claims rotatedToken ONCE
      final staleSelfOrder = await postJson(
        '/api/v1/public/session/$sessionId/self-order',
        {
          'items': [
            {'menuItemId': secondItem.id, 'qty': 1},
          ],
        },
        extraHeaders: {
          'X-Session-Token': draftToken,
          'X-Client-Fp': fpHeader,
        },
      );
      expect(staleSelfOrder.statusCode, 403);
      expect((jsonDecode(staleSelfOrder.body) as Map)['tokenRotated'], isTrue);

      final claimRes = await getWithHeaders(
        '/api/v1/public/session/$sessionId',
        extraHeaders: {
          'X-Session-Token': draftToken,
          'X-Client-Fp': fpHeader,
        },
      );
      expect(claimRes.statusCode, 200);
      final rotatedToken =
          (jsonDecode(claimRes.body) as Map)['rotatedToken'] as String?;
      expect(rotatedToken, isNotNull);
      expect(rotatedToken, isNot(equals(draftToken)));

      // Second attempt to claim with old draftToken fails (403)
      final replayClaim = await getWithHeaders(
        '/api/v1/public/session/$sessionId',
        extraHeaders: {
          'X-Session-Token': draftToken,
          'X-Client-Fp': fpHeader,
        },
      );
      expect(replayClaim.statusCode, 403);

      // 6. Self-order with rotatedToken succeeds -> 201, add-on KOT with customerSelfOrder
      final addOnRes = await postJson(
        '/api/v1/public/session/$sessionId/self-order',
        {
          'note': 'Extra napkins',
          'items': [
            {'menuItemId': secondItem.id, 'qty': 1},
          ],
        },
        extraHeaders: {
          'X-Session-Token': rotatedToken!,
          'X-Client-Fp': fpHeader,
        },
      );
      expect(addOnRes.statusCode, 201);
      final addOnKot = (jsonDecode(addOnRes.body) as Map)['kot'] as Map;
      expect(addOnKot['source'], 'customerSelfOrder');

      // 7. Close session requires canCloseSession (waiter -> 403; cashier -> 200)
      expect(
        (await postJson(
          '/api/v1/sessions/$sessionId/close',
          {'reason': 'Try close'},
          bearerToken: waiterToken,
        )).statusCode,
        403,
      );
      final closeRes = await postJson(
        '/api/v1/sessions/$sessionId/close',
        {'reason': 'Bill settled'},
        bearerToken: cashierToken,
      );
      expect(closeRes.statusCode, 200);
      final closeBody = jsonDecode(closeRes.body) as Map<String, dynamic>;
      expect((closeBody['session'] as Map)['status'], 'closed');
      expect((closeBody['table'] as Map)['status'], 'free');

      // 8. Self-order AFTER close rejected (403)
      final afterCloseRes = await postJson(
        '/api/v1/public/session/$sessionId/self-order',
        {
          'items': [
            {'menuItemId': secondItem.id, 'qty': 1},
          ],
        },
        extraHeaders: {
          'X-Session-Token': rotatedToken,
          'X-Client-Fp': fpHeader,
        },
      );
      expect(afterCloseRes.statusCode, 403);
    },
  );

  test(
    'WebSocket enforces staff Bearer auth, scopes customer broadcasts, and supports admin kick',
    () async {
      Future<void> waitUntil(bool Function() condition) async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (!condition()) {
          if (DateTime.now().isAfter(deadline)) {
            fail('Timed out waiting for condition.');
          }
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      }

      // 1. Unauthenticated staff WS REGISTER is rejected with AUTH_ERROR
      final unauthWs = WebSocketChannel.connect(Uri.parse(wsUrl));
      await unauthWs.ready;
      final unauthMsgs = <Map<String, dynamic>>[];
      final unauthDone = Completer<void>();
      final unauthSub = unauthWs.stream.listen(
        (raw) => unauthMsgs.add(jsonDecode(raw.toString()) as Map<String, dynamic>),
        onDone: () {
          if (!unauthDone.isCompleted) unauthDone.complete();
        },
      );
      unauthWs.sink.add(
        jsonEncode({'type': 'REGISTER', 'deviceId': 'rogue', 'role': 'admin'}),
      );
      await unauthDone.future.timeout(const Duration(seconds: 3));
      expect(unauthMsgs.any((m) => m['type'] == 'AUTH_ERROR'), isTrue);
      await unauthSub.cancel();

      // 2. Authenticated Staff WS receives KOT_CREATED, SESSION_CLOSED & supports Admin kick
      final adminToken = await loginPinToken('admin', '1234');
      final waiterToken = await loginPinToken('waiter', '3333');
      final staffWs = WebSocketChannel.connect(Uri.parse(wsUrl));
      await staffWs.ready;

      final staffReceived = <Map<String, dynamic>>[];
      final staffDone = Completer<void>();
      final staffSub = staffWs.stream.listen(
        (raw) {
          if (raw is String) {
            staffReceived.add(jsonDecode(raw) as Map<String, dynamic>);
          }
        },
        onDone: () {
          if (!staffDone.isCompleted) staffDone.complete();
        },
      );
      staffWs.sink.add(
        jsonEncode({
          'type': 'REGISTER',
          'deviceId': 'waiter-phone-1',
          'name': 'Priya Phone',
          'role': 'waiter',
          'token': waiterToken,
        }),
      );
      await waitUntil(
        () => server.connectedDevices.any((d) => d.deviceId == 'waiter-phone-1'),
      );

      // 3. Scoped Customer WS receives MENU_UPDATED only (zero staff BILL/ACCOUNT/LOG events!)
      final sigT02 = signTable('T02');
      final custWs = WebSocketChannel.connect(Uri.parse(wsUrl));
      await custWs.ready;
      final custReceived = <Map<String, dynamic>>[];
      final custSub = custWs.stream.listen((raw) {
        if (raw is String) {
          custReceived.add(jsonDecode(raw) as Map<String, dynamic>);
        }
      });
      custWs.sink.add(
        jsonEncode({
          'type': 'REGISTER',
          'role': 'customer',
          'tableId': 'T02',
          'tableSig': sigT02,
        }),
      );
      await waitUntil(() => custReceived.any((m) => m['type'] == 'REGISTERED'));

      // Create a bill + menu update as Admin -> customer must see MENU_UPDATED, NEVER BILL_CREATED
      await postJson(
        '/api/v1/bills',
        {
          'orderType': 'directCounter',
          'subtotal': 100.0,
          'grandTotal': 105.0,
          'items': const [],
        },
        bearerToken: adminToken,
      );
      await postJson(
        '/api/v1/menu',
        {
          'id': 'item-ws-test',
          'categoryId': hostDb.menuCategories.first.id,
          'name': 'WS Coffee',
          'price': 90,
        },
        bearerToken: adminToken,
      );
      await waitUntil(
        () => custReceived.any((m) => m['type'] == WsEventType.menuUpdated),
      );
      expect(
        custReceived.any((m) => m['type'] == WsEventType.billCreated),
        isFalse,
      );
      expect(
        custReceived.any((m) => m['type'] == WsEventType.deviceListUpdated),
        isFalse,
      );

      // Trigger KOT_CREATED & SESSION_CLOSED for waiter WS
      final draftRes = await postJson(
        '/api/v1/public/session/draft',
        {
          'tableId': 'T02',
          'items': [
            {'menuItemId': hostDb.menuItems.first.id, 'qty': 1},
          ],
        },
        extraHeaders: {'X-Table-Sig': sigT02},
      );
      final sessionId =
          (jsonDecode(draftRes.body) as Map)['sessionId'] as String;
      await postJson(
        '/api/v1/sessions/$sessionId/waiter-verify',
        {},
        bearerToken: waiterToken,
      );
      await postJson(
        '/api/v1/sessions/$sessionId/close',
        {},
        bearerToken: adminToken,
      );

      await waitUntil(
        () =>
            staffReceived.any((e) => e['type'] == WsEventType.kotCreated) &&
            staffReceived.any((e) => e['type'] == WsEventType.sessionClosed),
      );

      // Admin kicks waiter device
      final kicked = await server.disconnectDevice('waiter-phone-1');
      expect(kicked, isTrue);
      await staffDone.future.timeout(const Duration(seconds: 3));
      expect(
        server.connectedDevices.any((d) => d.deviceId == 'waiter-phone-1'),
        isFalse,
      );

      await staffSub.cancel();
      await custSub.cancel();
      await custWs.sink.close();
    },
  );

  test(
    'LanClientService blocks SSRF, authenticates via Bearer, syncs live KOT, forwards mutations & logs out',
    () async {
      final client = LanClientService(
        repository: clientRepo,
        deviceId: 'admin-tab-1',
        deviceName: 'Admin Tablet',
        deviceRole: 'admin',
        initialBackoff: const Duration(milliseconds: 100),
      );
      addTearDown(() => client.dispose());

      // Anti-SSRF: public IPs, metadata IPs, and userinfo URLs are blocked!
      expect(await client.connect(host: '8.8.8.8', port: 8080), isFalse);
      expect(
        await client.connect(host: '169.254.169.254', port: 80),
        isFalse,
      );
      expect(
        await client.connectFromQr('http://user:pass@192.168.1.5:8080'),
        isFalse,
      );
      expect(await client.connectFromQr('file:///etc/passwd'), isFalse);

      // Connect pre-login (health + login-info)
      final reachable = await client.connect(
        host: '127.0.0.1',
        port: server.port,
      );
      expect(reachable, isTrue);
      expect(client.loginStaffDirectory.length, 5);

      // Authenticate via PIN -> stores Bearer token, bootstraps state, opens authenticated WS
      final authRes = await client.authenticatePinDetailed(
        username: 'admin',
        pin: '1234',
      );
      expect(authRes.isSuccess, isTrue);
      expect(client.hasAuthToken, isTrue);
      expect(clientRepo.state.tables.length, hostDb.tables.length);
      expect(clientRepo.state.menuItems.length, hostDb.menuItems.length);
      expect(clientRepo.state.lanStatus.isOnline, isTrue);

      // Host creates KOT -> authenticated client receives live WS KOT_CREATED
      final item = hostDb.menuItems.first;
      await hostRepo.createKot(
        KotOrder(
          id: 'kot-live-1',
          kotNumber: '',
          tableId: hostDb.tables.first.id,
          tableCode: hostDb.tables.first.code,
          source: KotSource.table,
          items: [
            OrderLineItem(
              menuItemId: item.id,
              name: item.name,
              qty: 2,
              unitPrice: item.price,
            ),
          ],
          createdByUserId: 'usr-waiter',
          createdByName: 'Waiter',
          createdAt: DateTime.now().toUtc(),
          updatedAt: DateTime.now().toUtc(),
        ),
      );

      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (!clientRepo.state.kots.any((k) => k.id == 'kot-live-1')) {
        if (DateTime.now().isAfter(deadline)) {
          fail('Client repository did not receive live KOT_CREATED event.');
        }
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }

      // Authenticated forwardMutation succeeds
      final forwarded = await client.forwardMutation(
        method: 'POST',
        path: '/api/menu/items',
        body: {
          'id': 'item-remote-1',
          'categoryId': hostDb.menuCategories.first.id,
          'name': 'Remote Masala Chai',
          'price': 60.0,
        },
      );
      expect(forwarded, isTrue);
      expect(hostDb.menuItems.any((i) => i.id == 'item-remote-1'), isTrue);

      // Logout revokes Bearer token on Host and clears local authToken
      final oldToken = client.authToken!;
      await client.logout();
      expect(client.hasAuthToken, isFalse);
      expect(
        (await getWithHeaders('/api/v1/bootstrap', bearerToken: oldToken))
            .statusCode,
        401,
      );
    },
  );

  test(
    'QR payload parsing (anti-SSRF), signed table URL builder & backup preview validation',
    () async {
      final encoded = LanNetworkUtils.buildQrConnectPayload(
        host: '192.168.1.42',
        port: 8080,
        restaurantName: 'PlateGrid Bistro',
        hostAlias: 'plategrid.local',
      );
      final parsed = LanNetworkUtils.parseQrConnectPayload(encoded);
      expect(parsed, isNotNull);
      expect(parsed!.host, '192.168.1.42');
      expect(parsed.port, 8080);
      expect(parsed.alias, 'plategrid.local');

      expect(
        LanNetworkUtils.parseQrConnectPayload('http://10.0.0.5:9090')?.host,
        '10.0.0.5',
      );
      expect(LanNetworkUtils.parseQrConnectPayload('http://8.8.8.8:8080'), isNull);
      expect(
        LanNetworkUtils.parseQrConnectPayload('http://user:pw@192.168.1.5:8080'),
        isNull,
      );
      expect(LanNetworkUtils.parseQrConnectPayload('ftp://192.168.1.5:21'), isNull);

      final signedUrl = LanNetworkUtils.buildSignedTableOrderUrl(
        host: '192.168.1.42',
        port: 8080,
        table: hostDb.tables.first,
        config: hostDb.config.copyWith(hostAlias: 'plategrid.local'),
      );
      expect(signedUrl, startsWith('http://plategrid.local:8080/order/T01?sig='));

      final backupJson = await hostDb.exportFullBackupJson(reason: 'test');
      final goodPreview = LanNetworkUtils.validateAndPreviewBackup(backupJson);
      expect(goodPreview.isValid, isTrue);
      expect(goodPreview.hasIntegrityHmac, isTrue);
      expect(goodPreview.counts['accounts'], 5);
      expect(goodPreview.counts['tables'], 8);

      final tampered = backupJson.replaceFirst('PlateGrid Bistro', 'Tampered Cafe');
      final badPreview = LanNetworkUtils.validateAndPreviewBackup(tampered);
      expect(badPreview.isValid, isFalse);
    },
  );

  test(
    'live HTTP + WS shift: validates KOT items, supports split-timing ready/serve endpoints, auto-completes partial void, and locks KOTs with 409 after bill settled & session closed',
    () async {
      final adminToken = await loginPinToken('admin', '1234');
      final waiterToken = await loginPinToken('waiter', '3333');
      final firstItem = hostDb.menuItems.first;
      final secondItem = hostDb.menuItems[1];

      // Connect a live staff WebSocket listener to observe real-time KOT_UPDATED pushes.
      final ws = await WebSocket.connect(
        wsUrl,
        headers: {'Authorization': 'Bearer $waiterToken'},
      );
      final wsEvents = <WsEvent>[];
      final wsSub = ws.listen((raw) {
        final decoded = jsonDecode(raw.toString()) as Map<String, dynamic>;
        wsEvents.add(WsEvent.fromJson(decoded));
      });
      addTearDown(() async {
        await wsSub.cancel();
        await ws.close();
      });

      Future<void> waitForWs(bool Function(WsEvent) predicate) async {
        final deadline = DateTime.now().add(const Duration(seconds: 3));
        while (DateTime.now().isBefore(deadline)) {
          if (wsEvents.any(predicate)) return;
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        fail('Timed out waiting for expected WebSocket event');
      }

      // 1. Backend validation rejects empty KOT items (400).
      final emptyKotRes = await postJson(
        '/api/v1/kots',
        {'tableId': 'tbl-t04', 'tableCode': 'T04', 'items': <dynamic>[]},
        bearerToken: waiterToken,
      );
      expect(emptyKotRes.statusCode, 400);

      // 2. Open an active table session on T04 and fire a 2-item KOT.
      final sessRes = await postJson(
        '/api/v1/sessions',
        {
          'sessionId': 'sess-split-live',
          'tableId': 'tbl-t04',
          'tableCode': 'T04',
          'status': 'waiterVerified',
          'guestCount': 2,
        },
        bearerToken: waiterToken,
      );
      expect(sessRes.statusCode, 201);

      final kotRes = await postJson(
        '/api/v1/kots',
        {
          'sessionId': 'sess-split-live',
          'tableId': 'tbl-t04',
          'tableCode': 'T04',
          'status': 'preparing',
          'items': [
            {
              'menuItemId': firstItem.id,
              'name': firstItem.name,
              'qty': 1,
              'unitPrice': firstItem.price,
              'gstPercent': firstItem.gstPercent,
            },
            {
              'menuItemId': secondItem.id,
              'name': secondItem.name,
              'qty': 2,
              'unitPrice': secondItem.price,
              'gstPercent': secondItem.gstPercent,
            },
          ],
        },
        bearerToken: waiterToken,
      );
      expect(kotRes.statusCode, 201);
      final kot = jsonDecode(kotRes.body) as Map<String, dynamic>;
      final kotId = kot['id'] as String;

      // 3. Early item #0 marked Ready -> still preparing, WS broadcasts KOT_UPDATED.
      wsEvents.clear();
      final ready0Res = await postJson(
        '/api/v1/kots/$kotId/items/0/ready',
        {},
        bearerToken: adminToken,
      );
      expect(ready0Res.statusCode, 200);
      final ready0Kot = jsonDecode(ready0Res.body) as Map<String, dynamic>;
      expect(ready0Kot['status'], 'preparing');
      expect(((ready0Kot['items'] as List)[0] as Map)['isDone'], isTrue);
      expect(((ready0Kot['items'] as List)[0] as Map)['readyAt'], isNotNull);
      expect(((ready0Kot['items'] as List)[1] as Map)['isDone'], isFalse);
      await waitForWs(
        (e) =>
            e.type == WsEventType.kotUpdated && e.payload['id'] == kotId,
      );

      // 4. Waiter serves only the ready item(s) -> item #0 served, item #1 still cooking.
      final serveReadyRes = await postJson(
        '/api/v1/kots/$kotId/serve-ready',
        {},
        bearerToken: waiterToken,
      );
      expect(serveReadyRes.statusCode, 200);
      final serveReadyKot =
          jsonDecode(serveReadyRes.body) as Map<String, dynamic>;
      expect(serveReadyKot['status'], 'preparing');
      expect(((serveReadyKot['items'] as List)[0] as Map)['isServed'], isTrue);
      expect(((serveReadyKot['items'] as List)[1] as Map)['isServed'], isFalse);

      // 5. Slow item #1 marked Ready -> auto-promotes KOT to ready.
      final ready1Res = await postJson(
        '/api/v1/kots/$kotId/items/1/ready',
        {},
        bearerToken: adminToken,
      );
      expect(ready1Res.statusCode, 200);
      final ready1Kot = jsonDecode(ready1Res.body) as Map<String, dynamic>;
      expect(ready1Kot['status'], 'ready');

      // 6. Serve slow item #1 -> KOT auto-transitions to served.
      final serve1Res = await postJson(
        '/api/v1/kots/$kotId/items/1/serve',
        {},
        bearerToken: waiterToken,
      );
      expect(serve1Res.statusCode, 200);
      final serve1Kot = jsonDecode(serve1Res.body) as Map<String, dynamic>;
      expect(serve1Kot['status'], 'served');

      // 7. Partial void auto-completion test on a second KOT in the same open session.
      final kot2Res = await postJson(
        '/api/v1/kots',
        {
          'sessionId': 'sess-split-live',
          'tableId': 'tbl-t04',
          'tableCode': 'T04',
          'status': 'preparing',
          'items': [
            {
              'menuItemId': firstItem.id,
              'name': firstItem.name,
              'qty': 1,
              'unitPrice': firstItem.price,
              'gstPercent': firstItem.gstPercent,
            },
            {
              'menuItemId': secondItem.id,
              'name': secondItem.name,
              'qty': 1,
              'unitPrice': secondItem.price,
              'gstPercent': secondItem.gstPercent,
            },
          ],
        },
        bearerToken: waiterToken,
      );
      expect(kot2Res.statusCode, 201);
      final kot2 = jsonDecode(kot2Res.body) as Map<String, dynamic>;
      final kot2Id = kot2['id'] as String;
      await postJson('/api/v1/kots/$kot2Id/items/0/serve', {}, bearerToken: waiterToken);
      final kot2Items = List<Map<String, dynamic>>.from(
        (kot2['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)),
      );
      kot2Items[0]['isServed'] = true;
      kot2Items[0]['isDone'] = true;
      kot2Items[1]['isVoided'] = true;
      kot2Items[1]['voidReason'] = 'Out of stock';
      final voidPartialRes = await putJson(
        '/api/v1/kots/$kot2Id',
        {'items': kot2Items},
        bearerToken: adminToken,
      );
      expect(voidPartialRes.statusCode, 200);
      expect((jsonDecode(voidPartialRes.body) as Map)['status'], 'served');

      // 8. Settle bill & close session -> ALL undo/modify/add-KOT attempts return 409!
      final billSubtotal = firstItem.price + secondItem.price * 2;
      final billTax = billSubtotal * (firstItem.gstPercent / 100);
      final billRes = await postJson(
        '/api/v1/bills',
        {
          'orderType': 'table',
          'sessionId': 'sess-split-live',
          'tableId': 'tbl-t04',
          'tableCode': 'T04',
          'items': [
            {
              'menuItemId': firstItem.id,
              'name': firstItem.name,
              'qty': 1,
              'unitPrice': firstItem.price,
              'gstPercent': firstItem.gstPercent,
            },
            {
              'menuItemId': secondItem.id,
              'name': secondItem.name,
              'qty': 2,
              'unitPrice': secondItem.price,
              'gstPercent': secondItem.gstPercent,
            },
          ],
          'subtotal': billSubtotal,
          'cgst': billTax / 2,
          'sgst': billTax / 2,
          'taxTotal': billTax,
          'grandTotal': billSubtotal + billTax,
          'paymentMode': 'cash',
          'cashReceived': billSubtotal + billTax,
        },
        bearerToken: adminToken,
      );
      expect(billRes.statusCode, 201);

      final closeRes = await postJson(
        '/api/v1/sessions/sess-split-live/close',
        {'reason': 'Bill settled'},
        bearerToken: adminToken,
      );
      expect(closeRes.statusCode, 200);

      expect(
        (await postJson(
          '/api/v1/kots/$kotId/status',
          {'status': 'ready'},
          bearerToken: adminToken,
        )).statusCode,
        409,
      );
      expect(
        (await postJson(
          '/api/v1/kots/$kotId/items/0/serve',
          {},
          bearerToken: adminToken,
        )).statusCode,
        409,
      );
      expect(
        (await postJson(
          '/api/v1/kots/$kotId/items/0/ready',
          {},
          bearerToken: adminToken,
        )).statusCode,
        409,
      );
      expect(
        (await putJson(
          '/api/v1/kots/$kotId',
          {'notes': 'tamper after close'},
          bearerToken: adminToken,
        )).statusCode,
        409,
      );
      expect(
        (await postJson(
          '/api/v1/kots',
          {
            'sessionId': 'sess-split-live',
            'tableId': 'tbl-t04',
            'tableCode': 'T04',
            'items': [
              {
                'menuItemId': firstItem.id,
                'name': firstItem.name,
                'qty': 1,
                'unitPrice': firstItem.price,
                'gstPercent': firstItem.gstPercent,
              },
            ],
          },
          bearerToken: waiterToken,
        )).statusCode,
        409,
      );
    },
  );

  });

  group('LanManagementScreen RBAC & Responsive UI', () {
    testWidgets(
      'LanManagementScreen enforces RBAC and renders without overflow across Phone, Tablet, and PC',
      (WidgetTester tester) async {
        final tempDir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('plategrid_lan_ui_'),
        );
        final uiDb = JsonDatabase(rootDirectory: tempDir!);
        await tester.runAsync(() => uiDb.init());
        addTearDown(() async {
          await tester.runAsync(() async {
            if (await tempDir.exists()) {
              await tempDir.delete(recursive: true);
            }
          });
        });

        // 1. Fail-closed when unauthenticated
        await tester.pumpWidget(
          ProviderScope(
            overrides: [jsonDatabaseProvider.overrideWithValue(uiDb)],
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: const Scaffold(body: LanManagementScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Restricted: LAN & Backup Admin Only'), findsOneWidget);

        // 2. Render as Admin across Phone (390x844), Tablet (820x1180), PC (1440x900)
        final admin = uiDb.accounts.firstWhere((a) => a.role == UserRole.admin);
        final sizes = <Size>[
          const Size(390, 844),
          const Size(820, 1180),
          const Size(1440, 900),
        ];

        for (final size in sizes) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          final container = ProviderContainer(
            overrides: [jsonDatabaseProvider.overrideWithValue(uiDb)],
          );
          container.read(appDataProvider.notifier).setCurrentUser(admin);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: PlateGridTheme.light(),
                home: const Scaffold(body: LanManagementScreen()),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('LAN Server & Backups'), findsOneWidget);
          expect(find.text('Network Security & IP Lock'), findsOneWidget);
          expect(find.text('HMAC-Signed Table QR URLs'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Unmount cleanly before disposing container
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          container.dispose();
        }
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );
  });
}
