import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/models/system_models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';

Widget _wrapWithTheme(Widget child, {ThemeData? theme}) {
  return MaterialApp(
    theme: theme ?? PlateGridTheme.light(),
    home: Scaffold(body: Center(child: child)),
  );
}

void main() {
  group('PgActionGuard anti-double-click engine', () {
    test('locks duplicate async invocations while in-flight and resets on error', () async {
      final guard = PgActionGuard(defaultDebounceCooldown: Duration.zero);
      var callCount = 0;
      final firstCompleter = Completer<void>();

      final f1 = guard.run(() {
        callCount++;
        return firstCompleter.future;
      }, showSuccessState: false);

      expect(guard.isProcessing, isTrue);
      expect(guard.isLocked, isTrue);
      expect(callCount, 1);

      // Second invocation while first is still processing must be dropped.
      final f2 = guard.run(() async {
        callCount++;
      }, showSuccessState: false);
      expect(f2, isNull);
      expect(callCount, 1);

      firstCompleter.complete();
      await f1;

      expect(guard.isProcessing, isFalse);
      expect(guard.state, PgActionState.idle);

      // Failing action cleanly resets state so user can retry.
      await expectLater(
        () async => await guard.run(
          () async {
            callCount++;
            throw StateError('boom');
          },
          errorHoldDuration: Duration.zero,
        ),
        throwsStateError,
      );

      expect(callCount, 2);
      expect(guard.isProcessing, isFalse);
      expect(guard.state, PgActionState.idle);
      guard.dispose();
    });

    test('blocks rapid duplicate synchronous taps inside cooldown window', () async {
      final guard = PgActionGuard(
        defaultDebounceCooldown: const Duration(milliseconds: 250),
        enforceCooldownInTests: true,
      );
      var taps = 0;

      guard.run(() {
        taps++;
      });
      guard.run(() {
        taps++;
      });
      expect(taps, 1);

      await Future<void>.delayed(const Duration(milliseconds: 270));
      guard.run(() {
        taps++;
      });
      expect(taps, 2);
      guard.dispose();
    });
  });

  group('Guarded interactive widgets', () {
    testWidgets('PgButton locks double-tap during Future and settles cleanly', (
      tester,
    ) async {
      var invocations = 0;
      final completer = Completer<void>();

      await tester.pumpWidget(
        _wrapWithTheme(
          PgButton(
            label: 'Settle Bill',
            loadingLabel: 'Settling...',
            debounceCooldown: Duration.zero,
            onPressed: () {
              invocations++;
              return completer.future;
            },
          ),
        ),
      );

      await tester.tap(find.text('Settle Bill'));
      await tester.pump();

      expect(invocations, 1);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Settling...'), findsOneWidget);

      // Duplicate tap while busy must not invoke again.
      await tester.tap(find.byType(PgButton));
      await tester.pump();
      expect(invocations, 1);

      completer.complete();
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Settle Bill'), findsOneWidget);
    });

    testWidgets('PgAsyncIconButton shows spinner while processing and stops on settle', (
      tester,
    ) async {
      var taps = 0;
      final completer = Completer<void>();

      await tester.pumpWidget(
        _wrapWithTheme(
          PgAsyncIconButton(
            tooltip: 'Sync',
            debounceCooldown: Duration.zero,
            showSuccessFeedback: false,
            icon: const Icon(Icons.refresh),
            onPressed: () {
              taps++;
              return completer.future;
            },
          ),
        ),
      );

      await tester.tap(find.byType(PgAsyncIconButton));
      await tester.pump();

      expect(taps, 1);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.tap(find.byType(PgAsyncIconButton));
      await tester.pump();
      expect(taps, 1);

      completer.complete();
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byIcon(Icons.refresh), findsOneWidget);
    });

    testWidgets('PgAsyncInkWell, PgAsyncSwitch, and PgCard prevent double-submit', (
      tester,
    ) async {
      var inkTaps = 0;
      var switchChanges = 0;
      var cardTaps = 0;
      final inkCompleter = Completer<void>();
      final switchCompleter = Completer<void>();
      final cardCompleter = Completer<void>();

      await tester.pumpWidget(
        _wrapWithTheme(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PgAsyncInkWell(
                debounceCooldown: Duration.zero,
                onTap: () {
                  inkTaps++;
                  return inkCompleter.future;
                },
                child: const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Ink Target'),
                ),
              ),
              const SizedBox(height: 12),
              PgAsyncSwitch(
                value: false,
                debounceCooldown: Duration.zero,
                onChanged: (_) {
                  switchChanges++;
                  return switchCompleter.future;
                },
              ),
              const SizedBox(height: 12),
              PgCard(
                debounceCooldown: Duration.zero,
                onTap: () {
                  cardTaps++;
                  return cardCompleter.future;
                },
                child: const Text('Card Target'),
              ),
            ],
          ),
        ),
      );

      await tester.tap(find.text('Ink Target'));
      await tester.tap(find.byType(Switch));
      await tester.tap(find.text('Card Target'));
      await tester.pump();

      expect(inkTaps, 1);
      expect(switchChanges, 1);
      expect(cardTaps, 1);
      expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Duplicate taps while pending are ignored across all three controls.
      await tester.tap(find.text('Ink Target'));
      await tester.tap(find.byType(Switch));
      await tester.tap(find.text('Card Target'));
      await tester.pump();

      expect(inkTaps, 1);
      expect(switchChanges, 1);
      expect(cardTaps, 1);

      inkCompleter.complete();
      switchCompleter.complete();
      cardCompleter.complete();
      await tester.pumpAndSettle();

      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('PgConfirmDialog guards onConfirmAsync against double-click', (
      tester,
    ) async {
      var confirmCalls = 0;
      final completer = Completer<void>();

      await tester.pumpWidget(
        _wrapWithTheme(
          Builder(
            builder: (context) => PgButton(
              label: 'Open Confirm',
              onPressed: () {
                PgConfirmDialog.show(
                  context,
                  title: 'Void Bill',
                  message: 'Confirm void?',
                  confirmLabel: 'Confirm Void',
                  isDestructive: true,
                  onConfirmAsync: () {
                    confirmCalls++;
                    return completer.future;
                  },
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Confirm'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm Void'), findsOneWidget);

      await tester.tap(find.text('Confirm Void'));
      await tester.pump();
      expect(confirmCalls, 1);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Second tap on dialog confirm button is ignored while busy.
      await tester.tap(find.byType(PgButton).last);
      await tester.pump();
      expect(confirmCalls, 1);

      completer.complete();
      await tester.pumpAndSettle();
      expect(find.text('Confirm Void'), findsNothing);
    });

    testWidgets(
      'PgAsyncInkWell unlocks automatically after cooldown even when parent rebuilds mid-cooldown',
      (tester) async {
        final guard = PgActionGuard(
          defaultDebounceCooldown: const Duration(milliseconds: 250),
          enforceCooldownInTests: true,
        );
        var isDark = true;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              return MaterialApp(
                theme: isDark ? PlateGridTheme.dark() : PlateGridTheme.light(),
                home: Scaffold(
                  body: Center(
                    child: PgAsyncInkWell(
                      guard: guard,
                      showProgressBar: false,
                      onTap: () => setState(() => isDark = !isDark),
                      child: Text(isDark ? 'Dark' : 'Light'),
                    ),
                  ),
                ),
              );
            },
          ),
        );

        // Toggle 1: Dark -> Light (AnimatedTheme runs 200ms < 250ms cooldown).
        await tester.tap(find.text('Dark'));
        await tester.pump(const Duration(milliseconds: 210));
        expect(isDark, isFalse);
        expect(guard.isInCooldown, isTrue);

        // Tap inside cooldown should still be blocked.
        await tester.tap(find.text('Light'));
        await tester.pump();
        expect(isDark, isFalse);

        // Once cooldown timer finishes, control must unlock automatically.
        await tester.pump(const Duration(milliseconds: 60));
        expect(guard.isInCooldown, isFalse);

        // Toggle 2: Light -> Dark
        await tester.tap(find.text('Light'));
        await tester.pump(const Duration(milliseconds: 260));
        expect(isDark, isTrue);

        // Toggle 3: Dark -> Light
        await tester.tap(find.text('Dark'));
        await tester.pump(const Duration(milliseconds: 260));
        expect(isDark, isFalse);

        // Toggle 4: Light -> Dark
        await tester.tap(find.text('Light'));
        await tester.pump(const Duration(milliseconds: 260));
        expect(isDark, isTrue);

        await tester.pumpAndSettle();
        guard.dispose();
      },
    );

    testWidgets(
      'AdaptiveShell theme toggle supports rapid repeated Dark/Light switching without locking',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final ctrl = ThemeModeController();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              themeModeProvider.overrideWith((_) => ctrl),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                final mode = ref.watch(themeModeProvider);
                return MaterialApp(
                  theme: PlateGridTheme.light(),
                  darkTheme: PlateGridTheme.dark(),
                  themeMode: mode,
                  home: Builder(
                    builder: (innerCtx) => AdaptiveShell(
                      restaurantName: 'Test Bistro',
                      currentRoute: '/dashboard',
                      navItems: const [
                        PgNavItem(
                          label: 'Dashboard',
                          icon: Icons.dashboard_outlined,
                          route: '/dashboard',
                          isPrimary: true,
                        ),
                      ],
                      currentUser: null,
                      cloudStatus: const CloudSyncStatus(),
                      onNavigate: (_) {},
                      onLogout: () async {},
                      themeMode: mode,
                      onSelectThemeMode: (m) =>
                          ref.read(themeModeProvider.notifier).setThemeMode(m),
                      onToggleTheme: () => ref
                          .read(themeModeProvider.notifier)
                          .toggle(
                            platformBrightness: MediaQuery.platformBrightnessOf(
                              innerCtx,
                            ),
                          ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final topToggle = find.byKey(const Key('shell_theme_toggle_btn'));
        expect(topToggle, findsOneWidget);
        expect(ctrl.state, ThemeMode.dark);

        // Rapidly alternate: Dark -> Light -> Dark -> Light -> Dark
        for (final expected in [
          ThemeMode.light,
          ThemeMode.dark,
          ThemeMode.light,
          ThemeMode.dark,
        ]) {
          await tester.tap(topToggle);
          await tester.pump(const Duration(milliseconds: 50));
          expect(ctrl.state, expected);
        }

        // Also test the sidebar segmented selector (Light -> Dark -> Light).
        final selector = find.byKey(const Key('shell_theme_mode_selector'));
        expect(selector, findsOneWidget);
        await tester.tap(
          find.descendant(of: selector, matching: find.text('Light')),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(ctrl.state, ThemeMode.light);

        await tester.tap(
          find.descendant(of: selector, matching: find.text('Dark')),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(ctrl.state, ThemeMode.dark);

        await tester.tap(
          find.descendant(of: selector, matching: find.text('Light')),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(ctrl.state, ThemeMode.light);

        await tester.pumpAndSettle();
      },
    );
  });

  group('ThemeModeController persistence', () {
    test('persists Light/Dark/System in ui_prefs.json without mutating RestaurantConfig', () async {
      final tempDir = await Directory.systemTemp.createTemp('plategrid_theme_');
      try {
        final db = JsonDatabase(rootDirectory: tempDir);
        await db.init();
        final originalConfigName = db.config.name;
        final originalGst = db.config.defaultGstPercent;

        final ctrl = ThemeModeController(database: db);
        expect(ctrl.state, ThemeMode.dark);

        Future<void> waitForThemeDisk(String expected) async {
          for (var i = 0; i < 20; i++) {
            if (db.loadUiThemeModeSync() == expected) return;
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
        }

        ctrl.setThemeMode(ThemeMode.light);
        await waitForThemeDisk('light');
        expect(ctrl.state, ThemeMode.light);
        expect(db.loadUiThemeModeSync(), 'light');

        // Re-instantiating loads persisted light mode from disk.
        final ctrl2 = ThemeModeController(database: db);
        expect(ctrl2.state, ThemeMode.light);

        ctrl2.setThemeMode(ThemeMode.system);
        await waitForThemeDisk('system');
        expect(db.loadUiThemeModeSync(), 'system');

        ctrl2.toggle(platformBrightness: Brightness.light);
        await waitForThemeDisk('dark');
        expect(ctrl2.state, ThemeMode.dark);
        expect(db.loadUiThemeModeSync(), 'dark');

        // RestaurantConfig business settings must remain untouched.
        expect(db.config.name, originalConfigName);
        expect(db.config.defaultGstPercent, originalGst);

        ctrl.dispose();
        ctrl2.dispose();
        await db.close();
      } finally {
        for (var i = 0; i < 5; i++) {
          try {
            if (await tempDir.exists()) {
              await tempDir.delete(recursive: true);
            }
            break;
          } on PathAccessException {
            await Future<void>.delayed(const Duration(milliseconds: 80));
          }
        }
      }
    });
  });
}
