import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/models.dart';
import '../theme/plategrid_theme.dart';
import 'pg_async_action.dart';
import 'pg_badge.dart';
import 'pg_theme_reveal.dart';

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

/// Persistent LAN health pill displayed inside the shell sidebar / app bar.
class LanStatusPill extends StatelessWidget {
  const LanStatusPill({
    super.key,
    required this.status,
    this.onTap,
    this.compact = false,
    this.maskHostIp = false,
    this.endpointOverride,
  });

  final LanStatus status;
  final FutureOr<void> Function()? onTap;
  final bool compact;
  final bool maskHostIp;
  final String? endpointOverride;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final tone = status.isOnline
        ? PgBadgeTone.success
        : (status.mode == AppMode.offline
              ? PgBadgeTone.warning
              : PgBadgeTone.danger);

    final color = switch (tone) {
      PgBadgeTone.success => tokens.lanOnlineColor,
      PgBadgeTone.warning => tokens.lanWarningColor,
      PgBadgeTone.danger => tokens.lanOfflineColor,
      _ => tokens.textSecondary,
    };

    final title = switch (status.mode) {
      AppMode.host => status.isOnline ? 'LAN Host Active' : 'Host Offline',
      AppMode.client => status.isOnline ? 'Client Connected' : 'Sync Lost',
      AppMode.offline => 'Host Offline',
    };

    final endpointText = endpointOverride ??
        (status.mode == AppMode.offline
            ? 'Local JSON only'
            : status.displayEndpoint(isAdminOrManager: !maskHostIp));

