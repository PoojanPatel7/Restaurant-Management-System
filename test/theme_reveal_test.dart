import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';

Future<ui.Image> _createDummyImage({int width = 8, int height = 8}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF0A120E),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  return image;
}

class _StatefulRevealProbe extends StatefulWidget {
  const _StatefulRevealProbe({
    required this.onToggle,
    required this.controller,
  });

  final void Function(BuildContext btnCtx) onToggle;
  final TextEditingController controller;

  @override
  State<_StatefulRevealProbe> createState() => _StatefulRevealProbeState();
}

class _StatefulRevealProbeState extends State<_StatefulRevealProbe> {
  int _counter = 0;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Scaffold(
      backgroundColor: tokens.canvas,
      body: Stack(
        children: [
          Positioned(
            top: 16,
            left: 16,
            child: Builder(
              builder: (btnCtx) => ElevatedButton(
                key: const Key('probe_theme_btn'),
                onPressed: () => widget.onToggle(btnCtx),
                child: Text(tokens.isDark ? 'To Light' : 'To Dark'),
              ),
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Count: $_counter', key: const Key('probe_counter_txt')),
                ElevatedButton(
                  key: const Key('probe_inc_btn'),
                  onPressed: () => setState(() => _counter++),
                  child: const Text('Increment'),
                ),
                SizedBox(
                  width: 240,
                  child: TextField(
                    key: const Key('probe_text_field'),
                    controller: widget.controller,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

void main() {
  group('computeMaxRevealRadius geometry helper', () {
    test('computes diagonal distance from top-left to bottom-right', () {
      const origin = Offset.zero;
      const viewport = Size(1200, 800);
      expect(
        computeMaxRevealRadius(origin, viewport),
        closeTo(math.sqrt(1200 * 1200 + 800 * 800), 1e-6),
      );
    });

    test('computes farthest corner distance for center and arbitrary origins', () {
      expect(
        computeMaxRevealRadius(const Offset(600, 400), const Size(1200, 800)),
        closeTo(math.sqrt(600 * 600 + 400 * 400), 1e-6),
      );
      expect(
        computeMaxRevealRadius(const Offset(1200, 0), const Size(1200, 800)),
        closeTo(math.sqrt(1200 * 1200 + 800 * 800), 1e-6),
      );
      expect(
        computeMaxRevealRadius(const Offset(100, 50), const Size(1000, 600)),
        closeTo(math.sqrt(900 * 900 + 550 * 550), 1e-6),
      );
      expect(
        computeMaxRevealRadius(const Offset(-20, 10), const Size(100, 100)),
        closeTo(150.0, 1e-6),
      );
    });

    test('handles zero and non-finite inputs safely', () {
      expect(computeMaxRevealRadius(Offset.zero, Size.zero), 0.0);
      expect(
        computeMaxRevealRadius(const Offset(double.nan, 0), const Size(100, 100)),
        0.0,
      );
      expect(
        computeMaxRevealRadius(Offset.zero, const Size(double.infinity, 100)),
        0.0,
      );
    });
    test('enforces strict Agave Teal & Antique Brass palette and modern withValues API', () {
      expect(PgThemeRevealPalette.agaveLight, const Color(0xFF008771));
      expect(PgThemeRevealPalette.agaveDark, const Color(0xFF00D6B4));
      expect(PgThemeRevealPalette.brassLight, const Color(0xFFB68524));
      expect(PgThemeRevealPalette.brassDark, const Color(0xFFDCA52E));
      expect(
        PgThemeRevealPalette.iconColorFor(isDark: true),
        const Color(0xFFDCA52E),
      );
      expect(
        PgThemeRevealPalette.iconColorFor(isDark: false),
        const Color(0xFF008771),
      );

      final revealSrc = File('lib/core/widgets/pg_theme_reveal.dart').readAsStringSync();
      final toggleSrc = File('lib/core/widgets/pg_theme_toggle_button.dart').readAsStringSync();
      expect(revealSrc, isNot(contains('.withOpacity(')));
      expect(toggleSrc, isNot(contains('.withOpacity(')));
      // Release-safety regression guard: debugNeedsPaint throws
      // LateInitializationError in AOT release builds unless gated by kDebugMode.
      expect(
        revealSrc,
        contains('if (kDebugMode) {'),
        reason: 'debugNeedsPaint must be gated behind compile-time kDebugMode',
      );
    });
  });

  group('PgThemeRevealClipper & buildLiquidWavePath', () {
    test('builds organic non-circular liquid wavefront mid-flood and covers viewport at 1.0', () {
      const origin = Offset(200, 150);
      final midPath = buildLiquidWavePath(
        origin: origin,
        baseRadius: 100,
        progress: 0.45,
        maxRadius: 300,
        waveSeed: 1,
      );
      // Sample around radius 100: organic lobes must push some angles out and pull others in.
      bool hasOutsideAt102 = false;
      bool hasInsideAt102 = false;
      for (int i = 0; i < 24; i++) {
        final theta = (i / 24) * 2 * math.pi;
        final pt = Offset(
          origin.dx + 102 * math.cos(theta),
          origin.dy + 102 * math.sin(theta),
        );
        if (midPath.contains(pt)) {
          hasInsideAt102 = true;
        } else {
          hasOutsideAt102 = true;
        }
      }
      expect(hasInsideAt102, isTrue);
      expect(hasOutsideAt102, isTrue);

      final endPath = buildLiquidWavePath(
        origin: Offset.zero,
        baseRadius: 520,
        progress: 1.0,
        maxRadius: 520,
      );
      expect(endPath.contains(const Offset(400, 300)), isTrue);
    });

    test('punches out expanding liquid wave with PathFillType.evenOdd', () {
      const clipper = PgThemeRevealClipper(
        origin: Offset(200, 150),
        radius: 100,
        progress: 0.5,
        maxRadius: 300,
      );
      final path = clipper.getClip(const Size(400, 300));
      expect(path.fillType, PathFillType.evenOdd);
      // Inside wave -> punched out (transparent hole revealing live new theme).
      expect(path.contains(const Offset(200, 150)), isFalse);
      // Far outside wave -> kept (old theme snapshot remains visible).
      expect(path.contains(const Offset(10, 10)), isTrue);

      const zeroClipper = PgThemeRevealClipper(
        origin: Offset(200, 150),
        radius: 0,
      );
      expect(
        zeroClipper.getClip(const Size(400, 300)).contains(const Offset(200, 150)),
        isTrue,
      );

      expect(
        clipper.shouldReclip(
          const PgThemeRevealClipper(
            origin: Offset(200, 150),
            radius: 100,
            progress: 0.5,
            maxRadius: 300,
          ),
        ),
        isFalse,
      );
      expect(
        clipper.shouldReclip(
          const PgThemeRevealClipper(
            origin: Offset(200, 150),
            radius: 120,
            progress: 0.5,
            maxRadius: 300,
          ),
        ),
        isTrue,
      );
    });
  });

  group('PgThemeRevealHost', () {
    testWidgets(
      'animates circular reveal from button origin, preserves state, locks double-clicks, and disposes snapshot',
      (tester) async {
        tester.view.physicalSize = const Size(1000, 700);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final modeNotifier = ValueNotifier<ThemeMode>(ThemeMode.dark);
        addTearDown(modeNotifier.dispose);
        final textCtrl = TextEditingController();
        addTearDown(textCtrl.dispose);

        final capturedImages = <ui.Image>[];
        var switchCalls = 0;

        await tester.pumpWidget(
          ValueListenableBuilder<ThemeMode>(
            valueListenable: modeNotifier,
            builder: (context, mode, _) {
              return PgThemeRevealHost(
                enableInTests: true,
                duration: const Duration(milliseconds: 400),
                snapshotCapture: (_, _) async {
                  final img = await _createDummyImage();
                  capturedImages.add(img);
                  return img;
                },
                child: MaterialApp(
                  theme: PlateGridTheme.light(),
                  darkTheme: PlateGridTheme.dark(),
                  themeMode: mode,
                  themeAnimationDuration: Duration.zero,
                  home: _StatefulRevealProbe(
                    controller: textCtrl,
                    onToggle: (btnCtx) {
                      PgThemeReveal.trigger(
                        btnCtx,
                        onSwitchTheme: () {
                          switchCalls++;
                          modeNotifier.value =
                              modeNotifier.value == ThemeMode.dark
                                  ? ThemeMode.light
                                  : ThemeMode.dark;
                        },
                      );
                    },
                  ),
                ),
              );
            },
          ),
        );
        await tester.pumpAndSettle();

        // Populate local stateful counter & TextField before theme transition.
        await tester.tap(find.byKey(const Key('probe_inc_btn')));
        await tester.tap(find.byKey(const Key('probe_inc_btn')));
        await tester.enterText(
          find.byKey(const Key('probe_text_field')),
          'Table 4 Espresso',
        );
        await tester.pumpAndSettle();
        expect(find.text('Count: 2'), findsOneWidget);

        final btnFinder = find.byKey(const Key('probe_theme_btn'));
        final expectedOrigin = tester.getCenter(btnFinder);

        await tester.tap(btnFinder);
        // Let async snapshotFuture resolve and animation start.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(switchCalls, 1);
        expect(modeNotifier.value, ThemeMode.light);
        expect(capturedImages, hasLength(1));

        final hostCtx = tester.element(find.byType(MaterialApp));
        expect(PgThemeReveal.of(hostCtx).isTransitioning, isTrue);

        // Verify ClipPath + HaloPainter overlay active mid-flight with matching origin.
        final clipFinder = find.byWidgetPredicate(
          (w) => w is ClipPath && w.clipper is PgThemeRevealClipper,
        );
        expect(clipFinder, findsOneWidget);
        final clipper =
            tester.widget<ClipPath>(clipFinder).clipper! as PgThemeRevealClipper;
        expect(clipper.origin.dx, closeTo(expectedOrigin.dx, 0.5));
        expect(clipper.origin.dy, closeTo(expectedOrigin.dy, 0.5));
        expect(clipper.radius, greaterThan(0));

        expect(
          find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is PgThemeRevealHaloPainter,
          ),
          findsOneWidget,
        );

        // State inside live tree is 100% preserved mid-transition.
        expect(find.text('Count: 2'), findsOneWidget);
        expect(textCtrl.text, 'Table 4 Espresso');

        // Anti-double-click lock: second tap while transitioning is ignored.
        await tester.tap(btnFinder);
        await tester.pump(const Duration(milliseconds: 50));
        expect(switchCalls, 1);

        // Complete animation + post-frame snapshot disposal.
        await tester.pumpAndSettle();
        expect(PgThemeReveal.of(hostCtx).isTransitioning, isFalse);
        expect(clipFinder, findsNothing);
        expect(capturedImages.single.debugDisposed, isTrue);

        // State remains preserved after completion, and consecutive toggles
        // (2nd, 3rd, 4th) must all animate mid-flight and dispose snapshots.
        expect(find.text('Count: 2'), findsOneWidget);
        expect(textCtrl.text, 'Table 4 Espresso');

        for (int round = 2; round <= 4; round++) {
          final expectedMode =
              round.isEven ? ThemeMode.dark : ThemeMode.light;
          await tester.tap(btnFinder);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));

          expect(switchCalls, round);
          expect(modeNotifier.value, expectedMode);
          expect(capturedImages, hasLength(round));
          expect(
            PgThemeReveal.of(hostCtx).isTransitioning,
            isTrue,
            reason: 'Reveal round $round must actively animate mid-flight',
          );
          expect(
            clipFinder,
            findsOneWidget,
            reason: 'Reveal round $round must render liquid ClipPath overlay',
          );
          expect(
            find.byWidgetPredicate(
              (w) => w is CustomPaint && w.painter is PgThemeRevealHaloPainter,
            ),
            findsOneWidget,
          );

          await tester.pumpAndSettle();
          expect(PgThemeReveal.of(hostCtx).isTransitioning, isFalse);
          expect(clipFinder, findsNothing);
          expect(capturedImages[round - 1].debugDisposed, isTrue);
        }
      },
    );

    testWidgets(
      'disposes snapshot safely when unmounted mid-transition',
      (tester) async {
        final modeNotifier = ValueNotifier<ThemeMode>(ThemeMode.dark);
        addTearDown(modeNotifier.dispose);
        final textCtrl = TextEditingController();
        addTearDown(textCtrl.dispose);

        ui.Image? captured;

        await tester.pumpWidget(
          ValueListenableBuilder<ThemeMode>(
            valueListenable: modeNotifier,
            builder: (context, mode, _) => PgThemeRevealHost(
              enableInTests: true,
              duration: const Duration(milliseconds: 500),
              snapshotCapture: (_, _) async {
                captured = await _createDummyImage();
                return captured;
              },
              child: MaterialApp(
                theme: PlateGridTheme.light(),
                darkTheme: PlateGridTheme.dark(),
                themeMode: mode,
                themeAnimationDuration: Duration.zero,
                home: _StatefulRevealProbe(
                  controller: textCtrl,
                  onToggle: (btnCtx) => PgThemeReveal.trigger(
                    btnCtx,
                    onSwitchTheme: () {
                      modeNotifier.value = ThemeMode.light;
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('probe_theme_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(captured, isNotNull);
        expect(captured!.debugDisposed, isFalse);

        // Unmount host mid-animation.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        expect(captured!.debugDisposed, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'falls back immediately when disableAnimations is true or snapshot capture fails/returns null',
      (tester) async {
        final modeNotifier = ValueNotifier<ThemeMode>(ThemeMode.dark);
        addTearDown(modeNotifier.dispose);
        final textCtrl = TextEditingController();
        addTearDown(textCtrl.dispose);
        var captureCalls = 0;

        // Case 1: MediaQuery.disableAnimations = true
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: ValueListenableBuilder<ThemeMode>(
              valueListenable: modeNotifier,
              builder: (context, mode, _) => PgThemeRevealHost(
                enableInTests: true,
                snapshotCapture: (_, _) async {
                  captureCalls++;
                  return _createDummyImage();
                },
                child: MaterialApp(
                  theme: PlateGridTheme.light(),
                  darkTheme: PlateGridTheme.dark(),
                  themeMode: mode,
                  themeAnimationDuration: Duration.zero,
                  home: _StatefulRevealProbe(
                    controller: textCtrl,
                    onToggle: (btnCtx) => PgThemeReveal.trigger(
                      btnCtx,
                      onSwitchTheme: () {
                        modeNotifier.value =
                            modeNotifier.value == ThemeMode.dark
                                ? ThemeMode.light
                                : ThemeMode.dark;
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('probe_theme_btn')));
        await tester.pump();
        expect(modeNotifier.value, ThemeMode.light);
        expect(captureCalls, 0);
        expect(tester.takeException(), isNull);

        // Case 2: snapshotCapture returns null
        await tester.pumpWidget(
          ValueListenableBuilder<ThemeMode>(
            valueListenable: modeNotifier,
            builder: (context, mode, _) => PgThemeRevealHost(
              enableInTests: true,
              snapshotCapture: (_, _) async => null,
              child: MaterialApp(
                theme: PlateGridTheme.light(),
                darkTheme: PlateGridTheme.dark(),
                themeMode: mode,
                themeAnimationDuration: Duration.zero,
                home: _StatefulRevealProbe(
                  controller: textCtrl,
                  onToggle: (btnCtx) => PgThemeReveal.trigger(
                    btnCtx,
                    onSwitchTheme: () {
                      modeNotifier.value =
                          modeNotifier.value == ThemeMode.dark
                              ? ThemeMode.light
                              : ThemeMode.dark;
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('probe_theme_btn')));
        await tester.pump();
        expect(modeNotifier.value, ThemeMode.dark);
        expect(tester.takeException(), isNull);

        // Case 3: snapshotCapture throws
        await tester.pumpWidget(
          ValueListenableBuilder<ThemeMode>(
            valueListenable: modeNotifier,
            builder: (context, mode, _) => PgThemeRevealHost(
              enableInTests: true,
              snapshotCapture: (_, _) async => throw StateError('GPU error'),
              child: MaterialApp(
                theme: PlateGridTheme.light(),
                darkTheme: PlateGridTheme.dark(),
                themeMode: mode,
                themeAnimationDuration: Duration.zero,
                home: _StatefulRevealProbe(
                  controller: textCtrl,
                  onToggle: (btnCtx) => PgThemeReveal.trigger(
                    btnCtx,
                    onSwitchTheme: () {
                      modeNotifier.value =
                          modeNotifier.value == ThemeMode.dark
                              ? ThemeMode.light
                              : ThemeMode.dark;
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('probe_theme_btn')));
        await tester.pump();
        expect(modeNotifier.value, ThemeMode.light);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'disposes snapshot and releases lock immediately if onSwitchTheme throws',
      (tester) async {
        ui.Image? captured;
        await tester.pumpWidget(
          PgThemeRevealHost(
            enableInTests: true,
            snapshotCapture: (_, _) async {
              captured = await _createDummyImage();
              return captured;
            },
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              darkTheme: PlateGridTheme.dark(),
              themeMode: ThemeMode.dark,
              home: Scaffold(
                body: Center(
                  child: Builder(
                    builder: (btnCtx) => ElevatedButton(
                      key: const Key('throw_btn'),
                      onPressed: () async {
                        try {
                          await PgThemeReveal.of(btnCtx).revealFromContext(
                            btnCtx,
                            onSwitchTheme: () => throw StateError('boom'),
                          );
                        } on StateError {
                          // Expected in error-path test.
                        }
                      },
                      child: const Text('Throw'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('throw_btn')));
        await tester.pumpAndSettle();

        final hostCtx = tester.element(find.byType(MaterialApp));
        expect(captured, isNotNull);
        expect(captured!.debugDisposed, isTrue);
        expect(PgThemeReveal.of(hostCtx).isTransitioning, isFalse);
      },
    );

    testWidgets(
      'PgThemeToggleButton uses strictly Agave Teal & Antique Brass icons',
      (tester) async {
        var isDark = true;
        await tester.pumpWidget(
          ProviderScope(
            child: StatefulBuilder(
              builder: (context, setState) => PgThemeRevealHost(
                child: MaterialApp(
                  theme: PlateGridTheme.light(),
                  darkTheme: PlateGridTheme.dark(),
                  themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
                  home: Scaffold(
                    body: Center(
                      child: PgThemeToggleButton(
                        compact: false,
                        onToggleOverride: () => setState(() => isDark = !isDark),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final darkIcon = tester.widget<Icon>(find.byType(Icon));
        expect(darkIcon.color, PgThemeRevealPalette.brassDark);

        await tester.tap(find.byType(PgThemeToggleButton));
        await tester.pumpAndSettle();

        final lightIcon = tester.widget<Icon>(find.byType(Icon));
        expect(lightIcon.color, PgThemeRevealPalette.agaveLight);
      },
    );
  });

  group('Hosted Guest Web App View Transitions Circular Reveal', () {
    test('web_guest/ ships local circular reveal and dual-mode tokens with zero external CDNs', () {
      final html = File('web_guest/index.html').readAsStringSync();
      final js = File('web_guest/app.js').readAsStringSync();
      final css = File('web_guest/styles.css').readAsStringSync();

      expect(html, isNot(contains('http://')));
      expect(html, isNot(contains('https://')));
      expect(js, isNot(contains('http://')));
      expect(js, isNot(contains('https://')));
      expect(html, contains('id="themeToggleBtn"'));
      expect(js, contains('pg_customer_theme'));
      expect(js, contains('startViewTransition'));
      expect(js, contains('::view-transition-new(root)'));
      expect(js, contains('circle(0px at '));
      expect(js, contains('#008771'));
      expect(js, contains('#00D6B4'));
      expect(js, contains('#B68524'));
      expect(js, contains('#DCA52E'));
      expect(css, contains('prefers-reduced-motion: reduce'));
      expect(css, contains('--agave-teal: #008771'));
      expect(css, contains('--agave-teal: #00D6B4'));
      expect(css, contains('--antique-brass: #B68524'));
      expect(css, contains('--antique-brass: #DCA52E'));
      expect(css, contains('data-theme="light"'));
      expect(css, contains('#0A84FF'));
      expect(css, contains('#0071E3'));
      expect(css, contains('#FF9F0A'));
    });
  });

  group('Hosted Customer Web Menu Theme Toggle', () {
    test('legacy Firebase customer_web is removed and web_guest defaults to Light/Dark dual-mode with QR', () {
      expect(Directory('customer_web').existsSync(), isFalse);
      final html = File('web_guest/index.html').readAsStringSync();
      final css = File('web_guest/styles.css').readAsStringSync();
      final js = File('web_guest/app.js').readAsStringSync();
      final qrJs = File('web_guest/qr.js').readAsStringSync();

      expect(html, contains('data-theme="light"'));
      expect(html, contains('id="themeToggleBtn"'));
      expect(html, contains('/qr.js'));
      expect(css, contains(':root[data-theme="dark"]'));
      expect(css, contains('#0071E3'));
      expect(css, contains('#0A84FF'));
      expect(js, contains('pg_customer_theme'));
      expect(js, contains('PlateGridQR'));
      expect(qrJs, contains('renderSvg'));
    });
  });
}
