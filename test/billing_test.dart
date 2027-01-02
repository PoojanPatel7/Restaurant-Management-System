import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';
import 'package:plategrid_local/features/billing/billing.dart';

class _RecordingLanSyncDelegate implements SyncDelegate {
  final List<WsEvent> events = [];
  final List<({String method, String path, Map<String, dynamic>? body})>
  mutations = [];
  bool nextMutationSucceeds = true;
  @override
  int? lastMutationStatusCode;
  @override
  String? lastMutationError;
  @override
  Map<String, dynamic>? lastMutationResponseBody;

  @override
  Future<void> drainOutbox() async {}

  @override
  Future<void> refreshBootstrap() async {}

  @override
  Future<void> logout() async {}

  @override
  Future<bool> updateDeviceSettings({
    String? deviceId,
    bool? isPrintHost,
    bool? autoPrintBills,
    bool? autoPrintKots,
  }) async => true;

  @override
  Future<void> revokeDevice(String deviceId) async {}

  @override
  Future<void> rotateQrKey() async {}

  @override
  Future<void> revokeAllStaffTokens() async {}

  @override
  Future<CloudUploadResult> uploadLocalDataToCloud({
    void Function(CloudUploadProgress progress)? onProgress,
    bool replaceRemote = false,
  }) async => const CloudUploadResult(usedBulkEndpoint: true);

