import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/models.dart';
import '../theme/plategrid_theme.dart';
import 'pg_async_action.dart';
import 'pg_badge.dart';
import 'pg_motion_widgets.dart';
import 'pg_theme_reveal.dart';

/// Live Hosted Web Menu sync summary shown in the shell / dashboard when configured.
class LiveWebMenuStatus {
  const LiveWebMenuStatus({
    this.hostedUrl = DefaultCloudMenuConfig.hostedMenuUrl,
    this.liveVersion = 0,
    this.pendingChangesCount = 0,
    this.lastPushedAt,
  });

  final String hostedUrl;
  final int liveVersion;
  final int pendingChangesCount;
  final DateTime? lastPushedAt;

  bool get hasPending => pendingChangesCount > 0;
  bool get isPublished => liveVersion > 0 || lastPushedAt != null;
  bool get isConfigured => hostedUrl.trim().isNotEmpty;

  String get shortHost {
    final uri = Uri.tryParse(hostedUrl);
    if (uri != null && uri.host.isNotEmpty) return uri.host;
    return hostedUrl;
  }

  String get displayHost => shortHost;
}

class _ShortcutHandlerEntry {
  _ShortcutHandlerEntry(this.handler);
  final VoidCallback handler;
}

/// Global LIFO keyboard shortcut dispatch bus for active POS screens.
///
/// Screens and sheets register search (`F4`) and print (`Ctrl+P`) handlers
/// while mounted and invoke the returned disposer in `dispose()`.
abstract final class PlateGridShortcutBus {
  static final List<_ShortcutHandlerEntry> _searchStack = [];
  static final List<_ShortcutHandlerEntry> _printStack = [];

  static VoidCallback registerSearch(VoidCallback handler) {
    final entry = _ShortcutHandlerEntry(handler);
    _searchStack.add(entry);
    return () => _searchStack.remove(entry);
  }

  static VoidCallback registerPrint(VoidCallback handler) {
    final entry = _ShortcutHandlerEntry(handler);
    _printStack.add(entry);
    return () => _printStack.remove(entry);
  }

  static bool triggerSearch() {
    if (_searchStack.isEmpty) return false;
    _searchStack.last.handler();
    return true;
  }

  static bool triggerPrint() {
    if (_printStack.isEmpty) return false;
    _printStack.last.handler();
    return true;
  }
}

bool _matchesShellRoute(String currentRoute, String itemRoute) {
  return currentRoute == itemRoute || currentRoute.startsWith('$itemRoute/');
}

bool _isNavItemActive(
  String currentRoute,
  PgNavItem item,
  List<PgNavItem> allItems,
) {
  if (currentRoute == item.route) return true;
  if (!currentRoute.startsWith('${item.route}/')) return false;
  return !allItems.any(
    (other) =>
        other.route != item.route &&
        other.route.length > item.route.length &&
        _matchesShellRoute(currentRoute, other.route),
  );
}

/// Descriptor for a role-gated navigation item inside [AdaptiveShell].
class PgNavItem {
  const PgNavItem({
    required this.route,
    required this.label,
    required this.icon,
    this.isPrimary = false,
    this.shortcutHint,
    this.canAccess,
    this.badgeCount = 0,
  });

  final String route;
  final String label;
  final IconData icon;
  final bool isPrimary;
  final String? shortcutHint;
  final bool Function(UserAccount user)? canAccess;
  final int badgeCount;

  bool isVisibleTo(UserAccount? user) {
    if (user == null) return false;
    if (canAccess == null) return true;
    return canAccess!(user);
  }
}

/// Persistent Cloud & Outbox health pill displayed inside the shell sidebar / app bar.
class CloudStatusPill extends StatelessWidget {
  const CloudStatusPill({
    super.key,
    required this.status,
    this.onTap,
    this.compact = false,
    this.endpointOverride,
  });

  final CloudSyncStatus status;
  final FutureOr<void> Function()? onTap;
  final bool compact;
  final String? endpointOverride;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final tone = status.isOnline
        ? PgBadgeTone.success
        : (status.isPaired ? PgBadgeTone.warning : PgBadgeTone.danger);

    final color = switch (tone) {
      PgBadgeTone.success => tokens.lanOnlineColor,
      PgBadgeTone.warning => tokens.lanWarningColor,
      PgBadgeTone.danger => tokens.lanOfflineColor,
      _ => tokens.textSecondary,
    };

    final title = switch (status.mode) {
      AppMode.cloudOnline => 'Cloud Live',
      AppMode.offlineCounter =>
        status.pendingOutboxCount > 0
            ? 'Outbox (${status.pendingOutboxCount})'
            : (status.isPaired ? 'Offline Outbox' : 'Local Mode'),
      AppMode.unpaired => 'Unpaired',
    };

    final endpointText = endpointOverride ?? status.displayEndpoint;

    final tooltipText = switch (status.mode) {
      AppMode.cloudOnline =>
        'Cloud Live · $endpointText · ${status.connectedDeviceCount} terminal(s)',
      AppMode.offlineCounter =>
        'Offline Outbox (${status.pendingOutboxCount} queued) · $endpointText',
      AppMode.unpaired => 'Terminal not paired with cloud backend',
    };

    final animDuration = PgMotion.duration(context, PgMotion.fast);

    final content = compact
        ? SizedBox(
            width: AppSpacing.minTouchTarget,
            height: AppSpacing.minTouchTarget,
            child: Center(
              child: AnimatedContainer(
                duration: animDuration,
                curve: PgMotion.standardEasing,
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: tokens.isDark
                      ? tokens.surfaceCard
                      : tokens.surfaceLowest,
                  borderRadius: AppRadius.pillBorder,
                ),
                alignment: Alignment.center,
                child: _LanPulseDot(color: color, active: status.isOnline),
              ),
            ),
          )
        : AnimatedContainer(
            duration: animDuration,
            curve: PgMotion.standardEasing,
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTouchTarget,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm + 2,
            ),
            decoration: BoxDecoration(
              color: tokens.isDark
                  ? tokens.surfaceCard
                  : tokens.surfaceLowest.withValues(alpha: 0.8),
              borderRadius: AppRadius.controlBorder,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _LanPulseDot(color: color, active: status.isOnline),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: AppTextStyles.label.copyWith(color: color),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        endpointText,
                        style: AppTextStyles.monoSmall.copyWith(
                          color: tokens.textSecondary,
                          fontSize: 11,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (status.isPaired &&
                    (status.connectedDeviceCount > 0 ||
                        status.pendingOutboxCount > 0)) ...[
                  const SizedBox(width: AppSpacing.sm),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.16),
                      borderRadius: AppRadius.pillBorder,
                    ),
                    child: Text(
                      status.pendingOutboxCount > 0
                          ? '${status.pendingOutboxCount}'
                          : '${status.connectedDeviceCount}',
                      style: AppTextStyles.monoSmall.copyWith(
                        color: tokens.textPrimary,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );

    final interactive = onTap == null
        ? content
        : PgAsyncInkWell(
            onTap: onTap,
            borderRadius:
                compact ? AppRadius.pillBorder : AppRadius.controlBorder,
            child: content,
          );

    return Tooltip(
      message: tooltipText,
      child: interactive,
    );
  }
}

class _LanPulseDot extends StatefulWidget {
  const _LanPulseDot({required this.color, required this.active});

  final Color color;
  final bool active;

  @override
  State<_LanPulseDot> createState() => _LanPulseDotState();
}

