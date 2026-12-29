import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import 'core/branding/branding.dart';
import 'core/navigation/app_router.dart';
import 'core/providers/app_providers.dart';
import 'core/theme/plategrid_theme.dart';
import 'core/widgets/widgets.dart';
import 'features/customer_qr/customer_qr.dart';
import 'features/lan_server/lan_server.dart';

/// Root MaterialApp wired to PlateGrid themes, offline QR web bundle,
/// LAN Host/Client sync bridge, inactivity auto-lock, and `go_router`.
class PlateGridApp extends ConsumerStatefulWidget {
  const PlateGridApp({
    super.key,
    this.idleLockTimeout = const Duration(minutes: 15),
    this.showIntro = true,
  });

  /// Plays the white-theme Dawatos landing intro on cold start.
  final bool showIntro;

  /// Inactivity timeout after which an authenticated session auto-locks.
  /// Pass `Duration.zero` to disable automatic inactivity locking.
  final Duration idleLockTimeout;

  @override
  ConsumerState<PlateGridApp> createState() => _PlateGridAppState();
}

class _PlateGridAppState extends ConsumerState<PlateGridApp> {
  Timer? _idleTimer;

  @override
  void initState() {
    super.initState();
    GoogleFonts.config.allowRuntimeFetching = false;
    // Register the offline Customer QR Ordering Web App so GET /order/<tableId>
    // and GET /order/assets/qr.js work immediately when the LAN server starts.
    CustomerWebAppBundle.register(ref.read(customerWebAppRegistryProvider));
    // Bind the default LAN sync delegate so Host/Client sync is always initialized.
    final repo = ref.read(appDataProvider.notifier);
    repo.registerLanSyncDelegate(ref.read(lanHostServerProvider));
    repo.registerLogoutHook(() => ref.read(lanClientServiceProvider).logout());
  }

  @override
  void dispose() {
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
          title: 'Dawatos',
          debugShowCheckedModeBanner: false,
          theme: PlateGridTheme.light(),
          darkTheme: PlateGridTheme.dark(),
          themeMode: themeMode,
          themeAnimationDuration: Duration.zero,
          routerConfig: router,
          builder: (context, child) {
            return DawatosIntroGate(
              enabled: widget.showIntro,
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
