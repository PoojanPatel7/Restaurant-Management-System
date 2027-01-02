import 'dart:async';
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
import 'package:plategrid_local/features/customer_qr/waiter_verification_screen.dart';
import 'package:plategrid_local/features/waiter_orders/waiter_orders.dart';

class _ControlledLanDelegate implements SyncDelegate {
  final List<({String method, String path, Map<String, dynamic>? body})>
  mutations = [];
  Completer<void>? holdNextMutation;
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
    if (holdNextMutation != null) {
      await holdNextMutation!.future;
    }
    lastMutationStatusCode = 201;
    lastMutationError = null;
    if (body != null && path == '/api/v1/bills') {
      lastMutationResponseBody = {
        ...body,
        'billNumber': 'PG-9001',
      };
    } else if (body != null && path == '/api/v1/kots') {
      lastMutationResponseBody = {
        ...body,
        'kotNumber': 'KOT-901',
      };
    } else if (path.endsWith('/open')) {
      lastMutationResponseBody = {
        'session': {
          'sessionId': 'sess-open-901',
          'tableId': 'tbl-t01',
          'tableCode': 'T01',
          'status': 'waiter_verified',
          'token': 'tok-open-901',
          'tablePin': '4829',
          'pinVersion': 1,
          'tokenVersion': 1,
          'createdAt': DateTime.now().toUtc().toIso8601String(),
        },
        'table': {
          'id': 'tbl-t01',
          'code': 'T01',
          'name': 'Table 1',
          'zone': 'Main Hall',
          'status': 'active_session',
          'currentSessionId': 'sess-open-901',
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
        },
      };
    } else {
      lastMutationResponseBody = body;
    }
    return true;
  }
}

