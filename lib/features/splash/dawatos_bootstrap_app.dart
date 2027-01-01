import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../core/navigation/app_router.dart';
import '../../core/providers/app_providers.dart';
import '../../core/storage/json_database.dart';
import '../../core/theme/plategrid_theme.dart';
import '../landing/landing.dart';
import 'dawatos_mobile_splash_screen.dart';
import 'dawatos_splash_screen.dart';
import 'widgets/dawatos_magnetic_logo.dart';

/// Launches immediately on frame 1 with the **5-second Apple-style White-Theme
/// Multi-Scene Dawatos Intro Animation** ([DawatosAppleIntroScreen]) while
/// opening [JsonDatabase] and precaching brand assets concurrently, then
/// transitions smoothly into the Apple-style **Dawatos Landing Page**
/// (`/landing`), where users can tap **"Login to your Resto"** to enter the
/// Staff Sign-In screen (`/login`).
class DawatosBootstrapApp extends StatefulWidget {
  const DawatosBootstrapApp({
    super.key,
    this.openDatabase,
    this.minDisplayDuration = const Duration(seconds: 5),
    this.themeMode = ThemeMode.light,
    this.forceMobileSplash,
    this.showLandingFirst = true,
    this.appBuilder,
  });

  /// Optional database opener override for testing. Defaults to [JsonDatabase.openDefault].
  final Future<JsonDatabase> Function()? openDatabase;

  /// Total duration of the 5-second multi-scene intro animation. Runs in
  /// parallel with database loading so slow I/O never adds extra wait.
  final Duration minDisplayDuration;

  /// Theme mode used during initial launch before user preferences load.
  /// Defaults to [ThemeMode.light] for the pure white Apple intro stage.
  final ThemeMode themeMode;

  /// Optional override to force legacy [DawatosMobileSplashScreen] (`true`) or
  /// [DawatosSplashScreen] (`false`). When `null` (the default), runs the new
  /// unified 5-second Apple white-theme multi-scene [DawatosAppleIntroScreen].
  final bool? forceMobileSplash;

  /// When `true` (default), boots into the Apple-style Dawatos Landing Page
  /// (`/landing`) after the 5-second intro, with **"Login to your Resto"**
  /// leading straight to `/login`.
  final bool showLandingFirst;

  /// Optional builder for the resolved application widget (used in tests).
  final Widget Function(JsonDatabase db)? appBuilder;

  @override
  State<DawatosBootstrapApp> createState() => _DawatosBootstrapAppState();
}

class _DawatosBootstrapAppState extends State<DawatosBootstrapApp> {
  JsonDatabase? _database;
  String? _errorMessage;
  bool _bootStarted = false;
  Completer<void>? _introGateCompleter;
  Timer? _introTimer;

