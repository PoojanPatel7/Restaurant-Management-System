import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/app.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/features/accounts/accounts.dart';
import 'package:plategrid_local/features/splash/splash.dart';

void main() {
  late Directory tempDir;
  late JsonDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dawatos_desktop_splash_');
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
    'DawatosSplashScreen renders minimal logo, animated illustration, and precision loader cleanly across desktop and resized windows',
    (tester) async {
      const viewports = <Size>[
        Size(1920, 1080),
        Size(1440, 900),
        Size(1280, 720),
        Size(1024, 768),
        Size(800, 600),
        Size(640, 480),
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
              home: const DawatosSplashScreen(
                progress: 0.72,
                statusText: 'Preparing your workspace...',
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow or error at $size ($mode)',
          );
          expect(find.text('Preparing your workspace...'), findsOneWidget);
          expect(find.text('72%'), findsOneWidget);
          expect(find.text('Enterprise Restaurant Operations'), findsNothing);
          expect(
            find.byWidgetPredicate(
              (w) =>
                  w is Image &&
                  w.image is AssetImage &&
                  (w.image as AssetImage).assetName ==
                      DawatosSplashScreen.logoAssetPath,
            ),
            findsOneWidget,
          );
          expect(find.byType(ElevatedButton), findsNothing);
          expect(find.byType(TextButton), findsNothing);
          expect(find.byType(OutlinedButton), findsNothing);

          if (size.width >= 900 && size.height >= 540) {
            expect(find.byType(DawatosOperationsIllustration), findsOneWidget);
          }
        }
      }

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    },
  );

  testWidgets(
    'DawatosSplashScreen smoothly animates progress and illustration workflow across 5 seconds',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: PlateGridTheme.light(),
          darkTheme: PlateGridTheme.dark(),
          themeMode: ThemeMode.light,
          home: const DawatosSplashScreen(
            animateTimelineInTests: true,
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Preparing your workspace...'), findsOneWidget);
      expect(find.text('100%'), findsNothing);

      await tester.pump(const Duration(milliseconds: 2200));
      expect(find.text('100%'), findsNothing);

      await tester.pump(const Duration(milliseconds: 2500));
      expect(find.text('100%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DawatosSplashScreen respects system light/dark brightness and reduced motion',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearPlatformBrightnessTestValue();
      });

      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpWidget(
        MaterialApp(
          theme: PlateGridTheme.light(),
          darkTheme: PlateGridTheme.dark(),
          themeMode: ThemeMode.system,
          builder: (context, child) {
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: const DawatosSplashScreen(),
        ),
      );
      await tester.pump();

      final ctx = tester.element(find.byType(DawatosSplashScreen));
      expect(DawatosSplashColors.of(ctx).isDark, isTrue);
      expect(DawatosSplashColors.of(ctx).primary, const Color(0xFF0071E3));
      expect(find.text('Preparing your workspace...'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DawatosBootstrapApp defaults to 5-second splash duration before transitioning smoothly to PlateGridApp',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      expect(
        const DawatosBootstrapApp().minDisplayDuration,
        const Duration(seconds: 5),
      );

      await tester.pumpWidget(
        DawatosBootstrapApp(
          openDatabase: () async => db,
          themeMode: ThemeMode.light,
          forceMobileSplash: false,
        ),
      );
      await tester.pump();

      expect(find.byType(DawatosSplashScreen), findsOneWidget);
      expect(find.byType(DawatosOperationsIllustration), findsOneWidget);
      expect(find.byType(LoginScreen), findsNothing);

      // Still showing splash at 4.5s
      await tester.pump(const Duration(milliseconds: 4500));
      expect(find.byType(DawatosSplashScreen), findsOneWidget);
      expect(find.byType(LoginScreen), findsNothing);

      // Completes 5s window and cross-fades cleanly into workspace
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(DawatosSplashScreen), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DawatosBootstrapApp surfaces desktop retry recovery when initialization fails',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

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
          forceMobileSplash: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DawatosSplashScreen), findsOneWidget);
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

  testWidgets(
    'DawatosSplashGate transitions smoothly into PlateGridApp after 5 seconds when enabled',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
          child: const PlateGridApp(
            idleLockTimeout: Duration.zero,
            showSplash: true,
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(DawatosSplashScreen), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();

      expect(find.byType(DawatosSplashScreen), findsNothing);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
