import 'package:flutter/widgets.dart';
import 'package:google_fonts/google_fonts.dart';

import 'features/splash/splash.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Zero-internet guarantee: never fetch font files from fonts.googleapis.com.
  GoogleFonts.config.allowRuntimeFetching = false;

  runApp(const DawatosBootstrapApp());
}