void main() {
  late Directory tempDir;
  late JsonDatabase db;

  const sampleDish = MenuItem(
    id: 'm-fast-paneer',
    categoryId: 'cat-starters',
    name: 'Crispy Paneer Tikka',
    sku: 'ST-101',
    price: 250,
    gstPercent: 5,
    dietaryType: DietaryType.veg,
  );

  const sampleCurry = MenuItem(
    id: 'm-fast-butter',
    categoryId: 'cat-mains',
    name: 'Chicken Butter Masala',
    sku: 'MN-204',
    price: 380,
    gstPercent: 5,
    dietaryType: DietaryType.nonVeg,
  );

  const sampleCategoryStarters = MenuCategory(
    id: 'cat-starters',
    name: 'Starters',
    sortOrder: 1,
  );

  const sampleCategoryMains = MenuCategory(
    id: 'cat-mains',
    name: 'Mains',
    sortOrder: 2,
  );

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('plategrid_pos_matrix_');
    db = JsonDatabase(rootDirectory: tempDir);
    await db.init();
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<ProviderContainer> buildContainer({
    UserRole role = UserRole.admin,
    SyncDelegate? delegate,
    AppMode mode = AppMode.offlineCounter,
  }) async {
    final container = ProviderContainer(
      overrides: [jsonDatabaseProvider.overrideWithValue(db)],
    );
    final repo = container.read(appDataProvider.notifier);
    if (delegate != null) {
      repo.registerSyncDelegate(delegate);
    }
    final user = db.accounts.firstWhere((a) => a.role == role);
    repo.setCurrentUser(user);
    await repo.upsertCategory(sampleCategoryStarters);
    await repo.upsertCategory(sampleCategoryMains);
    await repo.upsertMenuItem(sampleDish);
    await repo.upsertMenuItem(sampleCurry);
    if (mode == AppMode.cloudOnline) {
      repo.setCloudStatus(
        const CloudSyncStatus(
          mode: AppMode.cloudOnline,
          isOnline: true,
          isPaired: true,
          cloudApiBaseUrl: 'https://api.plategrid.in',
        ),
      );
    }
    return container;
  }

  Future<void> seedDraftQrSession(
    ProviderContainer container, {
    String sessionId = 'SES-QR-1',
  }) async {
    final repo = container.read(appDataProvider.notifier);
    final tables = container.read(tablesProvider);
    final targetTable = tables.length > 1 ? tables[1] : tables.first;
    final now = DateTime.now().toUtc().subtract(const Duration(minutes: 2));
    await repo.upsertSession(
      TableSession(
        sessionId: sessionId,
        tableId: targetTable.id,
        tableCode: targetTable.code,
        status: SessionStatus.draftQr,
        token: 'tok-$sessionId',
        guestCount: 3,
        customerNote: 'Serve hot',
        draftItems: const [
          OrderLineItem(
            menuItemId: 'm-fast-paneer',
            name: 'Crispy Paneer Tikka',
            qty: 2,
            unitPrice: 250,
            gstPercent: 5,
            dietaryType: DietaryType.veg,
          ),
        ],
        createdAt: now,
      ),
    );
  }

  group('Multi-Viewport & Dual-Theme Matrix', () {
    final viewports = <({String name, Size size})>[
      (name: 'Desktop', size: const Size(1440, 900)),
      (name: 'Tablet Landscape', size: const Size(1024, 768)),
      (name: 'Smartphone', size: const Size(390, 844)),
    ];

    final themes = <({String name, ThemeData theme, bool isDark})>[
      (name: 'Light', theme: PlateGridTheme.light(), isDark: false),
      (name: 'Dark', theme: PlateGridTheme.dark(), isDark: true),
    ];

    for (final vp in viewports) {
      for (final th in themes) {
        testWidgets(
          'DirectBillScreen, WaiterOrdersScreen (POS), & WaiterVerificationScreen render cleanly on ${vp.name} (${th.name})',
          (tester) async {
            tester.view.physicalSize = vp.size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(() {
              tester.view.resetPhysicalSize();
              tester.view.resetDevicePixelRatio();
            });

            final container = (await tester.runAsync(() async {
              final c = await buildContainer();
              await seedDraftQrSession(c);
              return c;
            }))!;
            addTearDown(container.dispose);

            final firstTableId = container.read(tablesProvider).first.id;

            // 1. DirectBillScreen
            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: container,
                child: MaterialApp(
                  theme: th.theme,
                  home: const Scaffold(body: DirectBillScreen()),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(find.text('Direct Bill'), findsOneWidget);
            final dbCtx = tester.element(find.byType(DirectBillScreen));
            expect(dbCtx.pgTokens.isDark, th.isDark);
            expect(tester.takeException(), isNull);

            // 2. WaiterOrdersScreen (inline POS mode)
            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: container,
                child: MaterialApp(
                  theme: th.theme,
                  home: WaiterOrdersScreen(initialOrderTableId: firstTableId),
                ),
              ),
            );
            await tester.pumpAndSettle();
            if (vp.size.width >= 760) {
              expect(find.byType(WaiterTabletSplitView), findsOneWidget);
            } else {
              expect(find.byType(WaiterMobileOrderView), findsOneWidget);
            }
            expect(tester.takeException(), isNull);

            // 3. WaiterVerificationScreen
            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: container,
                child: MaterialApp(
                  theme: th.theme,
                  home: const WaiterVerificationScreen(),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(find.text('SES-QR-1'), findsOneWidget);
            expect(find.byKey(const ValueKey('qr_approve_SES-QR-1')), findsOneWidget);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });

  group('Direct Bill Flow & Anti-Double-Bill Protection', () {
    testWidgets(
      'DirectBillScreen adds tiles, switches Takeaway <-> Counter, applies discount, holds/resumes bill, and locks 4 rapid PAY taps to 1 bill',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final delegate = _ControlledLanDelegate();
        final container = (await tester.runAsync(
          () => buildContainer(delegate: delegate, mode: AppMode.cloudOnline),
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

        // Tap dish twice -> verify circular qty badge appears ('1', then '2')
        final tileFinder = find.widgetWithText(PgQuickMenuTile, 'Crispy Paneer Tikka');
        expect(tileFinder, findsOneWidget);
        await tester.tap(tileFinder);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: tileFinder, matching: find.text('1')),
          findsOneWidget,
        );
        await tester.tap(tileFinder);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: tileFinder, matching: find.text('2')),
          findsOneWidget,
        );

        // Switch Counter -> Takeaway -> Counter
        await tester.tap(find.text('Takeaway').first);
        await tester.pumpAndSettle();
        expect(find.text('Takeaway'), findsNWidgets(2));
        await tester.tap(find.text('Counter').first);
        await tester.pumpAndSettle();
        expect(find.text('Counter'), findsNWidgets(2));

        // Apply 10% discount
        await tester.tap(find.byKey(const ValueKey('direct_bill_discount_row')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('% Percent'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('billing_discount_input')),
          '10',
        );
        await tester.pumpAndSettle();

        // Hold bill -> cart clears -> Held (1) -> Resume held bill
        await tester.tap(find.byKey(const ValueKey('direct_bill_hold_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Held (1)'), findsOneWidget);

        // Let the info toast auto-dismiss so it doesn't overlap the header button.
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('direct_bill_held_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Resume'));
        await tester.pumpAndSettle();
        expect(find.text('Held (0)'), findsOneWidget);

        // Rapidly tap PAY & PRINT BILL 4 times while mutation completer is held
        final payCompleter = Completer<void>();
        delegate.holdNextMutation = payCompleter;
        final payBtn = find.byKey(const ValueKey('direct_bill_pay_button'));
        for (var i = 0; i < 4; i++) {
          await tester.tap(payBtn);
          await tester.pump(const Duration(milliseconds: 20));
        }

        final billCallsWhileLocked = delegate.mutations
            .where((m) => m.path == '/api/v1/bills')
            .length;
        expect(billCallsWhileLocked, 1);

        payCompleter.complete();
        for (var i = 0; i < 40; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
          if (container.read(billsProvider).isNotEmpty) break;
        }
        await tester.pumpAndSettle();
        expect(
          delegate.mutations.where((m) => m.path == '/api/v1/bills').length,
          1,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Waiter POS & QR Anti-Duplicate-KOT Protection', () {
    testWidgets(
      'Tablet 58/42 split adds kitchen note and locks 4 rapid SEND TO KITCHEN taps to 1 KOT',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final delegate = _ControlledLanDelegate();
        final container = (await tester.runAsync(
          () => buildContainer(
            role: UserRole.waiter,
            delegate: delegate,
            mode: AppMode.cloudOnline,
          ),
        ))!;
        addTearDown(container.dispose);

        final firstTable = container.read(tablesProvider).first;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.dark(),
              home: Scaffold(body: WaiterAddOrderSheet(table: firstTable)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(WaiterTabletSplitView), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('waiter_menu_item_m-fast-paneer')),
        );
        await tester.pumpAndSettle();

        // Tap preset kitchen note chip
        await tester.tap(find.text('Less Spicy'));
        await tester.pumpAndSettle();

        final kotCompleter = Completer<void>();
        delegate.holdNextMutation = kotCompleter;
        final fireBtn = find.byKey(const ValueKey('waiter_fire_kot_button'));
        for (var i = 0; i < 4; i++) {
          await tester.tap(fireBtn, warnIfMissed: false);
          await tester.pump(const Duration(milliseconds: 20));
        }

        expect(
          delegate.mutations.where((m) => m.path.endsWith('/open')).length,
          1,
        );

        kotCompleter.complete();
        for (var i = 0; i < 60; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
          if (container.read(kotsProvider).isNotEmpty) break;
        }
        await tester.pumpAndSettle();
        expect(
          delegate.mutations.where((m) => m.path == '/api/v1/kots').length,
          1,
        );
        expect(
          delegate.mutations
              .firstWhere((m) => m.path == '/api/v1/kots')
              .body?['notes'],
          'Less Spicy',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Phone floating cart bar (390x844) locks 4 rapid SEND KOT taps to 1 KOT',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final delegate = _ControlledLanDelegate();
        final container = (await tester.runAsync(
          () => buildContainer(
            role: UserRole.waiter,
            delegate: delegate,
            mode: AppMode.cloudOnline,
          ),
        ))!;
        addTearDown(container.dispose);

        final firstTable = container.read(tablesProvider).first;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: WaiterOrdersScreen(initialOrderTableId: firstTable.id),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(WaiterMobileOrderView), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('waiter_menu_item_m-fast-butter')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('waiter_floating_cart_bar')),
          findsOneWidget,
        );
        expect(find.text('SEND KOT →'), findsOneWidget);

        final kotCompleter = Completer<void>();
        delegate.holdNextMutation = kotCompleter;
        final sendBtn = find.byKey(const ValueKey('waiter_fire_kot_button'));
        for (var i = 0; i < 4; i++) {
          await tester.tap(sendBtn);
          await tester.pump(const Duration(milliseconds: 20));
        }

        expect(
          delegate.mutations.where((m) => m.path.endsWith('/open')).length,
          1,
        );
        kotCompleter.complete();
        for (var i = 0; i < 60; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
          if (container.read(kotsProvider).isNotEmpty) break;
        }
        await tester.pumpAndSettle();
        expect(
          delegate.mutations.where((m) => m.path == '/api/v1/kots').length,
          1,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'WaiterVerificationScreen locks 4 rapid Approve & Send KOT taps to 1 KOT',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final container = (await tester.runAsync(() async {
          final c = await buildContainer(role: UserRole.waiter);
          await seedDraftQrSession(c);
          return c;
        }))!;
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.dark(),
              home: const WaiterVerificationScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final approveBtn = find.byKey(const ValueKey('qr_approve_SES-QR-1'));
        expect(approveBtn, findsOneWidget);

        for (var i = 0; i < 4; i++) {
          await tester.tap(approveBtn, warnIfMissed: false);
          await tester.pump(const Duration(milliseconds: 20));
        }
        for (var i = 0; i < 80; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump();
          if (find.text('All QR Orders Verified').evaluate().isNotEmpty) {
            break;
          }
        }
        await tester.pumpAndSettle();

        final kots = container.read(kotsProvider);
        expect(kots.length, 1);
        expect(find.text('All QR Orders Verified'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
