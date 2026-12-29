import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../branding/branding.dart';
import '../models/models.dart';
import '../theme/plategrid_theme.dart';
import 'pg_async_action.dart';
import 'pg_responsive_layout.dart';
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

/// Live Hosted Web Menu sync summary shown in the shell sidebar / top bar.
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

/// Persistent Live Hosted Web Menu status pill displayed inside the shell.
class LiveMenuStatusPill extends StatelessWidget {
  const LiveMenuStatusPill({
    super.key,
    required this.status,
    this.onTap,
    this.compact = false,
  });

  final LiveWebMenuStatus status;
  final FutureOr<void> Function()? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final color = status.hasPending
        ? tokens.secondary
        : (status.isPublished ? tokens.success : tokens.primary);

    final title = status.hasPending
        ? '${status.pendingChangesCount} Unpushed Change${status.pendingChangesCount == 1 ? '' : 's'}'
        : (status.isPublished ? 'Web Menu Live' : 'Web Menu Ready');

    final subtitle = status.shortHost;
    final tooltipText = status.hasPending
        ? 'Live Web Menu · ${status.pendingChangesCount} pending change(s) to push · $subtitle'
        : 'Live Hosted Web Menu · $subtitle';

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
                child: _StatusPulseDot(
                  color: color,
                  active: status.hasPending || status.isPublished,
                ),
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
                _StatusPulseDot(
                  color: color,
                  active: status.hasPending || status.isPublished,
                ),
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
                        subtitle,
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

    return Tooltip(message: tooltipText, child: interactive);
  }
}

class _StatusPulseDot extends StatefulWidget {
  const _StatusPulseDot({required this.color, required this.active});

  final Color color;
  final bool active;

  @override
  State<_StatusPulseDot> createState() => _StatusPulseDotState();
}

