import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/utils/utils.dart';
import 'package:plategrid_local/core/navigation/app_router.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';
import 'package:plategrid_local/features/billing/bill_printer_service.dart';
import 'package:plategrid_local/features/reports/reports.dart';
import 'package:plategrid_local/features/settings/printers_setup_screen.dart';
import 'package:plategrid_local/features/web_menu_backups/backup_utils.dart';
import 'package:plategrid_local/features/web_menu_backups/web_menu_backups_providers.dart';
import 'package:plategrid_local/features/web_menu_backups/web_menu_backups_screen.dart';

void main() {
  late Directory tempDir;
  late JsonDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dawatos_reports_printers_');
    db = JsonDatabase(rootDirectory: tempDir);
    await db.init();
  });

  tearDown(() async {
    await db.close();
    for (var attempt = 0; attempt < 5; attempt++) {
      try {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
        break;
      } on PathAccessException {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });

  Widget host(ProviderContainer container, Widget child) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: PlateGridTheme.light(),
        darkTheme: PlateGridTheme.dark(),
        themeMode: ThemeMode.light,
        home: PgToastScope(child: child),
      ),
    );
  }

  group('Upgraded Printers & Receipt Studio + Kitchen Routing', () {
    testWidgets(
      'PrintersSetupScreen configures receipt style, custom QR, custom bill text, kitchen printer & generates PDFs',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = ProviderContainer(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        final admin = container
            .read(accountsProvider)
            .firstWhere((a) => a.role == UserRole.admin);
        container.read(appDataProvider.notifier).setCurrentUser(admin);

        await tester.pumpWidget(host(container, const PrintersSetupScreen()));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('printers_setup_screen')), findsOneWidget);

        // Assign Kitchen KOT printer manually
        final manualField = find.byKey(const Key('printer_manual_name_field'));
        await tester.ensureVisible(manualField);
        await tester.pumpAndSettle();
        await tester.enterText(manualField, 'Epson TM-T82 Kitchen');
        final kitchenBtn = find.byKey(const Key('printer_assign_kitchen_btn'));
        await tester.ensureVisible(kitchenBtn);
        await tester.pumpAndSettle();
        await tester.tap(kitchenBtn);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(
          container.read(restaurantConfigProvider).kitchenPrinterName,
          'Epson TM-T82 Kitchen',
        );

        // Switch receipt style to Detailed GST
        final detailedCard = find.byKey(const Key('receipt_style_detailedGst'));
        await tester.ensureVisible(detailedCard);
        await tester.pumpAndSettle();
        await tester.tap(detailedCard);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(
          container.read(restaurantConfigProvider).receiptStyle,
          ReceiptPrintStyle.detailedGst,
        );

        // Update Custom UPI QR + Custom Header & Promo Text
        final qrField = find.byKey(const Key('printer_custom_qr_data_field'));
        await tester.ensureVisible(qrField);
        await tester.pumpAndSettle();
        await tester.enterText(qrField, 'gulmoharbistro@okicici');
        final headerField = find.byKey(const Key('printer_header_text_field'));
        await tester.ensureVisible(headerField);
        await tester.pumpAndSettle();
        await tester.enterText(headerField, 'Pure Veg Kitchen · Est. 2021');
        final promoField = find.byKey(const Key('printer_promo_text_field'));
        await tester.ensureVisible(promoField);
        await tester.pumpAndSettle();
        await tester.enterText(promoField, 'Free Wi-Fi: Gulmohar5G');
        final saveBtn = find.byKey(const Key('printer_save_custom_text_btn'));
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        final updatedCfg = container.read(restaurantConfigProvider);
        expect(updatedCfg.customReceiptQrData, 'gulmoharbistro@okicici');
        expect(updatedCfg.receiptHeaderText, 'Pure Veg Kitchen · Est. 2021');
        expect(updatedCfg.receiptPromoText, 'Free Wi-Fi: Gulmohar5G');
        expect(
          updatedCfg.resolvedReceiptQrPayload(billAmount: 504, billNumber: 'INV-101'),
          contains('upi://pay?'),
        );
        expect(find.byKey(const Key('preview_custom_qr_image')), findsOneWidget);

        // Verify real PDF generation for BOTH Thermal Bill (with QR & text) and Kitchen KOT
        final now = DateTime.utc(2027, 1, 1);
        final billPdf = await BillPrinterService.buildReceiptPdf(
          BillModel(
            id: 'b-1',
            billNumber: 'INV-101',
            items: const [
              OrderLineItem(
                menuItemId: 'm1',
                name: 'Paneer Tikka',
                qty: 2,
                unitPrice: 320,
              ),
            ],
            subtotal: 640,
            gstEnabled: true,
            cgstAmount: 16,
            sgstAmount: 16,
            totalTax: 32,
            grandTotal: 672,
            createdByUserId: admin.id,
            createdByName: admin.displayName,
            createdAt: now,
          ),
          updatedCfg,
        );
        expect(billPdf.length, greaterThan(1000));

        final kotPdf = await BillPrinterService.buildKotPdf(
          kots: [
            KotOrder(
              id: 'k-1',
              kotNumber: 'KOT-001',
              items: const [
                OrderLineItem(
                  menuItemId: 'm1',
                  name: 'Paneer Tikka',
                  qty: 2,
                  unitPrice: 320,
                ),
              ],
              createdByUserId: admin.id,
              createdByName: admin.displayName,
              createdAt: now,
              updatedAt: now,
            ),
          ],
          table: TableModel(
            id: 't-1',
            code: 'T01',
            name: 'Table 1',
            zone: 'Main Hall',
            capacity: 4,
            updatedAt: now,
          ),
          config: updatedCfg,
          stationLabel: 'KITCHEN',
        );
        expect(kotPdf.length, greaterThan(500));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('1-Year Busy Restaurant Big-Data JSON + All 7 Dedicated Report Pages', () {
    test(
      '1-year JSON backup passes checksum validation, restores cleanly into JsonDatabase, and powers all 7 analytics engines fast',
      () async {
        final file = File('test_data/dawatos_1year_busy_restaurant_backup.json');
        expect(await file.exists(), isTrue);

        final rawJson = await file.readAsString();
        final preview = BackupUtils.validateAndPreviewBackup(rawJson);
        expect(preview.isValid, isTrue, reason: preview.errorMessage);
        expect(preview.counts['bills'], greaterThan(4500));
        expect(preview.counts['expenses'], greaterThan(500));
        expect(preview.counts['tables'], 18);
        expect(preview.counts['menuItems'], 56);

        await db.restoreFromBackupJson(rawJson);
        expect(db.bills.length, greaterThan(4500));
        expect(db.expenses.length, greaterThan(500));

        final state = PlateGridState(
          config: db.config,
          accounts: db.accounts,
          menuCategories: db.menuCategories,
          menuItems: db.menuItems,
          tables: db.tables,
          sessions: db.sessions,
          kots: db.kots,
          bills: db.bills,
          expenses: db.expenses,
          logs: db.logs,
          currentUser: db.accounts.first,
        );
        final window = SuiteDateWindow.resolve(
          SuiteReportRange.oneYear,
          now: DateTime(2027, 1, 1, 23, 0),
          bills: state.bills,
        );

        final sw = Stopwatch()..start();
        final sales = ReportSuiteEngine.computeSales(state, window);
        final expenses = ReportSuiteEngine.computeExpenses(state, window);
        final gst = ReportSuiteEngine.computeGst(state, window);
        final tables = ReportSuiteEngine.computeTables(state, window);
        final stock = ReportSuiteEngine.computeStock(state, window);
        final menu = ReportSuiteEngine.computeMenu(state, window);
        final pnl = ReportSuiteEngine.computePnl(state, window);
        sw.stop();

        // All 7 full-year engines run cleanly with meaningful data
        expect(sales.billCount, greaterThan(4500));
        expect(sales.netSales, greaterThan(5000000));
        expect(expenses.totalExpenses, greaterThan(3000000));
        expect(gst.totalGstCollected, greaterThan(200000));
        expect(gst.slabs.length, greaterThanOrEqualTo(4));
        expect(tables.tables.length, 18);
        expect(tables.zones.length, 4);
        expect(stock.outOfStockCount, 4);
        expect(menu.starCount, greaterThan(0));
        expect(menu.dogCount, greaterThan(0));
        expect(pnl.monthlyRows.length, greaterThanOrEqualTo(12));
        expect(pnl.netProfit, greaterThan(0));
        expect(sw.elapsedMilliseconds, lessThan(2500));
      },
    );

    testWidgets(
      'Sidebar displays Reports (not Reports & P&L), RBAC guards all 7 /reports/* routes, and all 8 report screens render cleanly on Desktop & Phone',
      (tester) async {
        final container = ProviderContainer(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        final admin = container
            .read(accountsProvider)
            .firstWhere((a) => a.role == UserRole.admin);
        final waiter = container
            .read(accountsProvider)
            .firstWhere((a) => a.role == UserRole.waiter);
        container.read(appDataProvider.notifier).setCurrentUser(admin);

        // Verify sidebar label & RBAC for all 7 routes
        final navItems = buildPlateGridNavItems(container.read(appDataProvider));
        final reportsNav = navItems.firstWhere((n) => n.route == AppRoutes.reports);
        expect(reportsNav.label, 'Reports');
        for (final r in kAllReportPages) {
          expect(canAccessRoute(admin, r.route), isTrue);
          expect(canAccessRoute(waiter, r.route), isFalse);
        }

        final screens = <(String, Widget)>[
          ('Hub', const ReportsHubScreen()),
          ('Sales', const SalesReportScreen()),
          ('Expenses', const ExpenseReportScreen()),
          ('GST', const GstReportScreen()),
          ('Tables', const TableReportScreen()),
          ('Stock', const StockReportScreen()),
          ('Menu', const MenuReportScreen()),
          ('P&L', const PnlReportScreen()),
        ];

        for (final size in const [Size(1440, 900), Size(390, 844)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          for (final entry in screens) {
            await tester.pumpWidget(host(container, entry.$2));
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '${entry.$1} failed at $size',
            );
          }
        }
        addTearDown(tester.view.reset);
      },
    );

    test(
      'Restore keeps active admin logged in across different UUIDs and uploads restored data to Cloud (no pause)',
      () async {
        final file = File('test_data/dawatos_1year_busy_restaurant_backup.json');
        final rawJson = await file.readAsString();

        final container = ProviderContainer(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        final repo = container.read(appDataProvider.notifier);
        final ctrl = container.read(webMenuBackupsControllerProvider.notifier);

        var uploadCalls = 0;
        final stubDelegate = _RecordingCloudUploadDelegate(
          onUpload: () {
            uploadCalls++;
            return const CloudUploadResult(
              usedBulkEndpoint: true,
              uploadedCounts: {'bills': 4600, 'menuItems': 56, 'tables': 18},
              message: 'Uploaded restored 1-year backup to Cloud.',
            );
          },
        );
        repo.registerSyncDelegate(stubDelegate);

        // Simulate a live cloud-paired admin with a completely different UUID and no local PIN hash.
        final liveCloudAdmin = UserAccount(
          id: 'live-cloud-admin-uuid-999',
          username: 'admin',
          displayName: 'Kishan',
          role: UserRole.admin,
          permissions: UserPermissions.defaultsForRole(UserRole.admin),
          pinSalt: '',
          pinHash: '',
          passwordSalt: '',
          passwordHash: '',
          isActive: true,
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2027, 1, 1),
        );
        repo.setCurrentUser(liveCloudAdmin, authToken: 'live-jwt-token');
        repo.setCloudStatus(
          const CloudSyncStatus(
            mode: AppMode.cloudOnline,
            isOnline: true,
            isPaired: true,
            cloudApiBaseUrl: 'https://plategrid-api.onrender.com',
            restaurantId: '01b75f7e-2a93-4d36-ae93-4bdb154e2e5f',
            restaurantSlug: 'gulmohar-bistro',
            restaurantName: 'Gulmohar Bistro',
          ),
        );

        final safety = await ctrl.restoreFromBackupJson(
          rawJson,
          uploadToCloud: true,
        );
        expect(safety, isNotNull);
        expect(uploadCalls, 1);

        final after = container.read(appDataProvider);
        expect(after.currentUser, isNotNull);
        expect(after.currentUser!.id, 'live-cloud-admin-uuid-999');
        expect(after.currentUser!.isActive, isTrue);
        expect(canAccessRoute(after.currentUser, AppRoutes.webMenu), isTrue);
        expect(after.bills.length, greaterThan(4500));
        expect(after.expenses.length, greaterThan(500));
        expect(after.tables.length, 18);
        expect(after.menuItems.length, 56);
        expect(
          SecurityUtils.verifySecret(
            '1234',
            after.currentUser!.pinSalt,
            after.currentUser!.pinHash,
          ),
          isTrue,
        );

        final window = SuiteDateWindow.resolve(
          SuiteReportRange.oneYear,
          now: DateTime(2027, 1, 1, 23, 0),
          bills: after.bills,
        );
        expect(ReportSuiteEngine.computeSales(after, window).billCount, greaterThan(4500));
        expect(ReportSuiteEngine.computePnl(after, window).monthlyRows.length, greaterThanOrEqualTo(12));

        // Direct on-demand upload from Backups controller also succeeds cleanly.
        final directResult = await ctrl.uploadLocalDataToCloud();
        expect(directResult, isNotNull);
        expect(directResult!.totalUploaded, greaterThan(4500));
        expect(uploadCalls, 2);
      },
    );

    test(
      'Restore preserves active user even when backup has no matching username or ID',
      () async {
        final file = File('test_data/dawatos_1year_busy_restaurant_backup.json');
        final rawJson = await file.readAsString();

        final container = ProviderContainer(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        final repo = container.read(appDataProvider.notifier);
        final uniqueOwner = UserAccount(
          id: 'unique-owner-uuid-777',
          username: 'poojan_owner',
          displayName: 'Poojan',
          role: UserRole.admin,
          permissions: UserPermissions.defaultsForRole(UserRole.admin),
          pinSalt: '',
          pinHash: '',
          passwordSalt: '',
          passwordHash: '',
          isActive: true,
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2027, 1, 1),
        );
        repo.setCurrentUser(uniqueOwner);

        await repo.restoreFromBackupJson(rawJson);

        final after = container.read(appDataProvider);
        expect(after.currentUser, isNotNull);
        expect(after.currentUser!.id, 'unique-owner-uuid-777');
        expect(after.currentUser!.username, 'poojan_owner');
        expect(after.accounts.any((a) => a.id == 'unique-owner-uuid-777'), isTrue);
        expect(after.bills.length, greaterThan(4500));
      },
    );

    testWidgets(
      'Backups screen renders Cloud Data Upload card cleanly on Desktop & Phone (no pause banner)',
      (tester) async {
        final container = ProviderContainer(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        final admin = container
            .read(accountsProvider)
            .firstWhere((a) => a.role == UserRole.admin);
        final repo = container.read(appDataProvider.notifier);
        repo.setCurrentUser(admin);
        repo.setCloudStatus(
          const CloudSyncStatus(
            mode: AppMode.cloudOnline,
            isOnline: true,
            isPaired: true,
            restaurantId: '01b75f7e-2a93-4d36-ae93-4bdb154e2e5f',
            restaurantName: 'Gulmohar Bistro',
          ),
        );

        for (final size in const [Size(1440, 900), Size(390, 844)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          await tester.pumpWidget(host(container, const WebMenuBackupsScreen()));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('backups_cloud_upload_card')), findsOneWidget);
          expect(find.byKey(const Key('backups_upload_to_cloud_btn')), findsWidgets);
          expect(find.textContaining('auto-overwrite is paused'), findsNothing);
          expect(
            tester.takeException(),
            isNull,
            reason: 'Backups upload card overflowed at $size',
          );
        }
        addTearDown(tester.view.reset);
      },
    );
  });
}

class _RecordingCloudUploadDelegate implements SyncDelegate {
  _RecordingCloudUploadDelegate({required this.onUpload});

  final CloudUploadResult Function() onUpload;

  @override
  int? lastMutationStatusCode;

  @override
  String? lastMutationError;

  @override
  Map<String, dynamic>? lastMutationResponseBody;

  @override
  Future<bool> forwardMutation({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async => true;

  @override
  Future<void> logout() async {}

  @override
  Future<void> drainOutbox() async {}

  @override
  Future<void> refreshBootstrap() async {}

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
  }) async {
    onProgress?.call(
      const CloudUploadProgress(
        stage: 'Uploading test backup',
        completedSteps: 1,
        totalSteps: 1,
      ),
    );
    return onUpload();
  }
}
