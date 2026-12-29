import 'dart:convert';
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
import 'package:plategrid_local/features/accounts/accounts.dart';
import 'package:plategrid_local/features/customer_qr/customer_qr.dart';
import 'package:plategrid_local/features/tables/tables.dart';
import 'package:plategrid_local/features/web_menu_backups/web_menu_backups.dart';

void main() {
  group('PlateGrid Local Security Hardening Suite', () {
    late Directory tempDir;
    late JsonDatabase db;
    late AppDataRepository repo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('plategrid_sec_');
      db = JsonDatabase(rootDirectory: tempDir);
      await db.init();
      repo = AppDataRepository(database: db, deviceId: 'sec-pc');
    });

    tearDown(() async {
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
      final payload = CloudMenuSyncService.buildLiveMenuPayload(
        config: db.config,
        categories: db.menuCategories,
        items: db.menuItems,
        tables: db.tables,
        nextVersion: 1,
        pushedAt: DateTime.utc(2026, 12, 29),
        pushedBy: 'Owner Admin',
        syncNonce: 'nonce-12345678',
      );
      final encoded = jsonEncode(payload);
      expect(encoded, isNot(contains(db.config.cloudSyncKey)));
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
