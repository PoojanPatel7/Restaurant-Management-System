import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/utils/utils.dart';

void main() {
  late Directory tempDir;
  late JsonDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('plategrid_db_test_');
    db = JsonDatabase(rootDirectory: tempDir);
    await db.init();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('first launch seeds all 9 JSON collections with realistic demo data', () async {
    for (final name in DbCollections.all) {
      final file = File('${tempDir.path}${Platform.pathSeparator}$name.json');
      expect(await file.exists(), isTrue, reason: 'Missing $name.json');
    }

    expect(db.config.currencySymbol, '₹');
    expect(db.config.lanPort, 8080);
    expect(db.accounts.length, 5);
    expect(db.tables.length, 8);
    expect(db.menuCategories.length, 5);
    expect(db.menuItems.length, 16);
    expect(db.logs.length, greaterThanOrEqualTo(1));

    final zones = db.tables.map((t) => t.zone).toSet();
    expect(zones, containsAll(['Main Hall', 'Outdoor', 'AC Lounge']));

    final dietaryTypes = db.menuItems.map((i) => i.dietaryType).toSet();
    expect(
      dietaryTypes,
      containsAll([DietaryType.veg, DietaryType.nonVeg, DietaryType.egg]),
    );
  });

  test('seeded accounts use unique salted SHA-256 hashes and verify properly', () {
    final expectedCreds = <String, (String pin, String pass, UserRole role)>{
      'admin': ('1234', 'admin123', UserRole.admin),
      'manager': ('2222', 'manager123', UserRole.manager),
      'waiter': ('3333', 'waiter123', UserRole.waiter),
      'kitchen': ('4444', 'kitchen123', UserRole.kitchen),
      'cashier': ('5555', 'cashier123', UserRole.cashier),
    };

    final seenSalts = <String>{};
    for (final entry in expectedCreds.entries) {
      final account = db.accounts.firstWhere((a) => a.username == entry.key);
      final (pin, pass, role) = entry.value;

      expect(account.role, role);
      expect(seenSalts.add(account.pinSalt), isTrue);
      expect(seenSalts.add(account.passwordSalt), isTrue);
      expect(
        SecurityUtils.verifySecret(pin, account.pinSalt, account.pinHash),
        isTrue,
      );
      expect(
        SecurityUtils.verifySecret('9999', account.pinSalt, account.pinHash),
        isFalse,
      );
      expect(
        SecurityUtils.verifySecret(
          pass,
          account.passwordSalt,
          account.passwordHash,
        ),
        isTrue,
      );
      expect(
        SecurityUtils.verifySecret(
          'wrongpass',
          account.passwordSalt,
          account.passwordHash,
        ),
        isFalse,
      );
    }

    // Confirm admin has all 11 permissions enabled and kitchen has none.
    final admin = db.accounts.firstWhere((a) => a.username == 'admin');
    expect(admin.permissions.canMakeDirectBill, isTrue);
    expect(admin.permissions.canApplyDiscount, isTrue);
    expect(admin.permissions.maxDiscountPercent, 100);
    expect(admin.permissions.canVoidItem, isTrue);
    expect(admin.permissions.canEditMenu, isTrue);
    expect(admin.permissions.canManageTables, isTrue);
    expect(admin.permissions.canVerifyCustomerSession, isTrue);
    expect(admin.permissions.canCloseSession, isTrue);
    expect(admin.permissions.canAccessReports, isTrue);
    expect(admin.permissions.canManageLanAndBackups, isTrue);
    expect(admin.permissions.canManageAccounts, isTrue);

    final kitchen = db.accounts.firstWhere((a) => a.username == 'kitchen');
    expect(kitchen.permissions.canMakeDirectBill, isFalse);
    expect(kitchen.permissions.canManageAccounts, isFalse);
  });

  test('concurrent atomic writes via mutex leave valid JSON with no lost sequences', () async {
    final kotFutures = List.generate(25, (_) => db.allocateNextKotNumber());
    final logFutures = List.generate(
      25,
      (i) => db.appendLog(
        AuditLog(
          id: 'log-$i',
          timestamp: DateTime.now().toUtc(),
          category: AuditCategory.ordersKot,
          action: 'CONCURRENT_TEST',
          message: 'Entry $i',
        ),
      ),
    );

    final kotNumbers = await Future.wait(kotFutures);
    await Future.wait(logFutures);

    // Every sequence number allocated under concurrency must be unique.
    expect(kotNumbers.toSet().length, 25);

    // Reload from disk and verify zero corruption and zero leftover temp files.
    final fresh = JsonDatabase(rootDirectory: tempDir);
    await fresh.init();
    expect(fresh.logs.length, 26); // 1 boot seed + 25 appended
    expect(fresh.config.nextKotSeq, 26);

    final entries = await tempDir.list().toList();
    final leftoverTemps = entries.where((e) => e.path.endsWith('.tmp'));
    expect(leftoverTemps, isEmpty);
  });

  test('exportFullBackupJson and restoreFromBackupJson validate checksum and create safety snapshot', () async {
    // Capture clean backup before mutating.
    final backupJson = await db.exportFullBackupJson(reason: 'unit_test');
    final parsed = jsonDecode(backupJson) as Map<String, dynamic>;
    expect(parsed['schemaVersion'], 1);
    expect((parsed['checksumSha256'] as String).length, 64);

    // Mutate database state.
    await db.saveConfig(db.config.copyWith(name: 'Mutated Cafe Name'));
    expect(db.config.name, 'Mutated Cafe Name');

    // Restore valid bundle.
    final safety = await db.restoreFromBackupJson(
      backupJson,
      actorUserId: 'usr-admin',
      actorUserName: 'Owner Admin',
      actorUserRole: 'admin',
    );
    expect(safety.reason, 'pre_restore_safety');
    expect(await File(safety.path).exists(), isTrue);

    // Live DB should match original seeded name and record the restore audit log.
    expect(db.config.name, 'PlateGrid Bistro & Cafe');
    expect(db.logs.any((l) => l.action == 'BACKUP_RESTORED'), isTrue);

    // Safety snapshot must preserve the mutated state before restore.
    final safetyParsed =
        jsonDecode(await File(safety.path).readAsString())
            as Map<String, dynamic>;
    final safetyConfig =
        (safetyParsed['collections'] as Map<String, dynamic>)['config']
            as Map<String, dynamic>;
    expect(safetyConfig['name'], 'Mutated Cafe Name');
  });

  test('restoreFromBackupJson rejects tampered checksum and bad schemaVersion', () async {
    final validJson = await db.exportFullBackupJson(reason: 'tamper_test');
    final tampered = jsonDecode(validJson) as Map<String, dynamic>;
    final collections = tampered['collections'] as Map<String, dynamic>;
    (collections['config'] as Map<String, dynamic>)['name'] = 'Evil Corp';

    await expectLater(
      db.restoreFromBackupJson(jsonEncode(tampered)),
      throwsA(isA<BackupValidationException>()),
    );
    expect(db.config.name, 'PlateGrid Bistro & Cafe');

    final badSchema = jsonDecode(validJson) as Map<String, dynamic>;
    badSchema['schemaVersion'] = 99;
    await expectLater(
      db.restoreFromBackupJson(jsonEncode(badSchema)),
      throwsA(isA<BackupValidationException>()),
    );
  });

  test('rolling snapshots prune cleanly to max 14 files', () async {
    for (var i = 0; i < 18; i++) {
      await db.saveSnapshot(reason: 'roll_$i');
      // Slight spacing so UTC millisecond timestamps remain strictly ordered.
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    final snapshots = await db.listSnapshots();
    expect(snapshots.length, 14);
    expect(snapshots.first.reason, 'roll_17');
    expect(snapshots.last.reason, 'roll_4');
  });

  test('AppDataRepository authenticates and persists mutations atomically', () async {
    final repo = AppDataRepository(database: db, deviceId: 'test-host');

    final fail = await repo.loginWithPin(username: 'admin', pin: '0000');
    expect(fail, isNull);
    expect(repo.state.isAuthenticated, isFalse);

    final user = await repo.loginWithPin(username: 'admin', pin: '1234');
    expect(user, isNotNull);
    expect(user!.username, 'admin');
    expect(repo.state.isAuthenticated, isTrue);

    final kot = await repo.createKot(
      KotOrder(
        id: 'kot-1',
        kotNumber: '',
        tableId: 'tbl-t01',
        tableCode: 'T01',
        source: KotSource.table,
        items: const [
          OrderLineItem(
            menuItemId: 'itm-filter-coffee',
            name: 'Madras Filter Coffee',
            qty: 2,
            unitPrice: 95,
          ),
        ],
        createdByUserId: user.id,
        createdByName: user.displayName,
        createdAt: DateTime.now().toUtc(),
        updatedAt: DateTime.now().toUtc(),
      ),
    );
    expect(kot.kotNumber, 'KOT-0001');
    expect(repo.state.kots.length, 1);

    await repo.updateKotStatus(kot.id, KotStatus.preparing);
    expect(repo.state.kots.first.status, KotStatus.preparing);
    expect(repo.state.kots.first.preparedAt, isNotNull);
  });

  test('security config defaults, secret redaction, and safe seed log metadata', () {
    expect(db.config.qrSigningSecret.length, greaterThanOrEqualTo(32));
    expect(db.config.qrKeyVersion, 1);
    expect(db.config.enableSubnetLock, isTrue);
    expect(db.config.requireSignedQrUrls, isTrue);
    expect(db.config.bindSessionToClientIp, isTrue);
    expect(db.config.maskHostIpInUi, isTrue);

    final nonAdminConfig = db.config.toPublicJson(includeAdminFields: false);
    expect(nonAdminConfig.containsKey('qrSigningSecret'), isFalse);
    expect(nonAdminConfig.containsKey('wifiPassword'), isFalse);
    expect(nonAdminConfig.containsKey('bannedIps'), isFalse);

    final adminConfig = db.config.toPublicJson(includeAdminFields: true);
    expect(adminConfig.containsKey('qrSigningSecret'), isFalse);
    expect(adminConfig.containsKey('wifiPassword'), isTrue);

    final publicSync = db.exportPublicSyncState();
    final encodedSync = jsonEncode(publicSync);
    expect(encodedSync, isNot(contains(db.config.qrSigningSecret)));
    expect(encodedSync, isNot(contains('pinHash')));
    expect(encodedSync, isNot(contains('passwordHash')));

    // Seed audit log must not leak local filesystem paths.
    final seedLog = db.logs.firstWhere((l) => l.action == 'SYSTEM_SEEDED');
    expect(seedLog.metadata.containsKey('dataDir'), isFalse);
  });

  test('backup passphrase HMAC integrity and 25 MB size cap enforcement', () async {
    final protectedBackup = await db.exportFullBackupJson(
      reason: 'secure_export',
      passphrase: 'CafeVault!2026',
    );
    final parsed = jsonDecode(protectedBackup) as Map<String, dynamic>;
    expect(parsed['hmacKind'], 'passphrase');
    expect((parsed['integrityHmacSha256'] as String).length, 64);

    // Restoring without passphrase or with wrong passphrase must fail.
    await expectLater(
      db.restoreFromBackupJson(protectedBackup),
      throwsA(isA<BackupValidationException>()),
    );
    await expectLater(
      db.restoreFromBackupJson(protectedBackup, passphrase: 'wrong-pass'),
      throwsA(isA<BackupValidationException>()),
    );

    // Mutate and restore cleanly with matching passphrase.
    await db.saveConfig(db.config.copyWith(name: 'Temp Mutated'));
    await db.restoreFromBackupJson(
      protectedBackup,
      passphrase: 'CafeVault!2026',
    );
    expect(db.config.name, 'PlateGrid Bistro & Cafe');

    // Oversized backup (>25 MB) is rejected immediately.
    final huge = 'a' * (JsonDatabase.maxBackupSizeBytes + 16);
    await expectLater(
      db.restoreFromBackupJson(huge),
      throwsA(isA<BackupValidationException>()),
    );
  });

  test('SecurityUtils HMAC, bearer tokens, CSV formula neutralization, and LAN validators', () {
    // Table QR HMAC signing & constant-time verification
    final secret = SecurityUtils.generateSecretKey();
    final sigT01 = SecurityUtils.signTableQr(
      secret: secret,
      tableId: 'tbl-t01',
      keyVersion: 1,
    );
    expect(
      SecurityUtils.verifyTableQr(
        secret: secret,
        tableId: 'tbl-t01',
        keyVersion: 1,
        signature: sigT01,
      ),
      isTrue,
    );
    expect(
      SecurityUtils.verifyTableQr(
        secret: secret,
        tableId: 'tbl-t02',
        keyVersion: 1,
        signature: sigT01,
      ),
      isFalse,
    );
    expect(
      SecurityUtils.verifyTableQr(
        secret: secret,
        tableId: 'tbl-t01',
        keyVersion: 2,
        signature: sigT01,
      ),
      isFalse,
    );

    // Bearer token signing & expiry checks
    final now = DateTime.now().toUtc();
    final token = SecurityUtils.createSignedBearerToken(
      secret: secret,
      userId: 'usr-admin',
      role: 'admin',
      jti: 'jti-123',
      issuedAt: now,
      expiresAt: now.add(const Duration(hours: 2)),
    );
    final claims = SecurityUtils.verifySignedBearerToken(
      secret: secret,
      token: token,
      now: now.add(const Duration(minutes: 5)),
    );
    expect(claims?['sub'], 'usr-admin');
    expect(claims?['jti'], 'jti-123');
    expect(
      SecurityUtils.verifySignedBearerToken(
        secret: secret,
        token: token,
        now: now.add(const Duration(hours: 3)),
      ),
      isNull,
    );
    expect(
      SecurityUtils.verifySignedBearerToken(
        secret: 'wrong-secret',
        token: token,
      ),
      isNull,
    );

    // IP masking & metadata redaction
    expect(SecurityUtils.maskIpAddress('192.168.1.42'), '•••.•••.•••.42');
    expect(SecurityUtils.maskIpAddress('127.0.0.1'), 'local-host');
    final redacted = SecurityUtils.redactSensitiveMap({
      'token': 'secret-tok',
      'qrSigningSecret': 'top-secret',
      'checksumSha256': 'abc123',
      'nested': {'passwordHash': 'deadbeef', 'safe': 'ok'},
    });
    expect(redacted['token'], '[REDACTED]');
    expect(redacted['qrSigningSecret'], '[REDACTED]');
    expect(redacted['checksumSha256'], 'abc123');
    expect((redacted['nested'] as Map)['passwordHash'], '[REDACTED]');
    expect((redacted['nested'] as Map)['safe'], 'ok');

    // CSV formula injection neutralization
    expect(CsvJsonUtils.escapeCsvCell('=CMD("calc")'), startsWith('"\'=CMD'));
    expect(CsvJsonUtils.escapeCsvCell('+1+1'), "'+1+1");
    expect(CsvJsonUtils.escapeCsvCell('@SUM(A1:A2)'), "'@SUM(A1:A2)");
    expect(CsvJsonUtils.escapeCsvCell('-1+CMD'), "'-1+CMD");
    expect(CsvJsonUtils.escapeCsvCell('\t=2+2'), "'\t=2+2");
    expect(CsvJsonUtils.escapeCsvCell('  =1+1'), "'  =1+1");
    expect(CsvJsonUtils.escapeCsvCell('-42.50'), '-42.50');
    expect(CsvJsonUtils.escapeCsvCell(-42.5), '-42.5');

    // Private-LAN & anti-SSRF host/URL validators
    expect(PgValidators.isAllowedLanHost('192.168.1.10'), isTrue);
    expect(PgValidators.isAllowedLanHost('10.0.0.5'), isTrue);
    expect(PgValidators.isAllowedLanHost('172.16.4.20'), isTrue);
    expect(PgValidators.isAllowedLanHost('127.0.0.1'), isTrue);
    expect(PgValidators.isAllowedLanHost('plategrid.local'), isTrue);
    expect(PgValidators.isAllowedLanHost('8.8.8.8'), isFalse);
    expect(PgValidators.isAllowedLanHost('169.254.169.254'), isFalse);
    expect(PgValidators.isAllowedLanHost('0.0.0.0'), isFalse);
    expect(PgValidators.isAllowedLanHost('evil.com'), isFalse);
    expect(PgValidators.isAllowedLanHost('192.168.1.10@evil.com'), isFalse);
    expect(PgValidators.isSafeLanHttpUrl('http://192.168.1.10:8080/api'), isTrue);
    expect(PgValidators.isSafeLanHttpUrl('http://admin:123@192.168.1.10:8080'), isFalse);
    expect(PgValidators.isSafeLanHttpUrl('http://169.254.169.254/latest/meta-data'), isFalse);
    expect(PgValidators.isSafeLanHttpUrl('file:///etc/passwd'), isFalse);
  });
}
