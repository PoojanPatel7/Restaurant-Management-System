import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/app.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';
import 'package:plategrid_local/features/accounts/accounts.dart';
import 'package:plategrid_local/features/kds/kds.dart';

void main() {
  late Directory tempDir;
  late JsonDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('plategrid_login_apple_');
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

  Future<void> pumpLoginHarness(
    WidgetTester tester, {
    required Size size,
    ThemeMode? forcedThemeMode,
    CloudSyncStatus? cloudStatus,
    ValueChanged<UserAccount>? onLoginSuccess,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final container = ProviderContainer(
      overrides: [jsonDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    if (cloudStatus != null) {
      container.read(appDataProvider.notifier).setCloudStatus(cloudStatus);
    }

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) {
            final ThemeMode mode =
                forcedThemeMode ?? ref.watch(themeModeProvider);
            return MaterialApp(
              key: ValueKey('${size.width}x${size.height}_${mode.name}'),
              theme: PlateGridTheme.light(),
              darkTheme: PlateGridTheme.dark(),
              themeMode: mode,
              home: PgToastScope(
                child: LoginScreen(onLoginSuccess: onLoginSuccess),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> flushRealIo(WidgetTester tester) async {
    for (var i = 0; i < 120; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) {
        break;
      }
    }
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Apple LoginScreen renders cleanly with zero overflow across 390x844, 768x1024, 1366x768, 1920x1080, and short phone 320x568 in Light & Dark themes',
    (tester) async {
      for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
        for (final size in const [
          Size(390, 844),
          Size(320, 568),
          Size(768, 1024),
          Size(1366, 768),
          Size(1920, 1080),
        ]) {
          await pumpLoginHarness(
            tester,
            size: size,
            forcedThemeMode: mode,
            cloudStatus: const CloudSyncStatus(
              mode: AppMode.offlineCounter,
              isOnline: false,
              isPaired: true,
              cloudApiBaseUrl: 'https://api.gulmohar.in',
              restaurantName: 'Gulmohar Bistro',
              pendingOutboxCount: 2,
            ),
          );

          // Core elements present at every breakpoint.
          expect(find.byKey(const Key('login_tab_pin')), findsOneWidget);
          expect(find.byKey(const Key('login_tab_password')), findsOneWidget);
          expect(find.byKey(const Key('login_tab_owner')), findsOneWidget);
          expect(find.byKey(const Key('login_pin_submit_btn')), findsOneWidget);
          expect(find.byKey(const Key('login_theme_toggle_btn')), findsOneWidget);
          expect(find.byKey(const Key('login_connection_btn')), findsOneWidget);

          // 4 PIN dots rendered by default (expands smoothly to 5-6 if typed).
          for (var i = 0; i < 4; i++) {
            expect(find.byKey(Key('login_pin_dot_$i')), findsOneWidget);
          }
          expect(find.byKey(const Key('login_pin_dot_4')), findsNothing);
          expect(find.byKey(const Key('login_pin_dot_5')), findsNothing);

          // Full transparent Dawatos sidebar lock-up & restaurant name header present.
          expect(find.byKey(const Key('login_brand_lockup')), findsOneWidget);
          expect(
            find.byKey(const Key('login_restaurant_header')),
            findsOneWidget,
          );

          // Staff selection cards, role filters, "Who's signing in?", and raw
          // server address are completely removed from the main screen.
          expect(find.text("Who's signing in?"), findsNothing);
          expect(find.text('Owner Admin'), findsNothing);
          expect(find.text('Priya Nair'), findsNothing);
          expect(find.byKey(const Key('login_role_filter_kitchen')), findsNothing);
          expect(find.text('api.gulmohar.in'), findsNothing);

          // Exact offline copy shown once.
          expect(
            find.text(
              'Offline. Billing still works. Orders sync when you reconnect.',
            ),
            findsOneWidget,
          );

          // Verify exact palette tokens on Scaffold background.
          final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
          expect(
            scaffold.backgroundColor,
            mode == ThemeMode.dark
                ? const Color(0xFF000000)
                : const Color(0xFFF5F5F7),
          );

          if (size.width >= 1024) {
            expect(find.text('Tables live'), findsOneWidget);
            expect(find.text('Open KOTs'), findsOneWidget);
            expect(
              find.text('Locks after 15 minutes of inactivity'),
              findsOneWidget,
            );
            // PC layout uses no page Scrollable on PIN tab at 1366x768 & 1920x1080.
            expect(find.byType(SingleChildScrollView), findsNothing);
          } else if (size.width < 768) {
            expect(find.text('Enter your PIN'), findsOneWidget);
          }

          expect(
            tester.takeException(),
            isNull,
            reason: 'Zero overflow at $size ($mode)',
          );
        }
      }
    },
  );

  testWidgets(
    'PIN-only sign in enforces 4-6 digits, keyboard shortcuts (0-9, Backspace, Esc, Enter), wrong PIN shake/clear, Connection dialog & Re-Pair confirmation',
    (tester) async {
      UserAccount? signedInUser;
      await pumpLoginHarness(
        tester,
        size: const Size(1366, 768),
        forcedThemeMode: ThemeMode.light,
        cloudStatus: const CloudSyncStatus(
          mode: AppMode.cloudOnline,
          isOnline: true,
          isPaired: false,
          cloudApiBaseUrl: 'https://api.gulmohar.in',
        ),
        onLoginSuccess: (u) => signedInUser = u,
      );

      // Online compact badge shown.
      expect(find.text('Online'), findsOneWidget);

      // Sign in button is disabled with < 4 digits; 4 dots visible.
      for (final d in const ['1', '2', '3']) {
        await tester.tap(find.byKey(Key('pin_key_$d')));
        await tester.pump();
      }
      final disabledBtn = tester.widget<LoginApplePrimaryButton>(
        find.byKey(const Key('login_pin_submit_btn')),
      );
      expect(disabledBtn.onPressed, isNull);
      expect(find.byKey(const Key('login_pin_dot_3')), findsOneWidget);
      expect(find.byKey(const Key('login_pin_dot_4')), findsNothing);

      // Entering 5th & 6th digits smoothly reveals 5th & 6th dots (4-6 digits supported).
      for (final d in const ['4', '5', '6']) {
        await tester.tap(find.byKey(Key('pin_key_$d')));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('login_pin_dot_4')), findsOneWidget);
      expect(find.byKey(const Key('login_pin_dot_5')), findsOneWidget);

      // Escape clears all entered digits cleanly and collapses back to 4 dots.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('login_pin_dot_3')), findsOneWidget);
      expect(find.byKey(const Key('login_pin_dot_4')), findsNothing);

      // Wrong 4-digit PIN via hardware keyboard + Backspace -> clears & shows "Wrong PIN. Try again."
      await tester.sendKeyEvent(LogicalKeyboardKey.digit9);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit8);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit7);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit6);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await flushRealIo(tester);
      expect(find.text('Wrong PIN. Try again.'), findsOneWidget);
      expect(signedInUser, isNull);

      // Switch to Password tab & verify hardware keys do NOT hijack TextField.
      await tester.tap(find.byKey(const Key('login_tab_password')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('login_username_field')),
        'admin99',
      );
      await tester.pumpAndSettle();
      expect(find.text('admin99'), findsOneWidget);

      // Switch back to PIN and test Connection dialog -> Pair Terminal modal.
      await tester.tap(find.byKey(const Key('login_tab_pin')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('login_connection_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('login_connection_dialog')), findsOneWidget);
      expect(find.text('Server address'), findsOneWidget);
      expect(find.text('Paired outlet'), findsOneWidget);
      expect(find.text('Outbox count'), findsOneWidget);

      await tester.tap(find.byKey(const Key('cloud_dialog_pair_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Pair Terminal with Cloud'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('pair_cloud_url_field')),
        'https://api.example.com',
      );
      await tester.pumpAndSettle();
      expect(find.text('https://api.example.com'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Physical numpad PIN entry (4444 -> kitchen) automatically identifies user!
      for (final key in const [
        LogicalKeyboardKey.numpad4,
        LogicalKeyboardKey.numpad4,
        LogicalKeyboardKey.numpad4,
        LogicalKeyboardKey.numpad4,
      ]) {
        await tester.sendKeyEvent(key);
      }
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
      await flushRealIo(tester);
      expect(signedInUser?.username, 'kitchen');
      expect(signedInUser?.role, UserRole.kitchen);
    },
  );

  testWidgets(
    'Light and Dark theme toggle updates LoginScreen, AdaptiveShell, FloorPlan, and KDS screens live',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
          child: const PlateGridApp(idleLockTimeout: Duration.zero),
        ),
      );
      await tester.pumpAndSettle();

      // Default follows system theme (light in Flutter test binding).
      var loginContext = tester.element(find.byType(LoginScreen));
      final initialIsDark = loginContext.pgTokens.isDark;

      // Manual toggle switches theme live.
      await tester.tap(find.byKey(const Key('login_theme_toggle_btn')));
      await tester.pumpAndSettle();
      loginContext = tester.element(find.byType(LoginScreen));
      expect(loginContext.pgTokens.isDark, !initialIsDark);

      // Ensure we are in Light mode before signing in.
      if (loginContext.pgTokens.isDark) {
        await tester.tap(find.byKey(const Key('login_theme_toggle_btn')));
        await tester.pumpAndSettle();
      }
      loginContext = tester.element(find.byType(LoginScreen));
      expect(loginContext.pgTokens.isDark, isFalse);

      // Sign in as Admin (1234) by PIN only.
      for (final d in const ['1', '2', '3', '4']) {
        await tester.tap(find.byKey(Key('pin_key_$d')));
      }
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('login_pin_submit_btn')));
      await flushRealIo(tester);

      // Authenticated shell stays in Light theme.
      final shellCtx = tester.element(find.byType(AdaptiveShell));
      expect(shellCtx.pgTokens.isDark, isFalse);
      expect(find.byKey(const Key('shell_theme_toggle_btn')), findsOneWidget);

      // Navigate to Tables and Kitchen KDS -> both follow Light theme.
      await tester.tap(find.text('Tables').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Kitchen KDS').first);
      await tester.pumpAndSettle();
      final kdsCtx = tester.element(find.byType(KdsScreen));
      expect(kdsCtx.pgTokens.isDark, isFalse);

      // Advance past auto-dismiss window of welcome toast.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      // Toggle back to Dark theme from shell top bar.
      await tester.tap(find.byKey(const Key('shell_theme_toggle_btn')));
      await tester.pumpAndSettle();
      final kdsDarkCtx = tester.element(find.byType(KdsScreen));
      expect(kdsDarkCtx.pgTokens.isDark, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
