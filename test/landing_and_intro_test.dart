import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/features/accounts/accounts.dart';
import 'package:plategrid_local/features/landing/landing.dart';
import 'package:plategrid_local/features/splash/splash.dart';
import 'package:visibility_detector/visibility_detector.dart';

// Minimal valid 1x1 emerald PNG encoded as base64 for restaurant logo testing.
const String _sampleLogoBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

void main() {
  setUpAll(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  group('5-Second White-Theme Apple Multi-Scene Intro', () {
    testWidgets(
      'plays all 4 scenes over 5 seconds cleanly on Desktop and 360px Phone, and fires onFinished',
      (tester) async {
        for (final size in const [Size(1440, 900), Size(360, 740)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          var finished = false;
          var skipped = false;

          await tester.pumpWidget(
            MaterialApp(
              theme: LandingTheme.light(),
              home: DawatosAppleIntroScreen(
                key: ValueKey<Size>(size),
                animateInTests: true,
                onFinished: () => finished = true,
                onSkip: () => skipped = true,
              ),
            ),
          );

          // Scene 1: Brand Reveal (0.4s)
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.byKey(const Key('intro_scene_brand')), findsOneWidget);
          expect(find.text('Smart Restaurant. Seamless Orders.'), findsOneWidget);
          expect(finished, isFalse);

          // Scene 2: Order QR scan (1.8s)
          await tester.pump(const Duration(milliseconds: 1400));
          expect(find.byKey(const Key('intro_scene_order')), findsOneWidget);
          expect(finished, isFalse);

          // Scene 3: Cook dark kitchen tile (3.1s)
          await tester.pump(const Duration(milliseconds: 1300));
          expect(find.byKey(const Key('intro_scene_cook')), findsOneWidget);
          expect(finished, isFalse);

          // Scene 4: Bill & Settle (4.3s)
          await tester.pump(const Duration(milliseconds: 1200));
          expect(find.byKey(const Key('intro_scene_bill')), findsOneWidget);
          expect(finished, isFalse);

          // Completion at 5.0s
          await tester.pump(const Duration(milliseconds: 900));
          expect(finished, isTrue);
          expect(skipped, isFalse);
          expect(tester.takeException(), isNull);
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );

    testWidgets('supports Skip button and reduced motion gracefully', (
      tester,
    ) async {
      var skipped = false;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            theme: LandingTheme.light(),
            home: DawatosAppleIntroScreen(onSkip: () => skipped = true),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('intro_skip_btn')), findsOneWidget);
      await tester.tap(find.byKey(const Key('intro_skip_btn')));
      await tester.pump();
      expect(skipped, isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  group('Apple-Style Dawatos Landing Page', () {
    testWidgets(
      'renders all required sections in Light Mode with zero overflow on PC (1440), Tablet (768), and Phone (360)',
      (tester) async {
        for (final size in const [
          Size(1440, 900),
          Size(768, 1024),
          Size(360, 740),
        ]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          var loginTapped = false;
          await tester.pumpWidget(
            MaterialApp(
              theme: PlateGridTheme.dark(), // Even in dark host app, landing stays light-only
              home: DawatosLandingPage(
                onLoginToResto: () => loginTapped = true,
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Exact logo asset used unmodified
          expect(
            find.byWidgetPredicate(
              (w) =>
                  w is Image &&
                  w.image is AssetImage &&
                  (w.image as AssetImage).assetName == kDawatosLandingLogoAsset,
            ),
            findsWidgets,
          );

          // Hero copy & actions
          expect(find.text('Smart Restaurant. Seamless Orders.'), findsOneWidget);
          expect(
            find.text('From table to bill.\nBeautifully simple.'),
            findsOneWidget,
          );
          expect(
            find.text(
              'QR ordering, kitchen display, billing and reports in one app.',
            ),
            findsOneWidget,
          );
          expect(find.byKey(const Key('landing_hero_login_btn')), findsOneWidget);
          expect(find.byKey(const Key('landing_hero_demo_btn')), findsOneWidget);
          expect(find.text('See how it works ›'), findsOneWidget);

          // Three tall tiles + 6s orange flow indicator
          expect(find.byKey(const Key('landing_flow_indicator')), findsWidgets);
          expect(find.byKey(const Key('landing_tile_order')), findsOneWidget);
          expect(find.byKey(const Key('landing_tile_cook')), findsOneWidget);
          expect(find.byKey(const Key('landing_tile_bill')), findsOneWidget);

          // 6 Bento Grid titles
          expect(find.text('Tables and floor plan'), findsOneWidget);
          expect(find.text('Menu'), findsOneWidget);
          expect(find.text('QR studio'), findsOneWidget);
          expect(find.text('Reports'), findsOneWidget);
          expect(find.text('Offline billing'), findsOneWidget);
          expect(find.text('Cloud sync'), findsOneWidget);

          // Scroll Story pinned phone & Dark Green CTA
          expect(find.byKey(const Key('landing_pinned_phone')), findsOneWidget);
          expect(find.byKey(const Key('landing_dark_cta')), findsOneWidget);

          // Tapping "Login to your Resto" invokes navigation callback
          await tester.tap(find.byKey(const Key('landing_hero_login_btn')));
          await tester.pump();
          expect(loginTapped, isTrue);

          // Phone menu opens full-screen navigation overlay cleanly
          if (size.width < 880) {
            await tester.tap(find.byKey(const Key('landing_mobile_menu_btn')));
            await tester.pumpAndSettle();
            expect(
              find.byKey(const Key('landing_mobile_fullscreen_menu')),
              findsOneWidget,
            );
            await tester.tap(find.byKey(const Key('landing_mobile_menu_close')));
            await tester.pumpAndSettle();
          }

          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow or error on landing page at $size',
          );
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );

    testWidgets('shows calm still page when disableAnimations is true and switches scroll story steps', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) {
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: const DawatosLandingPage(),
        ),
      );
      await tester.pump();

      expect(find.byKey(const ValueKey('phone_screen_order')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('landing_story_step_1')));
      await tester.tap(find.byKey(const Key('landing_story_step_1')));
      await tester.pump(const Duration(milliseconds: 650));
      expect(find.byKey(const ValueKey('phone_screen_kitchen')), findsOneWidget);

      await tester.tap(find.byKey(const Key('landing_story_step_2')));
      await tester.pump(const Duration(milliseconds: 650));
      expect(find.byKey(const ValueKey('phone_screen_bill')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('New-User Flow & Sign-In Upgrades', () {
    late Directory tempDir;
    late JsonDatabase db;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('dawatos_landing_flow_');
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
      'DawatosBootstrapApp runs 5s Apple intro -> Landing Page -> Login to your Resto -> Sign-In screen',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          DawatosBootstrapApp(openDatabase: () async => db),
        );
        await tester.pump();

        // 1. Plays the 5-second white Apple multi-scene intro immediately
        expect(find.byType(DawatosAppleIntroScreen), findsOneWidget);
        expect(find.byType(DawatosLandingPage), findsNothing);

        // Still on intro at 4.5s
        await tester.pump(const Duration(milliseconds: 4500));
        expect(find.byType(DawatosAppleIntroScreen), findsOneWidget);

        // 2. At 5.0s transitions cleanly to the Apple-style Landing Page
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pumpAndSettle();
        expect(find.byType(DawatosLandingPage), findsOneWidget);
        expect(find.byType(LoginScreen), findsNothing);

        // 3. Tapping "Login to your Resto" opens the Sign-In page
        await tester.tap(find.byKey(const Key('landing_hero_login_btn')));
        await tester.pumpAndSettle();
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(
          find.byKey(const Key('login_magnetic_segmented_control')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Sign-In displays custom restaurant logo image when configured and glides magnetic slider between PIN/Password/Owner',
      (tester) async {
        final cfg = db.config;
        await tester.runAsync(
          () => db.saveConfig(
            cfg.copyWith(logoBase64: 'data:image/png;base64,$_sampleLogoBase64'),
          ),
        );
        // Sanity check our sample base64 decodes properly
        expect(base64Decode(_sampleLogoBase64).isNotEmpty, isTrue);

        for (final size in const [Size(1440, 900), Size(390, 844)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            ProviderScope(
              overrides: [jsonDatabaseProvider.overrideWithValue(db)],
              child: MaterialApp(
                theme: PlateGridTheme.light(),
                home: const LoginScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Enlarged Dawatos lockup + custom restaurant logo image displayed
          expect(find.byKey(const Key('login_brand_lockup')), findsOneWidget);
          expect(
            find.byKey(const Key('login_restaurant_logo_image')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('login_magnetic_pill')), findsOneWidget);

          // Magnetic slider glides cleanly PIN -> Password -> Owner -> PIN
          await tester.tap(find.byKey(const Key('login_tab_password')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('login_username_field')), findsOneWidget);

          await tester.tap(find.byKey(const Key('login_tab_owner')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('owner_email_field')),
            findsOneWidget,
          );

          await tester.tap(find.byKey(const Key('login_tab_pin')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('pin_key_1')), findsOneWidget);
          expect(tester.takeException(), isNull);
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );
  });
}
