import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/features/billing/bill_calculator.dart';
import 'package:plategrid_local/features/kds/kds.dart';
import 'package:plategrid_local/features/waiter_orders/waiter_orders.dart';

class _ClientModeStubDelegate implements SyncDelegate {
  final List<({String method, String path, Map<String, dynamic>? body})>
  mutations = [];
  bool succeed = true;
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
    if (!succeed) {
      lastMutationStatusCode = 403;
      lastMutationError = 'Host rejected request (HTTP 403).';
      lastMutationResponseBody = null;
      return false;
    }
    lastMutationStatusCode = 201;
    lastMutationError = null;
    if (body != null && path == '/api/v1/kots') {
      lastMutationResponseBody = {
        ...body,
        'kotNumber': 'KOT-0777',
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
  late DateTime fixedNow;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('plategrid_kds_waiter_');
    db = JsonDatabase(rootDirectory: tempDir);
    await db.init();
    fixedNow = DateTime.utc(2026, 12, 19, 13, 0, 0);
  });

  tearDown(() async {
    await db.close();
    for (var attempt = 0; attempt < 6; attempt++) {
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

  ProviderContainer makeContainer({UserAccount? user}) {
    final container = ProviderContainer(
      overrides: [jsonDatabaseProvider.overrideWithValue(db)],
    );
    final actor =
        user ?? db.accounts.firstWhere((a) => a.role == UserRole.admin);
    container.read(appDataProvider.notifier).setCurrentUser(actor);
    return container;
  }

  Future<void> flushIo(
    WidgetTester tester, {
    int rounds = 3,
    Duration delay = const Duration(milliseconds: 50),
  }) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => Future<void>.delayed(delay));
    }
    await tester.pump(const Duration(milliseconds: 100));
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
      items: items ??
          const [
            OrderLineItem(
              menuItemId: 'item-1',
              name: 'Paneer Tikka',
              qty: 2,
              unitPrice: 280,
              dietaryType: DietaryType.veg,
              notes: 'Extra charred',
            ),
            OrderLineItem(
              menuItemId: 'item-2',
              name: 'Garlic Naan',
              qty: 3,
              unitPrice: 60,
              dietaryType: DietaryType.veg,
            ),
          ],
      createdByUserId: 'u-waiter',
      createdByName: 'Riya',
      createdAt: created,
      updatedAt: created,
      readyAt: status == KotStatus.ready
          ? fixedNow.subtract(const Duration(minutes: 1))
          : null,
      notes: notes,
    );
  }

  Future<void> setViewport(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  group('KdsAudioChime', () {
    test(
      'fires callback and increments count when unmuted, skips when muted',
      () async {
        var callbackHits = 0;
        final chime = KdsAudioChime(
          enablePlatformFeedback: false,
          onAlertPlayed: () => callbackHits += 1,
        );
        var notifications = 0;
        chime.addListener(() => notifications += 1);

        expect(await chime.playNewKotAlert(), isTrue);
        expect(chime.playCount, 1);
        expect(chime.skippedMutedCount, 0);
        expect(callbackHits, 1);

        chime.toggleMute();
        expect(chime.isMuted, isTrue);

        expect(await chime.playNewKotAlert(), isFalse);
        expect(await chime.playReadyAlert(), isFalse);
        expect(chime.playCount, 1);
        expect(chime.skippedMutedCount, 2);
        expect(callbackHits, 1);

        chime.setMuted(false);
        expect(await chime.playReadyAlert(), isTrue);
        expect(chime.playCount, 2);
        expect(callbackHits, 2);
        expect(notifications, greaterThanOrEqualTo(5));

        chime.dispose();
      },
    );
  });

  group('KDS Timer Thresholds & Ticket Card', () {
    test('classifies <10m, 10-18m, and >18m thresholds accurately', () {
      expect(
        kdsTimerSeverityFor(const Duration(minutes: 9, seconds: 59)),
        KdsTimerSeverity.normal,
      );
      expect(
        kdsTimerColorFor(KdsTimerSeverity.normal),
        AppColors.darkTextSecondary,
      );

      expect(
        kdsTimerSeverityFor(const Duration(minutes: 10)),
        KdsTimerSeverity.warning,
      );
      expect(
        kdsTimerSeverityFor(const Duration(minutes: 18)),
        KdsTimerSeverity.warning,
      );
      expect(
        kdsTimerColorFor(KdsTimerSeverity.warning),
        AppColors.darkSecondary,
      );

      expect(
        kdsTimerSeverityFor(const Duration(minutes: 18, seconds: 1)),
        KdsTimerSeverity.overdue,
      );
      expect(
        kdsTimerColorFor(KdsTimerSeverity.overdue),
        AppColors.darkDanger,
      );
    });

    testWidgets(
      'renders timer colors, overdue badge, and all 3 source badges',
      (tester) async {
        await setViewport(tester, const Size(1440, 900));
        final container = makeContainer();
        addTearDown(container.dispose);

        final repo = container.read(appDataProvider.notifier);
        final normalKot = makeKot(
          id: 'k-normal',
          kotNumber: 'KOT #001',
          source: KotSource.table,
          tableCode: 'T01',
          age: const Duration(minutes: 5),
        );
        final warningKot = makeKot(
          id: 'k-warning',
          kotNumber: 'KOT #002',
          source: KotSource.customerSelfOrder,
          tableCode: 'T04',
          age: const Duration(minutes: 14),
        );
        final overdueKot = makeKot(
          id: 'k-overdue',
          kotNumber: 'KOT #003',
          source: KotSource.takeawayDirectBill,
          tableId: null,
          tableCode: null,
          age: const Duration(minutes: 22),
        );
        await tester.runAsync(() async {
          await repo.upsertKot(normalKot);
          await repo.upsertKot(warningKot);
          await repo.upsertKot(overdueKot);
        });

        final chime = KdsAudioChime(enablePlatformFeedback: false);
        addTearDown(chime.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.darkKds(),
              home: KdsScreen(chime: chime, clock: () => fixedNow),
            ),
          ),
        );
        await tester.pump();

        // Source titles, QR badge, and dynamic station tabs
        expect(find.textContaining('T01'), findsWidgets);
        expect(find.text('QR ORDER'), findsOneWidget);
        expect(find.text('Takeaway • KOT #003'), findsOneWidget);
        expect(find.text('All Stations (3)'), findsOneWidget);
        expect(find.text('Dine-In (1)'), findsOneWidget);
        expect(find.text('Table QR (1)'), findsOneWidget);
        expect(find.text('Takeaway / Direct (1)'), findsOneWidget);

        // Elapsed timers and color thresholds
        expect(find.text('05:00'), findsOneWidget);
        expect(find.text('14:00'), findsOneWidget);
        expect(find.text('22:00'), findsOneWidget);

        final normalText = tester.widget<Text>(find.text('05:00'));
        final warningText = tester.widget<Text>(find.text('14:00'));
        final overdueText = tester.widget<Text>(find.text('22:00'));
        expect(normalText.style?.color, AppColors.darkTextSecondary);
        expect(warningText.style?.color, AppColors.darkSecondary);
        expect(overdueText.style?.color, AppColors.darkDanger);

        // Overdue badge only on k-overdue
        expect(find.byKey(const ValueKey('kds_overdue_k-normal')), findsNothing);
        expect(
          find.byKey(const ValueKey('kds_overdue_k-warning')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('kds_overdue_k-overdue')),
          findsOneWidget,
        );
        expect(find.text('OVERDUE'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('KdsScreen Workflows & Audio Chime', () {
    testWidgets(
      'persists item strike-off and progresses newOrder -> preparing -> ready -> served',
      (tester) async {
        await setViewport(tester, const Size(1440, 900));
        final container = makeContainer();
        addTearDown(container.dispose);

        final kot = makeKot(
          id: 'k-flow',
          kotNumber: 'KOT #004',
          age: const Duration(minutes: 3),
        );
        await tester.runAsync(
          () => container.read(appDataProvider.notifier).upsertKot(kot),
        );

        final chime = KdsAudioChime(enablePlatformFeedback: false);
        addTearDown(chime.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.darkKds(),
              home: KdsScreen(chime: chime, clock: () => fixedNow),
            ),
          ),
        );
        await tester.pump();

        // Strike off Paneer Tikka
        await tester.tap(find.text('Paneer Tikka'));
        await waitUntil(
          tester,
          () => container
              .read(kotsProvider)
              .firstWhere((k) => k.id == 'k-flow')
              .items[0]
              .isDone,
        );

        var persisted = container
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'k-flow');
        expect(persisted.items[0].isDone, isTrue);
        expect(persisted.items[1].isDone, isFalse);

        // Progress: QUEUED -> PREPARING
        await tester.tap(find.text('Start Prep'));
        await waitUntil(
          tester,
          () =>
              container
                  .read(kotsProvider)
                  .firstWhere((k) => k.id == 'k-flow')
                  .status ==
              KotStatus.preparing,
        );
        persisted = container
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'k-flow');
        expect(persisted.status, KotStatus.preparing);
        expect(persisted.preparedAt, isNotNull);

        // Progress: PREPARING -> READY
        await tester.tap(find.text('Mark Ready'));
        await waitUntil(
          tester,
          () =>
              container
                  .read(kotsProvider)
                  .firstWhere((k) => k.id == 'k-flow')
                  .status ==
              KotStatus.ready,
        );
        persisted = container
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'k-flow');
        expect(persisted.status, KotStatus.ready);
        expect(persisted.readyAt, isNotNull);

        // Progress: READY -> SERVED (Bump / Dispatch)
        await tester.tap(find.text('Bump / Dispatch'));
        await waitUntil(
          tester,
          () =>
              container
                  .read(kotsProvider)
                  .firstWhere((k) => k.id == 'k-flow')
                  .status ==
              KotStatus.served,
        );
        persisted = container
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'k-flow');
        expect(persisted.status, KotStatus.served);
        expect(persisted.servedAt, isNotNull);
      },
    );

    testWidgets(
      'supports partial per-item serving in one KOT (one item served, other still processing)',
      (tester) async {
        await setViewport(tester, const Size(1440, 900));
        final container = makeContainer();
        addTearDown(container.dispose);

        final kot = makeKot(
          id: 'k-partial',
          kotNumber: 'KOT #055',
          status: KotStatus.preparing,
          age: const Duration(minutes: 4),
        );
        await tester.runAsync(
          () => container.read(appDataProvider.notifier).upsertKot(kot),
        );

        final chime = KdsAudioChime(enablePlatformFeedback: false);
        addTearDown(chime.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.darkKds(),
              home: KdsScreen(chime: chime, clock: () => fixedNow),
            ),
          ),
        );
        await tester.pump();

        // Mark ONLY item #0 (Paneer Tikka) as Served; item #1 (Garlic Naan) stays Processing.
        await tester.tap(find.byKey(const ValueKey('kds_item_serve_k-partial_0')));
        await waitUntil(
          tester,
          () => container
              .read(kotsProvider)
              .firstWhere((k) => k.id == 'k-partial')
              .items[0]
              .isServed,
        );
        await tester.pump();

        var persisted = container
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'k-partial');
        expect(persisted.status, KotStatus.preparing);
        expect(persisted.isPartiallyServed, isTrue);
        expect(persisted.servedItemLineCount, 1);
        expect(persisted.unservedItemLineCount, 1);
        expect(find.text('1/2 Served · 1 Processing'), findsOneWidget);

        // Now mark item #1 (Garlic Naan) Served -> KOT auto-transitions to Served!
        await tester.tap(find.byKey(const ValueKey('kds_item_serve_k-partial_1')));
        await waitUntil(
          tester,
          () =>
              container
                  .read(kotsProvider)
                  .firstWhere((k) => k.id == 'k-partial')
                  .status ==
              KotStatus.served,
        );
        persisted = container
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'k-partial');
        expect(persisted.areAllItemsServed, isTrue);
      },
    );

    testWidgets(
      'plays chime on newly arriving KOT when unmuted and skips when muted',
      (tester) async {
        await setViewport(tester, const Size(1440, 900));
        final container = makeContainer();
        addTearDown(container.dispose);

        final chime = KdsAudioChime(enablePlatformFeedback: false);
        addTearDown(chime.dispose);

        // Seed one pre-existing KOT (should NOT trigger chime on mount).
        await tester.runAsync(
          () => container.read(appDataProvider.notifier).upsertKot(
                makeKot(
                  id: 'k-init',
                  kotNumber: 'KOT #010',
                  age: const Duration(minutes: 2),
                ),
              ),
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.darkKds(),
              home: KdsScreen(chime: chime, clock: () => fixedNow),
            ),
          ),
        );
        await tester.pump();
        expect(chime.playCount, 0);

        // Arrive while unmuted -> fires chime.
        await tester.runAsync(
          () => container.read(appDataProvider.notifier).upsertKot(
                makeKot(
                  id: 'k-new-1',
                  kotNumber: 'KOT #011',
                  age: Duration.zero,
                ),
              ),
        );
        await tester.pump();
        expect(chime.playCount, 1);

        // Toggle mute via top bar button.
        await tester.tap(find.byKey(const ValueKey('kds_mute_toggle')));
        await tester.pump();
        expect(chime.isMuted, isTrue);

        // Arrive while muted -> skipped.
        await tester.runAsync(
          () => container.read(appDataProvider.notifier).upsertKot(
                makeKot(
                  id: 'k-new-2',
                  kotNumber: 'KOT #012',
                  age: Duration.zero,
                ),
              ),
        );
        await tester.pump();
        expect(chime.playCount, 1);
        expect(chime.skippedMutedCount, 1);
      },
    );

    testWidgets(
      'guards Void KOT by canVoidItem permission and logs audit reason',
      (tester) async {
        await setViewport(tester, const Size(1440, 900));
        final kitchenUser = db.accounts.firstWhere(
          (a) => a.role == UserRole.kitchen,
        );
        final kitchenContainer = makeContainer(user: kitchenUser);
        addTearDown(kitchenContainer.dispose);

        await tester.runAsync(
          () => kitchenContainer.read(appDataProvider.notifier).upsertKot(
                makeKot(
                  id: 'k-void',
                  kotNumber: 'KOT #099',
                  age: const Duration(minutes: 1),
                ),
              ),
        );

        final chime = KdsAudioChime(enablePlatformFeedback: false);
        addTearDown(chime.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: kitchenContainer,
            child: MaterialApp(
              theme: PlateGridTheme.darkKds(),
              home: KdsScreen(chime: chime, clock: () => fixedNow),
            ),
          ),
        );
        await tester.pump();
        expect(find.byKey(const ValueKey('kds_void_k-void')), findsNothing);

        // Switch to admin who has canVoidItem.
        final adminUser = db.accounts.firstWhere(
          (a) => a.role == UserRole.admin,
        );
        kitchenContainer
            .read(appDataProvider.notifier)
            .setCurrentUser(adminUser);
        await tester.pump();
        expect(find.byKey(const ValueKey('kds_void_k-void')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('kds_void_k-void')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        await tester.enterText(
          find.byType(TextField),
          'Customer cancelled table',
        );
        await tester.tap(find.text('Void KOT'));
        await waitUntil(
          tester,
          () =>
              kitchenContainer
                  .read(kotsProvider)
                  .firstWhere((k) => k.id == 'k-void')
                  .status ==
              KotStatus.voided &&
              kitchenContainer
                  .read(logsProvider)
                  .any((l) => l.action == 'KOT_VOIDED'),
        );

        final voided = kitchenContainer
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'k-void');
        expect(voided.status, KotStatus.voided);
        expect(voided.items.every((i) => i.isVoided), isTrue);
        expect(
          kitchenContainer
              .read(logsProvider)
              .any((l) => l.action == 'KOT_VOIDED'),
          isTrue,
        );
      },
    );

    testWidgets('renders cleanly with zero overflow on Phone, Tablet, and PC', (
      tester,
    ) async {
      final container = makeContainer();
      addTearDown(container.dispose);
      await tester.runAsync(
        () => container.read(appDataProvider.notifier).upsertKot(
              makeKot(
                id: 'k-resp-1',
                kotNumber: 'KOT #101',
                source: KotSource.customerSelfOrder,
                age: const Duration(minutes: 20),
                notes: 'Allergy: peanuts — prepare separately',
              ),
            ),
      );
      final chime = KdsAudioChime(enablePlatformFeedback: false);
      addTearDown(chime.dispose);

      for (final size in const [
        Size(390, 844),
        Size(820, 1180),
        Size(1440, 900),
      ]) {
        await setViewport(tester, size);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.darkKds(),
              home: KdsScreen(chime: chime, clock: () => fixedNow),
            ),
          ),
        );
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: 'KdsScreen overflow at $size',
        );
      }
    });
  });

  group('WaiterOrdersScreen & Multi-Waiter WaiterAddOrderSheet', () {
    testWidgets(
      'shows READY banner and marks KOT served, plus draft QR verify callback',
      (tester) async {
        await setViewport(tester, const Size(1440, 900));
        final container = makeContainer();
        addTearDown(container.dispose);

        final repo = container.read(appDataProvider.notifier);
        final table = db.tables.first;
        await tester.runAsync(
          () => repo.upsertSession(
            TableSession(
              sessionId: 'sess-draft-1',
              tableId: table.id,
              tableCode: table.code,
              status: SessionStatus.draftQr,
              token: 'tok-draft-xyz',
              draftItems: const [
                OrderLineItem(
                  menuItemId: 'item-1',
                  name: 'Masala Chai',
                  qty: 2,
                  unitPrice: 50,
                ),
              ],
              createdAt: fixedNow.subtract(const Duration(minutes: 4)),
            ),
          ),
        );

        final chime = KdsAudioChime(enablePlatformFeedback: false);
        addTearDown(chime.dispose);

        String? verifiedSessionArg;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: WaiterOrdersScreen(
                chime: chime,
                clock: () => fixedNow,
                onOpenVerifyQr: (sid) => verifiedSessionArg = sid,
              ),
            ),
          ),
        );
        await tester.pump();

        // Draft strip appears and calls callback with sessionId.
        expect(find.byKey(const ValueKey('waiter_draft_strip')), findsOneWidget);
        await tester.tap(find.text('Verify Cart QR'));
        expect(verifiedSessionArg, 'sess-draft-1');

        // Now a KOT becomes READY -> banner appears and plays ready alert chime.
        expect(find.byKey(const ValueKey('waiter_ready_banner')), findsNothing);
        await tester.runAsync(
          () => repo.upsertKot(
            makeKot(
              id: 'k-ready-1',
              kotNumber: 'KOT #055',
              status: KotStatus.ready,
              tableCode: 'T04',
              age: const Duration(minutes: 8),
            ),
          ),
        );
        await tester.pump();
        expect(
          find.byKey(const ValueKey('waiter_ready_banner')),
          findsOneWidget,
        );
        expect(find.text('KOT #055'), findsOneWidget);
        expect(find.text('T04'), findsOneWidget);
        expect(chime.playCount, 1);

        // Tap Mark Served -> updates KOT status to served and clears banner.
        await tester.tap(
          find.byKey(const ValueKey('waiter_mark_served_k-ready-1')),
        );
        await waitUntil(
          tester,
          () =>
              container
                  .read(kotsProvider)
                  .firstWhere((k) => k.id == 'k-ready-1')
                  .status ==
              KotStatus.served,
        );
        await tester.pump();

        final servedKot = container
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'k-ready-1');
        expect(servedKot.status, KotStatus.served);
        expect(find.byKey(const ValueKey('waiter_ready_banner')), findsNothing);
      },
    );

    testWidgets(
      'adds Add-On KOT to active waiterVerified session without overwriting token, status, or prior kotIds',
      (tester) async {
        await setViewport(tester, const Size(1440, 900));
        final container = makeContainer();
        addTearDown(container.dispose);

        final repo = container.read(appDataProvider.notifier);
        final table = db.tables.first.copyWith(
          status: TableStatus.activeSession,
          currentSessionId: 'sess-active-1',
        );
        const originalToken = 'CUSTOMER_QR_SECRET_TOKEN_987';
        final verifiedAt = fixedNow.subtract(const Duration(minutes: 25));
        final activeSession = TableSession(
          sessionId: 'sess-active-1',
          tableId: table.id,
          tableCode: table.code,
          status: SessionStatus.waiterVerified,
          token: originalToken,
          kotIds: const ['kot-self-1'],
          verifiedByWaiterId: 'u-waiter-1',
          verifiedByWaiterName: 'Amit',
          createdAt: fixedNow.subtract(const Duration(minutes: 30)),
          verifiedAt: verifiedAt,
          guestCount: 4,
        );
        await tester.runAsync(() async {
          await repo.upsertTable(table);
          await repo.upsertSession(activeSession);
          await repo.upsertKot(
            makeKot(
              id: 'kot-self-1',
              kotNumber: 'KOT #001',
              source: KotSource.customerSelfOrder,
              status: KotStatus.preparing,
              tableId: table.id,
              tableCode: table.code,
              sessionId: activeSession.sessionId,
              age: const Duration(minutes: 20),
            ),
          );
        });

        // Pick a simple menu item with no variants/add-ons to quick-add.
        final simpleItem = db.menuItems.firstWhere(
          (m) => m.isAvailable && m.variants.isEmpty && m.addOns.isEmpty,
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: Scaffold(
                body: WaiterAddOrderSheet(
                  table: table,
                  existingSession: activeSession,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final searchField = find.byType(TextField).first;
        await tester.enterText(searchField, simpleItem.name);
        await tester.pump();

        final itemTile = find.byKey(
          ValueKey('waiter_menu_item_${simpleItem.id}'),
        );
        expect(itemTile, findsOneWidget);
        await tester.tap(itemTile);
        await tester.pump();

        await tester.tap(find.byKey(const ValueKey('waiter_fire_kot_button')));
        await waitUntil(
          tester,
          () =>
              container
                  .read(sessionsProvider)
                  .firstWhere((s) => s.sessionId == 'sess-active-1')
                  .kotIds
                  .length ==
              2,
        );
        await flushIo(tester);

        final updatedSession = container
            .read(sessionsProvider)
            .firstWhere((s) => s.sessionId == 'sess-active-1');

        // Critical multi-waiter invariants:
        expect(updatedSession.token, originalToken);
        expect(updatedSession.status, SessionStatus.waiterVerified);
        expect(updatedSession.verifiedByWaiterId, 'u-waiter-1');
        expect(updatedSession.verifiedByWaiterName, 'Amit');
        expect(updatedSession.verifiedAt, verifiedAt);
        expect(updatedSession.kotIds.length, 2);
        expect(updatedSession.kotIds.first, 'kot-self-1');

        final addedKotId = updatedSession.kotIds.last;
        final addedKot = container
            .read(kotsProvider)
            .firstWhere((k) => k.id == addedKotId);
        expect(addedKot.source, KotSource.table);
        expect(addedKot.sessionId, 'sess-active-1');
        expect(addedKot.status, KotStatus.newOrder);
        expect(addedKot.items.first.menuItemId, simpleItem.id);
      },
    );

    testWidgets(
      'starts a fresh waiterVerified session when opened on a free table',
      (tester) async {
        await setViewport(tester, const Size(1440, 900));
        final container = makeContainer();
        addTearDown(container.dispose);

        final freeTable = db.tables.first;
        final simpleItem = db.menuItems.firstWhere(
          (m) => m.isAvailable && m.variants.isEmpty && m.addOns.isEmpty,
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: Scaffold(
                body: WaiterAddOrderSheet(table: freeTable),
              ),
            ),
          ),
        );
        await tester.pump();

        final searchField = find.byType(TextField).first;
        await tester.enterText(searchField, simpleItem.name);
        await tester.pump();

        final itemTile = find.byKey(
          ValueKey('waiter_menu_item_${simpleItem.id}'),
        );
        expect(itemTile, findsOneWidget);
        await tester.tap(itemTile);
        await tester.pump();

        await tester.tap(find.byKey(const ValueKey('waiter_fire_kot_button')));
        await waitUntil(
          tester,
          () =>
              container
                  .read(tablesProvider)
                  .firstWhere((t) => t.id == freeTable.id)
                  .status ==
              TableStatus.activeSession,
        );
        await flushIo(tester);

        final updatedTable = container
            .read(tablesProvider)
            .firstWhere((t) => t.id == freeTable.id);
        expect(updatedTable.status, TableStatus.activeSession);
        expect(updatedTable.currentSessionId, isNotNull);

        final session = container
            .read(sessionsProvider)
            .firstWhere((s) => s.sessionId == updatedTable.currentSessionId);
        expect(session.status, SessionStatus.waiterVerified);
        expect(session.token, isNotEmpty);
        expect(session.kotIds.length, 1);
      },
    );

    testWidgets('WaiterOrdersScreen renders cleanly on Phone, Tablet, and PC', (
      tester,
    ) async {
      final container = makeContainer();
      addTearDown(container.dispose);

      final repo = container.read(appDataProvider.notifier);
      final table = db.tables.first.copyWith(
        status: TableStatus.activeSession,
        currentSessionId: 'sess-r1',
      );
      await tester.runAsync(() async {
        await repo.upsertTable(table);
        await repo.upsertSession(
          TableSession(
            sessionId: 'sess-r1',
            tableId: table.id,
            tableCode: table.code,
            status: SessionStatus.waiterVerified,
            token: 'tok-r1',
            kotIds: const ['k-r1'],
            createdAt: fixedNow.subtract(const Duration(minutes: 15)),
            verifiedAt: fixedNow.subtract(const Duration(minutes: 12)),
          ),
        );
        await repo.upsertKot(
          makeKot(
            id: 'k-r1',
            kotNumber: 'KOT #201',
            source: KotSource.customerSelfOrder,
            status: KotStatus.ready,
            tableId: table.id,
            tableCode: table.code,
            sessionId: 'sess-r1',
            age: const Duration(minutes: 11),
          ),
        );
      });

      final chime = KdsAudioChime(enablePlatformFeedback: false);
      addTearDown(chime.dispose);

      for (final size in const [
        Size(390, 844),
        Size(820, 1180),
        Size(1440, 900),
      ]) {
        await setViewport(tester, size);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: WaiterOrdersScreen(
                chime: chime,
                clock: () => fixedNow,
                onOpenVerifyQr: (_) {},
                onOpenSettlement: (_) {},
                onOpenFloorPlan: () {},
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: 'WaiterOrdersScreen overflow at $size',
        );
      }

      // Also smoke-test WaiterAddOrderSheet across Phone, Tablet, and PC.
      for (final size in const [
        Size(390, 844),
        Size(820, 1180),
        Size(1440, 900),
      ]) {
        await setViewport(tester, size);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: Scaffold(
                body: WaiterAddOrderSheet(table: table),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: 'WaiterAddOrderSheet overflow at $size',
        );
      }
    });

    testWidgets(
      'KdsScreen restricts Waiter role and renders READY ticket with Void cleanly on narrow Tablet (640x900) & Tablet (820x1180)',
      (tester) async {
        final waiterUser = db.accounts.firstWhere(
          (a) => a.role == UserRole.waiter,
        );
        final waiterContainer = makeContainer(user: waiterUser);
        addTearDown(waiterContainer.dispose);

        final chime = KdsAudioChime(enablePlatformFeedback: false);
        addTearDown(chime.dispose);

        await setViewport(tester, const Size(1440, 900));
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: waiterContainer,
            child: MaterialApp(
              theme: PlateGridTheme.darkKds(),
              home: KdsScreen(chime: chime, clock: () => fixedNow),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Kitchen Display Restricted'), findsOneWidget);

        // Admin with READY ticket + canVoid: true on narrow tablet widths.
        final adminContainer = makeContainer();
        addTearDown(adminContainer.dispose);
        await tester.runAsync(
          () => adminContainer.read(appDataProvider.notifier).upsertKot(
            makeKot(
              id: 'k-ready-narrow',
              kotNumber: 'KOT #305',
              status: KotStatus.ready,
              age: const Duration(minutes: 21),
            ),
          ),
        );

        for (final size in const [Size(640, 900), Size(820, 1180)]) {
          await setViewport(tester, size);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: adminContainer,
              child: MaterialApp(
                theme: PlateGridTheme.darkKds(),
                home: KdsScreen(chime: chime, clock: () => fixedNow),
              ),
            ),
          );
          await tester.pump();
          expect(find.text('Bump / Dispatch'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('kds_void_k-ready-narrow')),
            findsOneWidget,
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'KDS READY ticket overflow at $size',
          );
        }
      },
    );

    testWidgets(
      'WaiterOrdersScreen enforces RBAC (blocks kitchen, hides settle/void for waiter) and lets admin void KOT items with audit reason',
      (tester) async {
        await setViewport(tester, const Size(1440, 900));

        // 1. Kitchen role is restricted on WaiterOrdersScreen and WaiterAddOrderSheet.
        final kitchenUser = db.accounts.firstWhere(
          (a) => a.role == UserRole.kitchen,
        );
        final kitchenContainer = makeContainer(user: kitchenUser);
        addTearDown(kitchenContainer.dispose);

        final chime = KdsAudioChime(enablePlatformFeedback: false);
        addTearDown(chime.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: kitchenContainer,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: WaiterOrdersScreen(chime: chime, clock: () => fixedNow),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Waiter POS Restricted'), findsOneWidget);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: kitchenContainer,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: Scaffold(
                body: WaiterAddOrderSheet(table: db.tables.first),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Order Entry Restricted'), findsOneWidget);

        // 2. Waiter without canCloseSession / canVoidItem cannot see Settle or Void controls.
        final waiterUser = db.accounts.firstWhere(
          (a) => a.role == UserRole.waiter,
        );
        final container = makeContainer(user: waiterUser);
        addTearDown(container.dispose);

        final repo = container.read(appDataProvider.notifier);
        final table = db.tables.first.copyWith(
          status: TableStatus.billPrinted,
          currentSessionId: 'sess-void-test',
        );
        await tester.runAsync(() async {
          await repo.upsertTable(table);
          await repo.upsertSession(
            TableSession(
              sessionId: 'sess-void-test',
              tableId: table.id,
              tableCode: table.code,
              status: SessionStatus.waiterVerified,
              token: 'tok-void-test',
              kotIds: const ['kot-void-test'],
              createdAt: fixedNow.subtract(const Duration(minutes: 10)),
              verifiedAt: fixedNow.subtract(const Duration(minutes: 9)),
            ),
          );
          await repo.upsertKot(
            makeKot(
              id: 'kot-void-test',
              kotNumber: 'KOT #401',
              tableId: table.id,
              tableCode: table.code,
              sessionId: 'sess-void-test',
              age: const Duration(minutes: 8),
            ),
          );
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: WaiterOrdersScreen(
                chime: chime,
                clock: () => fixedNow,
                onOpenSettlement: (_) {},
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Bill Printed'), findsOneWidget);
        expect(
          find.byKey(ValueKey('waiter_settle_${table.id}')),
          findsNothing,
        );

        // Open KOTs inspector as Waiter -> no void buttons shown.
        await tester.tap(find.byKey(ValueKey('waiter_view_kots_${table.id}')));
        await tester.pumpAndSettle();
        expect(find.text('KOT #401'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('waiter_void_kot_kot-void-test')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('waiter_void_item_kot-void-test_0')),
          findsNothing,
        );

        // Switch to Admin (has canVoidItem) -> Void item button appears & persists audit log.
        final adminUser = db.accounts.firstWhere(
          (a) => a.role == UserRole.admin,
        );
        container.read(appDataProvider.notifier).setCurrentUser(adminUser);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('waiter_void_item_kot-void-test_0')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('waiter_void_item_kot-void-test_0')),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'Guest allergic');
        await tester.tap(find.text('Void Item'));
        await waitUntil(
          tester,
          () =>
              container
                  .read(kotsProvider)
                  .firstWhere((k) => k.id == 'kot-void-test')
                  .items[0]
                  .isVoided &&
              container
                  .read(logsProvider)
                  .any((l) => l.action == 'ITEM_VOIDED'),
        );

        final updatedKot = container
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'kot-void-test');
        expect(updatedKot.items[0].isVoided, isTrue);
        expect(updatedKot.items[0].voidReason, 'Guest allergic');
        expect(updatedKot.items[1].isVoided, isFalse);
      },
    );

    testWidgets(
      'WaiterAddOrderSheet in Client Mode does not overwrite session.kotIds and keeps sheet open on Host rejection',
      (tester) async {
        await setViewport(tester, const Size(1440, 900));
        final container = makeContainer();
        addTearDown(container.dispose);

        final repo = container.read(appDataProvider.notifier);
        final table = db.tables.first.copyWith(
          status: TableStatus.activeSession,
          currentSessionId: 'sess-client-1',
        );
        final activeSession = TableSession(
          sessionId: 'sess-client-1',
          tableId: table.id,
          tableCode: table.code,
          status: SessionStatus.waiterVerified,
          token: 'CLIENT_SESSION_TOK',
          kotIds: const ['kot-existing-1'],
          createdAt: fixedNow.subtract(const Duration(minutes: 15)),
          verifiedAt: fixedNow.subtract(const Duration(minutes: 10)),
        );
        await tester.runAsync(() async {
          await repo.upsertTable(table);
          await repo.upsertSession(activeSession);
        });

        final delegate = _ClientModeStubDelegate()..succeed = false;
        repo.registerSyncDelegate(delegate);
        repo.setCloudStatus(
          const CloudSyncStatus(
            mode: AppMode.cloudOnline,
            isOnline: true,
            isPaired: true,
            cloudApiBaseUrl: 'https://api.plategrid.in',
          ),
        );

        final simpleItem = db.menuItems.firstWhere(
          (m) => m.isAvailable && m.variants.isEmpty && m.addOns.isEmpty,
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: Scaffold(
                body: WaiterAddOrderSheet(
                  table: table,
                  existingSession: activeSession,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        await tester.enterText(find.byType(TextField).first, simpleItem.name);
        await tester.pump();
        await tester.tap(find.byKey(ValueKey('waiter_menu_item_${simpleItem.id}')));
        await tester.pump();

        // 1. Host rejects -> error banner shown, sheet stays open, never calls POST /api/sessions.
        await tester.runAsync(() async {
          await tester.tap(find.byKey(const ValueKey('waiter_fire_kot_button')));
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pumpAndSettle();

        expect(find.byType(WaiterAddOrderSheet), findsOneWidget);
        expect(find.textContaining('Host rejected'), findsOneWidget);
        expect(
          delegate.mutations.any((m) => m.path == '/api/v1/sessions'),
          isFalse,
        );

        // 2. Host accepts -> sends empty kotNumber to POST /api/v1/kots and does NOT overwrite /api/v1/sessions!
        delegate.mutations.clear();
        delegate.succeed = true;
        await tester.runAsync(() async {
          await tester.tap(find.byKey(const ValueKey('waiter_fire_kot_button')));
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pumpAndSettle();

        expect(
          delegate.mutations.any(
            (m) =>
                m.method == 'POST' &&
                m.path == '/api/v1/kots' &&
                (m.body?['kotNumber'] ?? '') == '',
          ),
          isTrue,
        );
        expect(
          delegate.mutations.any((m) => m.path == '/api/v1/sessions'),
          isFalse,
        );
      },
    );

    testWidgets(
      'split-timing order notifies waiter per table as early items become ready while slow items keep cooking',
      (tester) async {
        await setViewport(tester, const Size(1440, 900));
        final container = makeContainer();
        addTearDown(container.dispose);

        final repo = container.read(appDataProvider.notifier);
        final table = db.tables.firstWhere((t) => t.code == 'T04');
        await tester.runAsync(() async {
          await repo.upsertTable(
            table.copyWith(
              status: TableStatus.activeSession,
              currentSessionId: 'sess-split-ui',
            ),
          );
          await repo.upsertSession(
            TableSession(
              sessionId: 'sess-split-ui',
              tableId: table.id,
              tableCode: table.code,
              status: SessionStatus.waiterVerified,
              token: 'tok-split-ui',
              kotIds: const ['k-split-ui'],
              createdAt: fixedNow.subtract(const Duration(minutes: 10)),
              verifiedAt: fixedNow.subtract(const Duration(minutes: 9)),
            ),
          );
          await repo.upsertKot(
            makeKot(
              id: 'k-split-ui',
              kotNumber: 'KOT #701',
              status: KotStatus.preparing,
              tableId: table.id,
              tableCode: table.code,
              sessionId: 'sess-split-ui',
              age: const Duration(minutes: 5),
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
              home: WaiterOrdersScreen(chime: chime, clock: () => fixedNow),
            ),
          ),
        );
        await tester.pump();
        expect(find.byKey(const ValueKey('waiter_ready_banner')), findsNothing);

        // 1. Kitchen marks ONLY item #0 (Paneer Tikka) ready early -> waiter gets notified for T04!
        await tester.runAsync(() => repo.toggleKotItemReady('k-split-ui', 0));
        await tester.pump();

        var kot = container
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'k-split-ui');
        expect(kot.status, KotStatus.preparing);
        expect(kot.hasItemsReadyForPickup, isTrue);
        expect(find.byKey(const ValueKey('waiter_ready_banner')), findsOneWidget);
        expect(find.textContaining('Ready: 2× Paneer Tikka'), findsOneWidget);
        expect(find.textContaining('still cooking'), findsOneWidget);
        expect(chime.playCount, 1);

        // 2. Waiter taps Serve Ready (1) -> item #0 served, item #1 still cooking.
        await tester.runAsync(() async {
          await tester.tap(
            find.byKey(const ValueKey('waiter_mark_served_k-split-ui')),
          );
          for (var i = 0; i < 40; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
            final k = container
                .read(kotsProvider)
                .firstWhere((x) => x.id == 'k-split-ui');
            if (k.items[0].isServed) break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 80));
        });
        await tester.pumpAndSettle();

        kot = container
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'k-split-ui');
        expect(kot.status, KotStatus.preparing);
        expect(kot.items[0].isServed, isTrue);
        expect(kot.items[1].isDone, isFalse);
        expect(kot.items[1].isServed, isFalse);
        expect(find.byKey(const ValueKey('waiter_ready_banner')), findsNothing);

        // 3. Kitchen marks slow item #1 (Garlic Naan) ready -> auto-promotes to READY & alerts waiter again!
        await tester.runAsync(() => repo.toggleKotItemReady('k-split-ui', 1));
        await tester.pump();

        kot = container
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'k-split-ui');
        expect(kot.status, KotStatus.ready);
        expect(chime.playCount, 2);
        expect(find.byKey(const ValueKey('waiter_ready_banner')), findsOneWidget);
        expect(find.textContaining('Ready: 3× Garlic Naan'), findsOneWidget);

        // 4. Waiter serves final item -> KOT transitions to Served & all items served.
        await tester.runAsync(() async {
          await tester.tap(
            find.byKey(const ValueKey('waiter_mark_served_k-split-ui')),
          );
          for (var i = 0; i < 40; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
            final k = container
                .read(kotsProvider)
                .firstWhere((x) => x.id == 'k-split-ui');
            if (k.status == KotStatus.served) break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 80));
        });
        await tester.pumpAndSettle();

        kot = container
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'k-split-ui');
        expect(kot.status, KotStatus.served);
        expect(kot.areAllItemsServed, isTrue);
      },
    );

    testWidgets(
      'locks served KOT items on KDS History and blocks all undo/recall mutations after bill is settled and table is freed',
      (tester) async {
        await setViewport(tester, const Size(1440, 900));
        final container = makeContainer();
        addTearDown(container.dispose);

        final repo = container.read(appDataProvider.notifier);
        final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
        final table = db.tables.firstWhere((t) => t.code == 'T02');

        await tester.runAsync(() async {
          await repo.upsertTable(
            table.copyWith(
              status: TableStatus.activeSession,
              currentSessionId: 'sess-locked-1',
            ),
          );
          await repo.upsertSession(
            TableSession(
              sessionId: 'sess-locked-1',
              tableId: table.id,
              tableCode: table.code,
              status: SessionStatus.waiterVerified,
              token: 'tok-locked-1',
              kotIds: const ['k-locked-1'],
              createdAt: fixedNow.subtract(const Duration(minutes: 20)),
              verifiedAt: fixedNow.subtract(const Duration(minutes: 19)),
            ),
          );
          final kot = makeKot(
            id: 'k-locked-1',
            kotNumber: 'KOT #808',
            status: KotStatus.preparing,
            tableId: table.id,
            tableCode: table.code,
            sessionId: 'sess-locked-1',
            age: const Duration(minutes: 12),
          );
          await repo.upsertKot(kot);
          await repo.updateKotStatus(kot.id, KotStatus.served);

          final servedKot = container
              .read(kotsProvider)
              .firstWhere((k) => k.id == 'k-locked-1');
          final comp = BillCalculator.compute(
            items: BillCalculator.mergeKots([servedKot]),
            gstEnabled: true,
            discountType: DiscountType.none,
            paymentMode: PaymentMode.cash,
            cashReceived: 1000,
          );
          final bill = BillCalculator.buildBill(
            id: 'bill-locked-1',
            billNumber: await repo.allocateNextBillNumber(),
            orderType: OrderType.table,
            computation: comp,
            createdByUserId: admin.id,
            createdByName: admin.displayName,
            sessionId: 'sess-locked-1',
            tableId: table.id,
            tableCode: table.code,
          );
          await repo.createBill(bill);
          await repo.closeSession('sess-locked-1');
        });

        final chime = KdsAudioChime(enablePlatformFeedback: false);
        addTearDown(chime.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.darkKds(),
              home: KdsScreen(chime: chime, clock: () => fixedNow),
            ),
          ),
        );
        await tester.pump();

        // Open KDS History Drawer -> Recall to Ready and item serve toggle MUST be hidden/locked.
        await tester.tap(find.byKey(const ValueKey('kds_history_toggle')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('kds_settled_locked_k-locked-1')),
          findsOneWidget,
        );
        expect(find.text('Settled & Table Freed · Locked'), findsOneWidget);
        expect(find.text('Recall to Ready'), findsNothing);
        expect(
          find.byKey(const ValueKey('kds_item_serve_k-locked-1_0')),
          findsNothing,
        );

        // Backend repository MUST throw 409 LanMutationException on every undo/edit attempt.
        final lockedKot = container
            .read(kotsProvider)
            .firstWhere((k) => k.id == 'k-locked-1');
        await expectLater(
          repo.toggleKotItemServed(lockedKot.id, 0),
          throwsA(
            isA<SyncMutationException>().having(
              (e) => e.statusCode,
              'statusCode',
              409,
            ),
          ),
        );
        await expectLater(
          repo.toggleKotItemReady(lockedKot.id, 0),
          throwsA(
            isA<SyncMutationException>().having(
              (e) => e.statusCode,
              'statusCode',
              409,
            ),
          ),
        );
        await expectLater(
          repo.updateKotStatus(lockedKot.id, KotStatus.ready),
          throwsA(
            isA<SyncMutationException>().having(
              (e) => e.statusCode,
              'statusCode',
              409,
            ),
          ),
        );
        await expectLater(
          repo.upsertKot(lockedKot.copyWith(notes: 'try modify')),
          throwsA(
            isA<SyncMutationException>().having(
              (e) => e.statusCode,
              'statusCode',
              409,
            ),
          ),
        );
      },
    );
  });
}
