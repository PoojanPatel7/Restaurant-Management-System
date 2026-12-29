import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../core/providers/app_providers.dart';
import '../../core/storage/json_database.dart';
import '../../core/theme/plategrid_theme.dart';
import 'dawatos_mobile_splash_screen.dart';
import 'dawatos_splash_screen.dart';
import 'widgets/dawatos_magnetic_logo.dart';

/// Launches immediately on frame 1 with the platform-appropriate DAWATOS splash
/// screen ([DawatosMobileSplashScreen] on mobile/Android or narrow viewports,
/// [DawatosSplashScreen] on wide desktop) while opening [JsonDatabase] and
/// precaching brand assets concurrently, then transitions smoothly into
/// [PlateGridApp] without unnecessary loading delays.
class DawatosBootstrapApp extends StatefulWidget {
  const DawatosBootstrapApp({
    super.key,
    this.openDatabase,
    this.minDisplayDuration = const Duration(seconds: 5),
    this.themeMode = ThemeMode.system,
    this.forceMobileSplash,
    this.appBuilder,
  });

  /// Optional database opener override for testing. Defaults to [JsonDatabase.openDefault].
  final Future<JsonDatabase> Function()? openDatabase;

  /// Minimum time to allow the logo entrance animation to settle when startup I/O
  /// finishes instantaneously. Runs in parallel with database loading (never adds
  /// extra wait on top of slow startup).
  final Duration minDisplayDuration;

  /// Theme mode used during initial splash boot before user preferences load.
  /// Defaults to [ThemeMode.system] to match Android's light/dark launch screen.
  final ThemeMode themeMode;

  /// Optional override to force [DawatosMobileSplashScreen] (`true`) or
  /// [DawatosSplashScreen] (`false`). Defaults to automatic mobile/viewport selection.
  final bool? forceMobileSplash;

  /// Optional builder for the resolved application widget (used in tests).
  final Widget Function(JsonDatabase db)? appBuilder;

  @override
  State<DawatosBootstrapApp> createState() => _DawatosBootstrapAppState();
}

class _DawatosBootstrapAppState extends State<DawatosBootstrapApp> {
  JsonDatabase? _database;
  String? _errorMessage;
  bool _bootStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_bootStarted) {
      _bootStarted = true;
      unawaited(_bootstrap());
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

    try {
      final opener = widget.openDatabase ?? JsonDatabase.openDefault;
      final dbFuture = opener();
      unawaited(_safePrecacheLogo());
      final settleFuture = effectiveMinDuration > Duration.zero
          ? Future<void>.delayed(effectiveMinDuration)
          : Future<void>.value();

      final results = await Future.wait<dynamic>([
        dbFuture,
        settleFuture,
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

  bool _shouldUseMobileSplash() {
    if (widget.forceMobileSplash != null) {
      return widget.forceMobileSplash!;
    }
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  Future<void> _safePrecacheLogo() async {
    if (!mounted || PgMotion.isTestEnvironment) return;
    final useMobile = _shouldUseMobileSplash();
    final assetPath = useMobile
        ? DawatosMobileSplashScreen.logoAssetPath
        : DawatosSplashScreen.logoAssetPath;
    try {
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
        title: 'Dawat OS',
        debugShowCheckedModeBanner: false,
        theme: PlateGridTheme.light(),
        darkTheme: PlateGridTheme.dark(),
        themeMode: widget.themeMode,
        home: Builder(
          builder: (context) {
            final useMobile = _shouldUseMobileSplash();
            final retry = _errorMessage != null
                ? () => unawaited(_bootstrap())
                : null;
            if (useMobile) {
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
      activeChild = ProviderScope(
        key: const ValueKey<String>('dawatos_main_app'),
        overrides: [jsonDatabaseProvider.overrideWithValue(db)],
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