class _StatusPulseDotState extends State<_StatusPulseDot>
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
  void didUpdateWidget(covariant _StatusPulseDot oldWidget) {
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
      decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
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
/// - Tablet (`600–1023px`): collapsible `NavigationRail` (`72px`).
/// - PC/Desktop (`>= 1024px`): persistent `248px` sidebar + live Web Menu status pill.
class AdaptiveShell extends StatefulWidget {
  const AdaptiveShell({
    super.key,
    required this.currentRoute,
    required this.navItems,
    required this.currentUser,
    required this.onNavigate,
    required this.onLogout,
    required this.child,
    this.webMenuStatus = const LiveWebMenuStatus(),
    this.title,
    this.subtitle,
    this.restaurantName = 'Dawatos',
    this.restaurantLogoBase64,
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
  final LiveWebMenuStatus webMenuStatus;
  final ValueChanged<String> onNavigate;
  final FutureOr<void> Function() onLogout;
  final Widget child;
  final String? title;
  final String? subtitle;
  final String restaurantName;
  final String? restaurantLogoBase64;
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
            .where((e) => _matchesShellRoute(widget.currentRoute, e.route))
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
          child: PgResponsiveLayout(
            phone: (_) => _buildPhoneScaffold(context, visible, activeTitle),
            tablet: (_) => _buildTabletScaffold(context, visible, activeTitle),
            desktop: (_) =>
                _buildDesktopScaffold(context, visible, activeTitle),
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
                        webMenuStatus: widget.webMenuStatus,
                        onNavigate: widget.onNavigate,
                        onLogout: widget.onLogout,
                        onLockTerminal: widget.onLockTerminal,
                        onStatusPillTap: widget.onStatusPillTap,
                        onExpandToggle: () =>
                            setState(() => _desktopCollapsed = false),
                      )
                    : _ObsidianSidebar(
                        key: const ValueKey('desktop_sidebar_expanded'),
                        restaurantName: widget.restaurantName,
                        restaurantLogoBase64: widget.restaurantLogoBase64,
                        currentRoute: widget.currentRoute,
                        items: visible,
                        currentUser: widget.currentUser,
                        webMenuStatus: widget.webMenuStatus,
                        onNavigate: widget.onNavigate,
                        onLogout: widget.onLogout,
                        onLockTerminal: widget.onLockTerminal,
                        onStatusPillTap: widget.onStatusPillTap,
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
                    webMenuStatus: widget.webMenuStatus,
                    showCompactStatusPill: true,
                    onStatusPillTap: widget.onStatusPillTap,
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
                        restaurantLogoBase64: widget.restaurantLogoBase64,
                        currentRoute: widget.currentRoute,
                        items: visible,
                        currentUser: widget.currentUser,
                        webMenuStatus: widget.webMenuStatus,
                        onNavigate: widget.onNavigate,
                        onLogout: widget.onLogout,
                        onLockTerminal: widget.onLockTerminal,
                        onStatusPillTap: widget.onStatusPillTap,
                        onCollapseToggle: () =>
                            setState(() => _railExpanded = false),
                        themeMode: widget.themeMode,
                        onSelectThemeMode: widget.onSelectThemeMode,
                      )
                    : _CompactRail(
                        key: const ValueKey('shell_rail_compact'),
                        currentRoute: widget.currentRoute,
                        items: visible,
                        webMenuStatus: widget.webMenuStatus,
                        onNavigate: widget.onNavigate,
                        onLogout: widget.onLogout,
                        onLockTerminal: widget.onLockTerminal,
                        onStatusPillTap: widget.onStatusPillTap,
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
                    webMenuStatus: widget.webMenuStatus,
                    showCompactStatusPill: true,
                    onStatusPillTap: widget.onStatusPillTap,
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

  Widget _buildPhoneScaffold(
    BuildContext context,
    List<PgNavItem> visible,
    String activeTitle,
  ) {
    final scanQrItem = visible
        .where((i) => i.route == '/waiter/verify')
        .firstOrNull;
    final nonScanVisible = visible
        .where((i) => i.route != '/waiter/verify')
        .toList();
    final nonScanPrimaries = nonScanVisible.where((i) => i.isPrimary).toList();
    final sidePool = nonScanPrimaries.length >= 2
        ? nonScanPrimaries
        : nonScanVisible;

    final List<PgNavItem> bottomItems;
    if (scanQrItem != null && sidePool.length >= 2) {
      final maxSide = sidePool.length >= 4 ? 4 : 2;
      bottomItems = sidePool.take(maxSide).toList();
    } else {
      final primaries = visible.where((i) => i.isPrimary).take(5).toList();
      bottomItems = primaries.length >= 2
          ? primaries
          : visible.take(5).toList();
    }

    final activeIndex = bottomItems.indexWhere(
      (i) => _matchesShellRoute(widget.currentRoute, i.route),
    );
    final isPrimaryActive = activeIndex >= 0;
    final useCenterScanFooter =
        scanQrItem != null && sidePool.length >= 2 && !widget.fullscreenFocusMode;
    final isScanRouteActive =
        scanQrItem != null &&
        _matchesShellRoute(widget.currentRoute, scanQrItem.route);

    final tokens = context.pgTokens;
    return Scaffold(
      appBar: widget.fullscreenFocusMode
          ? null
          : AppBar(
        title: Text(activeTitle),
        actions: [
          ...widget.trailingActions,
          if (widget.onToggleTheme != null)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.xs),
              child: Center(
                child: Tooltip(
                  message: tokens.isDark
                      ? 'Switch to Light Mode'
                      : 'Switch to Dark Mode',
                  child: Builder(
                    builder: (btnCtx) => PgAsyncInkWell(
                      key: const Key('shell_theme_toggle_btn'),
                      onTap: () => PgThemeReveal.trigger(
                        btnCtx,
                        onSwitchTheme: widget.onToggleTheme!,
                      ),
                      debounceCooldown: Duration.zero,
                      borderRadius: AppRadius.pillBorder,
                      showProgressBar: false,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.isDark
                              ? tokens.surfaceCard
                              : tokens.surfaceLowest,
                          borderRadius: AppRadius.pillBorder,
                          border: Border.all(
                            color: tokens.border.withValues(alpha: 0.65),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedSwitcher(
                              duration: PgMotion.duration(
                                context,
                                const Duration(milliseconds: 360),
                              ),
                              switchInCurve: Curves.easeOutBack,
                              transitionBuilder: (child, anim) =>
                                  RotationTransition(
                                    turns: Tween<double>(
                                      begin: 0.5,
                                      end: 1.0,
                                    ).animate(anim),
                                    child: ScaleTransition(
                                      scale: anim,
                                      child: FadeTransition(
                                        opacity: anim,
                                        child: child,
                                      ),
                                    ),
                                  ),
                              child: Icon(
                                tokens.isDark
                                    ? LucideIcons.sun
                                    : LucideIcons.moon,
                                key: ValueKey<bool>(tokens.isDark),
                                size: 14,
                                color: tokens.isDark
                                    ? tokens.secondary
                                    : tokens.primary,
                              ),
                            ),
                            const SizedBox(width: 5),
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
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: Center(
              child: LiveMenuStatusPill(
                status: widget.webMenuStatus,
                compact: true,
                onTap: widget.onStatusPillTap,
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
            restaurantLogoBase64: widget.restaurantLogoBase64,
            currentRoute: widget.currentRoute,
            items: visible,
            currentUser: widget.currentUser,
            webMenuStatus: widget.webMenuStatus,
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
            onStatusPillTap: widget.onStatusPillTap == null
                ? null
                : () {
                    Navigator.of(context).pop();
                    return widget.onStatusPillTap?.call();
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
      bottomNavigationBar: widget.fullscreenFocusMode
          ? null
          : useCenterScanFooter
              ? _MobileCenterQrBottomBar(
                  sideItems: bottomItems,
                  scanItem: scanQrItem,
                  currentRoute: widget.currentRoute,
                  isScanActive: isScanRouteActive,
                  onNavigate: widget.onNavigate,
                )
              : bottomItems.length < 2
                  ? null
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        color: tokens.surfaceLow,
                        border: Border(top: BorderSide(color: tokens.border)),
                      ),
                      child: NavigationBar(
                        animationDuration: PgMotion.duration(
                          context,
                          PgMotion.medium,
                        ),
                        backgroundColor: Colors.transparent,
                        indicatorColor: Colors.transparent,
                        selectedIndex: isPrimaryActive ? activeIndex : 0,
                        onDestinationSelected: (idx) =>
                            widget.onNavigate(bottomItems[idx].route),
                        destinations: [
                          for (final item in bottomItems)
                            NavigationDestination(
                              icon: _NavBadgeIcon(
                                icon: item.icon,
                                badgeCount: item.badgeCount,
                                color: tokens.textSecondary,
                              ),
                              selectedIcon: _NavBadgeIcon(
                                icon: item.icon,
                                badgeCount: item.badgeCount,
                                color: isPrimaryActive
                                    ? tokens.primary
                                    : tokens.textSecondary,
                              ),
                              label: item.label,
                            ),
                        ],
                      ),
                    ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.webMenuStatus,
    required this.showCompactStatusPill,
    this.subtitle,
    this.showDashboardClock = false,
    this.onStatusPillTap,
    this.onToggleTheme,
    this.trailingActions = const [],
  });

  final String title;
  final String? subtitle;
  final bool showDashboardClock;
  final LiveWebMenuStatus webMenuStatus;
  final bool showCompactStatusPill;
  final FutureOr<void> Function()? onStatusPillTap;
  final VoidCallback? onToggleTheme;
  final List<Widget> trailingActions;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final statusColor = webMenuStatus.hasPending
        ? tokens.secondary
        : (webMenuStatus.isPublished ? tokens.success : tokens.primary);
    final statusLabel = webMenuStatus.hasPending
        ? 'Live Menu · ${webMenuStatus.pendingChangesCount} Pending'
        : (webMenuStatus.isPublished
              ? 'Live Menu · v${webMenuStatus.liveVersion}'
              : 'Live Web Menu');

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
                        AnimatedSwitcher(
                          duration: PgMotion.duration(
                            context,
                            const Duration(milliseconds: 360),
                          ),
                          switchInCurve: Curves.easeOutBack,
                          transitionBuilder: (child, anim) =>
                              RotationTransition(
                                turns: Tween<double>(
                                  begin: 0.5,
                                  end: 1.0,
                                ).animate(anim),
                                child: ScaleTransition(
                                  scale: anim,
                                  child: FadeTransition(
                                    opacity: anim,
                                    child: child,
                                  ),
                                ),
                              ),
                          child: Icon(
                            tokens.isDark ? LucideIcons.sun : LucideIcons.moon,
                            key: ValueKey<bool>(tokens.isDark),
                            size: 14,
                            color: tokens.isDark
                                ? tokens.secondary
                                : tokens.primary,
                          ),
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
          if (showCompactStatusPill) ...[
            const SizedBox(width: AppSpacing.md),
            Tooltip(
              message: webMenuStatus.hostedUrl,
              child: PgAsyncInkWell(
                onTap: onStatusPillTap,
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
                      _StatusPulseDot(
                        color: statusColor,
                        active: webMenuStatus.hasPending ||
                            webMenuStatus.isPublished,
                      ),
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
    this.restaurantLogoBase64,
    required this.currentRoute,
    required this.items,
    required this.currentUser,
    required this.webMenuStatus,
    required this.onNavigate,
    required this.onLogout,
    this.onLockTerminal,
    this.onStatusPillTap,
    this.onCollapseToggle,
    this.themeMode,
    this.onSelectThemeMode,
  });

  final String restaurantName;
  final String? restaurantLogoBase64;
  final String currentRoute;
  final List<PgNavItem> items;
  final UserAccount? currentUser;
  final LiveWebMenuStatus webMenuStatus;
  final ValueChanged<String> onNavigate;
  final FutureOr<void> Function() onLogout;
  final FutureOr<void> Function()? onLockTerminal;
  final FutureOr<void> Function()? onStatusPillTap;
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
                  _BrandAvatar(
                    logoBase64: restaurantLogoBase64,
                    size: 36,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Dawatos',
                          style: AppTextStyles.h3.copyWith(
                            color: tokens.textPrimary,
                            fontWeight: FontWeight.w700,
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
                  LiveMenuStatusPill(
                    status: webMenuStatus,
                    onTap: onStatusPillTap,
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
    required this.webMenuStatus,
    required this.onNavigate,
    required this.onLogout,
    required this.onExpandToggle,
    this.onLockTerminal,
    this.onStatusPillTap,
  });

  final String currentRoute;
  final List<PgNavItem> items;
  final LiveWebMenuStatus webMenuStatus;
  final ValueChanged<String> onNavigate;
  final FutureOr<void> Function() onLogout;
  final VoidCallback onExpandToggle;
  final FutureOr<void> Function()? onLockTerminal;
  final FutureOr<void> Function()? onStatusPillTap;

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
                  LiveMenuStatusPill(
                    status: webMenuStatus,
                    compact: true,
                    onTap: onStatusPillTap,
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
    '/waiter/verify',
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
    '/profile',
    '/accounts',
    '/logs',
    '/web-menu',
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

/// Restaurant custom logo avatar (falls back to Dawatos icon).
class _BrandAvatar extends StatelessWidget {
  const _BrandAvatar({required this.logoBase64, required this.size});

  final String? logoBase64;
  final double size;

  Uint8List? _decodeLogo() {
    final raw = logoBase64?.trim();
    if (raw == null || raw.isEmpty) return null;
    try {
      final bytes = base64Decode(raw);
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final bytes = _decodeLogo();
    if (bytes != null) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: tokens.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Image.memory(bytes, fit: BoxFit.cover),
      );
    }
    return DawatosAppIcon(size: size, shadow: false);
  }
}

/// Mobile bottom footer navigation bar with a prominent centered Scan QR
/// button placed right in the middle for fast waiter/manager table & order scans.
class _MobileCenterQrBottomBar extends StatelessWidget {
  const _MobileCenterQrBottomBar({
    required this.sideItems,
    required this.scanItem,
    required this.currentRoute,
    required this.isScanActive,
    required this.onNavigate,
  });

  final List<PgNavItem> sideItems;
  final PgNavItem scanItem;
  final String currentRoute;
  final bool isScanActive;
  final ValueChanged<String> onNavigate;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final half = sideItems.length ~/ 2;
    final leftItems = sideItems.sublist(0, half);
    final rightItems = sideItems.sublist(half);

    Widget buildTab(PgNavItem item) {
      final selected = _matchesShellRoute(currentRoute, item.route);
      final fg = selected ? tokens.primary : tokens.textSecondary;
      return Expanded(
        child: InkWell(
          onTap: () => onNavigate(item.route),
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _NavBadgeIcon(
                  icon: item.icon,
                  badgeCount: item.badgeCount,
                  color: fg,
                ),
                const SizedBox(height: 3),
                Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 10.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.surfaceLow,
        border: Border(top: BorderSide(color: tokens.border)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: tokens.isDark ? 0.30 : 0.06),
            blurRadius: 12,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (final item in leftItems) buildTab(item),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Semantics(
                  button: true,
                  label: 'Scan QR & Start Order',
                  child: InkWell(
                    key: const Key('mobile_center_scan_qr_btn'),
                    onTap: () => onNavigate(scanItem.route),
                    borderRadius: BorderRadius.circular(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedContainer(
                          duration: PgMotion.duration(context, PgMotion.fast),
                          width: 52,
                          height: 44,
                          decoration: BoxDecoration(
                            color: tokens.primary,
                            borderRadius: BorderRadius.circular(16),
                            border: isScanActive
                                ? Border.all(
                                    color: tokens.onPrimary.withValues(
                                      alpha: 0.9,
                                    ),
                                    width: 2,
                                  )
                                : null,
                            boxShadow: [
                              BoxShadow(
                                color: tokens.primary.withValues(
                                  alpha: isScanActive ? 0.45 : 0.28,
                                ),
                                blurRadius: isScanActive ? 14 : 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            LucideIcons.qrCode,
                            size: 23,
                            color: tokens.onPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Scan QR',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: isScanActive
                                ? tokens.primary
                                : tokens.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              for (final item in rightItems) buildTab(item),
            ],
          ),
        ),
      ),
    );
  }
}
