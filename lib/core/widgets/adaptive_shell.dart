import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/models.dart';
import '../theme/plategrid_theme.dart';
import 'pg_badge.dart';
import 'pg_responsive_layout.dart';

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
  final VoidCallback? onTap;
  final bool compact;
  final bool maskHostIp;
  final String? endpointOverride;

  @override
  Widget build(BuildContext context) {
    final tone = status.isOnline
        ? PgBadgeTone.success
        : (status.mode == AppMode.offline
              ? PgBadgeTone.warning
              : PgBadgeTone.danger);

    final color = switch (tone) {
      PgBadgeTone.success => AppColors.deepTeal,
      PgBadgeTone.warning => AppColors.warmAmber,
      PgBadgeTone.danger => AppColors.crimson,
      _ => AppColors.textDarkSecondary,
    };

    final title = switch (status.mode) {
      AppMode.host => status.isOnline ? 'LAN HOST' : 'HOST OFF',
      AppMode.client => status.isOnline ? 'LAN SYNC' : 'SYNC LOST',
      AppMode.offline => 'OFFLINE',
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
                  color: color.withValues(alpha: 0.16),
                  borderRadius: AppRadius.pillBorder,
                  border: Border.all(color: color.withValues(alpha: 0.5)),
                ),
                alignment: Alignment.center,
                child: Icon(
                  status.isOnline ? LucideIcons.wifi : LucideIcons.wifiOff,
                  size: 16,
                  color: color,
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
              color: AppColors.elevatedObsidian,
              borderRadius: AppRadius.controlBorder,
              border: Border.all(
                color: status.isOnline
                    ? color.withValues(alpha: 0.45)
                    : AppColors.borderDark,
              ),
            ),
            child: Row(
              children: [
                _LanPulseDot(color: color, active: status.isOnline),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: AppTextStyles.label.copyWith(color: color),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        endpointText,
                        style: AppTextStyles.monoSmall.copyWith(
                          color: AppColors.textDarkSecondary,
                          fontSize: 11,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (status.mode == AppMode.host && status.isOnline)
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
                        color: AppColors.textDarkPrimary,
                        fontSize: 11,
                      ),
                    ),
                  ),
              ],
            ),
          );

    final interactive = onTap == null
        ? content
        : InkWell(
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
  AnimationController? _ctrl;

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
    if (animate && _ctrl == null) {
      _ctrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1400),
      )..repeat(reverse: true);
    } else if (!animate && _ctrl != null) {
      _ctrl?.dispose();
      _ctrl = null;
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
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
    final ctrl = _ctrl;
    if (ctrl == null) return core;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: ctrl,
        builder: (context, child) {
          final t = ctrl.value;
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
    this.restaurantName = 'PlateGrid Local',
    this.maskHostIp = false,
    this.lanEndpointOverride,
    this.onLanPillTap,
    this.onLockTerminal,
    this.onDirectBillShortcut,
    this.onSearchShortcut,
    this.onPrintShortcut,
    this.trailingActions = const [],
  });

  final String currentRoute;
  final List<PgNavItem> navItems;
  final UserAccount? currentUser;
  final LanStatus lanStatus;
  final ValueChanged<String> onNavigate;
  final VoidCallback onLogout;
  final Widget child;
  final String? title;
  final String restaurantName;
  final bool maskHostIp;
  final String? lanEndpointOverride;
  final VoidCallback? onLanPillTap;
  final VoidCallback? onLockTerminal;
  final VoidCallback? onDirectBillShortcut;
  final VoidCallback? onSearchShortcut;
  final VoidCallback? onPrintShortcut;
  final List<Widget> trailingActions;

  @override
  State<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends State<AdaptiveShell> {
  bool _railExpanded = false;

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
    return Scaffold(
      body: Row(
        children: [
          SizedBox(
            width: AppSpacing.sidebarWidth,
            child: _ObsidianSidebar(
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
            ),
          ),
          Expanded(
            child: Column(
              children: [
                _TopBar(
                  title: activeTitle,
                  lanStatus: widget.lanStatus,
                  showCompactLanPill: false,
                  onLanPillTap: widget.onLanPillTap,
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
                _TopBar(
                  title: activeTitle,
                  lanStatus: widget.lanStatus,
                  showCompactLanPill: false,
                  onLanPillTap: widget.onLanPillTap,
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
    final primaries = visible.where((i) => i.isPrimary).take(5).toList();
    final bottomItems = primaries.length >= 2
        ? primaries
        : visible.take(5).toList();
    final activeIndex = bottomItems.indexWhere(
      (i) => _matchesShellRoute(widget.currentRoute, i.route),
    );
    final isPrimaryActive = activeIndex >= 0;

    return Scaffold(
      appBar: AppBar(
        title: Text(activeTitle),
        actions: [
          ...widget.trailingActions,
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
        backgroundColor: AppColors.obsidianSlate,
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
                    widget.onLanPillTap?.call();
                  },
          ),
        ),
      ),
      body: _ShellRouteSwitcher(
        currentRoute: widget.currentRoute,
        child: widget.child,
      ),
      bottomNavigationBar: bottomItems.length < 2
          ? null
          : NavigationBar(
              animationDuration: PgMotion.duration(context, PgMotion.medium),
              backgroundColor: AppColors.pureSurface,
              indicatorColor: isPrimaryActive
                  ? AppColors.burntSaffronSoft
                  : Colors.transparent,
              selectedIndex: isPrimaryActive ? activeIndex : 0,
              onDestinationSelected: (idx) =>
                  widget.onNavigate(bottomItems[idx].route),
              destinations: [
                for (final item in bottomItems)
                  NavigationDestination(
                    icon: _NavBadgeIcon(
                      icon: item.icon,
                      badgeCount: item.badgeCount,
                      color: AppColors.textLightSecondary,
                    ),
                    selectedIcon: _NavBadgeIcon(
                      icon: item.icon,
                      badgeCount: item.badgeCount,
                      color: isPrimaryActive
                          ? AppColors.burntSaffron
                          : AppColors.textLightSecondary,
                    ),
                    label: item.label,
                  ),
              ],
            ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.lanStatus,
    required this.showCompactLanPill,
    this.onLanPillTap,
    this.trailingActions = const [],
  });

  final String title;
  final LanStatus lanStatus;
  final bool showCompactLanPill;
  final VoidCallback? onLanPillTap;
  final List<Widget> trailingActions;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
      decoration: BoxDecoration(
        color: isDark ? AppColors.elevatedObsidian : AppColors.pureSurface,
        border: Border(
          bottom: BorderSide(
            color: isDark ? AppColors.borderDark : AppColors.borderLight,
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: AppTextStyles.h2.copyWith(
                color: isDark
                    ? AppColors.textDarkPrimary
                    : AppColors.textLightPrimary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          ...trailingActions,
          if (showCompactLanPill) ...[
            const SizedBox(width: AppSpacing.md),
            LanStatusPill(
              status: lanStatus,
              compact: true,
              onTap: onLanPillTap,
            ),
          ],
        ],
      ),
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
  });

  final String restaurantName;
  final String currentRoute;
  final List<PgNavItem> items;
  final UserAccount? currentUser;
  final LanStatus lanStatus;
  final ValueChanged<String> onNavigate;
  final VoidCallback onLogout;
  final bool maskHostIp;
  final String? lanEndpointOverride;
  final VoidCallback? onLockTerminal;
  final VoidCallback? onLanPillTap;
  final VoidCallback? onCollapseToggle;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.obsidianSlate,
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
                    color: AppColors.burntSaffron,
                    borderRadius: AppRadius.controlBorder,
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    LucideIcons.grid,
                    size: 18,
                    color: AppColors.pureSurface,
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
                          color: AppColors.textDarkPrimary,
                        ),
                      ),
                      Text(
                        restaurantName,
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.textDarkSecondary,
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
                    icon: const Icon(
                      LucideIcons.chevronLeft,
                      size: 18,
                      color: AppColors.textDarkSecondary,
                    ),
                  ),
              ],
            ),
          ),
          const Divider(color: AppColors.borderDark),
          Expanded(
            child: Builder(
              builder: (context) {
                final selectedIndex = items.indexWhere(
                  (i) => _matchesShellRoute(currentRoute, i.route),
                );
                const tileHeight = AppSpacing.minTouchTarget;
                const tileStride = tileHeight + AppSpacing.xs;
                final pillDuration = PgMotion.duration(
                  context,
                  PgMotion.medium,
                );

                return SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.md,
                  ),
                  child: Stack(
                    children: [
                      if (selectedIndex >= 0)
                        AnimatedPositioned(
                          duration: pillDuration,
                          curve: PgMotion.emphasizedDecelerate,
                          top: selectedIndex * tileStride,
                          left: 0,
                          right: 0,
                          height: tileHeight,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: AppColors.burntSaffron,
                              borderRadius: AppRadius.controlBorder,
                            ),
                          ),
                        ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final item in items)
                            _SidebarTile(
                              item: item,
                              isSelected: _matchesShellRoute(
                                currentRoute,
                                item.route,
                              ),
                              onTap: () => onNavigate(item.route),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const Divider(color: AppColors.borderDark),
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
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            currentUser?.displayName ?? 'Signed out',
                            style: AppTextStyles.caption.copyWith(
                              color: AppColors.textDarkPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            currentUser?.role.label ?? '',
                            style: AppTextStyles.label.copyWith(
                              color: AppColors.textDarkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (onLockTerminal != null)
                      IconButton(
                        tooltip: 'Lock terminal',
                        constraints: const BoxConstraints(
                          minWidth: AppSpacing.minTouchTarget,
                          minHeight: AppSpacing.minTouchTarget,
                        ),
                        onPressed: onLockTerminal,
                        icon: const Icon(
                          LucideIcons.lock,
                          size: 18,
                          color: AppColors.textDarkSecondary,
                        ),
                      ),
                    IconButton(
                      tooltip: 'Sign out',
                      constraints: const BoxConstraints(
                        minWidth: AppSpacing.minTouchTarget,
                        minHeight: AppSpacing.minTouchTarget,
                      ),
                      onPressed: onLogout,
                      icon: const Icon(
                        LucideIcons.logOut,
                        size: 18,
                        color: AppColors.textDarkSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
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
    final fg = isSelected
        ? AppColors.pureSurface
        : AppColors.textDarkSecondary;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.controlBorder,
        hoverColor: isSelected
            ? Colors.transparent
            : AppColors.subtleDarkFill.withValues(alpha: 0.7),
        child: Container(
          height: AppSpacing.minTouchTarget,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          decoration: const BoxDecoration(
            color: Colors.transparent,
            borderRadius: AppRadius.controlBorder,
          ),
          child: Row(
            children: [
              Icon(item.icon, size: 18, color: fg),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: AnimatedDefaultTextStyle(
                  duration: PgMotion.duration(context, PgMotion.fast),
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: isSelected
                        ? AppColors.pureSurface
                        : AppColors.textDarkPrimary,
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
                    color: isSelected
                        ? AppColors.obsidianSlate
                        : AppColors.warmAmber,
                    borderRadius: AppRadius.pillBorder,
                  ),
                  child: Text(
                    '${item.badgeCount}',
                    style: AppTextStyles.monoSmall.copyWith(
                      color: AppColors.pureSurface,
                      fontSize: 11,
                    ),
                  ),
                )
              else if (item.shortcutHint != null)
                Text(
                  item.shortcutHint!,
                  style: AppTextStyles.monoSmall.copyWith(
                    color: fg,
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
  final VoidCallback onLogout;
  final VoidCallback onExpandToggle;
  final bool maskHostIp;
  final String? lanEndpointOverride;
  final VoidCallback? onLockTerminal;
  final VoidCallback? onLanPillTap;

  @override
  Widget build(BuildContext context) {
    final selectedIndex = items.indexWhere(
      (i) => _matchesShellRoute(currentRoute, i.route),
    );
    const tileHeight = AppSpacing.minTouchTarget;
    const tilePaddingV = AppSpacing.xs;
    const tileStride = tileHeight + (tilePaddingV * 2);
    final pillDuration = PgMotion.duration(context, PgMotion.medium);

    return Material(
      color: AppColors.obsidianSlate,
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
            icon: const Icon(
              LucideIcons.menu,
              size: 20,
              color: AppColors.textDarkPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          const Divider(color: AppColors.borderDark),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Stack(
                children: [
                  if (selectedIndex >= 0)
                    AnimatedPositioned(
                      duration: pillDuration,
                      curve: PgMotion.emphasizedDecelerate,
                      top: (selectedIndex * tileStride) + tilePaddingV,
                      left: AppSpacing.md,
                      right: AppSpacing.md,
                      height: tileHeight,
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppColors.burntSaffron,
                          borderRadius: AppRadius.controlBorder,
                        ),
                      ),
                    ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final item in items)
                        Tooltip(
                          message: item.badgeCount > 0
                              ? '${item.label} (${item.badgeCount})'
                              : item.label,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                              vertical: tilePaddingV,
                            ),
                            child: InkWell(
                              onTap: () => onNavigate(item.route),
                              borderRadius: AppRadius.controlBorder,
                              hoverColor: _matchesShellRoute(
                                      currentRoute,
                                      item.route,
                                    )
                                  ? Colors.transparent
                                  : AppColors.subtleDarkFill.withValues(
                                      alpha: 0.7,
                                    ),
                              child: SizedBox(
                                height: tileHeight,
                                child: Center(
                                  child: _NavBadgeIcon(
                                    icon: item.icon,
                                    badgeCount: item.badgeCount,
                                    color: _matchesShellRoute(
                                            currentRoute,
                                            item.route,
                                          )
                                        ? AppColors.pureSurface
                                        : AppColors.textDarkSecondary,
                                    selectedOnBrand: _matchesShellRoute(
                                      currentRoute,
                                      item.route,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const Divider(color: AppColors.borderDark),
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
                  IconButton(
                    tooltip: 'Lock terminal',
                    constraints: const BoxConstraints(
                      minWidth: AppSpacing.minTouchTarget,
                      minHeight: AppSpacing.minTouchTarget,
                    ),
                    onPressed: onLockTerminal,
                    icon: const Icon(
                      LucideIcons.lock,
                      size: 18,
                      color: AppColors.textDarkSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.xs),
                IconButton(
                  tooltip: 'Sign out',
                  constraints: const BoxConstraints(
                    minWidth: AppSpacing.minTouchTarget,
                    minHeight: AppSpacing.minTouchTarget,
                  ),
                  onPressed: onLogout,
                  icon: const Icon(
                    LucideIcons.logOut,
                    size: 18,
                    color: AppColors.textDarkSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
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
              color: selectedOnBrand
                  ? AppColors.obsidianSlate
                  : AppColors.warmAmber,
              borderRadius: AppRadius.pillBorder,
            ),
            child: Text(
              badgeCount > 99 ? '99+' : '$badgeCount',
              style: AppTextStyles.monoSmall.copyWith(
                color: AppColors.pureSurface,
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

class _DirectBillIntent extends Intent {
  const _DirectBillIntent();
}

class _SearchIntent extends Intent {
  const _SearchIntent();
}

class _PrintIntent extends Intent {
  const _PrintIntent();
}
