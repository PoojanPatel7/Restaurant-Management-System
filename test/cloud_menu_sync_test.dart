import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/features/customer_qr/customer_qr_service.dart';
import 'package:plategrid_local/features/web_menu_backups/web_menu_backups.dart';

void main() {
  group('Order QR, Waiter Call Alerts & Local Backups', () {
    late Directory tempDir;
    late JsonDatabase db;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('dawatos_qr_waiter_test_');
      db = JsonDatabase(rootDirectory: tempDir);
      await db.init();
    });

    tearDown(() async {
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('parses PGO v2 Order QR with prep tags and confirms KOT to kitchen', () async {
      final container = ProviderContainer(
        overrides: [jsonDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      final repo = container.read(appDataProvider.notifier);
      final waiter = db.accounts.firstWhere((a) => a.role == UserRole.waiter);
      repo.setCurrentUser(waiter);

      final table = db.tables.firstWhere((t) => t.code == 'T01');
      final dish = db.menuItems.first;

      // Simulate WAITER_CALLED WebSocket event from web_guest
      await repo.applyRemoteWsEvent(
        WsEvent(
          type: WsEventType.waiterCalled,
          payload: {
            'table_id': table.id,
            'table_code': table.code,
            'table_name': table.name,
            'zone': table.zone,
            'order_ref': 'ORD-4821',
            'item_count': 2,
            'estimated_total': dish.price * 2,
            'reason': 'order_qr_ready',
            'called_at': DateTime.now().toUtc().toIso8601String(),
          },
          timestamp: DateTime.now().toUtc(),
        ),
      );

      expect(container.read(appDataProvider).activeWaiterCalls, hasLength(1));
      expect(
        container.read(appDataProvider).latestWaiterCallAlert?.orderRef,
        'ORD-4821',
      );

      final qrPayload = jsonEncode({
        't': 'PGO',
        'v': 2,
        'id': 'ORD-4821',
        'tb': table.code,
        'n': 'Serve hot',
        'i': [
          [dish.id, 2, '', <String>[], '[Jain, Less Spicy] Extra crispy', dish.name, dish.price],
        ],
      });

      final parsed = parseCustomerOrderQrPayload(
        qrPayload,
        menuItems: db.menuItems,
        tables: db.tables,
      );
      expect(parsed, isNotNull);
      expect(parsed!.orderRef, 'ORD-4821');
      expect(parsed.matchedTable?.id, table.id);
      expect(parsed.items, hasLength(1));
      expect(parsed.items.first.lineItem.prepTags, ['Jain', 'Less Spicy']);
      expect(parsed.items.first.lineItem.notes, 'Extra crispy');

      final verified = await confirmScannedOrderAndCreateKot(
        repository: repo,
        table: parsed.matchedTable!,
        items: parsed.items.map((e) => e.lineItem).toList(),
        orderRef: parsed.orderRef,
        customerNote: parsed.orderNote,
        actor: waiter,
      );
      expect(verified.kot.kotNumber, isNotEmpty);
      expect(verified.kot.items.first.prepTags, ['Jain', 'Less Spicy']);
      // Waiter call for this table is automatically dismissed once KOT is placed
      expect(container.read(appDataProvider).activeWaiterCalls, isEmpty);
    });

    test('local backups controller creates and lists snapshots cleanly without Firebase', () async {
      final container = ProviderContainer(
        overrides: [jsonDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(webMenuBackupsControllerProvider.notifier);
      final snap = await ctrl.backupNow();
      expect(snap, isNotNull);
      expect(container.read(webMenuBackupsControllerProvider).snapshots, isNotEmpty);
      expect(container.read(webMenuBackupsControllerProvider).isBackupBusy, isFalse);
    });
  });
}
