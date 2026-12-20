import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/navigation/app_router.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/utils/utils.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';
import 'package:plategrid_local/features/accounts/accounts.dart';
import 'package:plategrid_local/features/customer_qr/customer_qr.dart';
import 'package:plategrid_local/features/lan_server/lan_server.dart';
import 'package:plategrid_local/features/tables/tables.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

void main() {
  group('PlateGrid Local Security Hardening & IP-in-URL Pen-Test Suite', () {
    late Directory tempDir;
    late JsonDatabase db;
    late CustomerWebAppRegistry registry;
    late AppDataRepository repo;
    late LanHostServer server;
    late http.Client httpClient;
    late String baseUrl;
    late String wsUrl;

    setUp(() async {
      HttpOverrides.global = null;
      tempDir = await Directory.systemTemp.createTemp('plategrid_sec_');
      db = JsonDatabase(rootDirectory: tempDir);
      await db.init();

      registry = CustomerWebAppRegistry();
      CustomerWebAppBundle.register(registry);

      repo = AppDataRepository(
        database: db,
        deviceId: 'sec-host',
        customerWebRegistry: registry,
      );
      server = LanHostServer(
        database: db,
        repository: repo,
        customerWebRegistry: registry,
        hostDeviceId: 'sec-host',
        authMaxFailures: 5,
        authLockoutBase: const Duration(seconds: 60),
      );
      repo.registerLanSyncDelegate(server);

      await server.start(
        port: 0,
        bindAddress: '127.0.0.1',
        advertisedIp: '127.0.0.1',
        wifiSsid: 'SecretCafeWifi',
      );
      baseUrl = 'http://127.0.0.1:${server.port}';
      wsUrl = 'ws://127.0.0.1:${server.port}/ws';
      httpClient = http.Client();
    });

    tearDown(() async {
      httpClient.close();
      await server.stop();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<http.Response> getReq(
      String path, {
      String? bearer,
      Map<String, String>? headers,
    }) {
      return httpClient.get(
        Uri.parse('$baseUrl$path'),
        headers: {
          if (bearer != null) 'Authorization': 'Bearer $bearer',
          ...?headers,
        },
      );
    }

    Future<http.Response> postReq(
      String path,
      Map<String, dynamic> body, {
      String? bearer,
      Map<String, String>? headers,
    }) {
      return httpClient.post(
        Uri.parse('$baseUrl$path'),
        headers: {
          'Content-Type': 'application/json',
          if (bearer != null) 'Authorization': 'Bearer $bearer',
          ...?headers,
        },
        body: jsonEncode(body),
      );
    }

    Future<http.Response> putReq(
      String path,
      Map<String, dynamic> body, {
      String? bearer,
    }) {
      return httpClient.put(
        Uri.parse('$baseUrl$path'),
        headers: {
          'Content-Type': 'application/json',
          if (bearer != null) 'Authorization': 'Bearer $bearer',
        },
        body: jsonEncode(body),
      );
    }

    Future<http.Response> deleteReq(String path, {String? bearer}) {
      return httpClient.delete(
        Uri.parse('$baseUrl$path'),
        headers: {if (bearer != null) 'Authorization': 'Bearer $bearer'},
      );
    }

    Future<String> loginPin(String username, String pin) async {
      final res = await postReq('/api/v1/auth/pin', {
        'username': username,
        'pin': pin,
      });
      expect(res.statusCode, 200, reason: 'Login failed: ${res.body}');
      return (jsonDecode(res.body) as Map<String, dynamic>)['token'] as String;
    }

    String signTable(String tableCodeOrId) {
      final table = db.tables.firstWhere(
        (t) =>
            t.code.toLowerCase() == tableCodeOrId.toLowerCase() ||
            t.id.toLowerCase() == tableCodeOrId.toLowerCase(),
      );
      return SecurityUtils.signTableQr(
        secret: db.config.qrSigningSecret,
        tableId: table.id,
        keyVersion: db.config.qrKeyVersion,
      );
    }

    test(
      '1. Unauthenticated 401 on all staff /api/v1/* routes and 403 RBAC + discount cap enforcement',
      () async {
        // Every protected GET endpoint must return 401 without Bearer token
        final protectedGets = <String>[
          '/api/v1/bootstrap',
          '/api/v1/config',
          '/api/v1/menu',
          '/api/v1/menu/categories',
          '/api/v1/tables',
          '/api/v1/accounts',
          '/api/v1/bills',
          '/api/v1/kots',
          '/api/v1/sessions',
          '/api/v1/expenses',
          '/api/v1/logs',
          '/api/v1/devices',
          '/api/v1/auth/sessions',
          '/api/v1/security/status',
        ];
        for (final path in protectedGets) {
          final res = await getReq(path);
          expect(res.statusCode, 401, reason: 'Expected 401 for GET $path');
        }

        // Protected POST/PUT/DELETE routes return 401 without Bearer token
        expect((await putReq('/api/v1/config', {'name': 'Hacked'})).statusCode, 401);
        expect((await postReq('/api/v1/menu', {'name': 'Hacked'})).statusCode, 401);
        expect((await postReq('/api/v1/tables', {'code': 'T99'})).statusCode, 401);
        expect((await postReq('/api/v1/accounts', {'username': 'x'})).statusCode, 401);
        expect((await postReq('/api/v1/bills', {'subtotal': 10})).statusCode, 401);
        expect((await postReq('/api/v1/bills/b1/void', {})).statusCode, 401);
        expect((await postReq('/api/v1/kots', {'items': []})).statusCode, 401);
        expect((await postReq('/api/v1/sessions/s1/waiter-verify', {})).statusCode, 401);
        expect((await postReq('/api/v1/sessions/s1/close', {})).statusCode, 401);
        expect((await postReq('/api/v1/expenses', {'title': 'x'})).statusCode, 401);
        expect((await postReq('/api/v1/logs', {'message': 'x'})).statusCode, 401);
        expect((await deleteReq('/api/v1/devices/dev-1')).statusCode, 401);
        expect((await postReq('/api/v1/security/ban-ip', {'ip': '192.168.1.9'})).statusCode, 401);
        expect((await postReq('/api/v1/security/rotate-qr-key', {})).statusCode, 401);
        expect((await postReq('/api/v1/security/revoke-all-tokens', {})).statusCode, 401);

        // RBAC 403 checks across Kitchen, Waiter, Cashier
        final waiterTok = await loginPin('waiter', '3333');
        final kitchenTok = await loginPin('kitchen', '4444');
        final cashierTok = await loginPin('cashier', '5555');

        // Kitchen denied menu, bills, accounts, expenses, logs, config, security
        expect((await postReq('/api/v1/menu', {'name': 'X', 'price': 10}, bearer: kitchenTok)).statusCode, 403);
        expect((await getReq('/api/v1/bills', bearer: kitchenTok)).statusCode, 403);
        expect((await postReq('/api/v1/accounts', {'username': 'hack'}, bearer: kitchenTok)).statusCode, 403);
        expect((await getReq('/api/v1/expenses', bearer: kitchenTok)).statusCode, 403);
        expect((await getReq('/api/v1/logs', bearer: kitchenTok)).statusCode, 403);
        expect((await putReq('/api/v1/config', {'name': 'Hack'}, bearer: kitchenTok)).statusCode, 403);
        expect((await getReq('/api/v1/security/status', bearer: kitchenTok)).statusCode, 403);

        // Waiter denied logs, expenses, accounts, config, security, rotate-qr-key
        expect((await getReq('/api/v1/logs', bearer: waiterTok)).statusCode, 403);
        expect((await getReq('/api/v1/expenses', bearer: waiterTok)).statusCode, 403);
        expect((await postReq('/api/v1/accounts', {'username': 'hack'}, bearer: waiterTok)).statusCode, 403);
        expect((await putReq('/api/v1/config', {'name': 'Hack'}, bearer: waiterTok)).statusCode, 403);
        expect((await postReq('/api/v1/security/rotate-qr-key', {}, bearer: waiterTok)).statusCode, 403);

        // Cashier denied accounts, menu edits, security, and over-cap discount (>10%)
        expect((await postReq('/api/v1/accounts', {'username': 'hack'}, bearer: cashierTok)).statusCode, 403);
        expect((await postReq('/api/v1/menu', {'name': 'X', 'price': 5}, bearer: cashierTok)).statusCode, 403);
        expect((await postReq('/api/v1/security/revoke-all-tokens', {}, bearer: cashierTok)).statusCode, 403);

        final overCapBill = await postReq(
          '/api/v1/bills',
          {
            'orderType': 'directCounter',
            'subtotal': 1000.0,
            'discountType': 'percent',
            'discountValue': 40.0,
            'discountAmount': 400.0,
            'grandTotal': 600.0,
            'items': const [],
          },
          bearer: cashierTok,
        );
        expect(overCapBill.statusCode, 403);

        // Negative grandTotal tampering rejected
        final negBill = await postReq(
          '/api/v1/bills',
          {
            'orderType': 'directCounter',
            'subtotal': 100.0,
            'grandTotal': -50.0,
            'items': const [],
          },
          bearer: cashierTok,
        );
        expect(negBill.statusCode, anyOf(400, 403));
      },
    );

    test(
      '2. Signed QR URL enforcement, HttpOnly SameSite=Strict cookie, zero raw IP in HTML, malformed cookie & fallback XSS guard',
      () async {
        final sigT01 = signTable('T01');

        // Unsigned and forged signatures rejected with 403
        expect((await getReq('/order/T01')).statusCode, 403);
        expect((await getReq('/order/T01?sig=forged_sig_123')).statusCode, 403);
        expect((await getReq('/api/v1/public/table/T01')).statusCode, 403);
        expect(
          (await getReq('/api/v1/public/table/T01', headers: {'X-Table-Sig': 'bad'})).statusCode,
          403,
        );

        // Cross-table signature T01 -> T02 rejected
        expect((await getReq('/order/T02?sig=$sigT01')).statusCode, 403);
        expect(
          (await getReq('/api/v1/public/table/T02', headers: {'X-Table-Sig': sigT01})).statusCode,
          403,
        );

        // Valid signed /order/T01?sig=... returns 200 + HttpOnly SameSite=Strict cookie + hardened HTML
        final okPage = await getReq('/order/T01?sig=$sigT01');
        expect(okPage.statusCode, 200);
        final setCookie = okPage.headers['set-cookie'] ?? '';
        expect(setCookie, contains('pg_tbl_sig='));
        expect(setCookie, contains('HttpOnly'));
        expect(setCookie, contains('SameSite=Strict'));
        expect(okPage.headers['referrer-policy'], 'no-referrer');
        expect(okPage.body, contains('<meta name="referrer" content="no-referrer">'));
        expect(okPage.body, contains('history.replaceState'));
        expect(okPage.body, contains('X-Session-Token'));
        expect(okPage.body, isNot(contains('?token=')));
        expect(okPage.body, isNot(contains('127.0.0.1')));
        expect(okPage.body, isNot(contains('http://')));
        expect(okPage.body, isNot(contains('https://')));

        // Cookie-only reload on /order/T01 & /api/v1/public/table/T01 works (after ?sig= stripped)
        final cookiePair = setCookie.split(';').first.trim();
        expect(
          (await getReq('/order/T01', headers: {'Cookie': cookiePair})).statusCode,
          200,
        );
        expect(
          (await getReq('/api/v1/public/table/T01', headers: {'Cookie': cookiePair})).statusCode,
          200,
        );
        // Cookie bound to T01 cannot unlock T02
        expect(
          (await getReq('/order/T02', headers: {'Cookie': cookiePair})).statusCode,
          403,
        );

        // Regression test #1: malformed percent-encoded cookie must fail closed (403, NOT 500)
        final malformedCookieRes = await getReq(
          '/order/T01',
          headers: {'Cookie': 'pg_tbl_sig=%ZZinvalid'},
        );
        expect(malformedCookieRes.statusCode, 403);

        // Regression test #2: HTML special chars in restaurant name must be escaped in 403 fallback page
        await db.saveConfig(
          db.config.copyWith(name: 'Spice <script>alert(1)</script> Bistro'),
        );
        final xssFallbackRes = await getReq('/order/T01');
        expect(xssFallbackRes.statusCode, 403);
        expect(xssFallbackRes.body, isNot(contains('<script>alert(1)</script>')));
        expect(xssFallbackRes.body, contains('&lt;script&gt;'));

        // Key rotation immediately invalidates old signature
        await server.rotateQrSigningKey();
        expect((await getReq('/order/T01?sig=$sigT01')).statusCode, 403);
        final freshSig = signTable('T01');
        expect((await getReq('/order/T01?sig=$freshSig')).statusCode, 200);
      },
    );

    test(
      '3. Customer session device-fp binding, ?token= query rejection, 409 active-table lock, token rotation & post-close replay block',
      () async {
        final sigT01 = signTable('T01');
        final item1 = db.menuItems.first;
        final item2 = db.menuItems[1];
        final waiterTok = await loginPin('waiter', '3333');
        final cashierTok = await loginPin('cashier', '5555');
        const fpA = 'client_fp_legit_device_aaaaaa1111';
        const fpEvil = 'client_fp_evil_attacker_999999';

        // Create signed draft bound to fpA
        final draftRes = await postReq(
          '/api/v1/public/session/draft',
          {
            'tableId': 'T01',
            'items': [
              {'menuItemId': item1.id, 'qty': 1},
            ],
          },
          headers: {'X-Table-Sig': sigT01, 'X-Client-Fp': fpA},
        );
        expect(draftRes.statusCode, 201);
        final draftBody = jsonDecode(draftRes.body) as Map<String, dynamic>;
        final sessionId = draftBody['sessionId'] as String;
        final draftToken = draftBody['token'] as String;

        // Query-string ?token= MUST be rejected (403)
        expect(
          (await getReq(
            '/api/v1/public/session/$sessionId?token=$draftToken',
            headers: {'X-Client-Fp': fpA},
          )).statusCode,
          403,
        );

        // Wrong device fingerprint MUST be rejected (403)
        expect(
          (await getReq(
            '/api/v1/public/session/$sessionId',
            headers: {'X-Session-Token': draftToken, 'X-Client-Fp': fpEvil},
          )).statusCode,
          403,
        );

        // Waiter verifies session -> rotates token
        final verifyRes = await postReq(
          '/api/v1/sessions/$sessionId/waiter-verify',
          {'token': draftToken},
          bearer: waiterTok,
        );
        expect(verifyRes.statusCode, 200);

        // Active-table hijack attempt from another guest returns 409 Conflict
        final hijackRes = await postReq(
          '/api/v1/public/session/draft',
          {
            'tableId': 'T01',
            'items': [
              {'menuItemId': item1.id, 'qty': 1},
            ],
          },
          headers: {'X-Table-Sig': sigT01, 'X-Client-Fp': fpEvil},
        );
        expect(hijackRes.statusCode, 409);

        // Evil device CANNOT claim rotatedToken even if it steals old draftToken (403)
        expect(
          (await getReq(
            '/api/v1/public/session/$sessionId',
            headers: {'X-Session-Token': draftToken, 'X-Client-Fp': fpEvil},
          )).statusCode,
          403,
        );

        // Legit device claims rotatedToken ONCE
        final claim1 = await getReq(
          '/api/v1/public/session/$sessionId',
          headers: {'X-Session-Token': draftToken, 'X-Client-Fp': fpA},
        );
        expect(claim1.statusCode, 200);
        final rotatedToken =
            (jsonDecode(claim1.body) as Map<String, dynamic>)['rotatedToken']
                as String;
        expect(rotatedToken, isNot(equals(draftToken)));

        // Second claim with old draftToken is rejected (403)
        expect(
          (await getReq(
            '/api/v1/public/session/$sessionId',
            headers: {'X-Session-Token': draftToken, 'X-Client-Fp': fpA},
          )).statusCode,
          403,
        );

        // Self-order with rotatedToken from wrong device fails (403); legit device succeeds (201)
        expect(
          (await postReq(
            '/api/v1/public/session/$sessionId/self-order',
            {
              'items': [
                {'menuItemId': item2.id, 'qty': 1},
              ],
            },
            headers: {'X-Session-Token': rotatedToken, 'X-Client-Fp': fpEvil},
          )).statusCode,
          403,
        );
        expect(
          (await postReq(
            '/api/v1/public/session/$sessionId/self-order',
            {
              'items': [
                {'menuItemId': item2.id, 'qty': 1},
              ],
            },
            headers: {'X-Session-Token': rotatedToken, 'X-Client-Fp': fpA},
          )).statusCode,
          201,
        );

        // Close session -> post-close replay blocked (403)
        expect(
          (await postReq(
            '/api/v1/sessions/$sessionId/close',
            {'reason': 'Paid'},
            bearer: cashierTok,
          )).statusCode,
          200,
        );
        expect(
          (await postReq(
            '/api/v1/public/session/$sessionId/self-order',
            {
              'items': [
                {'menuItemId': item1.id, 'qty': 1},
              ],
            },
            headers: {'X-Session-Token': rotatedToken, 'X-Client-Fp': fpA},
          )).statusCode,
          403,
        );
        expect(
          (await getReq(
            '/api/v1/public/session/$sessionId',
            headers: {'X-Session-Token': rotatedToken, 'X-Client-Fp': fpA},
          )).statusCode,
          403,
        );
      },
    );

    test(
      '4. Anti-DNS-rebinding Host check, CSRF Origin block, security headers, minimal health, X-Forwarded-For immunity & ban-IP',
      () async {
        // Strict security headers & minimal unauthenticated /api/v1/health
        final healthRes = await getReq(
          '/api/v1/health',
          headers: {
            // Spoofed proxy headers must be completely ignored (socket is loopback)
            'X-Forwarded-For': '8.8.8.8',
            'X-Real-IP': '1.2.3.4',
          },
        );
        expect(healthRes.statusCode, 200);
        expect(healthRes.headers['referrer-policy'], 'no-referrer');
        expect(healthRes.headers['x-content-type-options'], 'nosniff');
        expect(healthRes.headers['x-frame-options'], 'DENY');
        expect(healthRes.headers['cross-origin-resource-policy'], 'same-origin');
        expect(healthRes.headers['permissions-policy'], isNotEmpty);
        expect(healthRes.headers['content-security-policy'], contains("default-src 'none'"));
        expect(healthRes.headers['cache-control'], contains('no-store'));
        expect(healthRes.headers['server'], isNull);
        expect(healthRes.headers['x-powered-by'], isNull);
        expect(healthRes.headers['access-control-allow-origin'], isNull);

        final healthMap = jsonDecode(healthRes.body) as Map<String, dynamic>;
        expect(healthMap['ok'], isTrue);
        expect(healthMap.containsKey('lanIp'), isFalse);
        expect(healthMap.containsKey('ssid'), isFalse);
        expect(healthMap.containsKey('port'), isFalse);
        expect(healthMap.containsKey('activeDevices'), isFalse);
        expect(healthRes.body, isNot(contains('SecretCafeWifi')));
        expect(healthRes.body, isNot(contains(db.config.qrSigningSecret)));

        // Anti-DNS-rebinding Host header rejection
        final evilHostRes = await getReq(
          '/api/v1/health',
          headers: {'Host': 'attacker.evil.test:${server.port}'},
        );
        expect(evilHostRes.statusCode, 403);

        // Cross-origin POST & OPTIONS blocked
        final evilPostRes = await postReq(
          '/api/v1/auth/pin',
          {'username': 'admin', 'pin': '1234'},
          headers: {'Origin': 'https://evil.example'},
        );
        expect(evilPostRes.statusCode, 403);
        expect(evilPostRes.headers['access-control-allow-origin'], isNull);

        // Banned IP lifecycle (persists non-loopback IP, refuses loopback ban)
        final adminTok = await loginPin('admin', '1234');
        expect(
          (await postReq(
            '/api/v1/security/ban-ip',
            {'ip': '127.0.0.1', 'reason': 'Self ban attempt'},
            bearer: adminTok,
          )).statusCode,
          400,
        );
        final banRes = await postReq(
          '/api/v1/security/ban-ip',
          {'ip': '192.168.1.99', 'reason': 'Rogue scanner'},
          bearer: adminTok,
        );
        expect(banRes.statusCode, 200);
        expect(db.config.bannedIps, contains('192.168.1.99'));
        expect(
          db.logs.any(
            (l) =>
                l.action == 'IP_BANNED' &&
                l.severity == AuditSeverity.critical,
          ),
          isTrue,
        );

        // Verify RFC1918 & /24 subnet lock helpers
        expect(PgValidators.isPrivateLanIpv4('192.168.1.45'), isTrue);
        expect(PgValidators.isPrivateLanIpv4('10.0.0.5'), isTrue);
        expect(PgValidators.isPrivateLanIpv4('172.16.5.2'), isTrue);
        expect(PgValidators.isPrivateLanIpv4('8.8.8.8'), isFalse);
        expect(PgValidators.isPrivateLanIpv4('169.254.169.254'), isFalse);
        expect(PgValidators.isSameSubnet24('192.168.1.10', '192.168.1.88'), isTrue);
        expect(PgValidators.isSameSubnet24('192.168.1.10', '192.168.2.88'), isFalse);
      },
    );

    test(
      '5. Brute-force 429 lockout + Retry-After + CRITICAL log, logout & revoke-all token revocation',
      () async {
        final adminTok = await loginPin('admin', '1234');
        final waiterTok = await loginPin('waiter', '3333');

        // Logout immediately revokes waiterTok
        expect(
          (await postReq('/api/v1/auth/logout', {}, bearer: waiterTok)).statusCode,
          200,
        );
        expect(
          (await getReq('/api/v1/bootstrap', bearer: waiterTok)).statusCode,
          401,
        );

        // Revoke-all immediately invalidates adminTok too
        expect(
          (await postReq(
            '/api/v1/security/revoke-all-tokens',
            {'reason': 'Shift rotation'},
            bearer: adminTok,
          )).statusCode,
          200,
        );
        expect(
          (await getReq('/api/v1/bootstrap', bearer: adminTok)).statusCode,
          401,
        );

        // 5 failed PIN attempts -> 429 + Retry-After + CRITICAL AUTH_LOCKOUT_TRIGGERED log
        for (var i = 0; i < 4; i++) {
          final failRes = await postReq('/api/v1/auth/pin', {
            'username': 'admin',
            'pin': '0000',
          });
          expect(failRes.statusCode, 401);
        }
        final lockedRes = await postReq('/api/v1/auth/pin', {
          'username': 'admin',
          'pin': '0000',
        });
        expect(lockedRes.statusCode, 429);
        expect(int.tryParse(lockedRes.headers['retry-after'] ?? ''), greaterThan(0));
        expect(
          db.logs.any(
            (l) =>
                l.action == 'AUTH_LOCKOUT_TRIGGERED' &&
                l.severity == AuditSeverity.critical,
          ),
          isTrue,
        );
      },
    );

    test(
      '6. Scoped WebSocket /ws blocks unauthenticated clients and isolates customer from staff events',
      () async {
        Future<void> waitUntil(bool Function() cond) async {
          final end = DateTime.now().add(const Duration(seconds: 4));
          while (!cond()) {
            if (DateTime.now().isAfter(end)) fail('Timed out waiting for WS');
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
        }

        // Unauthenticated staff WS rejected
        final rogueWs = WebSocketChannel.connect(Uri.parse(wsUrl));
        await rogueWs.ready;
        final rogueMsgs = <Map<String, dynamic>>[];
        final rogueDone = Completer<void>();
        final rogueSub = rogueWs.stream.listen(
          (m) => rogueMsgs.add(jsonDecode(m.toString()) as Map<String, dynamic>),
          onDone: () {
            if (!rogueDone.isCompleted) rogueDone.complete();
          },
        );
        rogueWs.sink.add(
          jsonEncode({'type': 'REGISTER', 'role': 'admin', 'deviceId': 'evil'}),
        );
        await rogueDone.future.timeout(const Duration(seconds: 3));
        expect(rogueMsgs.any((m) => m['type'] == 'AUTH_ERROR'), isTrue);
        await rogueSub.cancel();

        // Unsigned customer WS rejected
        final badCustWs = WebSocketChannel.connect(Uri.parse(wsUrl));
        await badCustWs.ready;
        final badCustMsgs = <Map<String, dynamic>>[];
        final badCustDone = Completer<void>();
        final badCustSub = badCustWs.stream.listen(
          (m) => badCustMsgs.add(jsonDecode(m.toString()) as Map<String, dynamic>),
          onDone: () {
            if (!badCustDone.isCompleted) badCustDone.complete();
          },
        );
        badCustWs.sink.add(
          jsonEncode({'type': 'REGISTER', 'role': 'customer', 'tableId': 'T01'}),
        );
        await badCustDone.future.timeout(const Duration(seconds: 3));
        expect(badCustMsgs.any((m) => m['type'] == 'AUTH_ERROR'), isTrue);
        await badCustSub.cancel();

        // Valid signed customer WS on T01 receives MENU_UPDATED only — NEVER BILL_CREATED, LOG_ADDED, ACCOUNT_UPDATED, DEVICE_LIST_UPDATED
        final sigT01 = signTable('T01');
        final custWs = WebSocketChannel.connect(Uri.parse(wsUrl));
        await custWs.ready;
        final custMsgs = <Map<String, dynamic>>[];
        final custSub = custWs.stream.listen((m) {
          if (m is String) custMsgs.add(jsonDecode(m) as Map<String, dynamic>);
        });
        custWs.sink.add(
          jsonEncode({
            'type': 'REGISTER',
            'role': 'customer',
            'tableId': 'T01',
            'tableSig': sigT01,
          }),
        );
        await waitUntil(() => custMsgs.any((m) => m['type'] == 'REGISTERED'));

        // Trigger sensitive staff actions as Admin
        final adminTok = await loginPin('admin', '1234');
        await postReq(
          '/api/v1/bills',
          {
            'orderType': 'directCounter',
            'subtotal': 200.0,
            'grandTotal': 210.0,
            'items': const [],
          },
          bearer: adminTok,
        );
        await postReq(
          '/api/v1/expenses',
          {
            'title': 'Secret Supplier Cost',
            'category': 'Supplies',
            'amount': 500.0,
            'paymentMode': 'cash',
          },
          bearer: adminTok,
        );
        await postReq(
          '/api/v1/menu',
          {
            'id': 'item-sec-ws',
            'categoryId': db.menuCategories.first.id,
            'name': 'Masala Chai',
            'price': 50.0,
          },
          bearer: adminTok,
        );

        await waitUntil(
          () => custMsgs.any((m) => m['type'] == WsEventType.menuUpdated),
        );
        expect(
          custMsgs.any((m) => m['type'] == WsEventType.billCreated),
          isFalse,
        );
        expect(
          custMsgs.any((m) => m['type'] == WsEventType.logAdded),
          isFalse,
        );
        expect(
          custMsgs.any((m) => m['type'] == WsEventType.expenseUpdated),
          isFalse,
        );
        expect(
          custMsgs.any((m) => m['type'] == WsEventType.deviceListUpdated),
          isFalse,
        );

        await custSub.cancel();
        await custWs.sink.close();
      },
    );

    test(
      '7. LAN client anti-SSRF, CSV formula neutralization, backup size/HMAC checks & logo byte validation',
      () async {
        // Anti-SSRF URL validation
        expect(LanNetworkUtils.parseQrConnectPayload('http://8.8.8.8:8080'), isNull);
        expect(LanNetworkUtils.parseQrConnectPayload('http://169.254.169.254:80'), isNull);
        expect(LanNetworkUtils.parseQrConnectPayload('http://evil.com:8080'), isNull);
        expect(LanNetworkUtils.parseQrConnectPayload('http://user:pass@192.168.1.10:8080'), isNull);
        expect(LanNetworkUtils.parseQrConnectPayload('file:///etc/passwd'), isNull);
        expect(LanNetworkUtils.parseQrConnectPayload('ftp://192.168.1.10:21'), isNull);

        expect(LanNetworkUtils.parseQrConnectPayload('http://192.168.1.10:8080')?.host, '192.168.1.10');
        expect(LanNetworkUtils.parseQrConnectPayload('http://10.0.0.5:8080')?.host, '10.0.0.5');
        expect(LanNetworkUtils.parseQrConnectPayload('http://plategrid.local:8080')?.host, 'plategrid.local');
        expect(LanNetworkUtils.parseQrConnectPayload('http://127.0.0.1:8080')?.host, '127.0.0.1');

        // LanClientService rejects SSRF connect attempts immediately
        final lanClient = LanClientService(
          repository: repo,
          deviceId: 'ssrf-test-client',
        );
        addTearDown(lanClient.dispose);
        expect(await lanClient.connect(host: '8.8.8.8', port: 8080), isFalse);
        expect(await lanClient.connect(host: '169.254.169.254', port: 80), isFalse);
        expect(await lanClient.connect(host: 'evil.com', port: 8080), isFalse);

        // CSV formula-injection neutralization
        expect(CsvJsonUtils.escapeCsvCell('=SUM(A1:A2)'), "'=SUM(A1:A2)");
        expect(
          CsvJsonUtils.escapeCsvCell('=CMD("calc")'),
          '"\'=CMD(""calc"")"',
        );
        expect(CsvJsonUtils.escapeCsvCell('+2+3'), startsWith("'+2+3"));
        expect(CsvJsonUtils.escapeCsvCell('@SUM(A1:A2)'), startsWith("'@SUM"));
        expect(CsvJsonUtils.escapeCsvCell('-cmd|x'), startsWith("'-cmd"));
        expect(CsvJsonUtils.escapeCsvCell('\t=1+1'), contains("'\t=1+1"));
        // Plain negative numbers preserved for accounting spreadsheets
        expect(CsvJsonUtils.escapeCsvCell('-42.50'), '-42.50');

        // Backup passphrase HMAC tamper rejection & 25MB size cap
        final signedBackup = await db.exportFullBackupJson(
          reason: 'sec_test',
          passphrase: 'strong-local-secret',
        );
        expect(signedBackup, contains('integrityHmacSha256'));
        expect(
          () => db.restoreFromBackupJson(signedBackup, passphrase: 'wrong'),
          throwsA(isA<BackupValidationException>()),
        );
        expect(
          () => db.restoreFromBackupJson(signedBackup),
          throwsA(isA<BackupValidationException>()),
        );

        // Logo magic-byte rejection (spoofed SVG / HTML payload)
        final svgBase64 = base64Encode(utf8.encode('<svg onload=alert(1)></svg>'));
        expect(QrPdfService.decodeLogoBytes(svgBase64), isNull);

        // Printed table tent masks raw IP and strips ?sig= by default
        final t01 = db.tables.firstWhere((t) => t.code == 'T01');
        final signedUrl = QrPdfService.buildSignedOrderUrl(
          host: '192.168.1.42',
          port: 8080,
          table: t01,
          config: db.config,
        );
        expect(signedUrl, contains('?sig='));
        final displayLabel = QrPdfService.buildPrintedCaption(
          table: t01,
          orderUrl: signedUrl,
          config: db.config.copyWith(maskHostIpInUi: true),
          maskRawIp: true,
        );
        expect(displayLabel, isNot(contains('192.168.1.42')));
        expect(displayLabel, isNot(contains('sig=')));

        final pdfBytes = await QrPdfService.buildSingleTablePdf(
          item: QrTentPrintItem(
            table: t01,
            orderUrl: signedUrl,
            maskUrlOnTent: true,
          ),
          config: db.config.copyWith(maskHostIpInUi: true),
        );
        expect(utf8.decode(pdfBytes.take(5).toList()), '%PDF-');
      },
    );

    testWidgets(
      '8. Route-level RBAC guards and UI IP masking across AdaptiveShell & LoginScreen',
      (tester) async {
        // Pure route RBAC matrix verification
        final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
        final waiter = db.accounts.firstWhere((a) => a.role == UserRole.waiter);
        final kitchen = db.accounts.firstWhere((a) => a.role == UserRole.kitchen);
        final cashier = db.accounts.firstWhere((a) => a.role == UserRole.cashier);

        expect(canAccessRoute(null, AppRoutes.dashboard), isFalse);
        expect(canAccessRoute(admin, AppRoutes.accounts), isTrue);
        expect(canAccessRoute(admin, AppRoutes.lan), isTrue);
        expect(canAccessRoute(admin, AppRoutes.logs), isTrue);

        expect(canAccessRoute(waiter, AppRoutes.accounts), isFalse);
        expect(canAccessRoute(waiter, AppRoutes.lan), isFalse);
        expect(canAccessRoute(waiter, AppRoutes.logs), isFalse);
        expect(canAccessRoute(waiter, AppRoutes.reports), isFalse);
        expect(canAccessRoute(waiter, AppRoutes.menu), isFalse);
        expect(canAccessRoute(waiter, AppRoutes.qrStudio), isFalse);

        expect(canAccessRoute(kitchen, AppRoutes.kds), isTrue);
        expect(canAccessRoute(kitchen, AppRoutes.bills), isFalse);
        expect(canAccessRoute(kitchen, AppRoutes.directBill), isFalse);
        expect(canAccessRoute(kitchen, AppRoutes.accounts), isFalse);
        expect(canAccessRoute(kitchen, AppRoutes.tables), isFalse);

        expect(canAccessRoute(cashier, AppRoutes.directBill), isTrue);
        expect(canAccessRoute(cashier, AppRoutes.accounts), isFalse);
        expect(canAccessRoute(cashier, AppRoutes.logs), isFalse);
        expect(canAccessRoute(cashier, AppRoutes.lan), isFalse);

        // LanStatus IP masking contract
        const lanStatus = LanStatus(
          mode: AppMode.host,
          isOnline: true,
          hostIp: '192.168.1.42',
          port: 8080,
          maskHostIp: true,
        );
        expect(
          lanStatus.displayEndpoint(isAdminOrManager: false),
          isNot(contains('192.168.1.42')),
        );
        expect(
          lanStatus.displayEndpoint(isAdminOrManager: true),
          '192.168.1.42:8080',
        );

        // AdaptiveShell hides raw IP from Waiter on desktop viewport
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            theme: PlateGridTheme.light(),
            home: AdaptiveShell(
              currentRoute: AppRoutes.waiter,
              navItems: buildPlateGridNavItems(repo.state),
              currentUser: waiter,
              lanStatus: lanStatus,
              maskHostIp: true,
              onNavigate: (_) {},
              onLogout: () {},
              child: const Center(child: Text('Waiter Home')),
            ),
          ),
        );
        await tester.pump();
        expect(find.textContaining('192.168.1.42'), findsNothing);
        expect(tester.takeException(), isNull);

        // LoginScreen masks raw LAN IP for unauthenticated terminals
        final container = ProviderContainer(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);
        container.read(appDataProvider.notifier).setLanStatus(lanStatus);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: const LoginScreen(),
            ),
          ),
        );
        await tester.pump();
        expect(find.textContaining('192.168.1.42'), findsNothing);
        expect(find.textContaining('Demo PIN'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
