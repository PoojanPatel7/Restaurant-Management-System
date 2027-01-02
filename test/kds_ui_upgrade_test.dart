import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/features/kds/kds.dart';

class _DelayedLanSyncDelegate implements SyncDelegate {
  final List<({String method, String path, Map<String, dynamic>? body})>
  mutations = [];
  Completer<bool>? pendingCompleter;
  @override
  int? lastMutationStatusCode;
  @override
  String? lastMutationError;
  @override
  Map<String, dynamic>? lastMutationResponseBody;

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
  }) async => const CloudUploadResult(usedBulkEndpoint: true);

  @override
  Future<bool> forwardMutation({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async {
    mutations.add((method: method, path: path, body: body));
    final completer = pendingCompleter;
    final ok = completer != null ? await completer.future : true;
    lastMutationStatusCode = ok ? 200 : 500;
    lastMutationError = ok ? null : 'Simulated error';
    lastMutationResponseBody = body;
    return ok;
  }
}

void main() {
  late Directory tempDir;
  late JsonDatabase db;
  late DateTime fixedNow;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('plategrid_kds_upgrade_');
    db = JsonDatabase(rootDirectory: tempDir);
    await db.init();
    fixedNow = DateTime.utc(2026, 12, 24, 13, 0, 0);
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  ProviderContainer makeContainer() {
    final container = ProviderContainer(
      overrides: [jsonDatabaseProvider.overrideWithValue(db)],
    );
    final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
    container.read(appDataProvider.notifier).setCurrentUser(admin);
    return container;
  }

  Future<void> waitUntil(
    WidgetTester tester,
    bool Function() predicate, {
    int maxAttempts = 40,
  }) async {
    for (var i = 0; i < maxAttempts; i++) {
      if (predicate()) return;
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
    }
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> setViewport(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  KotOrder makeKot({
    required String id,
    required String kotNumber,
    KotSource source = KotSource.table,
    KotStatus status = KotStatus.newOrder,
    String? tableId = 'tbl-t01',
    String? tableCode = 'T01',
    String? sessionId,
    required Duration age,
    List<OrderLineItem>? items,
    String notes = '',
  }) {
    final created = fixedNow.subtract(age);
    return KotOrder(
      id: id,
      kotNumber: kotNumber,
      sessionId: sessionId,
      tableId: tableId,
      tableCode: tableCode,
      source: source,
      status: status,
      items:
          items ??
          [
            OrderLineItem(
              menuItemId: db.menuItems.first.id,
              name: db.menuItems.first.name,
              variantName: 'Thin Crust',
              addOns: const [OrderAddOn(name: 'Extra Mozzarella', price: 40)],
              qty: 2,
              unitPrice: db.menuItems.first.price,
              dietaryType: db.menuItems.first.dietaryType,
              notes: 'Extra Spicy',
            ),
          ],
      createdByUserId: 'u-waiter',
      createdByName: 'Riya',
      createdAt: created,
      updatedAt: created,
      readyAt: status == KotStatus.ready
          ? fixedNow.subtract(const Duration(minutes: 1))
          : null,
      servedAt: status == KotStatus.served
          ? fixedNow.subtract(const Duration(minutes: 1))
          : null,
      notes: notes,
    );
  }

  testWidgets(
    'renders KdsScreen in Light and Dark themes across Desktop, Tablet, and Mobile with zero overflows',
    (tester) async {
      final container = makeContainer();
      addTearDown(container.dispose);

      final repo = container.read(appDataProvider.notifier);
      await tester.runAsync(() async {
        await repo.upsertKot(
          makeKot(
            id: 'k-light-dark-1',
            kotNumber: 'KOT-101',
            source: KotSource.table,
            status: KotStatus.newOrder,
            age: const Duration(minutes: 4),
          ),
        );
        await repo.upsertKot(
          makeKot(
            id: 'k-light-dark-2',
            kotNumber: 'KOT-102',
            source: KotSource.customerSelfOrder,
            status: KotStatus.preparing,
            tableCode: 'T02',
            age: const Duration(minutes: 12),
            notes: 'Allergy: no peanuts',
          ),
        );
        await repo.upsertKot(
          makeKot(
            id: 'k-light-dark-3',
            kotNumber: 'KOT-103',
            source: KotSource.takeawayDirectBill,
            status: KotStatus.ready,
            tableId: null,
            tableCode: null,
            age: const Duration(minutes: 22),
          ),
        );
      });

      final chime = KdsAudioChime(enablePlatformFeedback: false);
      addTearDown(chime.dispose);

      for (final theme in [PlateGridTheme.light(), PlateGridTheme.dark()]) {
        for (final size in const [
          Size(1440, 900),
          Size(900, 700),
          Size(390, 844),
        ]) {
          await setViewport(tester, size);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: theme,
                home: KdsScreen(chime: chime, clock: () => fixedNow),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason:
                'Overflow in ${theme.brightness.name} mode at ${size.width}x${size.height}',
          );
        }
      }
    },
  );

  testWidgets(
    'completes full lifecycle, Recall Last, History sheet recall, station tabs, spotlights, audio mute, and fullscreen toggle',
    (tester) async {
      await setViewport(tester, const Size(1440, 900));
      final container = makeContainer();
      addTearDown(container.dispose);

      final repo = container.read(appDataProvider.notifier);
      final firstMenuItem = db.menuItems.first;
      final firstCat = db.menuCategories.firstWhere(
        (c) => c.id == firstMenuItem.categoryId,
      );

      await tester.runAsync(() async {
        await repo.upsertKot(
          makeKot(
            id: 'k-life-1',
            kotNumber: 'KOT-201',
            source: KotSource.table,
            status: KotStatus.newOrder,
            age: const Duration(minutes: 5),
          ),
        );
        await repo.upsertKot(
          makeKot(
            id: 'k-life-2',
            kotNumber: 'KOT-202',
            source: KotSource.takeawayDirectBill,
            status: KotStatus.preparing,
            tableId: null,
            tableCode: null,
            age: const Duration(minutes: 21),
          ),
        );
      });

      final chime = KdsAudioChime(enablePlatformFeedback: false);
      addTearDown(chime.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PlateGridTheme.light(),
            home: KdsScreen(chime: chime, clock: () => fixedNow),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Dynamic station tabs + metrics strip
      expect(find.text('All Stations (2)'), findsOneWidget);
      expect(find.text('Dine-In (1)'), findsOneWidget);
      expect(find.text('Takeaway / Direct (1)'), findsOneWidget);
      expect(find.text('${firstCat.name} (2)'), findsOneWidget);
      expect(find.text('1 Queued'), findsOneWidget);
      expect(find.text('1 Preparing'), findsOneWidget);
      expect(find.text('1 Overdue'), findsOneWidget);

      // Spotlight filter to Queued -> shows only k-life-1
      await tester.tap(find.byKey(const ValueKey('kds_spotlight_queued')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('kds_ticket_k-life-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('kds_ticket_k-life-2')), findsNothing);

      // Clear spotlight
      await tester.tap(find.byKey(const ValueKey('kds_spotlight_queued')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('kds_ticket_k-life-2')), findsOneWidget);

      // Fullscreen toggle + Esc restore
      expect(container.read(kdsFullscreenProvider), isFalse);
      await tester.tap(find.byKey(const ValueKey('kds_fullscreen_toggle')));
      await tester.pumpAndSettle();
      expect(container.read(kdsFullscreenProvider), isTrue);
      expect(find.text('Exit Fullscreen'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(container.read(kdsFullscreenProvider), isFalse);
      expect(find.text('Fullscreen'), findsOneWidget);

      // Audio mute toggle
      expect(find.text('Audio: Chime On'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('kds_mute_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Audio: Muted'), findsOneWidget);

      // Lifecycle on k-life-1: Queued -> Start Prep -> Mark Ready -> Bump / Dispatch
      await tester.tap(find.byKey(const ValueKey('kds_action_k-life-1')));
      await waitUntil(
        tester,
        () =>
            container
                .read(kotsProvider)
                .firstWhere((k) => k.id == 'k-life-1')
                .status ==
            KotStatus.preparing,
      );
      await tester.pumpAndSettle();
      expect(
        container
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'k-life-1')
            .status,
        KotStatus.preparing,
      );

      await tester.tap(find.byKey(const ValueKey('kds_action_k-life-1')));
      await waitUntil(
        tester,
        () =>
            container
                .read(kotsProvider)
                .firstWhere((k) => k.id == 'k-life-1')
                .status ==
            KotStatus.ready,
      );
      await tester.pumpAndSettle();
      expect(
        container
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'k-life-1')
            .status,
        KotStatus.ready,
      );

      await tester.tap(find.byKey(const ValueKey('kds_action_k-life-1')));
      await waitUntil(
        tester,
        () =>
            container
                .read(kotsProvider)
                .firstWhere((k) => k.id == 'k-life-1')
                .status ==
            KotStatus.served,
      );
      await tester.pumpAndSettle();
      expect(
        container
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'k-life-1')
            .status,
        KotStatus.served,
      );
      expect(find.text('History (1)'), findsOneWidget);

      // Recall Last restores k-life-1 back to Ready
      await tester.tap(find.byKey(const ValueKey('kds_recall_last')));
      await waitUntil(
        tester,
        () =>
            container
                .read(kotsProvider)
                .firstWhere((k) => k.id == 'k-life-1')
                .status ==
            KotStatus.ready,
      );
      await tester.pumpAndSettle();
      expect(
        container
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'k-life-1')
            .status,
        KotStatus.ready,
      );

      // Bump again, then open History sheet and tap Recall Ticket
      await tester.tap(find.byKey(const ValueKey('kds_action_k-life-1')));
      await waitUntil(
        tester,
        () =>
            container
                .read(kotsProvider)
                .firstWhere((k) => k.id == 'k-life-1')
                .status ==
            KotStatus.served,
      );
      await tester.pumpAndSettle();
      expect(find.text('History (1)'), findsOneWidget);

      // Let previous status toasts auto-dismiss before opening the top-right History sheet
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('kds_history_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Dispatched & Voided History'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('kds_history_recall_k-life-1')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('kds_history_recall_k-life-1')),
      );
      await waitUntil(
        tester,
        () =>
            container
                .read(kotsProvider)
                .firstWhere((k) => k.id == 'k-life-1')
                .status ==
            KotStatus.ready,
      );
      await tester.pumpAndSettle();
      expect(
        container
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'k-life-1')
            .status,
        KotStatus.ready,
      );

      // Advance past auto-dismiss window for any active PgToasts so no timers linger.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'Anti-Double-Bump Stress Test: 4 rapid taps during pending async transition fire exactly once',
    (tester) async {
      await setViewport(tester, const Size(1440, 900));
      final container = makeContainer();
      addTearDown(container.dispose);

      final repo = container.read(appDataProvider.notifier);
      await tester.runAsync(() async {
        await repo.upsertKot(
          makeKot(
            id: 'k-stress',
            kotNumber: 'KOT-901',
            status: KotStatus.ready,
            age: const Duration(minutes: 6),
          ),
        );
      });

      final delegate = _DelayedLanSyncDelegate();
      repo.registerSyncDelegate(delegate);
      repo.setCloudStatus(
        const CloudSyncStatus(
          mode: AppMode.cloudOnline,
          isOnline: true,
          isPaired: true,
          cloudApiBaseUrl: 'https://api.plategrid.in',
        ),
      );

      final chime = KdsAudioChime(enablePlatformFeedback: false);
      addTearDown(chime.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PlateGridTheme.dark(),
            home: KdsScreen(chime: chime, clock: () => fixedNow),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Rapidly tap item checkbox 4 times while async PUT is pending
      final itemCompleter = Completer<bool>();
      delegate.pendingCompleter = itemCompleter;
      delegate.mutations.clear();

      final itemFinder = find.byKey(const ValueKey('kds_item_k-stress_0'));
      for (var i = 0; i < 4; i++) {
        await tester.tap(itemFinder);
        await tester.pump();
      }
      expect(delegate.mutations.length, 1);

      itemCompleter.complete(true);
      await tester.pumpAndSettle();

      // 2. Rapidly tap Bump / Dispatch 4 times while async POST /status is pending
      final bumpCompleter = Completer<bool>();
      delegate.pendingCompleter = bumpCompleter;
      delegate.mutations.clear();

      final actionFinder = find.byKey(const ValueKey('kds_action_k-stress'));
      for (var i = 0; i < 4; i++) {
        await tester.tap(actionFinder);
        await tester.pump();
      }
      expect(delegate.mutations.length, 1);
      expect(
        delegate.mutations.single.path,
        '/api/v1/kots/k-stress/status',
      );

      bumpCompleter.complete(true);
      await tester.pumpAndSettle();

      // Clear toast timers cleanly
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    },
  );
}