class _LanPulseDotState extends State<_LanPulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _animating = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _LanPulseDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _sync();
  }

  void _sync() {
    final animate = widget.active && PgMotion.shouldAnimateAmbient(context);
    if (animate && !_animating) {
      _animating = true;
      _ctrl.repeat(reverse: true);
    } else if (!animate && _animating) {
      _animating = false;
      _ctrl.stop();
      _ctrl.value = 0.0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final core = AnimatedContainer(
      duration: PgMotion.duration(context, PgMotion.fast),
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        color: widget.color,
        shape: BoxShape.circle,
      ),
    );
    if (!_animating) return core;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, child) {
          final t = _ctrl.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              Transform.scale(
                scale: 1.0 + (t * 0.9),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: widget.color.withValues(alpha: (1.0 - t) * 0.40),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              child!,
            ],
          );
        },
        child: core,
      ),
    );
  }
}

/// Adaptive POS navigation shell with role-filtered destinations and shortcuts.
///
/// - Phone (`< 680px`) & Tablet (`680–1199px`): sleek top bar + TrackEasy-style
///   floating capsule bottom navigation dock with morphing active pills,
///   center Workspace Hub / Quick Fan, and zero sidebar clutter.
/// - PC/Desktop (`>= 1200px`): persistent `248px` Obsidian sidebar (collapsible
///   to `72px` rail) + live LAN pill.
class AdaptiveShell extends StatefulWidget {
  const AdaptiveShell({
    super.key,
    required this.currentRoute,
    required this.navItems,
    required this.currentUser,
    this.cloudStatus = const CloudSyncStatus(),
    this.webMenuStatus = const LiveWebMenuStatus(),
    required this.onNavigate,
    required this.onLogout,
    required this.child,
    this.title,
    this.subtitle,
    this.restaurantName = 'Dawatos',
    this.restaurantLogoBase64,
    this.cloudEndpointOverride,
    this.onCloudPillTap,
    this.onStatusPillTap,
    this.onLockTerminal,
    this.onDirectBillShortcut,
    this.onSearchShortcut,
    this.onPrintShortcut,
    this.onToggleTheme,
    this.themeMode,
    this.onSelectThemeMode,
    this.fullscreenFocusMode = false,
    this.trailingActions = const [],
  });

  final String currentRoute;
  final List<PgNavItem> navItems;
  final UserAccount? currentUser;
  final CloudSyncStatus cloudStatus;
  final LiveWebMenuStatus webMenuStatus;
  final ValueChanged<String> onNavigate;
  final FutureOr<void> Function() onLogout;
  final Widget child;
  final String? title;
  final String? subtitle;
  final String restaurantName;
  final String? restaurantLogoBase64;
  final String? cloudEndpointOverride;
  final FutureOr<void> Function()? onCloudPillTap;
  final FutureOr<void> Function()? onStatusPillTap;
  final FutureOr<void> Function()? onLockTerminal;
  final VoidCallback? onDirectBillShortcut;
  final VoidCallback? onSearchShortcut;
  final VoidCallback? onPrintShortcut;
  final VoidCallback? onToggleTheme;
  final ThemeMode? themeMode;
  final ValueChanged<ThemeMode>? onSelectThemeMode;
  final bool fullscreenFocusMode;
  final List<Widget> trailingActions;