  bool get _usesAppleIntro => widget.forceMobileSplash == null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_bootStarted) {
      _bootStarted = true;
      unawaited(_bootstrap());
    }
  }

  @override
  void dispose() {
    _introTimer?.cancel();
    if (_introGateCompleter != null && !_introGateCompleter!.isCompleted) {
      _introGateCompleter!.complete();
    }
    super.dispose();
  }

  void _completeIntroGate() {
    _introTimer?.cancel();
    _introTimer = null;
    final completer = _introGateCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  Future<void> _bootstrap() async {
    if (mounted && _errorMessage != null) {
      setState(() => _errorMessage = null);
    }

    final reducedMotion = PgMotion.reduced(context);
    final effectiveMinDuration =
        reducedMotion || widget.minDisplayDuration <= Duration.zero
        ? Duration.zero
        : widget.minDisplayDuration;

    _introTimer?.cancel();
    _introGateCompleter = Completer<void>();
    if (effectiveMinDuration <= Duration.zero) {
      _completeIntroGate();
    } else {
      _introTimer = Timer(effectiveMinDuration, _completeIntroGate);
    }

    try {
      final opener = widget.openDatabase ?? JsonDatabase.openDefault;
      final dbFuture = opener();
      unawaited(_safePrecacheLogo());

      final results = await Future.wait<dynamic>([
        dbFuture,
        _introGateCompleter!.future,
      ]);

      if (!mounted) return;
      final db = results.first as JsonDatabase;
      setState(() {
        _database = db;
        _errorMessage = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Unable to initialize local restaurant data.';
      });
    }
  }

  bool _shouldUseLegacyMobileSplash() {
    if (widget.forceMobileSplash != null) {
      return widget.forceMobileSplash!;
    }
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  Future<void> _safePrecacheLogo() async {
    if (!mounted || PgMotion.isTestEnvironment) return;
    try {
      if (_usesAppleIntro) {
        await precacheImage(
          const AssetImage(kDawatosLandingLogoAsset),
          context,
        );
        return;
      }
      final useMobile = _shouldUseLegacyMobileSplash();
      final assetPath = useMobile
          ? DawatosMobileSplashScreen.logoAssetPath
          : DawatosSplashScreen.logoAssetPath;
      await Future.wait<void>([
        precacheImage(AssetImage(assetPath), context),
        if (!useMobile)
          DawatosLogoSpriteSheet.load().then((_) {}).catchError((_) {}),
      ]);
    } catch (_) {
      // Asset precache is an optimization; never block startup if skipped.
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = _database;
    final transitionDuration = PgMotion.duration(
      context,
      const Duration(milliseconds: 420),
    );

    final Widget activeChild;
    if (db == null) {
      activeChild = MaterialApp(
        key: const ValueKey<String>('dawatos_splash_app'),
        title: 'Dawatos',
        debugShowCheckedModeBanner: false,
        theme: _usesAppleIntro ? LandingTheme.light() : PlateGridTheme.light(),
        darkTheme: _usesAppleIntro
            ? LandingTheme.light()
            : PlateGridTheme.dark(),
        themeMode: _usesAppleIntro ? ThemeMode.light : widget.themeMode,
        home: Builder(
          builder: (context) {
            final retry = _errorMessage != null
                ? () => unawaited(_bootstrap())
                : null;
            if (_usesAppleIntro) {
              return DawatosAppleIntroScreen(
                duration: widget.minDisplayDuration,
                onSkip: _completeIntroGate,
                errorMessage: _errorMessage,
                onRetry: retry,
              );
            }
            if (_shouldUseLegacyMobileSplash()) {
              return DawatosMobileSplashScreen(
                errorMessage: _errorMessage,
                onRetry: retry,
              );
            }
            return DawatosSplashScreen(
              sequenceDuration: widget.minDisplayDuration,
              errorMessage: _errorMessage,
              onRetry: retry,
            );
          },
        ),
      );
    } else {
      final resolvedInitialRoute =
          widget.showLandingFirst ? AppRoutes.landing : AppRoutes.login;
      activeChild = ProviderScope(
        key: const ValueKey<String>('dawatos_main_app'),
        overrides: [
          jsonDatabaseProvider.overrideWithValue(db),
          initialUnauthenticatedRouteProvider.overrideWithValue(
            resolvedInitialRoute,
          ),
        ],
        child: widget.appBuilder?.call(db) ?? const PlateGridApp(),
      );
    }

    return AnimatedSwitcher(
      duration: transitionDuration,
      switchInCurve: PgMotion.emphasizedDecelerate,
      switchOutCurve: PgMotion.emphasizedAccelerate,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: Alignment.center,
          fit: StackFit.expand,
          children: [
            ...previousChildren,
            ...?(currentChild == null ? null : [currentChild]),
          ],
        );
      },
      transitionBuilder: (child, animation) {
        if (transitionDuration == Duration.zero) return child;
        final isSplash =
            child.key == const ValueKey<String>('dawatos_splash_app');
        final scale = isSplash
            ? 1.0 + ((1.0 - animation.value) * 0.02)
            : 0.985 + (animation.value * 0.015);
        return FadeTransition(
          opacity: animation,
          child: Transform.scale(scale: scale, child: child),
        );
      },
      child: activeChild,
    );
  }
}
