import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import 'core/navigation/app_router.dart';
import 'core/providers/app_providers.dart';
import 'core/theme/plategrid_theme.dart';
import 'core/widgets/widgets.dart';
import 'features/cloud_sync/cloud_sync.dart';
import 'features/splash/splash.dart';

/// Root MaterialApp wired to PlateGrid themes, encrypted SQLite outbox sync,
/// cloud WSS client, pointer+keyboard inactivity auto-lock, and `go_router`.
class PlateGridApp extends ConsumerStatefulWidget {
  const PlateGridApp({
    super.key,
    this.idleLockTimeout = const Duration(minutes: 15),
    this.showSplash = false,
  });

  /// Inactivity timeout after which an authenticated session auto-locks.
  /// Pass `Duration.zero` to disable automatic inactivity locking.
  final Duration idleLockTimeout;

  /// Controls whether [DawatosSplashGate] wraps the router workspace.
  final bool showSplash;

  @override
  ConsumerState<PlateGridApp> createState() => _PlateGridAppState();
}

class _PlateGridAppState extends ConsumerState<PlateGridApp> {
  Timer? _idleTimer;

  bool _handleIdleKeyEvent(KeyEvent event) {
    if (!mounted) return false;
    final state = ref.read(appDataProvider);
    if (state.isAuthenticated) {
      _resetIdleTimer(true);
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    GoogleFonts.config.allowRuntimeFetching = false;
    HardwareKeyboard.instance.addHandler(_handleIdleKeyEvent);
    // Initialize the CloudSyncService singleton so pairing, outbox counts,
    // and WSS/logout hooks are bound immediately on boot.
    ref.read(cloudSyncServiceProvider);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleIdleKeyEvent);
    _idleTimer?.cancel();
    _idleTimer = null;
    super.dispose();
  }

  void _resetIdleTimer(bool isAuthenticated) {
    _idleTimer?.cancel();
    _idleTimer = null;
    if (!isAuthenticated || widget.idleLockTimeout <= Duration.zero) {
      return;
    }
    _idleTimer = Timer(widget.idleLockTimeout, () {
      if (!mounted) return;
      final state = ref.read(appDataProvider);
      if (state.isAuthenticated) {
        unawaited(
          ref.read(appDataProvider.notifier).lockSession(reason: 'idle_timeout'),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(themeModeProvider);
    final isAuthenticated = ref.watch(
      appDataProvider.select((s) => s.isAuthenticated),
    );

    ref.listen<bool>(
      appDataProvider.select((s) => s.isAuthenticated),
      (prev, next) => _resetIdleTimer(next),
    );
    if (isAuthenticated && _idleTimer == null) {
      _resetIdleTimer(true);
    } else if (!isAuthenticated && _idleTimer != null) {
      _resetIdleTimer(false);
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        if (isAuthenticated) _resetIdleTimer(true);
      },
      child: PgThemeRevealHost(
        child: MaterialApp.router(
          title: 'Dawat OS',
          debugShowCheckedModeBanner: false,
          theme: PlateGridTheme.light(),
          darkTheme: PlateGridTheme.dark(),
          themeMode: themeMode,
          themeAnimationDuration: Duration.zero,
          routerConfig: router,
          builder: (context, child) {
            return DawatosSplashGate(
              enabled: widget.showSplash,
              child: PgToastScope(
                child: child ?? const SizedBox.shrink(),
              ),
            );
          },
        ),
      ),
    );
  }
}