  @override
  Future<bool> forwardMutation({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async {
    mutations.add((method: method, path: path, body: body));
    if (!nextMutationSucceeds) {
      lastMutationStatusCode = 403;
      lastMutationError = 'Host denied direct bill (403)';
      lastMutationResponseBody = null;
      return false;
    }
    lastMutationStatusCode = 201;
    lastMutationError = null;
    if (body != null && path == '/api/v1/bills') {
      lastMutationResponseBody = {
        ...body,
        'billNumber': 'PG-HOST-0099',
      };
    } else {
      lastMutationResponseBody = body;
    }
    return true;
  }
}

void main() {
  group('BillCalculator unit tests', () {
    test('computes mixed GST rates (5%, 12%, 18%) with CGST + SGST split', () {
      const items = [
        OrderLineItem(
          menuItemId: 'm1',
          name: 'Espresso',
          qty: 1,
          unitPrice: 100,
          gstPercent: 5,
        ),
        OrderLineItem(
          menuItemId: 'm2',
          name: 'Artisan Cheese Platter',
          qty: 1,
          unitPrice: 200,
          gstPercent: 12,
        ),
        OrderLineItem(
          menuItemId: 'm3',
          name: 'Cold Brew Pack',
          qty: 1,
          unitPrice: 300,
          gstPercent: 18,
        ),
      ];

      final res = BillCalculator.compute(items: items, gstEnabled: true);
      // Tax: 100*5%=5 + 200*12%=24 + 300*18%=54 => 83.00 total tax (41.50 + 41.50)
      expect(res.subtotal, 600.00);
      expect(res.discountAmount, 0.00);
      expect(res.taxableAmount, 600.00);
      expect(res.cgstAmount, 41.50);
      expect(res.sgstAmount, 41.50);
      expect(res.totalTax, 83.00);
      expect(res.grandTotal, 683.00);
      expect(res.taxBreakdownByRate[5.0], 5.00);
      expect(res.taxBreakdownByRate[12.0], 24.00);
      expect(res.taxBreakdownByRate[18.0], 54.00);
    });

    test('computes zero GST when gstEnabled is false', () {
      const items = [
        OrderLineItem(
          menuItemId: 'm1',
          name: 'Masala Chai',
          qty: 2,
          unitPrice: 80,
          gstPercent: 5,
        ),
      ];

      final res = BillCalculator.compute(items: items, gstEnabled: false);
      expect(res.subtotal, 160.00);
      expect(res.cgstAmount, 0.00);
      expect(res.sgstAmount, 0.00);
      expect(res.totalTax, 0.00);
      expect(res.grandTotal, 160.00);
    });

    test('applies flat ₹ and % discount proportionally across GST slabs', () {
      const items = [
        OrderLineItem(
          menuItemId: 'm1',
          name: 'Dish A',
          qty: 1,
          unitPrice: 100,
          gstPercent: 5,
        ),
        OrderLineItem(
          menuItemId: 'm2',
          name: 'Dish B',
          qty: 1,
          unitPrice: 100,
          gstPercent: 18,
        ),
      ];

      // 10% discount => ratio 0.9 => tax = (90*5% + 90*18%) = 4.5 + 16.2 = 20.70
      final pctRes = BillCalculator.compute(
        items: items,
        gstEnabled: true,
        discountType: DiscountType.percent,
        discountValue: 10,
      );
      expect(pctRes.discountAmount, 20.00);
      expect(pctRes.taxableAmount, 180.00);
      expect(pctRes.totalTax, 20.70);
      expect(pctRes.cgstAmount, 10.35);
      expect(pctRes.sgstAmount, 10.35);
      expect(pctRes.grandTotal, 200.70);

      // ₹50 flat discount on ₹200 => ratio 0.75 => tax = (75*5% + 75*18%) = 3.75 + 13.50 = 17.25
      final flatRes = BillCalculator.compute(
        items: items,
        gstEnabled: true,
        discountType: DiscountType.flatInr,
        discountValue: 50,
        maxDiscountPercent: 100,
      );
      expect(flatRes.discountAmount, 50.00);
      expect(flatRes.taxableAmount, 150.00);
      expect(flatRes.totalTax, 17.25);
      expect(flatRes.cgstAmount, 8.63);
      expect(flatRes.sgstAmount, 8.62);
      expect(flatRes.grandTotal, 167.25);
    });

    test('enforces canApplyDiscount and maxDiscountPercent clamping', () {
      const items = [
        OrderLineItem(
          menuItemId: 'm1',
          name: 'Pasta',
          qty: 1,
          unitPrice: 500,
          gstPercent: 5,
        ),
      ];

      final clampedPct = BillCalculator.compute(
        items: items,
        discountType: DiscountType.percent,
        discountValue: 25,
        canApplyDiscount: true,
        maxDiscountPercent: 10,
      );
      expect(clampedPct.wasDiscountClamped, isTrue);
      expect(clampedPct.effectiveDiscountValue, 10.0);
      expect(clampedPct.discountAmount, 50.0);
      expect(clampedPct.discountValidationMessage, contains('10%'));

      final clampedFlat = BillCalculator.compute(
        items: items,
        discountType: DiscountType.flatInr,
        discountValue: 200,
        canApplyDiscount: true,
        maxDiscountPercent: 10,
      );
      expect(clampedFlat.wasDiscountClamped, isTrue);
      expect(clampedFlat.discountAmount, 50.0);

      final denied = BillCalculator.compute(
        items: items,
        discountType: DiscountType.percent,
        discountValue: 5,
        canApplyDiscount: false,
        maxDiscountPercent: 10,
      );
      expect(denied.wasDiscountClamped, isTrue);
      expect(denied.discountAmount, 0.0);
    });

    test('validates split payments within ₹0.05 tolerance and cash change due', () {
      const items = [
        OrderLineItem(
          menuItemId: 'm1',
          name: 'Burger',
          qty: 1,
          unitPrice: 200,
          gstPercent: 5,
        ),
      ];

      // Grand total = 210.00
      final validSplit = BillCalculator.compute(
        items: items,
        paymentMode: PaymentMode.split,
        splitCash: 100,
        splitUpi: 59.96,
        splitCard: 50,
      );
      expect(validSplit.isSplitValid, isTrue);
      expect(validSplit.isPaymentValid, isTrue);

      final invalidSplit = BillCalculator.compute(
        items: items,
        paymentMode: PaymentMode.split,
        splitCash: 100,
        splitUpi: 50,
        splitCard: 50,
      );
      expect(invalidSplit.isSplitValid, isFalse);
      expect(invalidSplit.isPaymentValid, isFalse);
      expect(invalidSplit.splitDifference, 10.0);

      final cashOk = BillCalculator.compute(
        items: items,
        paymentMode: PaymentMode.cash,
        cashReceived: 500,
      );
      expect(cashOk.changeDue, 290.0);
      expect(cashOk.isPaymentValid, isTrue);

      final cashShort = BillCalculator.compute(
        items: items,
        paymentMode: PaymentMode.cash,
        cashReceived: 150,
      );
      expect(cashShort.cashShortfall, 60.0);
      expect(cashShort.isPaymentValid, isFalse);
    });

    test('skips voided line items and voided KOTs', () {
      const items = [
        OrderLineItem(
          menuItemId: 'm1',
          name: 'Coffee',
          qty: 1,
          unitPrice: 120,
          gstPercent: 5,
        ),
        OrderLineItem(
          menuItemId: 'm2',
          name: 'Cancelled Tart',
          qty: 2,
          unitPrice: 200,
          gstPercent: 5,
          isVoided: true,
          voidReason: 'Guest changed mind',
        ),
      ];

      final res = BillCalculator.compute(items: items, gstEnabled: true);
      expect(res.activeItems.length, 1);
      expect(res.voidedItemCount, 1);
      expect(res.subtotal, 120.0);

      final now = DateTime.now().toUtc();
      final merged = BillCalculator.mergeKots([
        KotOrder(
          id: 'k1',
          kotNumber: 'KOT-0001',
          items: items,
          createdByUserId: 'u1',
          createdByName: 'Waiter',
          createdAt: now,
          updatedAt: now,
        ),
        KotOrder(
          id: 'k2',
          kotNumber: 'KOT-0002',
          status: KotStatus.voided,
          items: const [
            OrderLineItem(
              menuItemId: 'm3',
              name: 'Voided KOT Item',
              qty: 1,
              unitPrice: 500,
            ),
          ],
          createdByUserId: 'u1',
          createdByName: 'Waiter',
          createdAt: now,
          updatedAt: now,
        ),
      ]);
      expect(merged.length, 1);
      expect(merged.first.menuItemId, 'm1');
    });

    test(
      'guards against NaN/Infinity/negative prices, GST >100%, and negative cash/split tenders',
      () {
        const tamperedItems = [
          OrderLineItem(
            menuItemId: 'm-bad',
            name: 'Tampered Dish',
            qty: 2,
            unitPrice: -500,
            gstPercent: 250,
            addOns: [OrderAddOn(name: 'Bad Addon', price: double.nan)],
          ),
          OrderLineItem(
            menuItemId: 'm-ok',
            name: 'Real Dish',
            qty: 1,
            unitPrice: 200,
            gstPercent: 150,
          ),
        ];

        final res = BillCalculator.compute(
          items: tamperedItems,
          gstEnabled: true,
          discountType: DiscountType.percent,
          discountValue: double.nan,
          canApplyDiscount: true,
          maxDiscountPercent: double.nan,
        );
        expect(res.subtotal, 200.0);
        expect(res.discountAmount, 0.0);
        expect(res.wasDiscountClamped, isTrue);
        // GST clamped to 100% max (200 * 100% = 200 tax)
        expect(res.totalTax, 200.0);
        expect(res.grandTotal, 400.0);

        final negCash = BillCalculator.compute(
          items: const [
            OrderLineItem(
              menuItemId: 'm1',
              name: 'Coffee',
              qty: 1,
              unitPrice: 100,
              gstPercent: 0,
            ),
          ],
          gstEnabled: false,
          paymentMode: PaymentMode.cash,
          cashReceived: -50,
        );
        expect(negCash.isPaymentValid, isFalse);
        expect(negCash.canFinalize, isFalse);

        final negSplit = BillCalculator.compute(
          items: const [
            OrderLineItem(
              menuItemId: 'm1',
              name: 'Coffee',
              qty: 1,
              unitPrice: 100,
              gstPercent: 0,
            ),
          ],
          gstEnabled: false,
          paymentMode: PaymentMode.split,
          splitCash: -50,
          splitUpi: 150,
          splitCard: 0,
        );
        expect(negSplit.isSplitValid, isFalse);
        expect(negSplit.isPaymentValid, isFalse);
        expect(negSplit.canFinalize, isFalse);
      },
    );
  });

  group('BillPrinterService PDF generation', () {
    final config = RestaurantConfig(
      name: 'PlateGrid Bistro & Cafe',
      address: '12 MG Road, Bengaluru',
      phone: '+91 98765 43210',
      gstin: '29ABCDE1234F1Z5',
      updatedAt: DateTime.now().toUtc(),
    );

    BillModel sampleBill({bool gstEnabled = true, bool isVoided = false}) {
      return BillModel(
        id: 'b1',
        billNumber: 'PG-20261219-0001',
        orderType: OrderType.table,
        tableCode: 'T02',
        items: const [
          OrderLineItem(
            menuItemId: 'm1',
            name: 'Truffle Pasta',
            variantName: 'Large',
            addOns: [OrderAddOn(name: 'Extra Cheese', price: 40)],
            qty: 2,
            unitPrice: 320,
            gstPercent: 5,
            notes: 'Al dente',
          ),
        ],
        subtotal: 720,
        gstEnabled: gstEnabled,
        cgstAmount: gstEnabled ? 18 : 0,
        sgstAmount: gstEnabled ? 18 : 0,
        totalTax: gstEnabled ? 36 : 0,
        discountType: DiscountType.flatInr,
        discountValue: 20,
        discountAmount: 20,
        grandTotal: gstEnabled ? 736 : 700,
        paymentMode: PaymentMode.split,
        paymentBreakdown: gstEnabled
            ? const {'cash': 400, 'upi': 336, 'card': 0}
            : const {'cash': 400, 'upi': 300, 'card': 0},
        createdByUserId: 'u1',
        createdByName: 'Cashier',
        createdAt: DateTime.now().toUtc(),
        customerName: 'Aarav',
        customerPhone: '9876501234',
        isVoided: isVoided,
        voidReason: isVoided ? 'Duplicate print' : '',
      );
    }

    test('generates valid %PDF- bytes for 58mm, 80mm, and A4 (GST/Non-GST/Voided)', () async {
      for (final size in PrinterPaperSize.values) {
        for (final gst in const [true, false]) {
          for (final voided in const [false, true]) {
            final bytes = await BillPrinterService.buildReceiptPdf(
              sampleBill(gstEnabled: gst, isVoided: voided),
              config,
              paperSize: size,
            );
            expect(bytes.length, greaterThan(500));
            final header = ascii.decode(bytes.take(5).toList());
            expect(header, '%PDF-');
          }
        }
      }
      expect(BillPrinterService.sanitizePdfText('₹500'), 'Rs. 500');
      expect(
        BillPrinterService.sanitizePdfText('Paneer पनीर 🌶️ … × 2'),
        'Paneer   ... x 2',
      );
      expect(
        BillPrinterService.sanitizePdfFilename('../../etc/passwd/PG-01'),
        'etc_passwd_PG-01',
      );
    });

    test(
      'generates multi-item 58mm/80mm/A4 PDFs with notes and long address without clipping or leaking secrets',
      () async {
        final longConfig = config.copyWith(
          address:
              'Floor 4, Heritage Courtyard, 128 Mahatma Gandhi Road, Indiranagar, Bengaluru 560038',
          billFooterNote:
              'Thank you for dining with us! Visit again soon for seasonal specials.',
          pairingCode: 'SECRET-PAIR-9999',
        );
        final manyItems = List<OrderLineItem>.generate(
          18,
          (i) => OrderLineItem(
            menuItemId: 'item-$i',
            name: 'Chef Special Platter Number ${i + 1} with Herbs',
            variantName: 'Large',
            addOns: const [OrderAddOn(name: 'Extra Dip', price: 30)],
            qty: 1,
            unitPrice: 250,
            gstPercent: 5,
            notes: 'Less spicy please',
          ),
        );
        final bigBill = sampleBill().copyWith(
          items: manyItems,
          subtotal: 5040,
          cgstAmount: 126,
          sgstAmount: 126,
          totalTax: 252,
          grandTotal: 5292,
          notes: 'Birthday table — pack extra tissues',
        );

        for (final size in PrinterPaperSize.values) {
          final bytes = await BillPrinterService.buildReceiptPdf(
            bigBill,
            longConfig,
            paperSize: size,
          );
          expect(bytes.length, greaterThan(1000));
          expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
          final rawLatin1 = latin1.decode(bytes, allowInvalid: true);
          expect(rawLatin1, isNot(contains('SECRET-PAIR-9999')));
        }
      },
    );
  });

  group('Billing widget tests', () {
    late Directory tempDir;
    late JsonDatabase db;
    late _RecordingLanSyncDelegate lanDelegate;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('plategrid_billing_');
      db = JsonDatabase(rootDirectory: tempDir);
      await db.init();
      lanDelegate = _RecordingLanSyncDelegate();
    });

    tearDown(() async {
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<ProviderContainer> buildContainer({
      required String loginUsername,
      required String loginPin,
    }) async {
      final container = ProviderContainer(
        overrides: [jsonDatabaseProvider.overrideWithValue(db)],
      );
      final repo = container.read(appDataProvider.notifier);
      repo.registerSyncDelegate(lanDelegate);
      final user = await repo.loginWithPin(
        username: loginUsername,
        pin: loginPin,
      );
      expect(user, isNotNull);
      return container;
    }

    testWidgets(
      'DirectBillScreen adds items, toggles GST, caps discount, computes change, persists bill & Takeaway KOT',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final container = (await tester.runAsync(
          () => buildContainer(loginUsername: 'cashier', loginPin: '5555'),
        ))!;
        addTearDown(container.dispose);

        // Seed one clean option-free item for fast tapping.
        const testItem = MenuItem(
          id: 'test-chai',
          categoryId: 'cat-beverages',
          name: 'House Special Chai',
          price: 100,
          gstPercent: 5,
          dietaryType: DietaryType.veg,
          isAvailable: true,
        );
        await tester.runAsync(() async {
          await container.read(appDataProvider.notifier).upsertMenuItem(testItem);
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: const Scaffold(body: DirectBillScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap menu tile twice -> ₹200 subtotal.
        await tester.tap(find.text('House Special Chai').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('House Special Chai').first);
        await tester.pumpAndSettle();

        // Toggle Without GST -> Total becomes ₹200.00, then back to With GST -> ₹210.00.
        await tester.ensureVisible(find.text('Without GST'));
        await tester.tap(find.text('Without GST'));
        await tester.pumpAndSettle();
        expect(find.text('₹200.00'), findsWidgets);

        await tester.ensureVisible(find.text('With GST'));
        await tester.tap(find.text('With GST'));
        await tester.pumpAndSettle();
        expect(find.text('₹210.00'), findsWidgets);

        // Cashier has maxDiscountPercent = 10%. Try 25% -> clamped hint shown!
        final discountRow = find.byKey(const ValueKey('direct_bill_discount_row'));
        await tester.ensureVisible(discountRow);
        await tester.tap(discountRow);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('% Percent'));
        await tester.tap(find.text('% Percent'));
        await tester.pumpAndSettle();
        final discountField = find.byKey(const ValueKey('billing_discount_input'));
        await tester.ensureVisible(discountField);
        await tester.enterText(discountField, '25');
        await tester.pumpAndSettle();
        expect(find.text('Capped at 10% max for your role.'), findsOneWidget);

        // Enter valid 10% discount -> ₹200 - ₹20 = ₹180 + 5% (₹9) = ₹189.00.
        await tester.enterText(discountField, '10');
        await tester.pumpAndSettle();
        expect(find.text('₹189.00'), findsWidgets);

        // Cash tendered ₹500 -> Change Due ₹311.00.
        final cashBtn = find.text('₹500');
        await tester.ensureVisible(cashBtn);
        await tester.tap(cashBtn);
        await tester.pumpAndSettle();
        expect(find.text('₹311.00'), findsOneWidget);

        // Enable Takeaway KOT checkbox.
        final kotToggle = find.text('Send Takeaway KOT to Kitchen');
        await tester.ensureVisible(kotToggle);
        await tester.tap(kotToggle);
        await tester.pumpAndSettle();

        // Generate & Print Bill (tap inside runAsync so disk I/O runs in real zone).
        final generateBtn = find.byKey(const ValueKey('direct_bill_pay_button'));
        await tester.ensureVisible(generateBtn);
        await tester.tap(generateBtn);
        await tester.pump();
        for (var i = 0; i < 100; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump();
          final s = container.read(appDataProvider);
          final hasLog = s.logs.any((l) => l.action == 'BILL_CREATED');
          if (s.bills.isNotEmpty &&
              s.kots.isNotEmpty &&
              hasLog &&
              find.byType(CircularProgressIndicator).evaluate().isEmpty &&
              find.text('Bill Generated!').evaluate().isNotEmpty) {
            break;
          }
        }
        await tester.pumpAndSettle();

        // Bill Generated animation appears FIRST before Receipt Preview.
        expect(find.text('Bill Generated!'), findsOneWidget);
        expect(find.text('Receipt Preview'), findsNothing);
        expect(find.text('Change ₹311.00'), findsOneWidget);

        // Tap View & Print Bill -> Receipt preview modal opens next.
        await tester.tap(
          find.byKey(const ValueKey('bill_generated_view_print_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Receipt Preview'), findsOneWidget);

        final state = container.read(appDataProvider);
        expect(state.bills.length, 1);
        final savedBill = state.bills.first;
        expect(savedBill.grandTotal, 189.0);
        expect(savedBill.discountAmount, 20.0);
        expect(savedBill.cashReceived, 500.0);
        expect(savedBill.changeDue, 311.0);
        expect(savedBill.gstEnabled, isTrue);

        // Takeaway KOT created with KotSource.takeawayDirectBill.
        expect(state.kots.length, 1);
        expect(state.kots.first.source, KotSource.takeawayDirectBill);

        // Local standalone bill & audit log persisted cleanly.
        expect(savedBill.billNumber, isNotEmpty);
        expect(
          state.logs.any((l) => l.action == 'BILL_CREATED'),
          isTrue,
        );
      },
    );

    testWidgets(
      'DirectBillScreen restricts access for waiter without canMakeDirectBill',
      (tester) async {
        final container = (await tester.runAsync(
          () => buildContainer(loginUsername: 'waiter', loginPin: '3333'),
        ))!;
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: const Scaffold(body: DirectBillScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Direct Billing Restricted'), findsOneWidget);
      },
    );

    testWidgets(
      'TableSettlementSheet merges Waiter + Customer Self-Order KOTs, settles bill, revokes token, and frees table',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final container = (await tester.runAsync(
          () => buildContainer(loginUsername: 'cashier', loginPin: '5555'),
        ))!;
        addTearDown(container.dispose);

        final repo = container.read(appDataProvider.notifier);
        final targetTable = container.read(tablesProvider).first;
        final now = DateTime.now().toUtc();

        const waiterKotId = 'kot-waiter-1';
        const customerKotId = 'kot-cust-2';
        const sessionId = 'sess-live-1';
        const originalToken = 'VALID_TOKEN_123456';

        await tester.runAsync(() async {
          await repo.upsertSession(
            TableSession(
              sessionId: sessionId,
              tableId: targetTable.id,
              tableCode: targetTable.code,
              status: SessionStatus.waiterVerified,
              token: originalToken,
              draftItems: const [
                // Must NOT be double-counted alongside KOT #1!
                OrderLineItem(
                  menuItemId: 'm-w1',
                  name: 'Paneer Tikka',
                  qty: 1,
                  unitPrice: 200,
                  gstPercent: 5,
                ),
              ],
              kotIds: const [waiterKotId, customerKotId],
              verifiedByWaiterId: 'u-waiter',
              verifiedByWaiterName: 'Waiter',
              createdAt: now.subtract(const Duration(minutes: 25)),
              verifiedAt: now.subtract(const Duration(minutes: 20)),
            ),
          );
          await repo.upsertTable(
            targetTable.copyWith(
              status: TableStatus.activeSession,
              currentSessionId: sessionId,
            ),
          );
          await repo.createKot(
            KotOrder(
              id: waiterKotId,
              kotNumber: 'KOT-0101',
              sessionId: sessionId,
              tableId: targetTable.id,
              tableCode: targetTable.code,
              source: KotSource.table,
              status: KotStatus.served,
              items: const [
                OrderLineItem(
                  menuItemId: 'm-w1',
                  name: 'Paneer Tikka',
                  qty: 1,
                  unitPrice: 200,
                  gstPercent: 5,
                ),
              ],
              createdByUserId: 'u-waiter',
              createdByName: 'Waiter',
              createdAt: now.subtract(const Duration(minutes: 20)),
              updatedAt: now,
            ),
          );
          await repo.createKot(
            KotOrder(
              id: customerKotId,
              kotNumber: 'KOT-0102',
              sessionId: sessionId,
              tableId: targetTable.id,
              tableCode: targetTable.code,
              source: KotSource.customerSelfOrder,
              status: KotStatus.ready,
              items: const [
                OrderLineItem(
                  menuItemId: 'm-c1',
                  name: 'Cold Coffee',
                  qty: 1,
                  unitPrice: 100,
                  gstPercent: 5,
                ),
              ],
              createdByUserId: 'customer',
              createdByName: 'Guest QR',
              createdAt: now.subtract(const Duration(minutes: 10)),
              updatedAt: now,
            ),
          );
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: Scaffold(
                body: TableSettlementSheet(tableId: targetTable.id),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Both KOTs & source badges displayed; draftItems NOT double-counted (subtotal 300 + 5% GST = 315).
        expect(find.text('KOT-0101'), findsOneWidget);
        expect(find.text('KOT-0102'), findsOneWidget);
        expect(find.text('Table'), findsOneWidget);
        expect(find.text('Customer Self-Order'), findsOneWidget);
        expect(find.text('₹315.00'), findsWidgets);

        // KOT-0102 is still Ready (not Served) -> Settlement button MUST be hidden!
        expect(find.text('Settle Bill & Free Table'), findsNothing);
        expect(
          find.byKey(const ValueKey('settlement_unserved_banner')),
          findsOneWidget,
        );

        // Mark KOT-0102 Served -> Settlement unlocks with ordered-items verification checkbox!
        await tester.runAsync(() async {
          await repo.updateKotStatus(customerKotId, KotStatus.served);
          // Allow Riverpod ProviderContainer's scheduled post-mutation microtask/Future flush to run.
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pumpAndSettle();
        final verifyCheckbox = find.byKey(
          const ValueKey('settlement_verify_items_checkbox'),
        );
        expect(verifyCheckbox, findsOneWidget);
        await tester.ensureVisible(verifyCheckbox);
        await tester.tap(verifyCheckbox);
        await tester.pumpAndSettle();

        final settleBtn = find.text('Settle Bill & Free Table');
        expect(settleBtn, findsOneWidget);
        await tester.ensureVisible(settleBtn);
        await tester.runAsync(() async {
          await tester.tap(settleBtn);
          for (var i = 0; i < 40; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
            final s = container.read(appDataProvider);
            final closed = s.sessions
                .where((x) => x.sessionId == sessionId)
                .firstOrNull;
            if (s.bills.isNotEmpty && closed?.status == SessionStatus.closed) {
              break;
            }
          }
          await Future<void>.delayed(const Duration(milliseconds: 120));
        });
        await tester.pumpAndSettle();

        // Settled table celebration animation appears first -> tap View & Print Bill -> Receipt Preview opens.
        expect(find.text('Table ${targetTable.code} Settled!'), findsOneWidget);
        await tester.runAsync(() async {
          await tester.tap(
            find.byKey(const ValueKey('settled_view_print_bill_btn')),
          );
          await Future<void>.delayed(const Duration(milliseconds: 80));
        });
        await tester.pumpAndSettle();
        expect(find.text('Receipt Preview'), findsOneWidget);

        final state = container.read(appDataProvider);
        expect(state.bills.length, 1);
        final bill = state.bills.first;
        expect(bill.orderType, OrderType.table);
        expect(bill.sessionId, sessionId);
        expect(bill.grandTotal, 315.0);

        final closedSession = state.sessions.firstWhere(
          (s) => s.sessionId == sessionId,
        );
        expect(closedSession.status, SessionStatus.closed);
        expect(closedSession.token, isNot(originalToken));
        expect(closedSession.token, startsWith('REVOKED_'));

        final freedTable = state.tables.firstWhere(
          (t) => t.id == targetTable.id,
        );
        expect(freedTable.status, TableStatus.free);
        expect(freedTable.currentSessionId, isNull);

        expect(
          state.logs.any((l) => l.action == 'BILL_CREATED'),
          isTrue,
        );
        expect(
          state.logs.any((l) => l.action == 'SESSION_CLOSED'),
          isTrue,
        );
      },
    );

    testWidgets(
      'DirectBillScreen & BillsHistoryScreen render without overflow on Phone (390x844) and Tablet (820x1180)',
      (tester) async {
        final container = (await tester.runAsync(
          () => buildContainer(loginUsername: 'admin', loginPin: '1234'),
        ))!;
        addTearDown(container.dispose);

        for (final size in const [Size(390, 844), Size(820, 1180)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: PlateGridTheme.light(),
                home: const Scaffold(body: DirectBillScreen()),
              ),
            ),
          );
          await tester.pumpAndSettle();
          if (size.width < 760) {
            expect(find.text('Direct Bill'), findsOneWidget);
            expect(find.text('Veg Only'), findsOneWidget);
          } else {
            expect(
              find.byKey(const ValueKey('direct_bill_pay_button')),
              findsOneWidget,
            );
          }
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: PlateGridTheme.light(),
                home: const Scaffold(body: BillsHistoryScreen()),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Active Revenue'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );

    testWidgets(
      'DirectBillScreen resets discount when switching Flat <-> Percent and restricts BillsHistoryScreen by role',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final adminContainer = (await tester.runAsync(
          () => buildContainer(loginUsername: 'admin', loginPin: '1234'),
        ))!;
        addTearDown(adminContainer.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: adminContainer,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: const Scaffold(body: DirectBillScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Select ₹ Flat and enter 50.
        final discountRow = find.byKey(const ValueKey('direct_bill_discount_row'));
        await tester.ensureVisible(discountRow);
        await tester.tap(discountRow);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('₹ Flat'));
        await tester.tap(find.text('₹ Flat'));
        await tester.pumpAndSettle();
        final discountField = find.byKey(
          const ValueKey('billing_discount_input'),
        );
        await tester.enterText(discountField, '50');
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(discountField).controller?.text,
          '50',
        );

        // Switch to % Percent -> field must clear so ₹50 does not become 50%!
        await tester.ensureVisible(find.text('% Percent'));
        await tester.tap(find.text('% Percent'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(discountField).controller?.text,
          isEmpty,
        );

        // Waiter cannot access BillsHistoryScreen.
        final waiterContainer = (await tester.runAsync(
          () => buildContainer(loginUsername: 'waiter', loginPin: '3333'),
        ))!;
        addTearDown(waiterContainer.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: waiterContainer,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: const Scaffold(body: BillsHistoryScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Bills Ledger Restricted'), findsOneWidget);
      },
    );

    testWidgets(
      'TableSettlementSheet blocks kitchen interim print and renders cleanly on Phone (390x844)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final container = (await tester.runAsync(
          () => buildContainer(loginUsername: 'kitchen', loginPin: '4444'),
        ))!;
        addTearDown(container.dispose);

        final repo = container.read(appDataProvider.notifier);
        final table = container.read(tablesProvider).first;
        final now = DateTime.now().toUtc();
        await tester.runAsync(() async {
          await repo.upsertSession(
            TableSession(
              sessionId: 'sess-phone-1',
              tableId: table.id,
              tableCode: table.code,
              status: SessionStatus.waiterVerified,
              token: 'tok-phone-1',
              kotIds: const ['kot-phone-1'],
              createdAt: now,
              verifiedAt: now,
            ),
          );
          await repo.upsertTable(
            table.copyWith(
              status: TableStatus.activeSession,
              currentSessionId: 'sess-phone-1',
            ),
          );
          await repo.createKot(
            KotOrder(
              id: 'kot-phone-1',
              kotNumber: 'KOT-0201',
              sessionId: 'sess-phone-1',
              tableId: table.id,
              tableCode: table.code,
              items: const [
                OrderLineItem(
                  menuItemId: 'm1',
                  name: 'Masala Dosa',
                  qty: 2,
                  unitPrice: 120,
                  gstPercent: 5,
                ),
              ],
              createdByUserId: 'u-waiter',
              createdByName: 'Waiter',
              createdAt: now,
              updatedAt: now,
            ),
          );
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: Scaffold(body: TableSettlementSheet(tableId: table.id)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Kitchen user cannot tap Print Interim Bill or Settle Bill (hidden while KOT unserved).
        final interimBtn = tester.widget<ElevatedButton>(
          find.ancestor(
            of: find.text('Print Interim Bill'),
            matching: find.byType(ElevatedButton),
          ),
        );
        expect(interimBtn.onPressed, isNull);
        expect(find.text('Settle Bill & Free Table'), findsNothing);
      },
    );

    testWidgets(
      'DirectBillScreen & BillsHistoryScreen wire PlateGridShortcutBus and DirectBill preserves cart when Client Mode Host rejects bill',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final container = (await tester.runAsync(
          () => buildContainer(loginUsername: 'cashier', loginPin: '5555'),
        ))!;
        addTearDown(container.dispose);

        const testItem = MenuItem(
          id: 'test-client-chai',
          categoryId: 'cat-beverages',
          name: 'Client Sync Tea',
          price: 100,
          gstPercent: 5,
          dietaryType: DietaryType.veg,
          isAvailable: true,
        );
        await tester.runAsync(() async {
          await container.read(appDataProvider.notifier).upsertMenuItem(testItem);
        });

        // Switch repository to Cloud Online Mode with failing delegate (Server rejects).
        final repo = container.read(appDataProvider.notifier);
        lanDelegate.nextMutationSucceeds = false;
        repo.setCloudStatus(
          const CloudSyncStatus(
            mode: AppMode.cloudOnline,
            isOnline: true,
            isPaired: true,
            cloudApiBaseUrl: 'https://api.plategrid.in',
          ),
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: const Scaffold(body: DirectBillScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Trigger F4 via global PlateGridShortcutBus -> focuses search field.
        expect(PlateGridShortcutBus.triggerSearch(), isTrue);
        await tester.pump();
        final searchField = tester.widget<PgSearchField>(
          find.byType(PgSearchField),
        );
        expect(searchField.focusNode?.hasFocus, isTrue);

        // Add item to cart and trigger Ctrl+P via PlateGridShortcutBus.
        await tester.tap(find.text('Client Sync Tea').first);
        await tester.pumpAndSettle();
        expect(find.text('1 items selected'), findsOneWidget);

        await tester.runAsync(() async {
          expect(PlateGridShortcutBus.triggerPrint(), isTrue);
          await Future<void>.delayed(const Duration(milliseconds: 120));
        });
        await tester.pumpAndSettle();

        // Host rejected -> cart MUST NOT clear, receipt MUST NOT open, error SnackBar shown, billNumber sent empty!
        expect(find.text('Receipt Preview'), findsNothing);
        expect(find.text('1 items selected'), findsOneWidget);
        expect(find.text('Host denied direct bill (403)'), findsOneWidget);
        expect(
          lanDelegate.mutations.any(
            (m) =>
                m.method == 'POST' &&
                m.path == '/api/v1/bills' &&
                (m.body?['bill_number'] ?? '') == '',
          ),
          isTrue,
        );

        // Switch to BillsHistoryScreen -> DirectBill unregistered, BillsHistory registers F4.
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: const Scaffold(body: BillsHistoryScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(PlateGridShortcutBus.triggerSearch(), isTrue);
        await tester.pump();
        final ledgerSearch = tester.widget<PgSearchField>(
          find.byType(PgSearchField),
        );
        expect(ledgerSearch.focusNode?.hasFocus, isTrue);

        // Dispose unregisters shortcut handlers cleanly.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(PlateGridShortcutBus.triggerSearch(), isFalse);
        expect(PlateGridShortcutBus.triggerPrint(), isFalse);
      },
    );

    testWidgets(
      'BillsHistoryScreen displays full bill details and supports Create, Edit, and Delete CRUD',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final container = (await tester.runAsync(
          () => buildContainer(loginUsername: 'admin', loginPin: '1234'),
        ))!;
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.dark(),
              builder: (_, c) =>
                  PgToastScope(child: c ?? const SizedBox.shrink()),
              home: const Scaffold(body: BillsHistoryScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // CREATE: click New Bill, add custom item, fill customer, save
        await tester.tap(find.byKey(const ValueKey('bills_create_btn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('bill_form_customer_name')),
          'Aarav Mehta',
        );
        await tester.enterText(
          find.byKey(const ValueKey('bill_form_custom_name')),
          'Tandoori Platter',
        );
        await tester.enterText(
          find.byKey(const ValueKey('bill_form_custom_price')),
          '400',
        );
        await tester.tap(
          find.byKey(const ValueKey('bill_form_add_custom_btn')),
        );
        await tester.pumpAndSettle();

        await tester.runAsync(() async {
          await tester.tap(find.byKey(const ValueKey('bill_form_save_btn')));
          for (var i = 0; i < 40; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
            if (container.read(billsProvider).isNotEmpty) break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pumpAndSettle();

        expect(container.read(billsProvider).length, 1);
        final createdBill = container.read(billsProvider).first;
        // Full item info displayed directly on bills page
        expect(find.textContaining('Tandoori Platter'), findsWidgets);
        expect(find.textContaining('Aarav Mehta'), findsWidgets);

        // EDIT: update customer name
        await tester.ensureVisible(
          find.byKey(ValueKey('bill_edit_${createdBill.id}')),
        );
        await tester.tap(find.byKey(ValueKey('bill_edit_${createdBill.id}')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('bill_form_customer_name')),
          'Riya Sharma',
        );
        await tester.runAsync(() async {
          await tester.tap(find.byKey(const ValueKey('bill_form_save_btn')));
          for (var i = 0; i < 40; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
            if (container.read(billsProvider).first.customerName ==
                'Riya Sharma') {
              break;
            }
          }
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pumpAndSettle();
        expect(
          container.read(billsProvider).first.customerName,
          'Riya Sharma',
        );

        // DELETE: remove bill via confirm dialog
        await tester.ensureVisible(
          find.byKey(ValueKey('bill_delete_${createdBill.id}')),
        );
        await tester.runAsync(() async {
          await tester.tap(find.byKey(ValueKey('bill_delete_${createdBill.id}')));
        });
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await tester.tap(find.widgetWithText(ElevatedButton, 'Delete Bill'));
          for (var i = 0; i < 60; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
            if (container.read(billsProvider).isEmpty &&
                container
                    .read(logsProvider)
                    .any((l) => l.action == 'BILL_DELETED')) {
              break;
            }
          }
          await Future<void>.delayed(const Duration(milliseconds: 120));
        });
        await tester.pumpAndSettle();
        expect(container.read(billsProvider), isEmpty);
      },
    );

    testWidgets(
      'BillsHistoryScreen defaults to Table view, paginates 10 bills at a time, and expands only the selected Card in Card view',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final container = (await tester.runAsync(
          () => buildContainer(loginUsername: 'admin', loginPin: '1234'),
        ))!;
        addTearDown(container.dispose);

        final repo = container.read(appDataProvider.notifier);
        final admin = container.read(currentUserProvider)!;
        final baseTime = DateTime(2026, 12, 24, 18, 0);

        // Seed 14 bills (newest first will be PG-T14 .. PG-T01)
        await tester.runAsync(() async {
          for (var i = 1; i <= 14; i++) {
            final numStr = i.toString().padLeft(2, '0');
            await repo.createBill(
              BillModel(
                id: 'bill-page-$numStr',
                billNumber: 'PG-T$numStr',
                orderType: OrderType.directCounter,
                items: [
                  OrderLineItem(
                    menuItemId: 'itm-$numStr',
                    name: 'Special Dish $numStr',
                    qty: 1,
                    unitPrice: 100 + i * 10,
                    gstPercent: 5,
                  ),
                ],
                subtotal: 100 + i * 10,
                gstEnabled: true,
                cgstAmount: (100 + i * 10) * 0.025,
                sgstAmount: (100 + i * 10) * 0.025,
                grandTotal: (100 + i * 10) * 1.05,
                paymentMode: PaymentMode.upi,
                customerName: 'Guest $numStr',
                createdByUserId: admin.id,
                createdByName: admin.displayName,
                createdAt: baseTime.add(Duration(minutes: i)),
              ),
            );
          }
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              builder: (_, c) =>
                  PgToastScope(child: c ?? const SizedBox.shrink()),
              home: const Scaffold(body: BillsHistoryScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Default view is Table View (shows table column header 'GUEST & ITEMS')
        expect(find.text('GUEST & ITEMS'), findsOneWidget);
        // Header reflects 10 of 14 invoices loaded initially
        expect(find.textContaining('Showing 10 of 14 invoices'), findsOneWidget);
        expect(find.text('PG-T14'), findsWidgets);
        // Scroll to bottom of ledger to inspect pagination footer & rows 5..10
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('bills_load_more_btn')),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Showing 10 of 14 bills'), findsOneWidget);
        expect(find.text('PG-T05'), findsOneWidget);
        expect(find.text('PG-T04'), findsNothing);
        expect(find.text('Load 4 More'), findsOneWidget);

        // 2. Tap Load More -> all 14 bills appear
        await tester.tap(find.byKey(const ValueKey('bills_load_more_btn')));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('PG-T01'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Showing 14 of 14 bills'), findsOneWidget);
        expect(find.text('PG-T04'), findsOneWidget);
        expect(find.text('PG-T01'), findsOneWidget);

        // 3. Scroll back up & switch to Card View -> all cards collapsed by default
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('bills_view_cards')),
          -300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('bills_view_cards')));
        await tester.pumpAndSettle();

        expect(find.text('GUEST & ITEMS'), findsNothing);
        // Full card detail actions ('Print / Preview') are not mounted while collapsed
        expect(find.text('Print / Preview'), findsNothing);

        // Tap newest card (PG-T14) -> ONLY that card expands
        await tester.ensureVisible(find.text('PG-T14').first);
        await tester.tap(find.text('PG-T14').first);
        await tester.pumpAndSettle();

        expect(find.text('Print / Preview'), findsOneWidget);
        expect(find.byKey(const ValueKey('bill_edit_bill-page-14')), findsOneWidget);
        expect(find.byKey(const ValueKey('bill_edit_bill-page-13')), findsNothing);

        // Tap second card (PG-T13) -> collapses PG-T14, expands ONLY PG-T13
        await tester.ensureVisible(find.text('PG-T13').first);
        await tester.tap(find.text('PG-T13').first);
        await tester.pumpAndSettle();

        expect(find.text('Print / Preview'), findsOneWidget);
        expect(find.byKey(const ValueKey('bill_edit_bill-page-14')), findsNothing);
        expect(find.byKey(const ValueKey('bill_edit_bill-page-13')), findsOneWidget);

        // Check zero overflows on 390x844 phone too
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const ValueKey('bills_view_table')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'DirectBillScreen keeps discount segments and quick tender pills inline on single rows',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final container = (await tester.runAsync(
          () => buildContainer(loginUsername: 'cashier', loginPin: '5555'),
        ))!;
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: const Scaffold(body: DirectBillScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Discount editor starts collapsed behind direct_bill_discount_row,
        // and when opened its segments share one horizontal row.
        expect(find.text('None'), findsNothing);
        await tester.ensureVisible(
          find.byKey(const ValueKey('direct_bill_discount_row')),
        );
        await tester.tap(find.byKey(const ValueKey('direct_bill_discount_row')));
        await tester.pumpAndSettle();
        final noneDy = tester.getCenter(find.text('None')).dy;
        final flatDy = tester.getCenter(find.text('₹ Flat')).dy;
        final pctDy = tester.getCenter(find.text('% Percent')).dy;
        expect((noneDy - flatDy).abs(), lessThan(2.0));
        expect((noneDy - pctDy).abs(), lessThan(2.0));

        // Quick tender pills share one horizontal row (not stretched full width).
        await tester.ensureVisible(find.text('Exact'));
        await tester.pumpAndSettle();
        final exactDy = tester.getCenter(find.text('Exact')).dy;
        final hundredDy = tester.getCenter(find.text('₹100')).dy;
        expect((exactDy - hundredDy).abs(), lessThan(2.0));

        // Customer details are collapsed behind '+ Customer' and open on tap.
        expect(find.text('Customer Name'), findsNothing);
        await tester.ensureVisible(find.text('+ Customer'));
        await tester.tap(find.text('+ Customer'));
        await tester.pumpAndSettle();
        expect(find.text('Customer Name'), findsOneWidget);
        expect(find.text('Phone Number'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'BillGeneratedAnimationDialog renders cleanly on Phone (390x844) in Light and Dark mode',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final bill = BillModel(
          id: 'bill-anim-1',
          billNumber: 'PG-2026-0042',
          orderType: OrderType.takeaway,
          items: const [
            OrderLineItem(
              menuItemId: 'm-1',
              name: 'Masala Chai',
              qty: 2,
              unitPrice: 90,
              gstPercent: 5,
            ),
          ],
          subtotal: 180,
          gstEnabled: true,
          cgstAmount: 4.5,
          sgstAmount: 4.5,
          totalTax: 9,
          grandTotal: 189,
          paymentMode: PaymentMode.cash,
          cashReceived: 500,
          changeDue: 311,
          createdByUserId: 'u-cashier',
          createdByName: 'Cashier',
          createdAt: DateTime(2026, 12, 24, 17, 0),
        );
        final config = RestaurantConfig(
          name: 'PlateGrid Bistro',
          address: 'MG Road',
          phone: '9876543210',
          currencySymbol: '₹',
          updatedAt: DateTime(2026, 12, 24, 17, 0),
        );

        for (final theme in [PlateGridTheme.light(), PlateGridTheme.dark()]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: Center(
                  child: BillGeneratedAnimationDialog(
                    bill: bill,
                    config: config,
                    kotNumber: 'KOT-0018',
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Bill Generated!'), findsOneWidget);
          expect(find.text('Takeaway'), findsOneWidget);
          expect(find.text('KOT Sent • KOT-0018'), findsOneWidget);
          expect(find.text('PG-2026-0042'), findsOneWidget);
          expect(find.text('2 items'), findsOneWidget);
          expect(find.text('₹189.00'), findsOneWidget);
          expect(find.text('Paid via Cash'), findsOneWidget);
          expect(find.text('Change ₹311.00'), findsOneWidget);
          expect(find.text('Opening print preview...'), findsOneWidget);
          expect(find.text('View & Print Bill'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