  @override
  State<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends State<AdaptiveShell> {
  bool _desktopCollapsed = false;
  bool _showQuickFan = false;
  bool _hubSheetOpen = false;

  List<PgNavItem> get _visibleItems =>
      widget.navItems.where((i) => i.isVisibleTo(widget.currentUser)).toList();

  @override
  void didUpdateWidget(covariant AdaptiveShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentRoute != widget.currentRoute && _showQuickFan) {
      _showQuickFan = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleItems;
    final activeTitle =
        widget.title ??
        visible
            .where((e) => _isNavItemActive(widget.currentRoute, e, visible))
            .map((e) => e.label)
            .firstOrNull ??
        widget.restaurantName;

    final shortcutMap = <ShortcutActivator, Intent>{
      if (widget.onDirectBillShortcut != null)
        const SingleActivator(LogicalKeyboardKey.f2): const _DirectBillIntent(),
      const SingleActivator(LogicalKeyboardKey.f4): const _SearchIntent(),
      const SingleActivator(LogicalKeyboardKey.keyP, control: true):
          const _PrintIntent(),
      const SingleActivator(LogicalKeyboardKey.keyP, meta: true):
          const _PrintIntent(),
    };

    final actionMap = <Type, Action<Intent>>{
      _DirectBillIntent: CallbackAction<_DirectBillIntent>(
        onInvoke: (_) {
          widget.onDirectBillShortcut?.call();
          return null;
        },
      ),
      _SearchIntent: CallbackAction<_SearchIntent>(
        onInvoke: (_) {
          final custom = widget.onSearchShortcut;
          if (custom != null) {
            custom();
          } else {
            PlateGridShortcutBus.triggerSearch();
          }
          return null;
        },
      ),
      _PrintIntent: CallbackAction<_PrintIntent>(
        onInvoke: (_) {
          final custom = widget.onPrintShortcut;
          if (custom != null) {
            custom();
          } else {
            PlateGridShortcutBus.triggerPrint();
          }
          return null;
        },
      ),
    };

    return Shortcuts(
      shortcuts: shortcutMap,
      child: Actions(
        actions: actionMap,
        child: Focus(
          autofocus: true,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              if (width < 1200) {
                return _buildMobileTabletScaffold(
                  context,
                  visible,
                  activeTitle,
                  isTablet: width >= 680,
                );
              }
              return _buildDesktopScaffold(context, visible, activeTitle);
            },
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopScaffold(
    BuildContext context,
    List<PgNavItem> visible,
    String activeTitle,
  ) {
    final railAnimDuration = PgMotion.duration(context, PgMotion.slow);
    final crossFadeDuration = PgMotion.duration(context, PgMotion.fast);

    return Scaffold(
      body: Row(
        children: [
          if (!widget.fullscreenFocusMode)
            AnimatedContainer(
              duration: railAnimDuration,
              curve: PgMotion.emphasizedDecelerate,
              width: _desktopCollapsed
                  ? AppSpacing.railWidth
                  : AppSpacing.sidebarWidth,
              child: AnimatedSwitcher(
                duration: crossFadeDuration,
                switchInCurve: PgMotion.standardEasing,
                switchOutCurve: PgMotion.standardEasing,
                child: _desktopCollapsed
                    ? _CompactRail(
                        key: const ValueKey('desktop_rail_compact'),
                        currentRoute: widget.currentRoute,
                        items: visible,
                        cloudStatus: widget.cloudStatus,
                        cloudEndpointOverride: widget.cloudEndpointOverride,
                        onNavigate: widget.onNavigate,
                        onLogout: widget.onLogout,
                        onLockTerminal: widget.onLockTerminal,
                        onCloudPillTap: widget.onCloudPillTap,
                        onExpandToggle: () =>
                            setState(() => _desktopCollapsed = false),
                      )
                    : _ObsidianSidebar(
                        key: const ValueKey('desktop_sidebar_expanded'),
                        restaurantName: widget.restaurantName,
                        currentRoute: widget.currentRoute,
                        items: visible,
                        currentUser: widget.currentUser,
                        cloudStatus: widget.cloudStatus,
                        cloudEndpointOverride: widget.cloudEndpointOverride,
                        onNavigate: widget.onNavigate,
                        onLogout: widget.onLogout,
                        onLockTerminal: widget.onLockTerminal,
                        onCloudPillTap: widget.onCloudPillTap,
                        onCollapseToggle: () =>
                            setState(() => _desktopCollapsed = true),
                        themeMode: widget.themeMode,
                        onSelectThemeMode: widget.onSelectThemeMode,
                      ),
              ),
            ),
          Expanded(
            child: Column(
              children: [
                if (!widget.fullscreenFocusMode)
                  _TopBar(
                    title: activeTitle,
                    subtitle: widget.subtitle,
                    showDashboardClock:
                        _matchesShellRoute(widget.currentRoute, '/dashboard'),
                    cloudStatus: widget.cloudStatus,
                    showCompactCloudPill: true,
                    cloudEndpointOverride: widget.cloudEndpointOverride,
                    onCloudPillTap: widget.onCloudPillTap,
                    onToggleTheme: widget.onToggleTheme,
                    trailingActions: widget.trailingActions,
                  ),
                Expanded(
                  child: _ShellRouteSwitcher(
                    currentRoute: widget.currentRoute,
                    child: widget.child,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _shortMobileLabel(PgNavItem item) {
    return switch (item.route) {
      '/dashboard' => 'Home',
      '/tables' => 'Tables',
      '/waiter' => 'Waiter',
      '/waiter/verify' => 'QR',
      '/kds' => 'KDS',
      '/direct-bill' => 'Bill',
      '/bills' => 'Bills',
      '/menu' => 'Menu',
      '/qr-studio' => 'QR Studio',
      '/reports' => 'Reports',
      '/accounts' => 'Staff',
      '/logs' => 'Logs',
      '/lan' => 'LAN',
      _ => item.label,
    };
  }

  List<_PhoneBottomTab> _buildDockTabs(List<PgNavItem> visible) {
    PgNavItem? byRoute(String route) {
      for (final item in visible) {
        if (item.route == route) return item;
      }
      return null;
    }

    final chosen = <PgNavItem>[];
    void tryAdd(PgNavItem? item) {
      if (item == null || chosen.length >= 4) return;
      if (!chosen.any((e) => e.route == item.route)) {
        chosen.add(item);
      }
    }

    final dashboard = byRoute('/dashboard');
    final tables = byRoute('/tables');
    final waiter = byRoute('/waiter');
    final qr = byRoute('/waiter/verify');
    final directBill = byRoute('/direct-bill');
    final bills = byRoute('/bills');
    final kds = byRoute('/kds');

    if (dashboard != null && tables != null && waiter != null) {
      tryAdd(dashboard);
      tryAdd(tables);
      tryAdd(waiter);
      tryAdd(directBill ?? qr ?? bills);
    } else if (tables != null && waiter != null) {
      tryAdd(tables);
      tryAdd(waiter);
      tryAdd(qr);
      tryAdd(bills ?? directBill);
    } else if (dashboard != null && tables != null) {
      tryAdd(dashboard);
      tryAdd(tables);
      tryAdd(directBill);
      tryAdd(bills);
    } else {
      for (final item in visible.where((i) => i.isPrimary)) {
        tryAdd(item);
      }
      for (final item in visible) {
        tryAdd(item);
      }
    }

    // Ensure KDS-only roles still have a primary dock tab if they can't reach others.
    if (chosen.isEmpty && kds != null) {
      tryAdd(kds);
    }

    return [
      for (final item in chosen)
        _PhoneBottomTab(
          label: _shortMobileLabel(item),
          icon: item.icon,
          route: item.route,
          badgeCount: item.badgeCount,
        ),
    ];
  }

  List<_PhoneBottomTab> _buildQuickFanActions(List<PgNavItem> visible) {
    const preferredOrder = <String>[
      '/direct-bill',
      '/waiter/verify',
      '/kds',
      '/menu',
      '/reports',
      '/tables',
    ];
    final picked = <_PhoneBottomTab>[];
    for (final route in preferredOrder) {
      if (picked.length >= 3) break;
      final match = visible.where((i) => i.route == route).firstOrNull;
      if (match != null && !_matchesShellRoute(widget.currentRoute, match.route)) {
        picked.add(
          _PhoneBottomTab(
            label: _shortMobileLabel(match),
            icon: match.icon,
            route: match.route,
            badgeCount: match.badgeCount,
          ),
        );
      }
    }
    if (picked.isEmpty) {
      for (final item in visible.take(3)) {
        picked.add(
          _PhoneBottomTab(
            label: _shortMobileLabel(item),
            icon: item.icon,
            route: item.route,
            badgeCount: item.badgeCount,
          ),
        );
      }
    }
    return picked;
  }

  Future<void> _openWorkspaceHubSheet(
    BuildContext context,
    List<PgNavItem> visible,
  ) async {
    if (_hubSheetOpen) return;
    setState(() {
      _showQuickFan = false;
      _hubSheetOpen = true;
    });
    try {
      await showPgBottomSheet<void>(
        context: context,
        builder: (sheetCtx) => _WorkspaceHubSheet(
          restaurantName: widget.restaurantName,
          currentRoute: widget.currentRoute,
          items: visible,
          currentUser: widget.currentUser,
          cloudStatus: widget.cloudStatus,
          cloudEndpointOverride: widget.cloudEndpointOverride,
          themeMode: widget.themeMode,
          onSelectThemeMode: widget.onSelectThemeMode,
          onToggleTheme: widget.onToggleTheme,
          onNavigate: (route) {
            Navigator.of(sheetCtx).pop();
            widget.onNavigate(route);
          },
          onCloudPillTap: widget.onCloudPillTap == null
              ? null
              : () {
                  Navigator.of(sheetCtx).pop();
                  return widget.onCloudPillTap?.call();
                },
          onLockTerminal: widget.onLockTerminal == null
              ? null
              : () {
                  Navigator.of(sheetCtx).pop();
                  return widget.onLockTerminal?.call();
                },
          onLogout: () {
            Navigator.of(sheetCtx).pop();
            return widget.onLogout();
          },
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _hubSheetOpen = false);
      }
    }
  }

  Widget _buildMobileTabletScaffold(
    BuildContext context,
    List<PgNavItem> visible,
    String activeTitle, {
    required bool isTablet,
  }) {
    final tokens = context.pgTokens;
    final dockTabs = _buildDockTabs(visible);
    final tabRoutesAsNav = [
      for (final tab in dockTabs)
        PgNavItem(route: tab.route, label: tab.label, icon: tab.icon),
    ];
    final isInSecondaryHubRoute =
        visible.any(
          (i) => _isNavItemActive(widget.currentRoute, i, visible),
        ) &&
        !dockTabs.any(
          (t) => _isNavItemActive(
            widget.currentRoute,
            PgNavItem(route: t.route, label: t.label, icon: t.icon),
            tabRoutesAsNav,
          ),
        );
    final quickFanActions = _buildQuickFanActions(visible);

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: widget.fullscreenFocusMode
          ? null
          : _MobileTabletTopBar(
              title: activeTitle,
              subtitle: widget.subtitle,
              isTablet: isTablet,
              showDashboardClock:
                  _matchesShellRoute(widget.currentRoute, '/dashboard'),
              currentUser: widget.currentUser,
              cloudStatus: widget.cloudStatus,
              cloudEndpointOverride: widget.cloudEndpointOverride,
              onCloudPillTap: widget.onCloudPillTap,
              onToggleTheme: widget.onToggleTheme,
              onOpenHub: () => _openWorkspaceHubSheet(context, visible),
              trailingActions: widget.trailingActions,
            ),
      body: Stack(
        children: [
          Positioned.fill(
            child: _ShellRouteSwitcher(
              currentRoute: widget.currentRoute,
              child: widget.child,
            ),
          ),
          if (_showQuickFan && !widget.fullscreenFocusMode)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => setState(() => _showQuickFan = false),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _QuickFanCapsule(
                      actions: quickFanActions,
                      onSelect: (route) {
                        setState(() => _showQuickFan = false);
                        widget.onNavigate(route);
                      },
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: widget.fullscreenFocusMode
          ? null
          : _FloatingMagneticDock(
              key: const ValueKey('shell_phone_bottom_bar'),
              tabs: dockTabs,
              tabRoutesAsNav: tabRoutesAsNav,
              currentRoute: widget.currentRoute,
              isTablet: isTablet,
              isHubHighlighted:
                  _hubSheetOpen || _showQuickFan || isInSecondaryHubRoute,
              isHubActiveRotation: _hubSheetOpen || _showQuickFan,
              onSelectRoute: (route) {
                if (_showQuickFan) {
                  setState(() => _showQuickFan = false);
                }
                widget.onNavigate(route);
              },
              onHubTap: () => _openWorkspaceHubSheet(context, visible),
              onHubLongPress: quickFanActions.isEmpty
                  ? null
                  : () {
                      HapticFeedback.mediumImpact();
                      setState(() => _showQuickFan = !_showQuickFan);
                    },
            ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.cloudStatus,
    required this.showCompactCloudPill,
    this.subtitle,
    this.showDashboardClock = false,
    this.cloudEndpointOverride,
    this.onCloudPillTap,
    this.onToggleTheme,
    this.trailingActions = const [],
  });

  final String title;
  final String? subtitle;
  final bool showDashboardClock;
  final CloudSyncStatus cloudStatus;
  final bool showCompactCloudPill;
  final String? cloudEndpointOverride;
  final FutureOr<void> Function()? onCloudPillTap;
  final VoidCallback? onToggleTheme;
  final List<Widget> trailingActions;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final statusColor = cloudStatus.isOnline
        ? tokens.lanOnlineColor
        : (cloudStatus.isPaired
              ? tokens.lanWarningColor
              : tokens.lanOfflineColor);
    final statusLabel = switch (cloudStatus.mode) {
      AppMode.cloudOnline => 'Cloud Live',
      AppMode.offlineCounter =>
        cloudStatus.pendingOutboxCount > 0
            ? 'Outbox (${cloudStatus.pendingOutboxCount})'
            : (cloudStatus.isPaired ? 'Offline Outbox' : 'Local Mode'),
      AppMode.unpaired => 'Unpaired',
    };

    final hasSubtitle =
        showDashboardClock || (subtitle != null && subtitle!.trim().isNotEmpty);

    return Container(
      constraints: BoxConstraints(minHeight: hasSubtitle ? 64 : 60),
      padding: EdgeInsets.symmetric(
        horizontal: AppSpacing.xl,
        vertical: hasSubtitle ? AppSpacing.sm + 2 : AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: tokens.surfaceLow,
        border: Border(
          bottom: BorderSide(color: tokens.hairlineBorder),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTextStyles.h2.copyWith(color: tokens.textPrimary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (showDashboardClock) ...[
                  const SizedBox(height: 2),
                  const _DashboardClockSubtitle(),
                ] else if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 12,
                      color: tokens.textSecondary,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          ...trailingActions,
          if (onToggleTheme != null) ...[
            const SizedBox(width: AppSpacing.sm),
            Tooltip(
              message: tokens.isDark
                  ? 'Switch to Light Mode'
                  : 'Switch to Dark Mode',
              child: Builder(
                builder: (btnCtx) => PgAsyncInkWell(
                  key: const Key('shell_theme_toggle_btn'),
                  onTap: () => PgThemeReveal.trigger(
                    btnCtx,
                    onSwitchTheme: onToggleTheme!,
                  ),
                  debounceCooldown: Duration.zero,
                  borderRadius: AppRadius.pillBorder,
                  showProgressBar: false,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.isDark
                          ? tokens.surfaceCard
                          : tokens.surfaceLowest,
                      borderRadius: AppRadius.pillBorder,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          tokens.isDark ? LucideIcons.sun : LucideIcons.moon,
                          size: 14,
                          color: tokens.isDark
                              ? tokens.secondary
                              : tokens.primary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          tokens.isDark ? 'Light' : 'Dark',
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
          if (showCompactCloudPill) ...[
            const SizedBox(width: AppSpacing.md),
            Tooltip(
              message: cloudEndpointOverride ?? cloudStatus.displayEndpoint,
              child: PgAsyncInkWell(
                onTap: onCloudPillTap,
                borderRadius: AppRadius.pillBorder,
                showProgressBar: false,
                child: AnimatedContainer(
                  duration: PgMotion.duration(context, PgMotion.fast),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.isDark
                        ? tokens.surfaceCard
                        : tokens.surfaceLowest,
                    borderRadius: AppRadius.pillBorder,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _LanPulseDot(color: statusColor, active: cloudStatus.isOnline),
                      const SizedBox(width: AppSpacing.sm),
                      Text(
                        statusLabel,
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DashboardClockSubtitle extends StatefulWidget {
  const _DashboardClockSubtitle();

  @override
  State<_DashboardClockSubtitle> createState() =>
      _DashboardClockSubtitleState();
}

class _DashboardClockSubtitleState extends State<_DashboardClockSubtitle> {
  static final DateFormat _dateFormat = DateFormat('EEE, MMM d, y');
  static final DateFormat _timeFormat = DateFormat('hh:mm a');

  late DateTime _now;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _now = DateTime.now().toLocal();
    if (!PgMotion.isTestEnvironment) {
      _timer = Timer.periodic(const Duration(seconds: 30), (_) {
        if (!mounted) return;
        final next = DateTime.now().toLocal();
        if (next.minute != _now.minute || next.hour != _now.hour) {
          setState(() => _now = next);
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static String _shiftForHour(int hour) {
    if (hour >= 5 && hour < 12) return 'Breakfast Shift';
    if (hour >= 12 && hour < 16) return 'Lunch Shift';
    if (hour >= 16 && hour < 19) return 'Evening Shift';
    return 'Dinner Shift';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final formatted =
        '${_dateFormat.format(_now)} • ${_timeFormat.format(_now)} • ${_shiftForHour(_now.hour)}';
    return Text(
      formatted,
      style: AppTextStyles.caption.copyWith(
        fontSize: 12,
        color: tokens.textSecondary,
        fontFeatures: AppTextStyles.tabular,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _ObsidianSidebar extends StatelessWidget {
  const _ObsidianSidebar({
    super.key,
    required this.restaurantName,
    required this.currentRoute,
    required this.items,
    required this.currentUser,
    required this.cloudStatus,
    required this.onNavigate,
    required this.onLogout,
    this.cloudEndpointOverride,
    this.onLockTerminal,
    this.onCloudPillTap,
    this.onCollapseToggle,
    this.themeMode,
    this.onSelectThemeMode,
  });

  final String restaurantName;
  final String currentRoute;
  final List<PgNavItem> items;
  final UserAccount? currentUser;
  final CloudSyncStatus cloudStatus;
  final ValueChanged<String> onNavigate;
  final FutureOr<void> Function() onLogout;
  final String? cloudEndpointOverride;
  final FutureOr<void> Function()? onLockTerminal;
  final FutureOr<void> Function()? onCloudPillTap;
  final VoidCallback? onCollapseToggle;
  final ThemeMode? themeMode;
  final ValueChanged<ThemeMode>? onSelectThemeMode;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Material(
      color: tokens.surfaceLow,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: tokens.border)),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.md,
              ),
              child: Row(
                children: [
                  Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: tokens.hairlineBorder),
                    ),
                    alignment: Alignment.center,
                    child: Image.asset(
                      'assets/images/dawatos_desktop_logo.png',
                      height: 28,
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Dawat OS',
                          style: AppTextStyles.h3.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                        Text(
                          restaurantName,
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textSecondary,
                            fontSize: 11,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (onCollapseToggle != null)
                    IconButton(
                      tooltip: 'Collapse rail',
                      constraints: const BoxConstraints(
                        minWidth: AppSpacing.minTouchTarget,
                        minHeight: AppSpacing.minTouchTarget,
                      ),
                      onPressed: onCollapseToggle,
                      icon: Icon(
                        LucideIcons.chevronLeft,
                        size: 18,
                        color: tokens.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
            Divider(color: tokens.hairlineBorder),
            Expanded(
              child: Builder(
                builder: (context) {
                  final sections = _groupSidebarItems(items);
                  return ListView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm + 2,
                    ),
                    children: [
                      for (var sIdx = 0; sIdx < sections.length; sIdx++) ...[
                        if (sIdx > 0) const SizedBox(height: AppSpacing.md),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.md,
                            AppSpacing.xs,
                            AppSpacing.md,
                            AppSpacing.xs + 2,
                          ),
                          child: Text(
                            sections[sIdx].title,
                            style: AppTextStyles.label.copyWith(
                              color: tokens.textMuted,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                        for (final item in sections[sIdx].items)
                          _SidebarTile(
                            item: item,
                            isSelected: _matchesShellRoute(
                              currentRoute,
                              item.route,
                            ),
                            onTap: () => onNavigate(item.route),
                          ),
                      ],
                    ],
                  );
                },
              ),
            ),
            Divider(color: tokens.border),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                children: [
                  CloudStatusPill(
                    status: cloudStatus,
                    endpointOverride: cloudEndpointOverride,
                    onTap: onCloudPillTap,
                  ),
                  if (onSelectThemeMode != null && themeMode != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    _ThemeModeSegmentedPill(
                      key: const Key('shell_theme_mode_selector'),
                      currentMode: themeMode!,
                      onSelect: onSelectThemeMode!,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: tokens.primaryTint,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          _shellUserInitials(currentUser?.displayName),
                          style: AppTextStyles.label.copyWith(
                            color: tokens.primary,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              currentUser?.displayName ?? 'Signed out',
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              currentUser?.role.label ?? '',
                              style: AppTextStyles.label.copyWith(
                                color: tokens.textSecondary,
                                fontSize: 10.5,
                                letterSpacing: 0.2,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      if (onLockTerminal != null)
                        PgAsyncIconButton(
                          tooltip: 'Lock terminal',
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          padding: const EdgeInsets.all(6),
                          onPressed: onLockTerminal,
                          icon: Icon(
                            LucideIcons.lock,
                            size: 16,
                            color: tokens.textSecondary,
                          ),
                        ),
                      PgAsyncIconButton(
                        tooltip: 'Sign out',
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        padding: const EdgeInsets.all(6),
                        onPressed: onLogout,
                        icon: Icon(
                          LucideIcons.logOut,
                          size: 16,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarTile extends StatelessWidget {
  const _SidebarTile({
    required this.item,
    required this.isSelected,
    required this.onTap,
  });

  final PgNavItem item;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final iconColor = isSelected ? tokens.primary : tokens.textSecondary;

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: PgAsyncInkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        showProgressBar: false,
        hoverColor: isSelected
            ? Colors.transparent
            : tokens.surfaceHover.withValues(alpha: 0.55),
        child: AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.fast),
          curve: PgMotion.standardEasing,
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          decoration: BoxDecoration(
            color: isSelected ? tokens.primaryTint : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Icon(item.icon, size: 17, color: iconColor),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: AnimatedDefaultTextStyle(
                  duration: PgMotion.duration(context, PgMotion.fast),
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontSize: 13.5,
                    color: isSelected
                        ? tokens.primary
                        : tokens.textPrimary.withValues(alpha: 0.88),
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  child: Text(item.label),
                ),
              ),
              if (item.badgeCount > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected ? tokens.primary : tokens.danger,
                    borderRadius: AppRadius.pillBorder,
                  ),
                  child: Text(
                    '${item.badgeCount}',
                    style: AppTextStyles.monoSmall.copyWith(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                )
              else if (item.shortcutHint != null)
                Text(
                  item.shortcutHint!,
                  style: AppTextStyles.monoSmall.copyWith(
                    color: tokens.textMuted,
                    fontSize: 10,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactRail extends StatelessWidget {
  const _CompactRail({
    super.key,
    required this.currentRoute,
    required this.items,
    required this.cloudStatus,
    required this.onNavigate,
    required this.onLogout,
    required this.onExpandToggle,
    this.cloudEndpointOverride,
    this.onLockTerminal,
    this.onCloudPillTap,
  });

  final String currentRoute;
  final List<PgNavItem> items;
  final CloudSyncStatus cloudStatus;
  final ValueChanged<String> onNavigate;
  final FutureOr<void> Function() onLogout;
  final VoidCallback onExpandToggle;
  final String? cloudEndpointOverride;
  final FutureOr<void> Function()? onLockTerminal;
  final FutureOr<void> Function()? onCloudPillTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    return Material(
      color: tokens.surfaceLow,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: tokens.hairlineBorder)),
        ),
        child: Column(
          children: [
            const SizedBox(height: AppSpacing.md),
            IconButton(
              tooltip: 'Expand navigation',
              constraints: const BoxConstraints(
                minWidth: AppSpacing.minTouchTarget,
                minHeight: AppSpacing.minTouchTarget,
              ),
              onPressed: onExpandToggle,
              icon: Icon(
                LucideIcons.panelLeftOpen,
                size: 19,
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Divider(color: tokens.hairlineBorder),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                children: [
                  for (final item in items) ...[
                    Builder(
                      builder: (context) {
                        final isSelected = _matchesShellRoute(
                          currentRoute,
                          item.route,
                        );
                        return Tooltip(
                          message: item.badgeCount > 0
                              ? '${item.label} (${item.badgeCount})'
                              : item.label,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                              vertical: 2,
                            ),
                            child: PgAsyncInkWell(
                              onTap: () => onNavigate(item.route),
                              borderRadius: BorderRadius.circular(10),
                              showProgressBar: false,
                              hoverColor: isSelected
                                  ? Colors.transparent
                                  : tokens.surfaceHover.withValues(alpha: 0.55),
                              child: AnimatedContainer(
                                duration: PgMotion.duration(
                                  context,
                                  PgMotion.fast,
                                ),
                                height: 42,
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? tokens.primaryTint
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Center(
                                  child: _NavBadgeIcon(
                                    icon: item.icon,
                                    badgeCount: item.badgeCount,
                                    color: isSelected
                                        ? tokens.primary
                                        : tokens.textSecondary,
                                    selectedOnBrand: isSelected,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
            Divider(color: tokens.border),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
              child: Column(
                children: [
                  CloudStatusPill(
                    status: cloudStatus,
                    compact: true,
                    endpointOverride: cloudEndpointOverride,
                    onTap: onCloudPillTap,
                  ),
                  if (onLockTerminal != null) ...[
                    const SizedBox(height: AppSpacing.xs),
                    PgAsyncIconButton(
                      tooltip: 'Lock terminal',
                      onPressed: onLockTerminal,
                      icon: Icon(
                        LucideIcons.lock,
                        size: 18,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.xs),
                  PgAsyncIconButton(
                    tooltip: 'Sign out',
                    onPressed: onLogout,
                    icon: Icon(
                      LucideIcons.logOut,
                      size: 18,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavBadgeIcon extends StatelessWidget {
  const _NavBadgeIcon({
    required this.icon,
    required this.badgeCount,
    required this.color,
    this.selectedOnBrand = false,
  });

  final IconData icon;
  final int badgeCount;
  final Color color;
  final bool selectedOnBrand;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final baseIcon = Icon(icon, size: 20, color: color);
    if (badgeCount <= 0) return baseIcon;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        baseIcon,
        Positioned(
          right: -10,
          top: -6,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: selectedOnBrand ? tokens.primary : tokens.danger,
              borderRadius: AppRadius.pillBorder,
            ),
            child: Text(
              badgeCount > 99 ? '99+' : '$badgeCount',
              style: AppTextStyles.monoSmall.copyWith(
                color: Colors.white,
                fontSize: 9,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ShellRouteSwitcher extends StatefulWidget {
  const _ShellRouteSwitcher({
    required this.currentRoute,
    required this.child,
  });

  final String currentRoute;
  final Widget child;

  @override
  State<_ShellRouteSwitcher> createState() => _ShellRouteSwitcherState();
}

class _ShellRouteSwitcherState extends State<_ShellRouteSwitcher>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _curved;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: PgMotion.fast,
      value: 1.0,
    );
    _curved = CurvedAnimation(
      parent: _ctrl,
      curve: PgMotion.emphasizedDecelerate,
    );
  }

  @override
  void didUpdateWidget(covariant _ShellRouteSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentRoute != widget.currentRoute) {
      if (PgMotion.reduced(context)) {
        _ctrl.value = 1.0;
      } else {
        _ctrl.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (PgMotion.reduced(context)) {
      return widget.child;
    }

    return AnimatedBuilder(
      animation: _curved,
      builder: (context, child) {
        final t = _curved.value.clamp(0.0, 1.0);
        if (t >= 0.999) return child!;
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 8.0 * (1.0 - t)),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

class _ThemeModeSegmentedPill extends StatelessWidget {
  const _ThemeModeSegmentedPill({
    super.key,
    required this.currentMode,
    required this.onSelect,
  });

  final ThemeMode currentMode;
  final ValueChanged<ThemeMode> onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    const options = <(ThemeMode mode, String label, IconData icon)>[
      (ThemeMode.light, 'Light', LucideIcons.sun),
      (ThemeMode.dark, 'Dark', LucideIcons.moon),
      (ThemeMode.system, 'Auto', LucideIcons.laptop),
    ];

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: tokens.surfaceLowest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          for (final opt in options)
            Expanded(
              child: Builder(
                builder: (segCtx) => PgAsyncInkWell(
                  onTap: () {
                    final targetBrightness = switch (opt.$1) {
                      ThemeMode.dark => Brightness.dark,
                      ThemeMode.light => Brightness.light,
                      ThemeMode.system =>
                        MediaQuery.platformBrightnessOf(segCtx),
                    };
                    if (Theme.of(segCtx).brightness == targetBrightness) {
                      onSelect(opt.$1);
                      return;
                    }
                    PgThemeReveal.trigger(
                      segCtx,
                      targetBrightness: targetBrightness,
                      onSwitchTheme: () => onSelect(opt.$1),
                    );
                  },
                  debounceCooldown: Duration.zero,
                  borderRadius: BorderRadius.circular(8),
                  showProgressBar: false,
                  child: AnimatedContainer(
                    duration: PgMotion.duration(context, PgMotion.fast),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: currentMode == opt.$1
                          ? (tokens.isDark
                                ? tokens.surfaceElevated
                                : tokens.surfaceCard)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: currentMode == opt.$1
                          ? [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: tokens.isDark ? 0.35 : 0.08,
                                ),
                                blurRadius: 4,
                                offset: const Offset(0, 1),
                              ),
                            ]
                          : null,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          opt.$3,
                          size: 11,
                          color: currentMode == opt.$1
                              ? tokens.textPrimary
                              : tokens.textMuted,
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            opt.$2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.label.copyWith(
                              fontSize: 10.5,
                              letterSpacing: 0,
                              color: currentMode == opt.$1
                                  ? tokens.textPrimary
                                  : tokens.textSecondary,
                              fontWeight: currentMode == opt.$1
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SidebarSection {
  const _SidebarSection(this.title, this.items);
  final String title;
  final List<PgNavItem> items;
}

List<_SidebarSection> _groupSidebarItems(List<PgNavItem> items) {
  const opsRoutes = <String>{
    '/dashboard',
    '/tables',
    '/waiter',
    '/kds',
    '/direct-bill',
  };
  const catalogRoutes = <String>{
    '/bills',
    '/menu',
    '/qr-studio',
    '/reports',
  };
  const systemRoutes = <String>{
    '/accounts',
    '/logs',
    '/lan',
  };

  final ops = <PgNavItem>[];
  final catalog = <PgNavItem>[];
  final system = <PgNavItem>[];
  final other = <PgNavItem>[];

  for (final item in items) {
    if (opsRoutes.contains(item.route)) {
      ops.add(item);
    } else if (catalogRoutes.contains(item.route)) {
      catalog.add(item);
    } else if (systemRoutes.contains(item.route)) {
      system.add(item);
    } else {
      other.add(item);
    }
  }

  return [
    if (ops.isNotEmpty) _SidebarSection('OPERATIONS', ops),
    if (catalog.isNotEmpty) _SidebarSection('CATALOG & SALES', catalog),
    if (system.isNotEmpty) _SidebarSection('SYSTEM', system),
    if (other.isNotEmpty) _SidebarSection('MORE', other),
  ];
}

String _shellUserInitials(String? name) {
  if (name == null || name.trim().isEmpty) return '?';
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
  return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
}

class _DirectBillIntent extends Intent {
  const _DirectBillIntent();
}

class _SearchIntent extends Intent {
  const _SearchIntent();
}

class _PrintIntent extends Intent {
  const _PrintIntent();
}

class _PhoneBottomTab {
  const _PhoneBottomTab({
    required this.label,
    required this.icon,
    required this.route,
    this.badgeCount = 0,
  });

  final String label;
  final IconData icon;
  final String route;
  final int badgeCount;
}

class _MobileTabletTopBar extends StatelessWidget
    implements PreferredSizeWidget {
  const _MobileTabletTopBar({
    required this.title,
    required this.isTablet,
    required this.showDashboardClock,
    required this.currentUser,
    required this.cloudStatus,
    required this.onOpenHub,
    this.subtitle,
    this.cloudEndpointOverride,
    this.onCloudPillTap,
    this.onToggleTheme,
    this.trailingActions = const [],
  });

  final String title;
  final String? subtitle;
  final bool isTablet;
  final bool showDashboardClock;
  final UserAccount? currentUser;
  final CloudSyncStatus cloudStatus;
  final String? cloudEndpointOverride;
  final FutureOr<void> Function()? onCloudPillTap;
  final VoidCallback? onToggleTheme;
  final VoidCallback onOpenHub;
  final List<Widget> trailingActions;

  @override
  Size get preferredSize => Size.fromHeight(isTablet ? 60 : 56);

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final hasSubtitle =
        showDashboardClock || (subtitle != null && subtitle!.trim().isNotEmpty);

    return Material(
      color: tokens.surfaceLow,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: tokens.hairlineBorder),
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            height: preferredSize.height,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: isTablet ? AppSpacing.lg : AppSpacing.md,
              ),
              child: Row(
                children: [
                  // Brand squircle badge
                  Container(
                    width: 32,
                    height: 32,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: tokens.hairlineBorder),
                    ),
                    child: Image.asset(
                      'assets/images/dawatos_mobile_logo.png',
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm + 2),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.h3.copyWith(
                            fontSize: isTablet ? 17 : 15.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.textPrimary,
                          ),
                        ),
                        if (hasSubtitle) ...[
                          const SizedBox(height: 1),
                          if (showDashboardClock)
                            const _DashboardClockSubtitle()
                          else
                            Text(
                              subtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 11,
                                color: tokens.textSecondary,
                                fontFeatures: AppTextStyles.tabular,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                  ...trailingActions,
                  if (onToggleTheme != null)
                    Builder(
                      builder: (btnCtx) => PgAsyncIconButton(
                        key: const Key('shell_theme_toggle_btn'),
                        onPressed: () => PgThemeReveal.trigger(
                          btnCtx,
                          onSwitchTheme: onToggleTheme!,
                        ),
                        debounceCooldown: Duration.zero,
                        showSuccessFeedback: false,
                        tooltip: tokens.isDark
                            ? 'Switch to Light Mode'
                            : 'Switch to Dark Mode',
                        icon: Icon(
                          tokens.isDark ? LucideIcons.sun : LucideIcons.moon,
                          size: 18,
                          color: tokens.isDark
                              ? tokens.secondary
                              : tokens.primary,
                        ),
                      ),
                    ),
                  CloudStatusPill(
                    status: cloudStatus,
                    compact: !isTablet,
                    endpointOverride: cloudEndpointOverride,
                    onTap: onCloudPillTap,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Tooltip(
                    message: currentUser != null
                        ? '${currentUser!.displayName} · Workspace Hub'
                        : 'Workspace Hub',
                    child: PgPressable(
                      pressedScale: 0.94,
                      enableHaptics: true,
                      borderRadius: AppRadius.pillBorder,
                      onTap: onOpenHub,
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: tokens.primaryTint,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: tokens.primary.withValues(alpha: 0.25),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          _shellUserInitials(currentUser?.displayName),
                          style: AppTextStyles.label.copyWith(
                            color: tokens.primary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// TrackEasy-inspired Floating Island Capsule HUD Bottom Navigation Dock.
///
/// Splits up to 4 primary role tabs evenly around a Center Workspace Hub
/// (`tap` for full module & account sheet; `long-press` for Quick Fan).
class _FloatingMagneticDock extends StatelessWidget {
  const _FloatingMagneticDock({
    super.key,
    required this.tabs,
    required this.tabRoutesAsNav,
    required this.currentRoute,
    required this.isTablet,
    required this.isHubHighlighted,
    required this.isHubActiveRotation,
    required this.onSelectRoute,
    required this.onHubTap,
    this.onHubLongPress,
  });

  final List<_PhoneBottomTab> tabs;
  final List<PgNavItem> tabRoutesAsNav;
  final String currentRoute;
  final bool isTablet;
  final bool isHubHighlighted;
  final bool isHubActiveRotation;
  final ValueChanged<String> onSelectRoute;
  final VoidCallback onHubTap;
  final VoidCallback? onHubLongPress;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reduced = PgMotion.reduced(context);

    final splitAt = (tabs.length / 2).ceil();
    final leftTabs = tabs.take(splitAt).toList(growable: false);
    final rightTabs = tabs.skip(splitAt).toList(growable: false);

    final capsuleBg = tokens.isDark
        ? tokens.surfaceCard.withValues(alpha: 0.88)
        : tokens.surfaceCard.withValues(alpha: 0.94);
    final capsuleBorder = tokens.isDark
        ? tokens.borderStrong.withValues(alpha: 0.65)
        : tokens.border;

    bool isTabActive(_PhoneBottomTab tab) => _isNavItemActive(
      currentRoute,
      PgNavItem(route: tab.route, label: tab.label, icon: tab.icon),
      tabRoutesAsNav,
    );

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          isTablet ? 24 : 12,
          4,
          isTablet ? 24 : 12,
          isTablet ? 14 : 10,
        ),
        child: Align(
          heightFactor: 1.0,
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: isTablet ? 560 : 480),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: AppRadius.pillBorder,
                boxShadow: tokens.cardShadow(
                  elevated: true,
                  reducedMotion: reduced,
                ),
              ),
              child: ClipRRect(
                borderRadius: AppRadius.pillBorder,
                child: BackdropFilter(
                  filter: reduced
                      ? ImageFilter.blur(sigmaX: 0, sigmaY: 0)
                      : ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                  child: Container(
                    height: 64,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: capsuleBg,
                      borderRadius: AppRadius.pillBorder,
                      border: Border.all(
                        color: capsuleBorder,
                        width: tokens.isDark ? 0.85 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        if (leftTabs.isNotEmpty)
                          Expanded(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                for (final tab in leftTabs)
                                  Flexible(
                                    child: _MagneticTabPill(
                                      tab: tab,
                                      isActive: isTabActive(tab),
                                      onTap: () => onSelectRoute(tab.route),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        _DockCenterHubButton(
                          isHighlighted: isHubHighlighted,
                          isRotated: isHubActiveRotation,
                          onTap: onHubTap,
                          onLongPress: onHubLongPress,
                        ),
                        if (rightTabs.isNotEmpty)
                          Expanded(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                for (final tab in rightTabs)
                                  Flexible(
                                    child: _MagneticTabPill(
                                      tab: tab,
                                      isActive: isTabActive(tab),
                                      onTap: () => onSelectRoute(tab.route),
                                    ),
                                  ),
                              ],
                            ),
                          )
                        else if (leftTabs.length == 1)
                          const Spacer(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Morphing Magnetic Tab Pill modeled after TrackEasy's `MagneticTabPill`.
///
/// Expands smoothly into a tinted capsule showing icon + label when active,
/// while keeping inactive tabs compact with accessible `48x48` touch targets.
class _MagneticTabPill extends StatelessWidget {
  const _MagneticTabPill({
    required this.tab,
    required this.isActive,
    required this.onTap,
  });

  final _PhoneBottomTab tab;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final colors = context.pgColors;
    final reduced = PgMotion.reduced(context);
    final duration = PgMotion.duration(context, PgMotion.fast);

    final activeBg = tokens.primaryTint;
    final activeBorder = tokens.primary.withValues(alpha: 0.28);
    final activeFg = tokens.primary;
    final inactiveFg = colors.onSurfaceVariant;

    return Semantics(
      button: true,
      selected: isActive,
      label: '${tab.label} tab',
      child: PgPressable(
        pressedScale: 0.90,
        enableHaptics: true,
        enableHoverTint: false,
        borderRadius: AppRadius.pillBorder,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppSpacing.minTouchTarget,
            minWidth: AppSpacing.minTouchTarget,
          ),
          child: Center(
            child: AnimatedContainer(
              duration: duration,
              curve: PgMotion.springFastCurve,
              height: 42,
              padding: EdgeInsets.symmetric(horizontal: isActive ? 11 : 10),
              decoration: BoxDecoration(
                color: isActive ? activeBg : Colors.transparent,
                borderRadius: AppRadius.pillBorder,
                border: isActive
                    ? Border.all(color: activeBorder, width: 0.85)
                    : null,
              ),
              child: AnimatedSize(
                duration: duration,
                curve: reduced ? Curves.linear : PgMotion.springFastCurve,
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _NavBadgeIcon(
                      icon: tab.icon,
                      badgeCount: tab.badgeCount,
                      color: isActive ? activeFg : inactiveFg,
                      selectedOnBrand: isActive,
                    ),
                    if (isActive) ...[
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          tab.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: activeFg,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockCenterHubButton extends StatelessWidget {
  const _DockCenterHubButton({
    required this.isHighlighted,
    required this.isRotated,
    required this.onTap,
    this.onLongPress,
  });

  final bool isHighlighted;
  final bool isRotated;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reduced = PgMotion.reduced(context);
    final duration = PgMotion.duration(context, PgMotion.medium);

    return Tooltip(
      message: 'All Modules & Account (hold for Quick Actions)',
      child: Semantics(
        button: true,
        label: 'Workspace Hub, hold for quick actions',
        child: PgPressable(
          key: const ValueKey('shell_dock_hub_btn'),
          pressedScale: 0.88,
          enableHaptics: true,
          enableHoverTint: false,
          borderRadius: AppRadius.pillBorder,
          onTap: onTap,
          onLongPress: onLongPress,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: AppSpacing.minTouchTarget,
              minHeight: AppSpacing.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Center(
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    AnimatedContainer(
                      duration: duration,
                      curve: PgMotion.standardEasing,
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color.lerp(tokens.primary, Colors.white, 0.14)!,
                            tokens.primary,
                            tokens.primaryPressed,
                          ],
                        ),
                        border: isHighlighted
                            ? Border.all(
                                color: tokens.secondary,
                                width: 2.0,
                              )
                            : null,
                        boxShadow: tokens.subtleGlow(
                          tokens.primary,
                          intensity: isHighlighted ? 0.95 : 0.65,
                          reducedMotion: reduced,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: AnimatedRotation(
                        turns: isRotated ? 0.125 : 0.0,
                        duration: duration,
                        curve: reduced
                            ? Curves.linear
                            : PgMotion.springDefaultCurve,
                        child: Icon(
                          LucideIcons.layoutGrid,
                          size: 20,
                          color: tokens.onPrimary,
                        ),
                      ),
                    ),
                    if (isHighlighted && !isRotated)
                      Positioned(
                        top: -1,
                        right: -1,
                        child: Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: tokens.secondary,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: tokens.surfaceCard,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickFanCapsule extends StatelessWidget {
  const _QuickFanCapsule({
    required this.actions,
    required this.onSelect,
  });

  final List<_PhoneBottomTab> actions;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reduced = PgMotion.reduced(context);

    return PgFadeSlideIn(
      duration: PgMotion.fast,
      beginOffset: const Offset(0, 14),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: tokens.surfaceElevated,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: tokens.borderStrong),
          boxShadow: tokens.cardShadow(
            elevated: true,
            reducedMotion: reduced,
          ),
        ),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            for (final action in actions)
              PgPressable(
                pressedScale: 0.95,
                enableHaptics: true,
                borderRadius: BorderRadius.circular(18),
                onTap: () => onSelect(action.route),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 40),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.primaryTint,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: tokens.primary.withValues(alpha: 0.28),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(action.icon, size: 16, color: tokens.primary),
                      const SizedBox(width: 6),
                      Text(
                        action.label,
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _WorkspaceHubSheet extends StatelessWidget {
  const _WorkspaceHubSheet({
    required this.restaurantName,
    required this.currentRoute,
    required this.items,
    required this.currentUser,
    required this.cloudStatus,
    required this.onNavigate,
    required this.onLogout,
    this.cloudEndpointOverride,
    this.themeMode,
    this.onSelectThemeMode,
    this.onToggleTheme,
    this.onCloudPillTap,
    this.onLockTerminal,
  });

  final String restaurantName;
  final String currentRoute;
  final List<PgNavItem> items;
  final UserAccount? currentUser;
  final CloudSyncStatus cloudStatus;
  final String? cloudEndpointOverride;
  final ThemeMode? themeMode;
  final ValueChanged<ThemeMode>? onSelectThemeMode;
  final VoidCallback? onToggleTheme;
  final ValueChanged<String> onNavigate;
  final FutureOr<void> Function()? onCloudPillTap;
  final FutureOr<void> Function()? onLockTerminal;
  final FutureOr<void> Function() onLogout;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final sections = _groupSidebarItems(items);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.84;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm + 2),
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: tokens.borderStrong,
                borderRadius: AppRadius.pillBorder,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: tokens.primaryTint,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    _shellUserInitials(currentUser?.displayName),
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: tokens.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        currentUser?.displayName ?? restaurantName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.h3.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                      Text(
                        currentUser != null
                            ? '${currentUser!.role.label} · $restaurantName'
                            : restaurantName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onLockTerminal != null)
                  PgAsyncIconButton(
                    tooltip: 'Lock terminal',
                    onPressed: onLockTerminal,
                    icon: Icon(
                      LucideIcons.lock,
                      size: 18,
                      color: tokens.textSecondary,
                    ),
                  ),
                PgAsyncIconButton(
                  tooltip: 'Sign out',
                  onPressed: onLogout,
                  icon: Icon(
                    LucideIcons.logOut,
                    size: 18,
                    color: tokens.danger,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Column(
              children: [
                CloudStatusPill(
                  status: cloudStatus,
                  endpointOverride: cloudEndpointOverride,
                  onTap: onCloudPillTap,
                ),
                if (onSelectThemeMode != null && themeMode != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  _ThemeModeSegmentedPill(
                    key: const Key('shell_theme_mode_selector'),
                    currentMode: themeMode!,
                    onSelect: onSelectThemeMode!,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Divider(color: tokens.hairlineBorder, height: 1),
          Flexible(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth >= 520 ? 3 : 2;
                return ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.md,
                    AppSpacing.lg,
                    AppSpacing.xl,
                  ),
                  children: [
                    for (var sIdx = 0; sIdx < sections.length; sIdx++) ...[
                      if (sIdx > 0) const SizedBox(height: AppSpacing.md),
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: Text(
                          sections[sIdx].title,
                          style: AppTextStyles.label.copyWith(
                            color: tokens.textMuted,
                            fontSize: 10.5,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: sections[sIdx].items.length,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                          childAspectRatio: cols == 3 ? 2.45 : 2.55,
                        ),
                        itemBuilder: (context, idx) {
                          final item = sections[sIdx].items[idx];
                          final isSelected = _matchesShellRoute(
                            currentRoute,
                            item.route,
                          );
                          return PgPressable(
                            pressedScale: 0.96,
                            enableHaptics: true,
                            borderRadius: AppRadius.controlBorder,
                            onTap: () => onNavigate(item.route),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? tokens.primaryTint
                                    : tokens.surfaceCard,
                                borderRadius: AppRadius.controlBorder,
                                border: Border.all(
                                  color: isSelected
                                      ? tokens.primary.withValues(alpha: 0.45)
                                      : tokens.hairlineBorder,
                                ),
                              ),
                              child: Row(
                                children: [
                                  _NavBadgeIcon(
                                    icon: item.icon,
                                    badgeCount: item.badgeCount,
                                    color: isSelected
                                        ? tokens.primary
                                        : tokens.textSecondary,
                                    selectedOnBrand: isSelected,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      item.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.bodyMedium.copyWith(
                                        fontSize: 13,
                                        fontWeight: isSelected
                                            ? FontWeight.w700
                                            : FontWeight.w600,
                                        color: isSelected
                                            ? tokens.primary
                                            : tokens.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
