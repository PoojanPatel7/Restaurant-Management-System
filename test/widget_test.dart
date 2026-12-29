import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/app.dart';
import 'package:plategrid_local/core/branding/branding.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';

void main() {
  late Directory tempDir;
  late JsonDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('plategrid_widget_');
    db = JsonDatabase(rootDirectory: tempDir);
    await db.init();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('PlateGridApp boots to login screen without internet', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        child: const PlateGridApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(DawatosWordmark), findsWidgets);
    expect(find.text(kDawatosTagline), findsWidgets);
    expect(find.text('Staff Sign In'), findsOneWidget);
    expect(find.text('Sign In with PIN'), findsOneWidget);
  });
}
