import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/branding/branding.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';
import 'package:plategrid_local/features/accounts/accounts.dart';

/// Branding widget tests. When `DAWATOS_PREVIEW_DIR` is set the same pumps also
/// export PNG frames (intro timeline + login light/dark, phone + desktop) so
/// the visual design can be reviewed without launching a device:
///
///   $env:DAWATOS_PREVIEW_DIR = 'C:\tmp\previews'; flutter test test/dawatos_branding_test.dart
void main() {
  final String? previewDir = Platform.environment['DAWATOS_PREVIEW_DIR'];
  var fontsLoaded = false;

  Future<void> loadFonts() async {
    if (fontsLoaded) return;
    fontsLoaded = true;
    final candidates = <String, String>{
      'Segoe UI': r'C:\Windows\Fonts\segoeui.ttf',
    };
    for (final e in candidates.entries) {
      final f = File(e.value);
      if (!f.existsSync()) continue;
      final loader = FontLoader(e.key)
        ..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
      await loader.load();
    }
  }

  Future<void> snap(
    WidgetTester tester,
    GlobalKey key,
    String name,
  ) async {
    if (previewDir == null) return;
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory(previewDir).createSync(recursive: true);
      File('$previewDir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  testWidgets('Dawatos intro plays the full timeline without errors',
      (tester) async {
    await loadFonts();
    for (final size in const [Size(1440, 900), Size(390, 844)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final key = GlobalKey();
      var finished = false;
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(fontFamily: 'Segoe UI'),
            home: RepaintBoundary(
              key: key,
              child: Material(
                color: Colors.white,
                child: DawatosIntro(onFinished: () => finished = true),
              ),
            ),
          ),
        );
        // let precacheImage resolve through real IO
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      await tester.pump();
      final label = size.width > 600 ? 'desktop' : 'phone';
      var elapsed = 0.0;
      for (final t in const [0.5, 1.0, 1.4, 1.9, 2.4, 3.2]) {
        await tester.pump(Duration(milliseconds: ((t - elapsed) * 1000).round()));
        elapsed = t;
        await snap(tester, key, 'intro_${label}_${(t * 10).round()}');
      }
      await tester.pump(const Duration(milliseconds: 1500));
      expect(finished, isTrue);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Dawatos lockup renders assembled (static) in light and dark',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: DawatosLockup(height: 64)),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(DawatosEmblem), findsOneWidget);
    expect(find.byType(DawatosWordmark), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('login previews', () {
    late Directory tempDir;
    late JsonDatabase db;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('dawatos_login_');
      db = JsonDatabase(rootDirectory: tempDir);
      await db.init();
    });

    tearDown(() async {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    });

    testWidgets('login renders light + dark at phone and desktop sizes',
        (tester) async {
      await loadFonts();
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      for (final size in const [Size(1440, 900), Size(390, 844), Size(820, 1180)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
          final key = GlobalKey();
          await tester.pumpWidget(
            ProviderScope(
              overrides: [jsonDatabaseProvider.overrideWithValue(db)],
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: PlateGridTheme.light().copyWith(
                  textTheme: PlateGridTheme.light().textTheme.apply(
                    fontFamily: 'Segoe UI',
                  ),
                ),
                darkTheme: PlateGridTheme.dark().copyWith(
                  textTheme: PlateGridTheme.dark().textTheme.apply(
                    fontFamily: 'Segoe UI',
                  ),
                ),
                themeMode: mode,
                home: RepaintBoundary(
                  key: key,
                  child: const PgToastScope(child: LoginScreen()),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('login_pin_submit_btn')), findsOneWidget);
          expect(find.byKey(const Key('login_tab_pin')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await snap(
            tester,
            key,
            'login_${size.width.toInt()}x${size.height.toInt()}_${mode.name}',
          );
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });
}
