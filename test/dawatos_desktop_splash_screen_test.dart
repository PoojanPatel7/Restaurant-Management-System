import 'dart:io';

import 'package:flutter/foundation.dart';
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

  test(
    'DawatosAnimation14 computes exact Magnetic Snap-Together kinematics, spring overshoot, and idle steam/sparkle loops',
    () {
      const renderedW = 520.0;

      // Before 0.20s delay: cloche starts hidden at (-70, -55) tilted -18 deg.
      final clocheInitial = DawatosAnimation14.evaluate(
        DawatosLogoPieceId.cloche,
        tSec: 0.10,
        renderedWidth: renderedW,
      );
      expect(clocheInitial.opacity, 0.0);
      expect(clocheInitial.offset, const Offset(-70, -55));
      expect(clocheInitial.angleRadians, closeTo(-18 * 3.14159265 / 180, 1e-4));

      // Odd vs even wordmark letters fly in from opposing vertical directions.
      final dInitial = DawatosAnimation14.evaluate(
        DawatosLogoPieceId.charD,
        tSec: 0.20,
        renderedWidth: renderedW,
      );
      final a1Initial = DawatosAnimation14.evaluate(
        DawatosLogoPieceId.charA1,
        tSec: 0.20,
        renderedWidth: renderedW,
      );
      expect(dInitial.offset, const Offset(45, -50));
      expect(a1Initial.offset, const Offset(55, 50));

      // Magnetic spring curve (cubic-bezier(0.34, 1.45, 0.64, 1)) overshoots past zero mid-snap.
      final clocheOvershoot = DawatosAnimation14.evaluate(
        DawatosLogoPieceId.cloche,
        tSec: 0.82,
        renderedWidth: renderedW,
      );
      expect(clocheOvershoot.opacity, 1.0);
      expect(clocheOvershoot.offset.dx, greaterThan(0.0));
      expect(clocheOvershoot.offset.dy, greaterThan(0.0));

      // Once snap finishes (t >= 1.70s), all non-idle parts lock cleanly at origin.
      final taglineSettled = DawatosAnimation14.evaluate(
        DawatosLogoPieceId.tagline,
        tSec: 1.75,
        renderedWidth: renderedW,
      );
      expect(taglineSettled.opacity, 1.0);
      expect(taglineSettled.offset, Offset.zero);
      expect(taglineSettled.angleRadians, 0.0);

      // Living idle steam float & sparkle shimmer run cleanly after 1.60s.
      final steamPeak = DawatosAnimation14.evaluate(
        DawatosLogoPieceId.steam1,
        tSec: 1.60 + 1.40, // Half-cycle peak of 2.8s idleSteamFloat
        renderedWidth: renderedW,
      );
      expect(steamPeak.offset.dy, closeTo(-3.5, 0.05));
      expect(steamPeak.scale, closeTo(1.04, 0.005));
      expect(steamPeak.opacity, closeTo(0.82, 0.01));

      final sparklePeak = DawatosAnimation14.evaluate(
        DawatosLogoPieceId.oSparkle,
        tSec: 1.60 + 1.25, // Half-cycle peak of 2.5s idleSparkleShimmer
        renderedWidth: renderedW,
      );
      expect(sparklePeak.scale, closeTo(1.14, 0.005));
      expect(sparklePeak.angleRadians, closeTo(12 * 3.14159265 / 180, 1e-4));
      expect(sparklePeak.opacity, closeTo(0.88, 0.01));
    },
  );

  testWidgets(
    'DawatosLogoSpriteSheet segments all 16 pieces from the official desktop logo asset',
    (tester) async {
      final sheet = await tester.runAsync(() => DawatosLogoSpriteSheet.load());
      expect(sheet, isNotNull);
      expect(sheet!.sprites.length, DawatosLogoPieceId.values.length);
      for (final id in DawatosLogoPieceId.values) {
        final sprite = sheet.sprites[id];
        expect(sprite, isNotNull, reason: 'Missing sprite for $id');
        expect(sprite!.image.width, greaterThan(0));
        expect(sprite.image.height, greaterThan(0));
      }
    },
  );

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
    'DawatosSplashScreen plays Animation 14 Magnetic Snap-Together and loader across 5 seconds',
    (tester) async {
      await tester.runAsync(() => DawatosLogoSpriteSheet.load());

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

      // Mid magnetic snap-in (~0.7s)
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byType(DawatosMagneticLogo), findsOneWidget);
      expect(find.text('Preparing your workspace...'), findsOneWidget);
      expect(find.text('100%'), findsNothing);

      // Idle steam/sparkle phase (~2.6s)
      await tester.pump(const Duration(milliseconds: 1900));
      expect(find.text('100%'), findsNothing);

      // Completion at 5s
      await tester.pump(const Duration(milliseconds: 2600));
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
    'DawatosBootstrapApp defaults to 5-second desktop splash even on resized windows before transitioning to PlateGridApp',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      try {
        expect(
          const DawatosBootstrapApp().minDisplayDuration,
          const Duration(seconds: 5),
        );

        await tester.pumpWidget(
          DawatosBootstrapApp(
            openDatabase: () async => db,
            themeMode: ThemeMode.light,
            forceMobileSplash: false,
            showLandingFirst: false,
          ),
        );
        await tester.pump();

        expect(find.byType(DawatosSplashScreen), findsOneWidget);
        expect(find.byType(DawatosMobileSplashScreen), findsNothing);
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
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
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
          showLandingFirst: false,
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
