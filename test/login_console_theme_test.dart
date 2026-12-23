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
    tempDir = await Directory.systemTemp.createTemp('plategrid_login_console_');
    db = JsonDatabase(rootDirectory: tempDir);
    await db.init();
  });

  tearDown(() async {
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
    ValueChanged<UserAccount>? onLoginSuccess,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        child: Consumer(
          builder: (context, ref, _) {
            final mode = ref.watch(themeModeProvider);
            return MaterialApp(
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
    'LoginScreen split console renders with zero overflow across 1440x900, 1024x768, and 390x844',
    (tester) async {
      for (final size in const [
        Size(1440, 900),
        Size(1024, 768),
        Size(390, 844),
      ]) {
        await pumpLoginHarness(tester, size: size);

        expect(find.text('Staff Sign In'), findsOneWidget);
        expect(find.text('Quick PIN'), findsOneWidget);
        expect(find.text('Password'), findsOneWidget);
        expect(find.byKey(const Key('login_pin_submit_btn')), findsOneWidget);
        expect(find.byKey(const Key('login_theme_toggle_btn')), findsOneWidget);
        if (size.width >= 960) {
          expect(find.text('Terminal & LAN Status'), findsOneWidget);
          expect(find.textContaining('Tables Live'), findsOneWidget);
          expect(find.textContaining('Open KOTs'), findsOneWidget);
        }
      }
    },
  );

  testWidgets(
    'LoginScreen handles profile selection, keypad + keyboard PIN entry, wrong-PIN error, and does not hijack Password or modal TextFields',
    (tester) async {
      UserAccount? signedInUser;
      await pumpLoginHarness(
        tester,
        size: const Size(1440, 900),
        onLoginSuccess: (u) => signedInUser = u,
      );

      // Select Owner Admin staff card
      await tester.tap(find.text('Owner Admin'));
      await tester.pumpAndSettle();
      expect(find.text('Unlock Terminal · Owner'), findsOneWidget);

      // Enter wrong 4-digit PIN via hardware keyboard digits + backspace
      await tester.sendKeyEvent(LogicalKeyboardKey.digit9);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit8);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit7);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit6);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await flushRealIo(tester);
      expect(
        find.text('Invalid credentials or account unavailable.'),
        findsOneWidget,
      );
      expect(signedInUser, isNull);

      // Switch to Password tab & confirm digits enter the username TextField cleanly
      await tester.tap(find.byKey(const Key('login_tab_password')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('login_username_field')),
        'admin99',
      );
      await tester.pumpAndSettle();
      expect(find.text('admin99'), findsOneWidget);

      // Switch back to Quick PIN and verify modal ConnectHostDialog TextField is not hijacked
      await tester.tap(find.byKey(const Key('login_tab_pin')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('login_connect_host_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Connect to Counter Host'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('connect_host_ip_field')),
        '192.168.1.50',
      );
      await tester.pumpAndSettle();
      expect(find.text('192.168.1.50'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Enter valid admin PIN (1234) via hardware keyboard and unlock
      for (final key in const [
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit2,
        LogicalKeyboardKey.digit3,
        LogicalKeyboardKey.digit4,
      ]) {
        await tester.sendKeyEvent(key);
      }
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await flushRealIo(tester);
      expect(signedInUser?.username, 'admin');
    },
  );

  testWidgets(
    'White and Dark theme toggle updates LoginScreen, AdaptiveShell, FloorPlan, and KDS screens live',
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

      // Initial theme is Dark
      var loginContext = tester.element(find.byType(LoginScreen));
      expect(loginContext.pgTokens.isDark, isTrue);

      // Toggle to White (Light) theme on LoginScreen
      await tester.tap(find.byKey(const Key('login_theme_toggle_btn')));
      await tester.pumpAndSettle();
      loginContext = tester.element(find.byType(LoginScreen));
      expect(loginContext.pgTokens.isDark, isFalse);
      expect(Theme.of(loginContext).brightness, Brightness.light);

      // Sign in as Admin (1234)
      for (final d in const ['1', '2', '3', '4']) {
        await tester.tap(find.byKey(Key('pin_key_$d')));
      }
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('login_pin_submit_btn')));
      await flushRealIo(tester);

      // Authenticated shell stays in Light theme
      final shellCtx = tester.element(find.byType(AdaptiveShell));
      expect(shellCtx.pgTokens.isDark, isFalse);
      expect(find.byKey(const Key('shell_theme_toggle_btn')), findsOneWidget);

      // Navigate to Tables (Floor Plan) and confirm White theme renders cleanly
      await tester.tap(find.text('Tables').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Navigate to Kitchen KDS and verify it follows White theme (no hardcoded dark override)
      await tester.tap(find.text('Kitchen KDS').first);
      await tester.pumpAndSettle();
      final kdsCtx = tester.element(find.byType(KdsScreen));
      expect(kdsCtx.pgTokens.isDark, isFalse);
      expect(Theme.of(kdsCtx).brightness, Brightness.light);

      // Advance past auto-dismiss window of the welcome toast so it doesn't cover top-right shell actions
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      // Toggle back to Dark theme from shell top bar
      await tester.tap(find.byKey(const Key('shell_theme_toggle_btn')));
      await tester.pumpAndSettle();
      final kdsDarkCtx = tester.element(find.byType(KdsScreen));
      expect(kdsDarkCtx.pgTokens.isDark, isTrue);
      expect(Theme.of(kdsDarkCtx).brightness, Brightness.dark);
      expect(tester.takeException(), isNull);
    },
  );
}