    final tooltipText = switch (status.mode) {
      AppMode.host =>
        status.isOnline
            ? 'Host Active · $endpointText · ${status.connectedClientCount} terminal(s)'
            : 'Host Offline · Port ${status.port}',
      AppMode.client =>
        status.isOnline
            ? 'Client Connected · $endpointText'
            : 'Reconnecting · $endpointText',
      AppMode.offline => 'Offline · Local JSON only',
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
                if (status.mode == AppMode.host && status.isOnline) ...[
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
                      '${status.connectedClientCount}',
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
/// - Phone (`< 600px`): bottom nav (max 5 primary tabs) + drawer for remaining items.
/// - Tablet (`600–1023px`): collapsible Obsidian `NavigationRail` (`72px`).
/// - PC/Desktop (`>= 1024px`): persistent `240px` Obsidian sidebar + live LAN pill.
class AdaptiveShell extends StatefulWidget {
  const AdaptiveShell({
    super.key,
    required this.currentRoute,
    required this.navItems,
    required this.currentUser,
    required this.lanStatus,
    required this.onNavigate,
    required this.onLogout,
    required this.child,
    this.title,
    this.subtitle,
    this.restaurantName = 'PlateGrid Local',
    this.maskHostIp = false,
    this.lanEndpointOverride,
    this.onLanPillTap,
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
  final LanStatus lanStatus;
  final ValueChanged<String> onNavigate;
  final FutureOr<void> Function() onLogout;
  final Widget child;
  final String? title;
  final String? subtitle;
  final String restaurantName;
  final bool maskHostIp;
  final String? lanEndpointOverride;
  final FutureOr<void> Function()? onLanPillTap;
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
  bool _railExpanded = false;
  bool _desktopCollapsed = false;

  List<PgNavItem> get _visibleItems =>
      widget.navItems.where((i) => i.isVisibleTo(widget.currentUser)).toList();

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
              if (width < 680) {
                return _buildPhoneScaffold(context, visible, activeTitle);
              }
              if (width < 1200) {
                return _buildTabletScaffold(context, visible, activeTitle);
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
                        lanStatus: widget.lanStatus,
                        maskHostIp: widget.maskHostIp,
                        lanEndpointOverride: widget.lanEndpointOverride,
                        onNavigate: widget.onNavigate,
                        onLogout: widget.onLogout,
                        onLockTerminal: widget.onLockTerminal,
                        onLanPillTap: widget.onLanPillTap,
                        onExpandToggle: () =>
                            setState(() => _desktopCollapsed = false),
                      )
                    : _ObsidianSidebar(
                        key: const ValueKey('desktop_sidebar_expanded'),
                        restaurantName: widget.restaurantName,
                        currentRoute: widget.currentRoute,
                        items: visible,
                        currentUser: widget.currentUser,
                        lanStatus: widget.lanStatus,
                        maskHostIp: widget.maskHostIp,
                        lanEndpointOverride: widget.lanEndpointOverride,
                        onNavigate: widget.onNavigate,
                        onLogout: widget.onLogout,
                        onLockTerminal: widget.onLockTerminal,
                        onLanPillTap: widget.onLanPillTap,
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
                    lanStatus: widget.lanStatus,
                    showCompactLanPill: true,
                    maskHostIp: widget.maskHostIp,
                    lanEndpointOverride: widget.lanEndpointOverride,
                    onLanPillTap: widget.onLanPillTap,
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

  Widget _buildTabletScaffold(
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
              width: _railExpanded
                  ? AppSpacing.sidebarWidth
                  : AppSpacing.railWidth,
              child: AnimatedSwitcher(
                duration: crossFadeDuration,
                switchInCurve: PgMotion.standardEasing,
                switchOutCurve: PgMotion.standardEasing,
                child: _railExpanded
                    ? _ObsidianSidebar(
                        key: const ValueKey('shell_sidebar_expanded'),
                        restaurantName: widget.restaurantName,
                        currentRoute: widget.currentRoute,
                        items: visible,
                        currentUser: widget.currentUser,
                        lanStatus: widget.lanStatus,
                        maskHostIp: widget.maskHostIp,
                        lanEndpointOverride: widget.lanEndpointOverride,
                        onNavigate: widget.onNavigate,
                        onLogout: widget.onLogout,
                        onLockTerminal: widget.onLockTerminal,
                        onLanPillTap: widget.onLanPillTap,
                        onCollapseToggle: () =>
                            setState(() => _railExpanded = false),
                        themeMode: widget.themeMode,
                        onSelectThemeMode: widget.onSelectThemeMode,
                      )
                    : _CompactRail(
                        key: const ValueKey('shell_rail_compact'),
                        currentRoute: widget.currentRoute,
                        items: visible,
                        lanStatus: widget.lanStatus,
                        maskHostIp: widget.maskHostIp,
                        lanEndpointOverride: widget.lanEndpointOverride,
                        onNavigate: widget.onNavigate,
                        onLogout: widget.onLogout,
                        onLockTerminal: widget.onLockTerminal,
                        onLanPillTap: widget.onLanPillTap,
                        onExpandToggle: () =>
                            setState(() => _railExpanded = true),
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
                    lanStatus: widget.lanStatus,
                    showCompactLanPill: true,
                    maskHostIp: widget.maskHostIp,
                    lanEndpointOverride: widget.lanEndpointOverride,
                    onLanPillTap: widget.onLanPillTap,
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

  List<_PhoneBottomTab> _buildPhoneTabs(List<PgNavItem> visible) {
    PgNavItem? byRoute(String route) {
      for (final item in visible) {
        if (item.route == route) return item;
      }
      return null;
    }

    final tables = byRoute('/tables');
    final waiter = byRoute('/waiter');
    final qr = byRoute('/waiter/verify');
    final bills = byRoute('/bills');
    final directBill = byRoute('/direct-bill');

    final floorTabs = [tables, waiter, qr].whereType<PgNavItem>().toList();
    if (floorTabs.length >= 2) {
      final result = <_PhoneBottomTab>[
        if (tables != null)
          _PhoneBottomTab(
            label: 'Tables',
            icon: tables.icon,
            route: tables.route,
            badgeCount: tables.badgeCount,
          ),
        if (waiter != null)
          _PhoneBottomTab(
            label: 'Waiter',
            icon: waiter.icon,
            route: waiter.route,
            badgeCount: 0,
          ),
        if (qr != null)
          _PhoneBottomTab(
            label: 'QR',
            icon: qr.icon,
            route: qr.route,
            badgeCount: qr.badgeCount,
          ),
      ];
      if (bills != null) {
        result.add(
          _PhoneBottomTab(
            label: 'Bills',
            icon: bills.icon,
            route: bills.route,
            badgeCount: bills.badgeCount,
          ),
        );
      } else if (directBill != null && result.length < 4) {
        result.add(
          _PhoneBottomTab(
            label: 'Direct Bill',
            icon: directBill.icon,
            route: directBill.route,
            badgeCount: directBill.badgeCount,
          ),
        );
      } else if (result.length < 4) {
        result.add(
          const _PhoneBottomTab(
            label: 'More',
            icon: LucideIcons.layoutGrid,
            opensDrawer: true,
          ),
        );
      }
      return result;
    }

    final primaries = visible.where((i) => i.isPrimary).take(4).toList();
    final chosen = primaries.length >= 2
        ? primaries
        : visible.take(4).toList();
    return [
      for (final item in chosen)
        _PhoneBottomTab(
          label: item.label,
          icon: item.icon,
          route: item.route,
          badgeCount: item.badgeCount,
        ),
    ];
  }

  Widget _buildPhoneScaffold(
    BuildContext context,
    List<PgNavItem> visible,
    String activeTitle,
  ) {
    final phoneTabs = _buildPhoneTabs(visible);
    final tabRoutesAsNav = [
      for (final tab in phoneTabs)
        if (tab.route != null)
          PgNavItem(route: tab.route!, label: tab.label, icon: tab.icon),
    ];
    final colors = context.pgColors;
    final tokens = context.pgTokens;

    return Scaffold(
      appBar: widget.fullscreenFocusMode
          ? null
          : AppBar(
              title: Text(activeTitle),
              actions: [
                ...widget.trailingActions,
                if (widget.onToggleTheme != null)
                  Builder(
                    builder: (btnCtx) => PgAsyncIconButton(
                      key: const Key('shell_theme_toggle_btn'),
                      onPressed: () => PgThemeReveal.trigger(
                        btnCtx,
                        onSwitchTheme: widget.onToggleTheme!,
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
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.sm),
                  child: Center(
                    child: LanStatusPill(
                      status: widget.lanStatus,
                      compact: true,
                      maskHostIp: widget.maskHostIp,
                      endpointOverride: widget.lanEndpointOverride,
                      onTap: widget.onLanPillTap,
                    ),
                  ),
                ),
              ],
            ),
      drawer: Drawer(
        backgroundColor: tokens.surfaceLow,
        child: SafeArea(
          child: _ObsidianSidebar(
            restaurantName: widget.restaurantName,
            currentRoute: widget.currentRoute,
            items: visible,
            currentUser: widget.currentUser,
            lanStatus: widget.lanStatus,
            maskHostIp: widget.maskHostIp,
            lanEndpointOverride: widget.lanEndpointOverride,
            onNavigate: (route) {
              Navigator.of(context).pop();
              widget.onNavigate(route);
            },
            onLogout: () {
              Navigator.of(context).pop();
              widget.onLogout();
            },
            onLockTerminal: widget.onLockTerminal == null
                ? null
                : () {
                    Navigator.of(context).pop();
                    widget.onLockTerminal?.call();
                  },
            onLanPillTap: widget.onLanPillTap == null
                ? null
                : () {
                    Navigator.of(context).pop();
                    return widget.onLanPillTap?.call();
                  },
            themeMode: widget.themeMode,
            onSelectThemeMode: widget.onSelectThemeMode,
          ),
        ),
      ),
      body: _ShellRouteSwitcher(
        currentRoute: widget.currentRoute,
        child: widget.child,
      ),
      bottomNavigationBar:
          widget.fullscreenFocusMode || phoneTabs.length < 2
              ? null
              : Container(
                  key: const ValueKey('shell_phone_bottom_bar'),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer,
                    border: Border(
                      top: BorderSide(color: colors.outlineVariant),
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: SizedBox(
                      height: 62,
                      child: Builder(
                        builder: (barCtx) => Row(
                          children: [
                            for (final tab in phoneTabs)
                              Expanded(
                                child: _PhoneBottomNavButton(
                                  tab: tab,
                                  isActive: tab.route != null &&
                                      _isNavItemActive(
                                        widget.currentRoute,
                                        PgNavItem(
                                          route: tab.route!,
                                          label: tab.label,
                                          icon: tab.icon,
                                        ),
                                        tabRoutesAsNav,
                                      ),
                                  onTap: () {
                                    if (tab.opensDrawer) {
                                      Scaffold.of(barCtx).openDrawer();
                                    } else if (tab.route != null) {
                                      widget.onNavigate(tab.route!);
                                    }
                                  },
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

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.lanStatus,
    required this.showCompactLanPill,
    this.subtitle,
    this.showDashboardClock = false,
    this.maskHostIp = false,
    this.lanEndpointOverride,
    this.onLanPillTap,
    this.onToggleTheme,
    this.trailingActions = const [],
  });

  final String title;
  final String? subtitle;
  final bool showDashboardClock;
  final LanStatus lanStatus;
  final bool showCompactLanPill;
  final bool maskHostIp;
  final String? lanEndpointOverride;
  final FutureOr<void> Function()? onLanPillTap;
  final VoidCallback? onToggleTheme;
  final List<Widget> trailingActions;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final lanColor = lanStatus.isOnline
        ? tokens.lanOnlineColor
        : tokens.lanOfflineColor;
    final lanLabel = switch (lanStatus.mode) {
      AppMode.host =>
        lanStatus.isOnline
            ? 'LAN Host Active • Port ${lanStatus.port}'
            : 'Host Offline',
      AppMode.client =>
        lanStatus.isOnline
            ? 'Client Connected • Port ${lanStatus.port}'
            : 'Reconnecting',
      AppMode.offline => 'Host Offline',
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
          if (showCompactLanPill) ...[
            const SizedBox(width: AppSpacing.md),
            Tooltip(
              message: lanEndpointOverride ??
                  (lanStatus.mode == AppMode.offline
                      ? 'Host Offline · Local JSON only'
                      : lanStatus.displayEndpoint(isAdminOrManager: !maskHostIp)),
              child: PgAsyncInkWell(
                onTap: onLanPillTap,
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
                      _LanPulseDot(color: lanColor, active: lanStatus.isOnline),
                      const SizedBox(width: AppSpacing.sm),
                      Text(
                        lanLabel,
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
    required this.lanStatus,
    required this.onNavigate,
    required this.onLogout,
    this.maskHostIp = false,
    this.lanEndpointOverride,
    this.onLockTerminal,
    this.onLanPillTap,
    this.onCollapseToggle,
    this.themeMode,
    this.onSelectThemeMode,
  });

  final String restaurantName;
  final String currentRoute;
  final List<PgNavItem> items;
  final UserAccount? currentUser;
  final LanStatus lanStatus;
  final ValueChanged<String> onNavigate;
  final FutureOr<void> Function() onLogout;
  final bool maskHostIp;
  final String? lanEndpointOverride;
  final FutureOr<void> Function()? onLockTerminal;
  final FutureOr<void> Function()? onLanPillTap;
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
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: tokens.primary,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      LucideIcons.grid,
                      size: 17,
                      color: tokens.onPrimary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PlateGrid',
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
                  LanStatusPill(
                    status: lanStatus,
                    maskHostIp: maskHostIp,
                    endpointOverride: lanEndpointOverride,
                    onTap: onLanPillTap,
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
    required this.lanStatus,
    required this.onNavigate,
    required this.onLogout,
    required this.onExpandToggle,
    this.maskHostIp = false,
    this.lanEndpointOverride,
    this.onLockTerminal,
    this.onLanPillTap,
  });

  final String currentRoute;
  final List<PgNavItem> items;
  final LanStatus lanStatus;
  final ValueChanged<String> onNavigate;
  final FutureOr<void> Function() onLogout;
  final VoidCallback onExpandToggle;
  final bool maskHostIp;
  final String? lanEndpointOverride;
  final FutureOr<void> Function()? onLockTerminal;
  final FutureOr<void> Function()? onLanPillTap;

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
                  LanStatusPill(
                    status: lanStatus,
                    compact: true,
                    maskHostIp: maskHostIp,
                    endpointOverride: lanEndpointOverride,
                    onTap: onLanPillTap,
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
    this.route,
    this.badgeCount = 0,
    this.opensDrawer = false,
  });

  final String label;
  final IconData icon;
  final String? route;
  final int badgeCount;
  final bool opensDrawer;
}

class _PhoneBottomNavButton extends StatelessWidget {
  const _PhoneBottomNavButton({
    required this.tab,
    required this.isActive,
    required this.onTap,
  });

  final _PhoneBottomTab tab;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final duration = PgMotion.duration(context, PgMotion.fast);

    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: AppSpacing.minTouchTarget,
          minWidth: AppSpacing.minTouchTarget,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            AnimatedContainer(
              duration: duration,
              curve: PgMotion.standardEasing,
              height: 3,
              width: isActive ? 28 : 0,
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(3),
                ),
              ),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Icon(
                        tab.icon,
                        size: 20,
                        color: isActive
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                      if (tab.badgeCount > 0)
                        Positioned(
                          right: -14,
                          top: -6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: colors.secondary,
                              borderRadius: AppRadius.pillBorder,
                            ),
                            child: Text(
                              tab.badgeCount > 99
                                  ? '99+'
                                  : '${tab.badgeCount}',
                              style: AppTextStyles.monoSmall.copyWith(
                                color: colors.onSecondary,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                fontFeatures: AppTextStyles.tabular,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    tab.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 11.5,
                      fontWeight:
                          isActive ? FontWeight.w700 : FontWeight.w500,
                      color: isActive
                          ? colors.primary
                          : colors.onSurfaceVariant,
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
