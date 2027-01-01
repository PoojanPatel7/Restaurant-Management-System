import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/features/accounts/accounts.dart';
import 'package:plategrid_local/features/splash/splash.dart';

void main() {
  late Directory tempDir;
  late JsonDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dawatos_splash_');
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

  testWidgets(
    'DawatosMobileSplashScreen renders 01 Signature Cloche Reveal, tagline, and loader cleanly across Android viewports and light/dark themes',
    (tester) async {
      const viewports = <Size>[
        Size(320, 568), // Compact Android phone
        Size(390, 844), // Standard Android phone
        Size(844, 390), // Landscape phone
        Size(800, 1280), // Android tablet
      ];

      for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
        for (final size in viewports) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            MaterialApp(
              theme: PlateGridTheme.light(),
              darkTheme: PlateGridTheme.dark(),
              themeMode: mode,
              home: const DawatosMobileSplashScreen(),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.bySemanticsLabel('Dawatos'), findsOneWidget);
          expect(
            find.text('Smart Restaurant. Seamless Orders.'),
            findsOneWidget,
          );
          expect(
            find.text('Preparing smart dining workspace'),
            findsOneWidget,
          );
          expect(find.byType(CustomPaint), findsWidgets);
        }
      }

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    },
  );

  testWidgets(
    'DawatosMobileSplashScreen animates 01 Signature Cloche Reveal choreography cleanly when animateInTests is enabled',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: PlateGridTheme.light(),
          home: const DawatosMobileSplashScreen(animateInTests: true),
        ),
      );

      // Early beat: intro pulse ring + cloche stroke draw
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);

      // Mid beat: fork, speed lines, steam wisps & staggered letters
      await tester.pump(const Duration(milliseconds: 1300));
      expect(tester.takeException(), isNull);

      // Final beat: sparkle 'o' + tagline hairline rules settled
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Dawatos'), findsOneWidget);
      expect(find.text('Smart Restaurant. Seamless Orders.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DawatosMobileSplashScreen settles immediately when reduced motion is enabled',
    (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            theme: PlateGridTheme.light(),
            home: const DawatosMobileSplashScreen(),
          ),
        ),
      );
      await tester.pump();

      expect(find.bySemanticsLabel('Dawatos'), findsOneWidget);
      expect(find.text('Smart Restaurant. Seamless Orders.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DawatosBootstrapApp shows mobile splash immediately then transitions smoothly to PlateGridApp',
    (tester) async {
      final dbCompleter = Completer<JsonDatabase>();

      await tester.pumpWidget(
        DawatosBootstrapApp(
          openDatabase: () => dbCompleter.future,
          minDisplayDuration: const Duration(milliseconds: 300),
          themeMode: ThemeMode.light,
          forceMobileSplash: true,
          showLandingFirst: false,
        ),
      );
      await tester.pump();

      // Frame 1 immediately shows the DAWATOS mobile splash screen while DB opens.
      expect(find.byType(DawatosMobileSplashScreen), findsOneWidget);
      expect(find.text('Smart Restaurant. Seamless Orders.'), findsOneWidget);
      expect(find.byType(LoginScreen), findsNothing);

      // Complete DB open and advance past minimum settle + transition window.
      dbCompleter.complete(db);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(DawatosMobileSplashScreen), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DawatosBootstrapApp surfaces retry recovery when initialization fails',
    (tester) async {
      var attempts = 0;

      await tester.pumpWidget(
        DawatosBootstrapApp(
          openDatabase: () async {
            attempts++;
            if (attempts == 1) {
              throw StateError('Disk unavailable');
            }
            return db;
          },
          minDisplayDuration: Duration.zero,
          themeMode: ThemeMode.dark,
          forceMobileSplash: true,
          showLandingFirst: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DawatosMobileSplashScreen), findsOneWidget);
      expect(
        find.text('Unable to initialize local restaurant data.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
