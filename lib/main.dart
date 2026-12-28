import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app.dart';
import 'core/providers/app_providers.dart';
import 'core/storage/json_database.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Edge-to-edge canvas: the header-less mobile/tablet shell draws behind the
  // status bar and gesture area (Apple-style full-bleed layout).
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));

  // Zero-internet guarantee: never fetch font files from fonts.googleapis.com.
  GoogleFonts.config.allowRuntimeFetching = false;

  final db = await JsonDatabase.openDefault();

  runApp(
    ProviderScope(
      overrides: [jsonDatabaseProvider.overrideWithValue(db)],
      child: const PlateGridApp(),
    ),
  );
}
