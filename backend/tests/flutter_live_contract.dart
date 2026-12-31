import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/storage/secure_vault.dart';
import 'package:plategrid_local/features/billing/bill_calculator.dart';
import 'package:plategrid_local/features/cloud_sync/cloud_sync_service.dart';
import 'package:plategrid_local/features/customer_qr/customer_qr.dart';
import 'package:uuid/uuid.dart';

void main() {
  test('Live FastAPI <-> Flutter CloudSyncService & AppDataRepository end-to-end contract', () async {
    final baseUrl = Platform.environment['PLATEGRID_CONTRACT_URL'] ?? '';
    final pairingCode = Platform.environment['PLATEGRID_PAIRING_CODE'] ?? '';
    expect(
      baseUrl,
      isNotEmpty,
      reason: 'PLATEGRID_CONTRACT_URL env var must be provided by pytest runner.',
    );
    expect(
      pairingCode,
      isNotEmpty,
      reason: 'PLATEGRID_PAIRING_CODE env var must be provided by pytest runner.',
    );

    final tempDir = await Directory.systemTemp.createTemp('dawatos_live_contract_');
    final db = JsonDatabase(rootDirectory: tempDir);
    await db.init();
    final repo = AppDataRepository(database: db, deviceId: 'contract-pos-01');
    final vault = SecureVault(store: MemorySecureKeyValueStore());
    final httpClient = http.Client();
    final syncService = CloudSyncService(
      repository: repo,
      secureVault: vault,
      httpClient: httpClient,
    );
    repo.registerSyncDelegate(syncService);

    try {
      const uuid = Uuid();

      // 1. Pair real terminal against live FastAPI /api/v1/pair
      final pairing = await syncService.pairTerminal(
        cloudApiBaseUrl: baseUrl,
        pairingCode: pairingCode,
        deviceName: 'Contract Test POS',
      );
      expect(pairing.restaurantId, isNotEmpty);

      // 2. Sign in as Admin -> /api/v1/auth/pin + /api/v1/sync/bootstrap + /ws
      final admin = await syncService.signIn(username: 'admin', pin: '1234');
      expect(admin?.role, UserRole.admin);
      expect(repo.snapshot.menuCategories, isNotEmpty);
      expect(repo.snapshot.tables, isNotEmpty);

      // 3. Menu item CRUD via canonical /api/v1/menu + /items alias parity
      final catId = repo.snapshot.menuCategories.first.id;
      final menuItemId = uuid.v4();
      final createdDish = MenuItem(
        id: menuItemId,
        categoryId: catId,
        name: 'Contract Truffle Kulcha',
        description: 'Live Dart -> FastAPI menu parity test',
        price: 195,
        gstPercent: 5,
        dietaryType: DietaryType.veg,
        prepTimeMinutes: 14,
        sortOrder: 99,
      );
      await repo.upsertMenuItem(createdDish);
      expect(
        repo.snapshot.menuItems.any((m) => m.id == menuItemId),
        isTrue,
      );

      await repo.upsertMenuItem(createdDish.copyWith(price: 215));
      expect(
        repo.snapshot.menuItems.firstWhere((m) => m.id == menuItemId).price,
        215.0,
      );

      // Also verify legacy /api/v1/menu/items alias works directly against FastAPI
      final aliasId = uuid.v4();
      final aliasOk = await syncService.forwardMutation(
        method: 'POST',
        path: '/api/v1/menu/items',
        body: {
          'id': aliasId,
          'category_id': catId,
          'name': 'Alias Saffron Lassi',
          'price': 160,
          'gst_percent': 5,
          'dietary_type': 'veg',
        },
      );
      expect(aliasOk, isTrue);
      expect(syncService.lastMutationStatusCode, 200);
      await repo.deleteMenuItem(aliasId);

      // 4. Staff Account create with client UUID & update
      final staffId = uuid.v4();
      final now = DateTime.now().toUtc();
      final newStaff = UserAccount(
        id: staffId,
        username: 'contract.waiter',
        displayName: 'Contract Waiter',
        role: UserRole.waiter,
        pinSalt: '',
        pinHash: '',
        passwordSalt: '',
        passwordHash: '',
        permissions: UserPermissions.defaultsForRole(UserRole.waiter),
        createdAt: now,
        updatedAt: now,
      );
      await repo.upsertAccount(
        newStaff,
        plainPin: '7654',
        plainPassword: 'password123',
      );
      expect(
        repo.snapshot.accounts.any((a) => a.id == staffId),
        isTrue,
      );
      await repo.upsertAccount(newStaff.copyWith(displayName: 'Contract Waiter Updated'));
      expect(
        repo.snapshot.accounts.firstWhere((a) => a.id == staffId).displayName,
        'Contract Waiter Updated',
      );

      // 5. Expense create (POST) & edit (PUT preserving idempotency key)
      final expId = uuid.v4();
      final exp = ExpenseItem(
        id: expId,
        title: 'Fresh Mint & Herbs',
        category: 'Ingredients',
        amount: 340,
        paymentMode: PaymentMode.cash,
        notes: 'Morning vendor',
        date: now,
        createdByUserId: admin!.id,
        createdByName: admin.displayName,
        createdAt: now,
      );
      await repo.upsertExpense(exp);
      await repo.upsertExpense(
        repo.snapshot.expenses
            .firstWhere((e) => e.id == expId)
            .copyWith(amount: 420, paymentMode: PaymentMode.upi),
      );
      expect(
        repo.snapshot.expenses.firstWhere((e) => e.id == expId).amount,
        420.0,
      );

      // 6. Waiter signIn -> confirmScannedOrderAndCreateKot -> markTableBillPrinted -> add-on KOT reopens billing table
      final waiter = await syncService.signIn(username: 'waiter', pin: '3333');
      expect(waiter?.role, UserRole.waiter);

      final t01 = repo.snapshot.tables.firstWhere((t) => t.code == 'T01');
      final dish = repo.snapshot.menuItems.firstWhere((m) => m.id == menuItemId);
      final qrRes = await CustomerQrService.confirmScannedOrderAndCreateKot(
        repository: repo,
        table: t01,
        items: [
          OrderLineItem(
            menuItemId: dish.id,
            name: dish.name,
            qty: 2,
            unitPrice: dish.price,
            gstPercent: dish.gstPercent,
            prepTags: const ['Jain', 'No Onion'],
            notes: 'Less oil',
          ),
        ],
        orderRef: 'QR-CONTRACT-1',
        customerNote: 'Table guest order',
        actor: waiter,
      );
      expect(qrRes.session.sessionId, isNotEmpty);
      expect(qrRes.kot.items.first.prepTags, containsAll(['Jain', 'No Onion']));

      await repo.markTableBillPrinted(
        tableId: t01.id,
        sessionId: qrRes.session.sessionId,
      );
      expect(
        repo.snapshot.tables.firstWhere((t) => t.id == t01.id).status,
        TableStatus.billPrinted,
      );
      expect(
        repo.snapshot.sessions
            .firstWhere((s) => s.sessionId == qrRes.session.sessionId)
            .status,
        SessionStatus.billing,
      );

      // Waiter fires another KOT on billing table -> backend & repo reopen it
      final addonKot = await repo.createKot(
        KotOrder(
          id: uuid.v4(),
          kotNumber: '',
          sessionId: qrRes.session.sessionId,
          tableId: t01.id,
          tableCode: t01.code,
          source: KotSource.table,
          status: KotStatus.newOrder,
          items: [
            OrderLineItem(
              menuItemId: dish.id,
              name: dish.name,
              qty: 1,
              unitPrice: dish.price,
              gstPercent: dish.gstPercent,
            ),
          ],
          createdByUserId: waiter!.id,
          createdByName: waiter.displayName,
          createdAt: now,
          updatedAt: now,
        ),
      );
      expect(addonKot.kotNumber, isNotEmpty);
      expect(
        repo.snapshot.tables.firstWhere((t) => t.id == t01.id).status,
        TableStatus.activeSession,
      );

      // 7. Manager signIn -> void single KOT item + fire custom-item KOT
      final manager = await syncService.signIn(username: 'manager', pin: '2222');
      expect(manager?.role, UserRole.manager);
      await repo.voidKotItem(
        kotId: qrRes.kot.id,
        itemIndex: 0,
        reason: 'Guest modified order',
      );
      expect(
        repo.snapshot.kots.firstWhere((k) => k.id == qrRes.kot.id).status,
        KotStatus.voided,
      );

      final customKot = await repo.createKot(
        KotOrder(
          id: uuid.v4(),
          kotNumber: '',
          sessionId: qrRes.session.sessionId,
          tableId: t01.id,
          tableCode: t01.code,
          source: KotSource.table,
          status: KotStatus.newOrder,
          items: const [
            OrderLineItem(
              menuItemId: 'custom-chef-platter',
              name: 'Chef Special Platter',
              qty: 1,
              unitPrice: 450,
              gstPercent: 5,
            ),
          ],
          createdByUserId: manager!.id,
          createdByName: manager.displayName,
          createdAt: now,
          updatedAt: now,
        ),
      );
      expect(customKot.items.first.name, 'Chef Special Platter');

      // 8. Cashier signIn -> create direct counter bill with custom item + prepTags + dietaryType
      final cashier = await syncService.signIn(username: 'cashier', pin: '5555');
      expect(cashier?.role, UserRole.cashier);
      const directItems = [
        OrderLineItem(
          menuItemId: 'custom-parcel-box',
          name: 'Catering Box',
          qty: 2,
          unitPrice: 200,
          gstPercent: 5,
          dietaryType: DietaryType.veg,
          prepTags: ['Jain'],
        ),
      ];
      final directComp = BillCalculator.compute(
        items: directItems,
        gstEnabled: true,
        paymentMode: PaymentMode.upi,
      );
      final bill = await repo.createBill(
        BillCalculator.buildBill(
          id: uuid.v4(),
          billNumber: '',
          orderType: OrderType.directCounter,
          computation: directComp,
          createdByUserId: cashier!.id,
          createdByName: cashier.displayName,
        ),
      );
      expect(bill.billNumber, isNotEmpty);
      expect(bill.grandTotal, 420.0);

      // 9. Admin config update preserves enableCustomerSelfOrder independently of hideMenuWhenClosed
      await syncService.signIn(username: 'admin', pin: '1234');
      await repo.updateConfig(
        repo.snapshot.config.copyWith(
          enableCustomerSelfOrder: false,
          hideMenuWhenClosed: false,
        ),
      );
      expect(repo.snapshot.config.enableCustomerSelfOrder, isFalse);
      expect(repo.snapshot.config.hideMenuWhenClosed, isFalse);
    } finally {
      await syncService.dispose();
      httpClient.close();
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  });
}
