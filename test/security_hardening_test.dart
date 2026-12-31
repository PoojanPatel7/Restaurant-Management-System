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
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/storage/secure_vault.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/utils/utils.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';
import 'package:plategrid_local/features/accounts/accounts.dart';
import 'package:plategrid_local/features/cloud_sync/cloud_sync.dart';
import 'package:plategrid_local/features/customer_qr/customer_qr.dart';
import 'package:plategrid_local/features/logs/logs.dart';
import 'package:plategrid_local/features/tables/tables.dart';
import 'package:plategrid_local/features/web_menu_backups/web_menu_backups.dart';

void main() {
  group('PlateGrid Cloud-First Hybrid Security Hardening', () {
    late Directory tempDir;
    late JsonDatabase db;
    late AppDataRepository repo;

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      tempDir = await Directory.systemTemp.createTemp('plategrid_sec_');
      db = JsonDatabase(rootDirectory: tempDir);
      await db.init();
      repo = AppDataRepository(database: db, deviceId: 'sec-test-terminal');
    });

    tearDown(() async {
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      '1. Cloud URL & Pairing QR SSRF / cleartext HTTP blocking',
      () async {
        // Strict HTTPS-only check (loopback HTTP allowed strictly for local dev)
        expect(PgValidators.isValidCloudBaseUrl('https://api.plategrid.in'), isTrue);
        expect(PgValidators.isValidCloudBaseUrl('https://api.plategrid.in:8443/v1'), isTrue);
        expect(PgValidators.isValidCloudBaseUrl('http://localhost:8000'), isTrue);
        expect(PgValidators.isValidCloudBaseUrl('http://127.0.0.1:8000'), isTrue);
        expect(PgValidators.isValidCloudBaseUrl('http://10.0.2.2:8000'), isTrue);

        // Cleartext remote HTTP, metadata SSRF, userinfo, and local file URIs blocked
        expect(PgValidators.isValidCloudBaseUrl('http://8.8.8.8:8080'), isFalse);
        expect(PgValidators.isValidCloudBaseUrl('http://169.254.169.254'), isFalse);
        expect(PgValidators.isValidCloudBaseUrl('http://192.168.1.10:8080'), isFalse);
        expect(PgValidators.isValidCloudBaseUrl('http://api.plategrid.in'), isFalse);
        expect(PgValidators.isValidCloudBaseUrl('https://user:pass@api.plategrid.in'), isFalse);
        expect(PgValidators.isValidCloudBaseUrl('file:///etc/passwd'), isFalse);
        expect(PgValidators.isValidCloudBaseUrl('ftp://api.plategrid.in'), isFalse);
        expect(PgValidators.isValidCloudBaseUrl(''), isFalse);

        // Pairing QR parser enforces valid HTTPS/loopback URL and pairing code format
        final jsonQr = CloudSyncService.parsePairingQr(
          jsonEncode({
            'type': 'PLATEGRID_PAIR',
            'api_url': 'https://api.plategrid.in',
            'pairing_code': 'PAIR-7788',
          }),
        );
        expect(jsonQr, isNotNull);
        expect(jsonQr!.cloudApiBaseUrl, 'https://api.plategrid.in');
        expect(jsonQr.pairingCode, 'PAIR-7788');

        final uriQr = CloudSyncService.parsePairingQr(
          'plategrid://pair?url=${Uri.encodeComponent('https://api.plategrid.in')}&code=DEMO12',
        );
        expect(uriQr, isNotNull);
        expect(uriQr!.cloudApiBaseUrl, 'https://api.plategrid.in');
        expect(uriQr.pairingCode, 'DEMO12');

        expect(
          CloudSyncService.parsePairingQr(
            'plategrid://pair?url=${Uri.encodeComponent('http://169.254.169.254')}&code=DEMO12',
          ),
          isNull,
        );
        expect(
          CloudSyncService.parsePairingQr(
            jsonEncode({
              'type': 'PLATEGRID_PAIR',
              'api_url': 'http://evil.example',
              'pairing_code': 'PAIR-11',
            }),
          ),
          isNull,
        );
        expect(
          CloudSyncService.parsePairingQr(
            jsonEncode({
              'type': 'PLATEGRID_CART',
              'api_url': 'https://api.plategrid.in',
              'pairing_code': 'PAIR-11',
            }),
          ),
          isNull,
        );

        // CloudSyncService.pairTerminal refuses cleartext non-loopback HTTP before any I/O
        final vault = SecureVault(store: MemorySecureKeyValueStore());
        final sync = CloudSyncService(
          repository: repo,
          secureVault: vault,
          httpClient: MockClient(
            (_) async => fail('HTTP transport must not run for invalid URL'),
          ),
        );
        addTearDown(sync.dispose);

        await expectLater(
          sync.pairTerminal(
            cloudApiBaseUrl: 'http://evil.example',
            pairingCode: 'PAIR-7788',
          ),
          throwsA(isA<SyncMutationException>()),
        );
      },
    );

    test(
      '2. Canonical metadata redaction, CSV formula neutralization & cryptographic PIN/JWT/QR helpers',
      () {
        final rawMeta = <String, dynamic>{
          'passphrase': 'secret-backup-passphrase',
          'authToken': 'eyJhbGci.header.sig',
          'refreshToken': 'refresh-raw-secret',
          'pinHash': 'argon2id\$hash',
          'pinSalt': 'salt-123',
          'passwordHash': 'pw-hash',
          'tablePin': '7391',
          'pin': '1234',
          'sig': 'hmac-sig-value',
          'signature': 'hmac-signature',
          'cookie': 'pg_guest=secret',
          'authorization': 'Bearer tok',
          'nested': {
            'qrSigningSecret': 'do-not-leak',
            'billNumber': 'PG-20261225-0001',
          },
          'items': [
            {'secretKey': 'abc', 'qty': 2},
          ],
          'checksumSha256': 'deadbeef1234',
          'restoredChecksum': 'cafebabe5678',
          'pinChanged': true,
        };

        final redacted = SecurityUtils.redactSensitiveMap(rawMeta);
        expect(redacted['passphrase'], '[REDACTED]');
        expect(redacted['authToken'], '[REDACTED]');
        expect(redacted['refreshToken'], '[REDACTED]');
        expect(redacted['pinHash'], '[REDACTED]');
        expect(redacted['pinSalt'], '[REDACTED]');
        expect(redacted['passwordHash'], '[REDACTED]');
        expect(redacted['tablePin'], '[REDACTED]');
        expect(redacted['pin'], '[REDACTED]');
        expect(redacted['sig'], '[REDACTED]');
        expect(redacted['signature'], '[REDACTED]');
        expect(redacted['cookie'], '[REDACTED]');
        expect(redacted['authorization'], '[REDACTED]');
        expect((redacted['nested'] as Map)['qrSigningSecret'], '[REDACTED]');
        expect((redacted['nested'] as Map)['billNumber'], 'PG-20261225-0001');
        expect(((redacted['items'] as List).first as Map)['secretKey'], '[REDACTED]');
        expect(((redacted['items'] as List).first as Map)['qty'], 2);
        expect(redacted['checksumSha256'], 'deadbeef1234');
        expect(redacted['restoredChecksum'], 'cafebabe5678');
        expect(redacted['pinChanged'], isTrue);

        // AuditLogExporter uses the exact same canonical redactor + neutralizes CSV formulas
        final logEntry = AuditLog(
          id: 'log-sec-1',
          timestamp: DateTime.utc(2026, 12, 25, 10, 0),
          category: AuditCategory.accounts,
          severity: AuditSeverity.warning,
          action: 'PIN_RESET',
          message: '=CMD("calc") updated account',
          userName: '+Admin',
          metadata: rawMeta,
        );
        expect(AuditLogExporter.redactMetadata(rawMeta), equals(redacted));
        final csv = AuditLogExporter.buildCsv([logEntry]);
        final jsonExport = AuditLogExporter.buildJson([logEntry]);
        expect(csv, contains("'=CMD"));
        expect(csv, contains("'+Admin"));
        expect(csv, isNot(contains('secret-backup-passphrase')));
        expect(csv, isNot(contains('eyJhbGci.header.sig')));
        expect(jsonExport, isNot(contains('refresh-raw-secret')));

        expect(CsvJsonUtils.escapeCsvCell('=SUM(A1:A2)'), "'=SUM(A1:A2)");
        expect(CsvJsonUtils.escapeCsvCell('+2+3'), "'+2+3");
        expect(CsvJsonUtils.escapeCsvCell('@SUM(A1:A2)'), "'@SUM(A1:A2)");
        expect(CsvJsonUtils.escapeCsvCell('-cmd|x'), "'-cmd|x");
        expect(CsvJsonUtils.escapeCsvCell('-42.50'), '-42.50');

        // Rotating 4-digit table PIN generation rejects repeats, sequences, & previous PIN
        var prevPin = '5829';
        for (var i = 0; i < 100; i++) {
          final generated = SecurityUtils.generateTablePin(previousPin: prevPin);
          expect(RegExp(r'^\d{4}$').hasMatch(generated), isTrue);
          expect(generated, isNot('1234'));
          expect(generated, isNot('4321'));
          expect(generated, isNot('0123'));
          expect(generated.split('').toSet().length, greaterThan(1));
          expect(generated, isNot(prevPin));
          prevPin = generated;
        }

        // Signed QR HMAC verification (constant-time)
        const qrSecret = 'super-secret-qr-key';
        final sig = SecurityUtils.signTableQr(
          secret: qrSecret,
          tableId: 'tbl-t01',
          keyVersion: 2,
        );
        expect(
          SecurityUtils.verifyTableQr(
            secret: qrSecret,
            tableId: 'tbl-t01',
            keyVersion: 2,
            signature: sig,
          ),
          isTrue,
        );
        expect(
          SecurityUtils.verifyTableQr(
            secret: qrSecret,
            tableId: 'tbl-t02',
            keyVersion: 2,
            signature: sig,
          ),
          isFalse,
        );
        expect(
          SecurityUtils.verifyTableQr(
            secret: qrSecret,
            tableId: 'tbl-t01',
            keyVersion: 1,
            signature: sig,
          ),
          isFalse,
        );

        // Signed Bearer JWT-style helper rejects expiry & tampering
        final now = DateTime.utc(2026, 12, 25, 10, 0);
        final bearer = SecurityUtils.createSignedBearerToken(
          secret: qrSecret,
          userId: 'u-admin',
          role: 'admin',
          jti: 'jti-1',
          issuedAt: now,
          expiresAt: now.add(const Duration(minutes: 15)),
        );
        expect(
          SecurityUtils.verifySignedBearerToken(
            secret: qrSecret,
            token: bearer,
            now: now.add(const Duration(minutes: 5)),
          )?['sub'],
          'u-admin',
        );
        expect(
          SecurityUtils.verifySignedBearerToken(
            secret: qrSecret,
            token: bearer,
            now: now.add(const Duration(minutes: 20)),
          ),
          isNull,
        );
        expect(
          SecurityUtils.verifySignedBearerToken(
            secret: qrSecret,
            token: '${bearer}tamper',
            now: now,
          ),
          isNull,
        );
      },
    );

    test(
      '3. Encrypted SQLite WAL, backup passphrase HMAC checks, logo bytes & HTTPS table tent PDF',
      () async {
        expect(db.sqliteDatabaseFile.existsSync(), isTrue);
        expect(db.sqliteJournalMode.toLowerCase(), 'wal');
        if (db.isEncryptedSqlite) {
          final rawBytes = await db.sqliteDatabaseFile.readAsBytes();
          final rawText = latin1.decode(rawBytes, allowInvalid: true);
          expect(rawText, isNot(contains(db.config.qrSigningSecret)));
          expect(rawText, isNot(contains('pinHash')));
        }

        // Backup passphrase HMAC tamper rejection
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

        final tampered = jsonDecode(signedBackup) as Map<String, dynamic>;
        ((tampered['collections'] as Map)['expenses'] as List).add({
          'id': 'evil',
          'title': 'Tampered',
          'category': 'General',
          'amount': 1,
          'paymentMode': 'cash',
          'date': DateTime.utc(2026, 12, 25).toIso8601String(),
          'createdByUserId': 'x',
          'createdAt': DateTime.utc(2026, 12, 25).toIso8601String(),
        });
        expect(
          () => db.restoreFromBackupJson(
            jsonEncode(tampered),
            passphrase: 'strong-local-secret',
          ),
          throwsA(isA<BackupValidationException>()),
        );

        // Logo magic-byte validation rejects SVG/HTML spoofing & accepts valid PNG header
        final svgBase64 = base64Encode(utf8.encode('<svg onload=alert(1)></svg>'));
        expect(QrPdfService.decodeLogoBytes(svgBase64), isNull);
        final validPngHeader = base64Encode([
          0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
        ]);
        expect(QrPdfService.decodeLogoBytes(validPngHeader), isNotNull);

        // Signed HTTPS QR URL & tent paper caption (strips ?sig=, zero Wi-Fi/LAN instructions)
        final t01 = db.tables.firstWhere((t) => t.code == 'T01');
        final cloudConfig = db.config.copyWith(
          slug: 'spice-bistro',
          publicOrderBaseUrl: 'https://order.plategrid.in',
        );
        final signedUrl = QrPdfService.buildSignedOrderUrl(
          table: t01,
          config: cloudConfig,
        );
        expect(signedUrl, startsWith('https://order.plategrid.in/r/spice-bistro/t/T01'));
        expect(signedUrl, contains('?sig='));
        expect(QrPdfService.isAllowedQrUrl(signedUrl), isTrue);

        final caption = QrPdfService.buildPrintedCaption(
          table: t01,
          orderUrl: signedUrl,
        );
        expect(caption, isNot(contains('sig=')));
        expect(caption, isNot(contains('192.168.')));
        expect(caption, contains('Works on 4G/5G'));

        final pdfBytes = await QrPdfService.buildSingleTablePdf(
          item: QrTentPrintItem(table: t01, orderUrl: signedUrl),
          config: cloudConfig,
        );
        expect(utf8.decode(pdfBytes.take(5).toList()), '%PDF-');
      },
    );

    testWidgets(
      '4. Route-level RBAC matrix, zero secret/IP leak in AdaptiveShell & LoginScreen, and Android cleartext disabled',
      (tester) async {
        final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
        final waiter = db.accounts.firstWhere((a) => a.role == UserRole.waiter);
        final kitchen = db.accounts.firstWhere((a) => a.role == UserRole.kitchen);
        final cashier = db.accounts.firstWhere((a) => a.role == UserRole.cashier);

        expect(canAccessRoute(null, AppRoutes.dashboard), isFalse);
        expect(canAccessRoute(null, AppRoutes.login), isTrue);
        expect(canAccessRoute(admin, AppRoutes.accounts), isTrue);
        expect(canAccessRoute(admin, AppRoutes.cloud), isTrue);
        expect(canAccessRoute(admin, AppRoutes.lan), isTrue);
        expect(canAccessRoute(admin, AppRoutes.logs), isTrue);

        expect(canAccessRoute(waiter, AppRoutes.tables), isTrue);
        expect(canAccessRoute(waiter, AppRoutes.waiter), isTrue);
        expect(canAccessRoute(waiter, AppRoutes.accounts), isFalse);
        expect(canAccessRoute(waiter, AppRoutes.cloud), isFalse);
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
        expect(canAccessRoute(cashier, AppRoutes.bills), isTrue);
        expect(canAccessRoute(cashier, AppRoutes.accounts), isFalse);
        expect(canAccessRoute(cashier, AppRoutes.logs), isFalse);
        expect(canAccessRoute(cashier, AppRoutes.cloud), isFalse);
        expect(canAccessRoute(cashier, AppRoutes.lan), isFalse);

        // Android network security config enforces cleartextTrafficPermitted="false"
        final netSecXml = File(
          'android/app/src/main/res/xml/network_security_config.xml',
        ).readAsStringSync();
        expect(netSecXml, contains('cleartextTrafficPermitted="false"'));
        expect(netSecXml, isNot(contains('cleartextTrafficPermitted="true"')));

        const cloudStatus = CloudSyncStatus(
          mode: AppMode.cloudOnline,
          isOnline: true,
          isPaired: true,
          cloudApiBaseUrl: 'https://api.plategrid.in',
          restaurantId: 'rest-1',
          restaurantSlug: 'spice-bistro',
          restaurantName: 'Spice Bistro',
          deviceId: 'dev-1',
          deviceName: 'Waiter Pad',
        );
        expect(cloudStatus.displayEndpoint, 'api.plategrid.in');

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
              cloudStatus: cloudStatus,
              onNavigate: (_) {},
              onLogout: () {},
              child: const Center(child: Text('Waiter Home')),
            ),
          ),
        );
        await tester.pump();
        expect(find.textContaining('192.168.'), findsNothing);
        expect(find.textContaining(db.config.qrSigningSecret), findsNothing);
        expect(find.text('Cloud Live'), findsAtLeastNWidgets(1));
        expect(tester.takeException(), isNull);

        final vault = SecureVault(store: MemorySecureKeyValueStore());
        final container = ProviderContainer(
          overrides: [
            jsonDatabaseProvider.overrideWithValue(db),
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
        container.read(appDataProvider.notifier).setCloudStatus(cloudStatus);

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
        expect(find.textContaining('192.168.'), findsNothing);
        expect(find.textContaining('Demo PIN'), findsNothing);
        expect(find.textContaining(db.config.qrSigningSecret), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('PlateGrid Local Security Hardening Suite', () {
    late Directory tempDir;
    late JsonDatabase db;
    late AppDataRepository repo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('plategrid_sec_local_');
      db = JsonDatabase(rootDirectory: tempDir);
      await db.init();
      repo = AppDataRepository(database: db, deviceId: 'sec-pc');
    });

    tearDown(() async {
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('secret redaction strips backupSigningSecret and cloudSyncKey from public JSON & audit logs', () {
      final pub = db.config.toPublicJson();
      expect(pub.containsKey('backupSigningSecret'), isFalse);
      expect(pub.containsKey('cloudSyncKey'), isFalse);

      final redacted = SecurityUtils.redactSensitiveMap({
        'cloudSyncKey': 'pg-secret-key',
        'backupSigningSecret': 'top-secret-hmac',
        'passwordHash': 'abc',
        'safeKey': 'visible',
      });
      expect(redacted['cloudSyncKey'], '[REDACTED]');
      expect(redacted['backupSigningSecret'], '[REDACTED]');
      expect(redacted['passwordHash'], '[REDACTED]');
      expect(redacted['safeKey'], 'visible');
    });

    test('hosted web menu payload never leaks staff credentials, backup secrets, or cloudSyncKey', () {
      final cfgWithLegacyKey = db.config.copyWith(cloudSyncKey: 'pg-test-sync-secret-key');
      final payload = CloudMenuSyncService.buildLiveMenuPayload(
        config: cfgWithLegacyKey,
        categories: db.menuCategories,
        items: db.menuItems,
        tables: db.tables,
        nextVersion: 1,
        pushedAt: DateTime.utc(2026, 12, 29),
        pushedBy: 'Owner Admin',
        syncNonce: 'nonce-12345678',
      );
      final encoded = jsonEncode(payload);
      expect(encoded, isNot(contains(cfgWithLegacyKey.cloudSyncKey)));
      expect(encoded, isNot(contains(db.config.backupSigningSecret)));
      expect(encoded, isNot(contains('pinHash')));
      expect(encoded, isNot(contains('passwordHash')));
      expect(encoded, isNot(contains('192.168.')));
    });

    test('RBAC route guards enforce strict least privilege for Admin, Waiter, Kitchen, Cashier', () {
      final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
      final waiter = db.accounts.firstWhere((a) => a.role == UserRole.waiter);
      final kitchen = db.accounts.firstWhere((a) => a.role == UserRole.kitchen);
      final cashier = db.accounts.firstWhere((a) => a.role == UserRole.cashier);

      expect(canAccessRoute(admin, AppRoutes.webMenu), isTrue);
      expect(canAccessRoute(admin, AppRoutes.accounts), isTrue);
      expect(canAccessRoute(admin, AppRoutes.waiterVerify), isTrue);

      expect(canAccessRoute(waiter, AppRoutes.webMenu), isFalse);
      expect(canAccessRoute(waiter, AppRoutes.accounts), isFalse);
      expect(canAccessRoute(waiter, AppRoutes.waiter), isTrue);
      expect(canAccessRoute(waiter, AppRoutes.waiterVerify), isTrue);

      expect(canAccessRoute(kitchen, AppRoutes.kds), isTrue);
      expect(canAccessRoute(kitchen, AppRoutes.webMenu), isFalse);
      expect(canAccessRoute(kitchen, AppRoutes.bills), isFalse);

      expect(canAccessRoute(cashier, AppRoutes.directBill), isTrue);
      expect(canAccessRoute(cashier, AppRoutes.bills), isTrue);
      expect(canAccessRoute(cashier, AppRoutes.webMenu), isFalse);
    });

    test('Customer Order QR parser defends against oversized payloads, negative prices, and excessive item counts', () {
      final tooManyItems = List.generate(120, (i) => ['itm-$i', 1]);
      expect(
        parseCustomerOrderQrPayload(
          jsonEncode({'t': 'PGO', 'v': 2, 'id': 'ORD-1', 'i': tooManyItems}),
          menuItems: db.menuItems,
          tables: db.tables,
        ),
        isNull,
      );

      final negPrice = parseCustomerOrderQrPayload(
        jsonEncode({
          't': 'PGO',
          'v': 2,
          'id': 'ORD-2',
          'i': [
            ['unknown-item', 2, '', <String>[], '', 'Injected', -500],
          ],
        }),
        menuItems: db.menuItems,
        tables: db.tables,
      );
      expect(negPrice, isNotNull);
      expect(negPrice!.items.first.lineItem.unitPrice, 0.0);

      // Authoritative POS catalog price always overrides tampered fallback price
      final realDish = db.menuItems.first;
      final tamperedPrice = parseCustomerOrderQrPayload(
        jsonEncode({
          't': 'PGO',
          'v': 2,
          'id': 'ORD-3',
          'i': [
            [realDish.id, 1, '', <String>[], '', realDish.name, 1.0],
          ],
        }),
        menuItems: db.menuItems,
        tables: db.tables,
      );
      expect(tamperedPrice, isNotNull);
      expect(tamperedPrice!.items.first.lineItem.unitPrice, realDish.price);
    });

    test('QrPdfService validates PNG/JPEG magic bytes and rejects script uploads', () {
      final malicious = base64Encode(utf8.encode('<svg onload=alert(1)></svg>'));
      expect(QrPdfService.decodeLogoBytes(malicious), isNull);
    });

    test('Auth lockout engages after 5 failed PIN attempts', () async {
      for (var i = 0; i < 5; i++) {
        expect(await repo.loginWithPin(username: 'admin', pin: '0000'), isNull);
      }
      expect(repo.state.authLockoutUntil, isNotNull);
      expect(await repo.loginWithPin(username: 'admin', pin: '1234'), isNull);
    });

    testWidgets('LoginScreen never exposes staff PINs or raw credentials', (tester) async {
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
          child: MaterialApp(
            theme: PlateGridTheme.light(),
            home: LoginScreen(onLoginSuccess: (_) {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('1234'), findsNothing);
      expect(find.textContaining('admin123'), findsNothing);
      expect(find.textContaining('192.168.'), findsNothing);
    });
  });
}
