import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/app.dart';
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
    await db.close();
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

    expect(find.byKey(const Key('login_tab_pin')), findsOneWidget);
    expect(find.byKey(const Key('login_tab_password')), findsOneWidget);
    expect(find.byKey(const Key('login_tab_owner')), findsOneWidget);
    expect(find.byKey(const Key('login_pin_submit_btn')), findsOneWidget);
  });
}
