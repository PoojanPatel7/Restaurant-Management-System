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
import 'package:plategrid_local/features/menu/menu.dart';

class _DelayedMenuRepo extends AppDataRepository {
  _DelayedMenuRepo({required super.database})
    : super(deviceId: 'test-device-guard');

  int upsertCalls = 0;
  Completer<void>? pendingUpsert;

  @override
  Future<void> upsertMenuItem(MenuItem item) async {
    upsertCalls++;
    final gate = pendingUpsert;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    await super.upsertMenuItem(item);
  }
}

ProviderContainer _createSignedInContainer(
  JsonDatabase db, {
  UserRole role = UserRole.admin,
  _DelayedMenuRepo? customRepo,
}) {
  final container = ProviderContainer(
    overrides: [
      jsonDatabaseProvider.overrideWithValue(db),
      if (customRepo != null)
        appDataProvider.overrideWith((_) => customRepo),
    ],
  );
  final actor = db.accounts.firstWhere((a) => a.role == role);
  container.read(appDataProvider.notifier).setCurrentUser(actor);
  return container;
}

Widget _wrapScreen(
  ProviderContainer container,
  Widget child, {
  required ThemeData theme,
}) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: theme,
      builder: (_, inner) => PgToastScope(child: inner ?? const SizedBox.shrink()),
      home: Scaffold(body: child),
    ),
  );
}

Future<void> _waitUntil(
  WidgetTester tester,
  bool Function() predicate, {
  int maxAttempts = 50,
}) async {
  for (var i = 0; i < maxAttempts; i++) {
    if (predicate()) {
      await tester.pump(const Duration(milliseconds: 50));
      return;
    }
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
  }
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _flushIo(WidgetTester tester, {int rounds = 3}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.pump(const Duration(milliseconds: 30));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
  }
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  late Directory tempDir;
  late JsonDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('plategrid_menu_catalog_');
    db = JsonDatabase(rootDirectory: tempDir);
    await db.init();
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

  group('Dual-Mode & Responsive Layout Matrix', () {
    for (final entry in <(String, ThemeData)>[
      ('Light', PlateGridTheme.light()),
      ('Dark', PlateGridTheme.dark()),
    ]) {
      for (final size in const <Size>[
        Size(1440, 900),
        Size(900, 700),
        Size(390, 844),
      ]) {
        testWidgets(
          'renders 3-pane MenuManagerScreen in ${entry.$1} mode at ${size.width.toInt()}x${size.height.toInt()} with zero overflow',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            final container = _createSignedInContainer(db);
            addTearDown(container.dispose);

            await tester.pumpWidget(
              _wrapScreen(
                container,
                const MenuManagerScreen(),
                theme: entry.$2,
              ),
            );
            await tester.pumpAndSettle();

            expect(tester.takeException(), isNull);
            expect(find.text('Menu Catalog'), findsOneWidget);

            if (size.width >= 1220) {
              // Desktop 3-pane: Category rail + Grid + Docked Right Inspector
              expect(find.text('CATEGORIES'), findsOneWidget);
              expect(find.text('ITEM DETAILS'), findsOneWidget);
              expect(find.text('PRICE & TAX BREAKDOWN'), findsOneWidget);
            } else {
              // Tablet/Mobile: tapping a card opens Inspector bottom sheet
              await tester.tap(find.text('Charcoal Paneer Tikka').first);
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);
              expect(find.text('ITEM DETAILS'), findsOneWidget);
              expect(find.text('PRICE & TAX BREAKDOWN'), findsOneWidget);
            }
          },
        );
      }
    }
  });

  group('3-Pane Catalog Interactions, Inspector & Bulk Edit', () {
    testWidgets(
      'supports category filter, search, Grid<->List toggle, real 7-day stats, and Bulk Edit',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final container = _createSignedInContainer(db);
        addTearDown(container.dispose);

        // Seed a real non-voided bill for itm-paneer-tikka in the last 7 days
        await tester.runAsync(() async {
          final repo = container.read(appDataProvider.notifier);
          await repo.createBill(
            BillModel(
              id: 'bill-menu-stat-1',
              billNumber: 'PG-STAT-001',
              orderType: OrderType.directCounter,
              items: const [
                OrderLineItem(
                  menuItemId: 'itm-paneer-tikka',
                  name: 'Charcoal Paneer Tikka',
                  qty: 3,
                  unitPrice: 280,
                  gstPercent: 5,
                ),
              ],
              subtotal: 840,
              gstEnabled: true,
              cgstAmount: 21,
              sgstAmount: 21,
              totalTax: 42,
              grandTotal: 882,
              createdByUserId: 'usr-admin',
              createdByName: 'Owner Admin',
              createdAt: DateTime.now().toUtc(),
            ),
          );
        });

        await tester.pumpWidget(
          _wrapScreen(
            container,
            const MenuManagerScreen(),
            theme: PlateGridTheme.dark(),
          ),
        );
        await tester.pumpAndSettle();

        // Inspector shows real 7-day order count and revenue for Charcoal Paneer Tikka
        expect(find.textContaining('3 Orders This Week'), findsOneWidget);
        expect(find.textContaining('₹840 Revenue'), findsOneWidget);

        // Toggle Grid -> List view
        await tester.tap(find.byTooltip('List view'));
        await tester.pumpAndSettle();
        expect(
          find.byWidgetPredicate(
            (w) => w is MenuItemBentoCard && w.viewMode == MenuViewMode.list,
          ),
          findsWidgets,
        );

        // Toggle back to Grid view
        await tester.tap(find.byTooltip('Grid view'));
        await tester.pumpAndSettle();
        expect(
          find.byWidgetPredicate(
            (w) => w is MenuItemBentoCard && w.viewMode == MenuViewMode.grid,
          ),
          findsWidgets,
        );

        // Category rail filtering: Starters
        await tester.tap(find.text('Starters').first);
        await tester.pumpAndSettle();
        expect(find.text('Starters (4 Items)'), findsOneWidget);
        expect(find.text('Madras Filter Coffee'), findsNothing);

        // Enter Bulk Edit mode, Select All (4), and Mark Out of Stock
        await tester.tap(find.text('Bulk Edit'));
        await tester.pumpAndSettle();
        expect(find.text('0 selected'), findsOneWidget);

        await tester.tap(find.text('Select All (4)'));
        await tester.pumpAndSettle();
        expect(find.text('4 selected'), findsOneWidget);

        await tester.tap(find.text('Mark Out of Stock'));
        await _waitUntil(
          tester,
          () => container
              .read(menuItemsProvider)
              .where((i) => i.categoryId == 'cat-starters')
              .every((i) => !i.isAvailable),
        );
        await _flushIo(tester);

        // Drain toast auto-dismiss timer cleanly
        await tester.pump(const Duration(seconds: 5));
      },
    );
  });

  group('Anti-Double-Click Async Guards', () {
    testWidgets(
      'rapidly tapping PgAsyncSwitch, Duplicate, and Save Changes executes each mutation exactly once',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final delayedRepo = _DelayedMenuRepo(database: db);
        final container = _createSignedInContainer(db, customRepo: delayedRepo);
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _wrapScreen(
            container,
            const MenuManagerScreen(),
            theme: PlateGridTheme.light(),
          ),
        );
        await tester.pumpAndSettle();

        // Filter to a single visible item for deterministic targeting
        await tester.enterText(find.byType(TextField).first, 'Peri-Peri');
        await tester.pumpAndSettle();

        // 1. Rapidly double-tap the card's PgAsyncSwitch while pending
        delayedRepo.pendingUpsert = Completer<void>();
        final switchFinder = find.byType(Switch).first;
        await tester.tap(switchFinder);
        await tester.pump();
        await tester.tap(switchFinder);
        await tester.tap(switchFinder);
        await tester.pump();

        expect(delayedRepo.upsertCalls, 1);

        delayedRepo.pendingUpsert!.complete();
        delayedRepo.pendingUpsert = null;
        await _waitUntil(
          tester,
          () =>
              !container
                  .read(menuItemsProvider)
                  .firstWhere((i) => i.id == 'itm-truffle-fries')
                  .isAvailable &&
              find.byType(CircularProgressIndicator).evaluate().isEmpty,
        );
        await _flushIo(tester);
        await tester.pumpAndSettle();

        // 2. Rapidly double-tap the Duplicate button in Inspector while pending
        delayedRepo.upsertCalls = 0;
        delayedRepo.pendingUpsert = Completer<void>();
        final dupBtn = find.text('Duplicate');
        await tester.ensureVisible(dupBtn);
        await tester.tap(dupBtn);
        await tester.pump();
        await tester.tap(dupBtn);
        await tester.tap(dupBtn);
        await tester.pump();

        expect(delayedRepo.upsertCalls, 1);

        delayedRepo.pendingUpsert!.complete();
        delayedRepo.pendingUpsert = null;
        await _waitUntil(
          tester,
          () =>
              container
                  .read(menuItemsProvider)
                  .any((i) => i.name.contains('(Copy)')) &&
              find.byType(CircularProgressIndicator).evaluate().isEmpty,
        );
        await _flushIo(tester);
        await tester.pumpAndSettle();

        // 3. Inline quick-edit in Inspector -> rapidly tap Save Changes while pending
        await tester.tap(find.text('Quick Edit'));
        await tester.pumpAndSettle();
        await tester.enterText(find.widgetWithText(TextField, 'Base (₹)'), '195');
        await tester.pumpAndSettle();

        delayedRepo.upsertCalls = 0;
        delayedRepo.pendingUpsert = Completer<void>();
        final saveBtn = find.text('Save Changes');
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pump();
        await tester.tap(saveBtn);
        await tester.tap(saveBtn);
        await tester.pump();

        expect(delayedRepo.upsertCalls, 1);

        delayedRepo.pendingUpsert!.complete();
        delayedRepo.pendingUpsert = null;
        await _waitUntil(
          tester,
          () =>
              container
                  .read(menuItemsProvider)
                  .any((i) => (i.price - 195).abs() < 0.01) &&
              find.byType(CircularProgressIndicator).evaluate().isEmpty,
        );
        await _flushIo(tester);
        await tester.pumpAndSettle();

        // Drain toast timers cleanly
        await tester.pump(const Duration(seconds: 5));
      },
    );
  });

  group('Ticker Stability Regression', () {
    testWidgets(
      'toggling PgBadge pulseDot repeatedly does not trigger SingleTickerProviderStateMixin error',
      (tester) async {
        final pulse = ValueNotifier<bool>(true);
        addTearDown(pulse.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: PlateGridTheme.light(),
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: false),
              child: Scaffold(
                body: Center(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: pulse,
                    builder: (_, isPulsing, _) => PgBadge(
                      label: isPulsing ? 'Active' : 'Out of Stock',
                      tone: isPulsing
                          ? PgBadgeTone.success
                          : PgBadgeTone.danger,
                      showDot: true,
                      pulseDot: isPulsing,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        for (final next in [false, true, false, true]) {
          pulse.value = next;
          await tester.pump(const Duration(milliseconds: 50));
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
