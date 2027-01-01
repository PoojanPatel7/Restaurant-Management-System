import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../branding/dawatos_emblem.dart';
import '../branding/dawatos_wordmark.dart';
import '../models/models.dart';
import '../search/search.dart';
import '../theme/plategrid_theme.dart';
import 'pg_async_action.dart';
import 'pg_badge.dart';
import 'pg_confirm_dialog.dart';
import 'pg_global_search_bar.dart';
import 'pg_theme_reveal.dart';
import 'pg_theme_toggle_button.dart';

part 'adaptive_shell_mobile.dart';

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
    this.searchIndex,
    this.onSearchSelect,
    this.recentSearches = const <String>[],
    this.onRecordRecentSearch,
    this.onClearRecentSearches,
    this.activeTablesCount = 0,
    this.totalTablesCount = 0,
    this.activeKotsCount = 0,
    this.onQuickTablesTap,
    this.onQuickKdsTap,
    this.onProfileTap,
    this.onRestaurantProfileTap,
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
  final PgGlobalSearchIndex? searchIndex;
  final ValueChanged<PgSearchHit>? onSearchSelect;
  final List<String> recentSearches;
  final ValueChanged<String>? onRecordRecentSearch;
  final VoidCallback? onClearRecentSearches;
  final int activeTablesCount;
  final int totalTablesCount;
  final int activeKotsCount;
  final VoidCallback? onQuickTablesTap;
  final VoidCallback? onQuickKdsTap;
  final VoidCallback? onProfileTap;
  final VoidCallback? onRestaurantProfileTap;

  @override
  State<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends State<AdaptiveShell> {
  bool _desktopCollapsed = false;
  double _scrollProgress = 0.0;
  bool _canRevealBehindHeader = false;
  final FocusNode _desktopSearchFocusNode = FocusNode(
    debugLabel: 'shell_desktop_spotlight_search',
  );
  PgGlobalSearchIndex? _fallbackIndex;
  List<PgNavItem>? _fallbackSourceItems;

  @override
  void didUpdateWidget(covariant AdaptiveShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentRoute != widget.currentRoute &&
        (_scrollProgress != 0.0 || _canRevealBehindHeader)) {
      _scrollProgress = 0.0;
      _canRevealBehindHeader = false;
    }
  }

  @override
  void dispose() {
    _desktopSearchFocusNode.dispose();
    super.dispose();
  }

  List<PgNavItem> get _visibleItems =>
      widget.navItems.where((i) => i.isVisibleTo(widget.currentUser)).toList();

  PgGlobalSearchIndex _resolvedSearchIndex(List<PgNavItem> visible) {
    if (widget.searchIndex != null) return widget.searchIndex!;
    if (_fallbackIndex != null &&
        identical(_fallbackSourceItems, widget.navItems)) {
      return _fallbackIndex!;
    }
    _fallbackSourceItems = widget.navItems;
    _fallbackIndex = PgGlobalSearchIndex.fromNavTargets([
      for (final item in visible)
        PgSearchNavTarget(
          route: item.route,
          label: item.label,
          icon: item.icon,
          shortcutHint: item.shortcutHint,
          badgeCount: item.badgeCount,
          isPrimary: item.isPrimary,
        ),
    ]);
    return _fallbackIndex!;
  }

  void _handleSearchHitSelected(PgSearchHit hit) {
    final cb = widget.onSearchSelect;
    if (cb != null) {
      cb(hit);
      return;
    }
    widget.onNavigate(hit.document.targetUri);
  }

  void _openMobileSearchSheet(BuildContext context, List<PgNavItem> visible) {
    unawaited(
      showPgGlobalSearchSheet(
        context,
        index: _resolvedSearchIndex(visible),
        recentQueries: widget.recentSearches,
        onRecordRecent: widget.onRecordRecentSearch,
        onClearRecent: widget.onClearRecentSearches,
        onSelect: _handleSearchHitSelected,
      ),
    );
  }

  bool _handleBodyScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    final maxExtent = notification.metrics.maxScrollExtent;
    if (maxExtent <= 8.0) return false;
    final pixels = notification.metrics.pixels.clamp(0.0, double.infinity);
    final nextProgress = (pixels / 64.0).clamp(0.0, 1.0);
    final nextReveal =
        maxExtent > 120.0 || (_canRevealBehindHeader && pixels > 2.0);
    final changed =
        (nextProgress - _scrollProgress).abs() > 0.015 ||
        (nextProgress == 0.0 && _scrollProgress != 0.0) ||
        (nextProgress == 1.0 && _scrollProgress != 1.0) ||
        nextReveal != _canRevealBehindHeader;
    if (changed && mounted) {
      setState(() {
        _scrollProgress = nextProgress;
        _canRevealBehindHeader = nextReveal;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleItems;
    final rawPageTitle =
        widget.title ??
        visible
            .where((e) => _isNavItemActive(widget.currentRoute, e, visible))
            .map((e) => e.label)
            .firstOrNull ??
        widget.restaurantName;
    final restoName = widget.restaurantName.trim();
    final isDashboardRoute = _matchesShellRoute(
      widget.currentRoute,
      '/dashboard',
    );
    final activeTitle = isDashboardRoute
        ? (restoName.isNotEmpty ? restoName : rawPageTitle)
        : (restoName.isNotEmpty &&
                rawPageTitle.trim().isNotEmpty &&
                rawPageTitle.trim() != restoName
            ? '$restoName - $rawPageTitle'
            : rawPageTitle);

    final shortcutMap = <ShortcutActivator, Intent>{
      if (widget.onDirectBillShortcut != null)
        const SingleActivator(LogicalKeyboardKey.f2): const _DirectBillIntent(),
      const SingleActivator(LogicalKeyboardKey.f4): const _SearchIntent(),
      const SingleActivator(LogicalKeyboardKey.keyK, control: true):
          const _GlobalSearchIntent(),
      const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
          const _GlobalSearchIntent(),
      const SingleActivator(LogicalKeyboardKey.keyP, control: true):
          const _PrintIntent(),
      const SingleActivator(LogicalKeyboardKey.keyP, meta: true):
          const _PrintIntent(),
    };

    void triggerSpotlight() {
      final width = MediaQuery.sizeOf(context).width;
      if (width >= 1200 && !widget.fullscreenFocusMode) {
        _desktopSearchFocusNode.requestFocus();
      } else {
        _openMobileSearchSheet(context, visible);
      }
    }

    final actionMap = <Type, Action<Intent>>{
      _DirectBillIntent: CallbackAction<_DirectBillIntent>(
        onInvoke: (_) {
          widget.onDirectBillShortcut?.call();
          return null;
        },
      ),
      _GlobalSearchIntent: CallbackAction<_GlobalSearchIntent>(
        onInvoke: (_) {
          triggerSpotlight();
          return null;
        },
      ),
      _SearchIntent: CallbackAction<_SearchIntent>(
        onInvoke: (_) {
          final handledByScreen = PlateGridShortcutBus.triggerSearch();
          if (handledByScreen) return null;
          final custom = widget.onSearchShortcut;
          if (custom != null) {
            custom();
            return null;
          }
          triggerSpotlight();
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
              if (width < 600) {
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
    final VoidCallback? effectiveRestoProfileTap =
        widget.onRestaurantProfileTap ??
        (visible.any((i) => i.route == '/profile')
            ? () => widget.onNavigate('/profile')
            : null);

    Future<void> handleConfirmedLock() async {
      final lockCb = widget.onLockTerminal;
      if (lockCb == null) return;
      final confirmed = await PgConfirmDialog.confirmLockTerminal(
        context,
        userName: widget.currentUser?.displayName,
      );
      if (confirmed && mounted) {
        await lockCb();
      }
    }

    Future<void> handleConfirmedLogout() async {
      final confirmed = await PgConfirmDialog.confirmLogout(
        context,
        userName: widget.currentUser?.displayName,
      );
      if (confirmed && mounted) {
        await widget.onLogout();
      }
    }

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
              clipBehavior: Clip.hardEdge,
              decoration: const BoxDecoration(),
              child: AnimatedSwitcher(
                duration: crossFadeDuration,
                switchInCurve: PgMotion.standardEasing,
                switchOutCurve: PgMotion.standardEasing,
                child: _desktopCollapsed
                    ? _CompactRail(
                        key: const ValueKey('desktop_rail_compact'),
                        restaurantName: widget.restaurantName,
                        restaurantLogoBase64: widget.restaurantLogoBase64,
                        currentRoute: widget.currentRoute,
                        items: visible,
                        onNavigate: widget.onNavigate,
                        onExpandToggle: () =>
                            setState(() => _desktopCollapsed = false),
                        onRestaurantProfileTap: effectiveRestoProfileTap,
                      )
                    : ClipRect(
                        key: const ValueKey('desktop_sidebar_expanded'),
                        child: OverflowBox(
                          alignment: Alignment.topLeft,
                          minWidth: AppSpacing.sidebarWidth,
                          maxWidth: AppSpacing.sidebarWidth,
                          child: _ObsidianSidebar(
                            restaurantName: widget.restaurantName,
                            restaurantLogoBase64: widget.restaurantLogoBase64,
                            currentRoute: widget.currentRoute,
                            items: visible,
                            onNavigate: widget.onNavigate,
                            onCollapseToggle: () =>
                                setState(() => _desktopCollapsed = true),
                            onRestaurantProfileTap: effectiveRestoProfileTap,
                          ),
                        ),
                      ),
              ),
            ),
          Expanded(
            child: widget.fullscreenFocusMode
                ? NotificationListener<ScrollNotification>(
                    onNotification: _handleBodyScroll,
                    child: _ShellRouteSwitcher(
                      currentRoute: widget.currentRoute,
                      child: widget.child,
                    ),
                  )
                : TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: _scrollProgress),
                    duration: PgMotion.duration(
                      context,
                      const Duration(milliseconds: 220),
                    ),
                    curve: Curves.easeOutCubic,
                    builder: (context, smoothT, bodyChild) {
                      const double headerHeight = 72.0;
                      final double topOffset = _canRevealBehindHeader
                          ? ui.lerpDouble(headerHeight, 0.0, smoothT)!
                          : headerHeight;
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          Positioned.fill(
                            top: topOffset,
                            child: bodyChild!,
                          ),
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: _TopBar(
                              title: activeTitle,
                              subtitle: widget.subtitle,
                              showDashboardClock: _matchesShellRoute(
                                widget.currentRoute,
                                '/dashboard',
                              ),
                              cloudStatus: widget.cloudStatus,
                              showCompactCloudPill: true,
                              cloudEndpointOverride:
                                  widget.cloudEndpointOverride,
                              onCloudPillTap: widget.onCloudPillTap,
                              onToggleTheme: widget.onToggleTheme,
                              onDirectBillTap: widget.onDirectBillShortcut,
                              onLockTerminal: widget.onLockTerminal != null
                                  ? handleConfirmedLock
                                  : null,
                              onLogout: handleConfirmedLogout,
                              currentUser: widget.currentUser,
                              restaurantName: widget.restaurantName,
                              onProfileTap: widget.onProfileTap,
                              onRestaurantProfileTap: effectiveRestoProfileTap,
                              isProfileActive: _matchesShellRoute(
                                widget.currentRoute,
                                '/my-profile',
                              ),
                              activeTablesCount: widget.activeTablesCount,
                              totalTablesCount: widget.totalTablesCount,
                              activeKotsCount: widget.activeKotsCount,
                              onQuickTablesTap: widget.onQuickTablesTap,
                              onQuickKdsTap: widget.onQuickKdsTap,
                              trailingActions: widget.trailingActions,
                              searchIndex: _resolvedSearchIndex(visible),
                              searchFocusNode: _desktopSearchFocusNode,
                              recentSearches: widget.recentSearches,
                              onRecordRecentSearch:
                                  widget.onRecordRecentSearch,
                              onClearRecentSearches:
                                  widget.onClearRecentSearches,
                              onSearchSelect: _handleSearchHitSelected,
                              scrollProgress: smoothT,
                            ),
                          ),
                        ],
                      );
                    },
                    child: NotificationListener<ScrollNotification>(
                      onNotification: _handleBodyScroll,
                      child: _ShellRouteSwitcher(
                        currentRoute: widget.currentRoute,
                        child: widget.child,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.cloudStatus,
    required this.showCompactCloudPill,
    required this.searchIndex,
    required this.onSearchSelect,
    this.searchFocusNode,
    this.recentSearches = const <String>[],
    this.onRecordRecentSearch,
    this.onClearRecentSearches,
    this.subtitle,
    this.showDashboardClock = false,
    this.cloudEndpointOverride,
    this.onCloudPillTap,
    this.onToggleTheme,
    this.onDirectBillTap,
    this.onLockTerminal,
    this.onLogout,
    this.currentUser,
    this.restaurantName = 'Dawatos',
    this.onProfileTap,
    this.onRestaurantProfileTap,
    this.isProfileActive = false,
    this.activeTablesCount = 0,
    this.totalTablesCount = 0,
    this.activeKotsCount = 0,
    this.onQuickTablesTap,
    this.onQuickKdsTap,
    this.trailingActions = const [],
    this.scrollProgress = 0.0,
  });

  final String title;
  final String? subtitle;
  final bool showDashboardClock;
  final CloudSyncStatus cloudStatus;
  final bool showCompactCloudPill;
  final String? cloudEndpointOverride;
  final FutureOr<void> Function()? onCloudPillTap;
  final VoidCallback? onToggleTheme;
  final VoidCallback? onDirectBillTap;
  final FutureOr<void> Function()? onLockTerminal;
  final FutureOr<void> Function()? onLogout;
  final UserAccount? currentUser;
  final String restaurantName;
  final VoidCallback? onProfileTap;
  final VoidCallback? onRestaurantProfileTap;
  final bool isProfileActive;
  final int activeTablesCount;
  final int totalTablesCount;
  final int activeKotsCount;
  final VoidCallback? onQuickTablesTap;
  final VoidCallback? onQuickKdsTap;
  final List<Widget> trailingActions;
  final PgGlobalSearchIndex searchIndex;
  final ValueChanged<PgSearchHit> onSearchSelect;
  final FocusNode? searchFocusNode;
  final List<String> recentSearches;
  final ValueChanged<String>? onRecordRecentSearch;
  final VoidCallback? onClearRecentSearches;
  final double scrollProgress;

  Widget _floatingElementShell({
    required BuildContext context,
    required Widget child,
    EdgeInsets floatingPadding = const EdgeInsets.symmetric(
      horizontal: 10,
      vertical: 5,
    ),
    double radius = 16,
  }) {
    final tokens = context.pgTokens;
    final t = scrollProgress.clamp(0.0, 1.0);
    final glassFill = tokens.isDark
        ? tokens.surfaceCard.withValues(alpha: 0.78)
        : Colors.white.withValues(alpha: 0.82);
    final glassBorder = tokens.isDark
        ? Colors.white.withValues(alpha: 0.13)
        : Colors.black.withValues(alpha: 0.08);
    final blurSigma = ui.lerpDouble(0.0, 24.0, t)!;

    final inner = Container(
      padding: EdgeInsets.lerp(EdgeInsets.zero, floatingPadding, t),
      decoration: BoxDecoration(
        color: Color.lerp(Colors.transparent, glassFill, t),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: Color.lerp(Colors.transparent, glassBorder, t)!,
        ),
      ),
      child: child,
    );

    final blurred = blurSigma > 0.25
        ? ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
              child: inner,
            ),
          )
        : inner;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: t > 0.02
            ? [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: (tokens.isDark ? 0.44 : 0.10) * t,
                  ),
                  blurRadius: 20 * t,
                  offset: Offset(0, 7 * t),
                ),
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: (tokens.isDark ? 0.24 : 0.04) * t,
                  ),
                  blurRadius: 5 * t,
                  offset: Offset(0, 1.5 * t),
                ),
              ]
            : const [],
      ),
      child: blurred,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
    final fastDur = PgMotion.duration(context, PgMotion.fast);
    final t = scrollProgress.clamp(0.0, 1.0);
    final isFloating = t > 0.25;
    final subtitleVisibility = (1.0 - t * 1.65).clamp(0.0, 1.0);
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

    return SizedBox(
      height: 72,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availWidth = constraints.maxWidth;
          final showQuickTables =
              onQuickTablesTap != null &&
              totalTablesCount > 0 &&
              availWidth >= 1140;
          final showQuickKds =
              onQuickKdsTap != null &&
              activeKotsCount > 0 &&
              availWidth >= 1060;
          final showQuickBill = onDirectBillTap != null && availWidth >= 900;
          final showCloudLabel = availWidth >= 1080;
          final showProfileName = currentUser != null && availWidth >= 1150;
          final showLockButton = onLockTerminal != null && availWidth >= 960;
          final searchIdle = availWidth >= 1280
              ? 236.0
              : (availWidth >= 1140 ? 196.0 : 172.0);
          final searchFocused = availWidth >= 1280
              ? 304.0
              : (availWidth >= 1140 ? 244.0 : 212.0);

          final titleBlock = _floatingElementShell(
            context: context,
            floatingPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 7,
            ),
            radius: 18,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (t > 0.05)
                      Opacity(
                        opacity: t,
                        child: Container(
                          width: 6 * t,
                          height: 6 * t,
                          margin: EdgeInsets.only(right: 8 * t),
                          decoration: BoxDecoration(
                            color: agave,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    Flexible(
                      child: Text(
                        title,
                        style: TextStyle.lerp(
                          AppTextStyles.h2.copyWith(color: tokens.textPrimary),
                          AppTextStyles.h3.copyWith(color: tokens.textPrimary),
                          t,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                if (hasSubtitle && subtitleVisibility > 0.01)
                  ClipRect(
                    child: Align(
                      alignment: Alignment.topLeft,
                      heightFactor: subtitleVisibility,
                      child: Opacity(
                        opacity: subtitleVisibility,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: showDashboardClock
                              ? const _DashboardClockSubtitle()
                              : Text(
                                  subtitle!,
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 12,
                                    color: tokens.textSecondary,
                                    fontFeatures: AppTextStyles.tabular,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );

          final searchIsland = _floatingElementShell(
            context: context,
            floatingPadding: const EdgeInsets.all(4),
            radius: 999,
            child: PgGlobalSearchBar(
              index: searchIndex,
              focusNode: searchFocusNode,
              recentQueries: recentSearches,
              onRecordRecent: onRecordRecentSearch,
              onClearRecent: onClearRecentSearches,
              onSelect: onSearchSelect,
              isFloating: isFloating,
              idleWidth: searchIdle,
              focusedWidth: searchFocused,
            ),
          );

          final utilitiesIsland = _floatingElementShell(
            context: context,
            floatingPadding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 5,
            ),
            radius: 999,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showQuickTables) ...[
                  _HeaderQuickActionPill(
                    key: const Key('header_quick_tables_btn'),
                    tooltip:
                        'Open Live Floor Plan ($activeTablesCount/$totalTablesCount active)',
                    icon: LucideIcons.grid,
                    label: '$activeTablesCount/$totalTablesCount',
                    accentColor: activeTablesCount > 0
                        ? tokens.success
                        : tokens.textSecondary,
                    highlight: activeTablesCount > 0,
                    onTap: onQuickTablesTap!,
                  ),
                  const SizedBox(width: 6),
                ],
                if (showQuickKds) ...[
                  _HeaderQuickActionPill(
                    key: const Key('header_quick_kds_btn'),
                    tooltip: 'Open Kitchen KDS ($activeKotsCount active KOTs)',
                    icon: LucideIcons.chefHat,
                    label: '$activeKotsCount',
                    accentColor: tokens.secondary,
                    highlight: true,
                    onTap: onQuickKdsTap!,
                  ),
                  const SizedBox(width: 6),
                ],
                if (showQuickBill) ...[
                  _HeaderQuickActionPill(
                    key: const Key('header_quick_bill_btn'),
                    tooltip: 'Quick Direct Bill (F2)',
                    icon: LucideIcons.plus,
                    label: 'Quick Bill',
                    accentColor: agave,
                    highlight: true,
                    onTap: onDirectBillTap!,
                  ),
                  const SizedBox(width: 6),
                ],
                ...trailingActions,
                if (onToggleTheme != null) ...[
                  if (trailingActions.isNotEmpty) const SizedBox(width: 6),
                  Tooltip(
                    message: tokens.isDark
                        ? 'Switch to Light Mode'
                        : 'Switch to Dark Mode',
                    child: Builder(
                      builder: (btnCtx) {
                        final accentColor = PgThemeRevealPalette.iconColorFor(
                          isDark: tokens.isDark,
                        );
                        return PgAsyncInkWell(
                          key: const Key('shell_theme_toggle_btn'),
                          onTap: () => PgThemeReveal.trigger(
                            btnCtx,
                            targetBrightness: tokens.isDark
                                ? Brightness.light
                                : Brightness.dark,
                            onSwitchTheme: onToggleTheme!,
                          ),
                          debounceCooldown: Duration.zero,
                          borderRadius: AppRadius.pillBorder,
                          hoverColor: accentColor.withValues(alpha: 0.10),
                          showProgressBar: false,
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(
                              5,
                              4,
                              AppSpacing.md,
                              4,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.surfaceCard,
                              borderRadius: AppRadius.pillBorder,
                              border: Border.all(
                                color: PgThemeRevealPalette.borderTintFor(
                                  isDark: tokens.isDark,
                                ),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color:
                                        PgThemeRevealPalette.iconBadgeTintFor(
                                          isDark: tokens.isDark,
                                        ),
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: PgThemeToggleIcon(
                                    isDark: tokens.isDark,
                                    size: 14,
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
                        );
                      },
                    ),
                  ),
                ],
                if (showCompactCloudPill) ...[
                  const SizedBox(width: 6),
                  Tooltip(
                    message:
                        cloudEndpointOverride ?? cloudStatus.displayEndpoint,
                    child: PgAsyncInkWell(
                      onTap: onCloudPillTap,
                      borderRadius: AppRadius.pillBorder,
                      showProgressBar: false,
                      child: AnimatedContainer(
                        duration: fastDur,
                        padding: EdgeInsets.symmetric(
                          horizontal: showCloudLabel ? 10 : 9,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.isDark
                              ? tokens.surfaceElevated.withValues(alpha: 0.72)
                              : tokens.surfaceLowest,
                          borderRadius: AppRadius.pillBorder,
                          border: Border.all(
                            color: tokens.border.withValues(alpha: 0.75),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _LanPulseDot(
                              color: statusColor,
                              active: cloudStatus.isOnline,
                            ),
                            if (showCloudLabel) ...[
                              const SizedBox(width: 7),
                              Text(
                                statusLabel,
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 11.5,
                                  color: tokens.textPrimary,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: AppTextStyles.tabular,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                if (showLockButton) ...[
                  const SizedBox(width: 6),
                  Tooltip(
                    message: 'Lock terminal',
                    child: PgAsyncInkWell(
                      key: const Key('header_quick_lock_btn'),
                      onTap: onLockTerminal,
                      borderRadius: AppRadius.pillBorder,
                      showProgressBar: false,
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: tokens.isDark
                              ? tokens.surfaceElevated.withValues(alpha: 0.72)
                              : tokens.surfaceLowest,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: tokens.border.withValues(alpha: 0.75),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          LucideIcons.lock,
                          size: 14,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
                if (currentUser != null) ...[
                  const SizedBox(width: 6),
                  _HeaderProfileHoverMenu(
                    currentUser: currentUser!,
                    restaurantName: restaurantName,
                    isProfileActive: isProfileActive,
                    showProfileName: showProfileName,
                    onProfileTap: onProfileTap,
                    onRestaurantProfileTap: onRestaurantProfileTap,
                    onToggleTheme: onToggleTheme,
                    onLockTerminal: onLockTerminal,
                    onLogout: onLogout,
                  ),
                ],
              ],
            ),
          );

          return Container(
            key: const Key('shell_desktop_header_surface'),
            padding: EdgeInsets.lerp(
              const EdgeInsets.symmetric(horizontal: AppSpacing.xl, vertical: 8),
              const EdgeInsets.fromLTRB(18, 8, 18, 6),
              t,
            ),
            decoration: BoxDecoration(
              color: Color.lerp(
                tokens.canvas,
                tokens.canvas.withValues(alpha: 0.0),
                t,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: titleBlock,
                  ),
                ),
                const SizedBox(width: 10),
                searchIsland,
                const SizedBox(width: 10),
                utilitiesIsland,
              ],
            ),
          );
        },
      ),
    );
  }
}

class _HeaderQuickActionPill extends StatelessWidget {
  const _HeaderQuickActionPill({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.label,
    required this.accentColor,
    required this.onTap,
    this.highlight = false,
  });

  final String tooltip;
  final IconData icon;
  final String label;
  final Color accentColor;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Tooltip(
      message: tooltip,
      child: PgAsyncInkWell(
        onTap: onTap,
        borderRadius: AppRadius.pillBorder,
        hoverColor: accentColor.withValues(alpha: 0.12),
        showProgressBar: false,
        child: AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.fast),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
          decoration: BoxDecoration(
            color: highlight
                ? accentColor.withValues(alpha: tokens.isDark ? 0.18 : 0.11)
                : tokens.surfaceLowest,
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: highlight
                  ? accentColor.withValues(alpha: tokens.isDark ? 0.42 : 0.30)
                  : tokens.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13.5, color: accentColor),
              const SizedBox(width: 5),
              Text(
                label,
                style: AppTextStyles.caption.copyWith(
                  fontSize: 11.5,
                  color: highlight ? accentColor : tokens.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
            ],
          ),
        ),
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
    required this.restaurantName,
    required this.currentRoute,
    required this.items,
    required this.onNavigate,
    this.restaurantLogoBase64,
    this.onCollapseToggle,
    this.onRestaurantProfileTap,
  });

  final String restaurantName;
  final String? restaurantLogoBase64;
  final String currentRoute;
  final List<PgNavItem> items;
  final ValueChanged<String> onNavigate;
  final VoidCallback? onCollapseToggle;
  final VoidCallback? onRestaurantProfileTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final isRestoProfileActive = _matchesShellRoute(currentRoute, '/profile');

    return Material(
      color: tokens.canvas,
      child: Column(
        children: [
            // Top transparent theme-adaptive Dawatos logo + collapse toggle.
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md + 4,
                AppSpacing.sm + 2,
                AppSpacing.sm + 2,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      label: 'Dawatos',
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                          key: const Key('sidebar_brand_logo'),
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              DawatosEmblem(
                                width: 34,
                                inverted: tokens.isDark,
                              ),
                              const SizedBox(width: 8),
                              DawatosWordmark(
                                height: 18,
                                inverted: tokens.isDark,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (onCollapseToggle != null)
                    IconButton(
                      key: const Key('sidebar_collapse_btn'),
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
            Expanded(
              child: Builder(
                builder: (context) {
                  final sidebarItems = onRestaurantProfileTap != null
                      ? items.where((i) => i.route != '/profile').toList()
                      : items;
                  final sections = _groupSidebarItems(sidebarItems);
                  return ScrollConfiguration(
                    behavior: ScrollConfiguration.of(
                      context,
                    ).copyWith(scrollbars: false),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.sm,
                        AppSpacing.md,
                        AppSpacing.lg,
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
                              isSelected: _isNavItemActive(
                                currentRoute,
                                item,
                                items,
                              ),
                              onTap: () => onNavigate(item.route),
                            ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
            // Bottom clickable Restaurant Name footer -> opens Resto Profile.
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.xs,
                AppSpacing.md,
                AppSpacing.md,
              ),
              child: _SidebarRestaurantFooter(
                restaurantName: restaurantName,
                logoBase64: restaurantLogoBase64,
                isActive: isRestoProfileActive,
                onTap: onRestaurantProfileTap,
              ),
            ),
          ],
      ),
    );
  }
}

class _SidebarTile extends StatefulWidget {
  const _SidebarTile({
    required this.item,
    required this.isSelected,
    required this.onTap,
  });

  final PgNavItem item;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  State<_SidebarTile> createState() => _SidebarTileState();
}

class _SidebarTileState extends State<_SidebarTile>
    with TickerProviderStateMixin {
  late final AnimationController _anim;
  late final AnimationController _floatCtrl;
  late final Animation<double> _curved;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 185),
      reverseDuration: const Duration(milliseconds: 120),
    );
    _floatCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    );
    _curved = CurvedAnimation(
      parent: _anim,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeOut,
    );
  }

  @override
  void dispose() {
    _floatCtrl.dispose();
    _anim.dispose();
    super.dispose();
  }

  void _syncFloatLoop(bool active) {
    if (active && PgMotion.shouldAnimateAmbient(context)) {
      if (!_floatCtrl.isAnimating) {
        _floatCtrl.repeat();
      }
    } else if (_floatCtrl.isAnimating) {
      _floatCtrl.stop();
      _floatCtrl.value = 0.0;
    }
  }

  void _setHovered(bool value) {
    if (_hovered == value) return;
    setState(() => _hovered = value);
    if (value) {
      _syncFloatLoop(true);
      if (PgMotion.reduced(context)) {
        _anim.value = 1.0;
      } else {
        _anim.forward();
      }
    } else {
      if (PgMotion.reduced(context) || PgMotion.isTestEnvironment) {
        _syncFloatLoop(false);
        _anim.value = 0.0;
      } else {
        _anim.reverse().whenComplete(() {
          if (mounted && !_hovered) {
            _syncFloatLoop(false);
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
    final brass = PgThemeRevealPalette.brassFor(isDark: tokens.isDark);
    final item = widget.item;
    final isSelected = widget.isSelected;
    final hovered = _hovered;
    final Color selectedBg = agave.withValues(
      alpha: tokens.isDark ? 0.20 : 0.13,
    );
    final Color hoveredBg = agave.withValues(
      alpha: tokens.isDark ? 0.14 : 0.09,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: RepaintBoundary(
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => _setHovered(true),
          onExit: (_) => _setHovered(false),
          child: PgAsyncInkWell(
            key: ValueKey('sidebar_tile_${item.route}'),
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(14),
            showProgressBar: false,
            hoverColor: Colors.transparent,
            child: AnimatedBuilder(
              animation: Listenable.merge([_curved, _floatCtrl]),
              builder: (context, _) {
                final t = _curved.value.clamp(0.0, 1.0);
                final phase = _floatCtrl.value * 2.0 * math.pi;
                final ambientBob = _floatCtrl.isAnimating
                    ? math.sin(phase) * 1.1 * t
                    : 0.0;
                final glideX = t * 2.2;
                final iconScale = 1.0 + (0.09 * t);
                final bgColor = isSelected
                    ? selectedBg
                    : Color.lerp(Colors.transparent, hoveredBg, t)!;
                final borderColor = isSelected
                    ? agave.withValues(alpha: tokens.isDark ? 0.44 : 0.30)
                    : agave.withValues(
                        alpha: (tokens.isDark ? 0.28 : 0.20) * t,
                      );
                final activeIconColor = isSelected
                    ? agave
                    : Color.lerp(tokens.textSecondary, agave, t)!;

                return Transform.translate(
                  offset: Offset(glideX, ambientBob),
                  child: CustomPaint(
                    painter: (t > 0.01 || isSelected)
                        ? _LiquidSidebarTilePainter(
                            progress: t,
                            wavePhase: phase,
                            agave: agave,
                            brass: brass,
                            isDark: tokens.isDark,
                            isSelected: isSelected,
                          )
                        : null,
                    child: AnimatedContainer(
                      duration: Duration.zero,
                      height: 42,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                      ),
                      decoration: BoxDecoration(
                        color: bgColor,
                        borderRadius: BorderRadius.circular(14),
                        border: (isSelected || t > 0.01)
                            ? Border.all(color: borderColor)
                            : null,
                      ),
                      child: Row(
                        children: [
                          Transform.scale(
                            scale: iconScale,
                            child: Icon(
                              item.icon,
                              size: 17,
                              color: activeIconColor,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Text(
                              item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.bodyMedium.copyWith(
                                fontSize: 13.5,
                                color: isSelected
                                    ? agave
                                    : (hovered
                                          ? tokens.textPrimary
                                          : tokens.textPrimary.withValues(
                                              alpha: 0.88,
                                            )),
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : (hovered
                                          ? FontWeight.w600
                                          : FontWeight.w500),
                              ),
                            ),
                          ),
                          if (item.badgeCount > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected ? agave : tokens.danger,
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
                                color: hovered ? agave : tokens.textMuted,
                                fontSize: 10,
                                fontWeight: hovered
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints the matching Agave Teal & Antique Brass liquid hover ripple,
/// translucent water sheen, specular top highlight, and gradient water rim
/// on full-view sidebar tiles (mirroring the collapsed rail water-drop style).
class _LiquidSidebarTilePainter extends CustomPainter {
  const _LiquidSidebarTilePainter({
    required this.progress,
    required this.wavePhase,
    required this.agave,
    required this.brass,
    required this.isDark,
    required this.isSelected,
  });

  final double progress;
  final double wavePhase;
  final Color agave;
  final Color brass;
  final bool isDark;
  final bool isSelected;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(14));

    final hoverT = progress.clamp(0.0, 1.0);
    final effectT = isSelected ? math.max(hoverT, 0.55) : hoverT;
    if (effectT <= 0.005) return;

    canvas.save();
    canvas.clipRRect(rrect);

    // 1. Refractive liquid Agave Teal -> Antique Brass body sheen sweeping across tile.
    final sheenShift = math.sin(wavePhase) * 0.12;
    final floodWidth = isSelected
        ? size.width
        : (size.width * (0.28 + 0.72 * hoverT)).clamp(0.0, size.width);
    if (floodWidth > 1) {
      final floodRect = Rect.fromLTWH(0, 0, floodWidth, size.height);
      canvas.drawRect(
        floodRect,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(size.width, size.height),
            [
              agave.withValues(alpha: (isDark ? 0.22 : 0.14) * effectT),
              agave.withValues(alpha: (isDark ? 0.05 : 0.03) * effectT),
              brass.withValues(alpha: (isDark ? 0.14 : 0.09) * effectT),
            ],
            [
              0.0,
              (0.48 + sheenShift).clamp(0.25, 0.75),
              1.0,
            ],
          ),
      );
    }

    // 3. Expanding water ripple ring + living radial glow anchored at the icon.
    if (hoverT > 0.01) {
      final iconCenter = Offset(20.5, size.height / 2);
      final baseR = size.height * 0.46;
      final ringAlpha = ((1.0 - hoverT) * (isDark ? 0.50 : 0.38)).clamp(
        0.0,
        1.0,
      );
      if (ringAlpha > 0.01) {
        canvas.drawCircle(
          iconCenter,
          baseR * (0.65 + 0.95 * hoverT),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6 * (1.0 - hoverT * 0.45)
            ..color = agave.withValues(alpha: ringAlpha),
        );
      }

      final pulse = 0.5 + 0.5 * math.sin(wavePhase);
      canvas.drawCircle(
        iconCenter,
        baseR * (1.05 + 0.14 * pulse),
        Paint()
          ..shader = ui.Gradient.radial(
            iconCenter,
            baseR * 1.45,
            [
              agave.withValues(alpha: (isDark ? 0.24 : 0.15) * hoverT),
              brass.withValues(alpha: (isDark ? 0.09 : 0.05) * hoverT),
              Colors.transparent,
            ],
            const [0.0, 0.62, 1.0],
          ),
      );
    }

    // 4. Crisp upper specular water-surface highlight bar.
    final highlightRect = Rect.fromLTWH(12, 2.0, size.width - 24, 6.5);
    if (highlightRect.width > 8) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(highlightRect, const Radius.circular(6)),
        Paint()
          ..shader = ui.Gradient.linear(
            highlightRect.topLeft,
            highlightRect.bottomLeft,
            [
              Colors.white.withValues(
                alpha: (isDark ? 0.16 : 0.58) * effectT,
              ),
              Colors.white.withValues(alpha: 0.0),
            ],
          ),
      );
    }

    canvas.restore();

    // 5. Luminous Agave Teal -> Antique Brass water-rim stroke.
    canvas.drawRRect(
      rrect.deflate(0.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 1.4 : 1.1
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(size.width, size.height),
          [
            agave.withValues(alpha: (isDark ? 0.68 : 0.52) * effectT),
            brass.withValues(alpha: (isDark ? 0.42 : 0.32) * effectT),
          ],
        ),
    );
  }

  @override
  bool shouldRepaint(_LiquidSidebarTilePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.wavePhase != wavePhase ||
      oldDelegate.isSelected != isSelected ||
      oldDelegate.isDark != isDark ||
      oldDelegate.agave != agave ||
      oldDelegate.brass != brass;
}

class _CompactRail extends StatelessWidget {
  const _CompactRail({
    super.key,
    required this.restaurantName,
    required this.currentRoute,
    required this.items,
    required this.onNavigate,
    required this.onExpandToggle,
    this.restaurantLogoBase64,
    this.onRestaurantProfileTap,
  });

  final String restaurantName;
  final String? restaurantLogoBase64;
  final String currentRoute;
  final List<PgNavItem> items;
  final ValueChanged<String> onNavigate;
  final VoidCallback onExpandToggle;
  final VoidCallback? onRestaurantProfileTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final isRestoActive = _matchesShellRoute(currentRoute, '/profile');

    return Material(
      color: tokens.canvas,
      child: Column(
        children: [
          const SizedBox(height: AppSpacing.md),
          Tooltip(
            message: 'Expand navigation',
            child: PgAsyncInkWell(
              key: const Key('sidebar_expand_btn'),
              onTap: onExpandToggle,
              borderRadius: BorderRadius.circular(12),
              showProgressBar: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 6,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DawatosEmblem(
                      key: const Key('compact_rail_brand_logo'),
                      width: 30,
                      inverted: tokens.isDark,
                    ),
                    const SizedBox(height: 4),
                    Icon(
                      LucideIcons.panelLeftOpen,
                      size: 13,
                      color: tokens.textMuted,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Expanded(
            child: Builder(
              builder: (context) {
                final railItems = onRestaurantProfileTap != null
                    ? items.where((i) => i.route != '/profile').toList()
                    : items;
                return ScrollConfiguration(
                  behavior: ScrollConfiguration.of(
                    context,
                  ).copyWith(scrollbars: false),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                      0,
                      AppSpacing.sm,
                      0,
                      AppSpacing.md,
                    ),
                    children: [
                      for (final item in railItems)
                        _CompactRailHoverTile(
                          key: ValueKey('compact_rail_item_${item.route}'),
                          item: item,
                          isSelected: _isNavItemActive(
                            currentRoute,
                            item,
                            items,
                          ),
                          onTap: () => onNavigate(item.route),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              0,
              AppSpacing.xs,
              0,
              AppSpacing.md,
            ),
            child: _CompactRailHoverTile(
              key: const Key('compact_rail_restaurant_profile_btn'),
              item: PgNavItem(
                route: '/profile',
                label: restaurantName,
                icon: LucideIcons.store,
              ),
              isSelected: isRestoActive,
              onTap: onRestaurantProfileTap ?? () {},
              customIcon: _SidebarRestaurantAvatar(
                restaurantName: restaurantName,
                logoBase64: restaurantLogoBase64,
                size: 28,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Collapsed sidebar icon tile that instantaneously glides out a full-sidebar-style
/// frosted pill showing ONLY that hovered link's name, badge, and shortcut.
class _CompactRailHoverTile extends StatefulWidget {
  const _CompactRailHoverTile({
    super.key,
    required this.item,
    required this.isSelected,
    required this.onTap,
    this.customIcon,
  });

  final PgNavItem item;
  final bool isSelected;
  final VoidCallback onTap;
  final Widget? customIcon;

  @override
  State<_CompactRailHoverTile> createState() => _CompactRailHoverTileState();
}

class _CompactRailHoverTileState extends State<_CompactRailHoverTile>
    with TickerProviderStateMixin {
  final OverlayPortalController _flyoutCtrl = OverlayPortalController();
  final LayerLink _link = LayerLink();
  late final AnimationController _anim;
  late final AnimationController _floatCtrl;
  late final Animation<double> _curved;
  bool _iconHovered = false;
  bool _pillHovered = false;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 185),
      reverseDuration: const Duration(milliseconds: 120),
    );
    _floatCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    );
    _curved = CurvedAnimation(
      parent: _anim,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeOut,
    );
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _floatCtrl.dispose();
    _anim.dispose();
    super.dispose();
  }

  void _syncFloatLoop(bool active) {
    if (active && PgMotion.shouldAnimateAmbient(context)) {
      if (!_floatCtrl.isAnimating) {
        _floatCtrl.repeat();
      }
    } else if (_floatCtrl.isAnimating) {
      _floatCtrl.stop();
      _floatCtrl.value = 0.0;
    }
  }

  void _syncHover() {
    _hideTimer?.cancel();
    if (_iconHovered || _pillHovered) {
      if (!_flyoutCtrl.isShowing) {
        _flyoutCtrl.show();
      }
      _syncFloatLoop(true);
      if (PgMotion.reduced(context)) {
        _anim.value = 1.0;
      } else {
        _anim.forward();
      }
    } else {
      final delay = PgMotion.isTestEnvironment
          ? Duration.zero
          : const Duration(milliseconds: 75);
      void startHide() {
        if (!mounted || _iconHovered || _pillHovered) return;
        if (PgMotion.reduced(context) || PgMotion.isTestEnvironment) {
          _syncFloatLoop(false);
          _anim.value = 0.0;
          if (_flyoutCtrl.isShowing) _flyoutCtrl.hide();
        } else {
          _anim.reverse().whenComplete(() {
            if (mounted &&
                !_iconHovered &&
                !_pillHovered &&
                _flyoutCtrl.isShowing) {
              _syncFloatLoop(false);
              _flyoutCtrl.hide();
            }
          });
        }
      }

      if (delay == Duration.zero) {
        startHide();
      } else {
        _hideTimer = Timer(delay, startHide);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
    final brass = PgThemeRevealPalette.brassFor(isDark: tokens.isDark);
    final item = widget.item;
    final isSelected = widget.isSelected;
    final hovered = _iconHovered || _pillHovered;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: 3,
      ),
      child: OverlayPortal(
        controller: _flyoutCtrl,
        overlayChildBuilder: (overlayCtx) {
          final overlayTokens = overlayCtx.pgTokens;
          final overlayAgave = PgThemeRevealPalette.agaveFor(
            isDark: overlayTokens.isDark,
          );
          final overlayBrass = PgThemeRevealPalette.brassFor(
            isDark: overlayTokens.isDark,
          );

          return CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: Alignment.centerRight,
            followerAnchor: Alignment.centerLeft,
            offset: const Offset(-4, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                  onEnter: (_) {
                    _pillHovered = true;
                    _syncHover();
                  },
                  onExit: (_) {
                    _pillHovered = false;
                    _syncHover();
                  },
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_curved, _floatCtrl]),
                    builder: (context, child) {
                      final rawT = _curved.value;
                      final t = rawT.clamp(0.0, 1.0);
                      final phase = _floatCtrl.value * 2.0 * math.pi;
                      final ambientBob = _floatCtrl.isAnimating
                          ? math.sin(phase) * 2.4 * t
                          : 0.0;
                      final stretchX = (0.35 + 0.65 * rawT).clamp(0.35, 1.08);
                      final stretchY = (0.68 + 0.32 * rawT).clamp(0.68, 1.04);

                      return RepaintBoundary(
                        child: Opacity(
                          opacity: (t * 1.15).clamp(0.0, 1.0),
                          child: Transform.translate(
                            offset: Offset(-10.0 * (1.0 - t), ambientBob),
                            child: Transform(
                              alignment: Alignment.centerLeft,
                              transform: Matrix4.diagonal3Values(
                                stretchX,
                                stretchY,
                                1.0,
                              ),
                              child: ClipPath(
                                clipper: _LiquidWaterDropClipper(
                                  progress: t,
                                  wavePhase: phase,
                                ),
                                child: CustomPaint(
                                  painter: _LiquidWaterDropPainter(
                                    progress: t,
                                    wavePhase: phase,
                                    fillColor: overlayTokens.isDark
                                        ? overlayTokens.surfaceCard.withValues(
                                            alpha: 0.94,
                                          )
                                        : Colors.white.withValues(alpha: 0.96),
                                    agave: overlayAgave,
                                    brass: overlayBrass,
                                    isDark: overlayTokens.isDark,
                                    isSelected: isSelected,
                                  ),
                                  child: child,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: ValueKey('compact_rail_flyout_${item.route}'),
                        onTap: () {
                          _iconHovered = false;
                          _pillHovered = false;
                          _syncFloatLoop(false);
                          if (_flyoutCtrl.isShowing) _flyoutCtrl.hide();
                          widget.onTap();
                        },
                        borderRadius: BorderRadius.circular(20),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: 44,
                            maxHeight: 44,
                            maxWidth: 248,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(26, 0, 16, 0),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Icon(
                                  item.icon,
                                  size: 16,
                                  color: isSelected
                                      ? overlayAgave
                                      : overlayTokens.textSecondary,
                                ),
                                const SizedBox(width: 9),
                                Flexible(
                                  fit: FlexFit.loose,
                                  child: Text(
                                    item.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      fontSize: 13.5,
                                      color: isSelected
                                          ? overlayAgave
                                          : overlayTokens.textPrimary,
                                      fontWeight: isSelected
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (item.badgeCount > 0) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? overlayAgave
                                          : overlayTokens.danger,
                                      borderRadius: AppRadius.pillBorder,
                                    ),
                                    child: Text(
                                      '${item.badgeCount}',
                                      style: AppTextStyles.monoSmall.copyWith(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ] else if (item.shortcutHint != null) ...[
                                  const SizedBox(width: 8),
                                  Text(
                                    item.shortcutHint!,
                                    style: AppTextStyles.monoSmall.copyWith(
                                      color: overlayTokens.textMuted,
                                      fontSize: 10,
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
                ),
              ),
            );
        },
        child: CompositedTransformTarget(
          link: _link,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) {
              setState(() => _iconHovered = true);
              _syncHover();
            },
            onExit: (_) {
              setState(() => _iconHovered = false);
              _syncHover();
            },
            child: RepaintBoundary(
              child: PgAsyncInkWell(
                onTap: widget.onTap,
                borderRadius: BorderRadius.circular(14),
                showProgressBar: false,
                hoverColor: Colors.transparent,
                child: AnimatedBuilder(
                  animation: Listenable.merge([_anim, _floatCtrl]),
                  builder: (context, iconChild) {
                    final t = _anim.value.clamp(0.0, 1.0);
                    final phase = _floatCtrl.value * 2.0 * math.pi;
                    return CustomPaint(
                      painter: t > 0.01
                          ? _LiquidIconRipplePainter(
                              progress: t,
                              wavePhase: phase,
                              agave: agave,
                              brass: brass,
                              isDark: tokens.isDark,
                            )
                          : null,
                      child: Container(
                        height: 44,
                        decoration: BoxDecoration(
                          color: isSelected
                              ? agave.withValues(
                                  alpha: tokens.isDark ? 0.20 : 0.13,
                                )
                              : agave.withValues(
                                  alpha: (tokens.isDark ? 0.14 : 0.09) * t,
                                ),
                          borderRadius: BorderRadius.circular(14),
                          border: (isSelected || t > 0.01)
                              ? Border.all(
                                  color: agave.withValues(
                                    alpha: isSelected
                                        ? (tokens.isDark ? 0.44 : 0.30)
                                        : (tokens.isDark ? 0.28 : 0.20) * t,
                                  ),
                                )
                              : null,
                        ),
                        child: iconChild,
                      ),
                    );
                  },
                  child: Center(
                    child: AnimatedScale(
                      scale: hovered ? 1.11 : 1.0,
                      duration: PgMotion.duration(context, PgMotion.fast),
                      curve: Curves.easeOutCubic,
                      child:
                          widget.customIcon ??
                          _NavBadgeIcon(
                            icon: item.icon,
                            badgeCount: item.badgeCount,
                            color: isSelected
                                ? agave
                                : (hovered ? agave : tokens.textSecondary),
                            selectedOnBrand: isSelected,
                          ),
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

/// Builds the organic liquid water-droplet path flowing seamlessly out of a
/// hovered collapsed-rail icon into the floating pill capsule.
Path _buildLiquidWaterDropPath(
  Size size, {
  required double progress,
  required double wavePhase,
}) {
  final w = size.width;
  final h = size.height;
  if (w <= 20 || h <= 8) {
    return Path()..addRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(h / 2)),
    );
  }

  final cy = h / 2;
  final pillLeft = 17.0;
  final r = math.min(h / 2, (w - pillLeft) / 2);
  final wave = math.sin(wavePhase) * 1.3 * progress;
  final neckPinch = (6.0 + 2.5 * (1.0 - progress)).clamp(4.0, 9.5);
  final tipHalfH = (8.5 + 3.0 * (1.0 - progress)).clamp(7.0, 12.0);

  return Path()
    // Start at the icon-side liquid anchor tip (organic rounded water meniscus)
    ..moveTo(0, cy - tipHalfH * 0.55)
    ..quadraticBezierTo(0, cy - tipHalfH, 5.5, cy - neckPinch + wave * 0.35)
    // Concave liquid surface-tension upper bridge swelling into the floating pill
    ..cubicTo(
      pillLeft * 0.55,
      cy - neckPinch + 1.5 + wave,
      pillLeft * 0.78,
      0.5,
      pillLeft + r,
      0.5,
    )
    // Top edge of the floating droplet capsule
    ..lineTo(w - r, 0.5)
    // Right semicircular water-drop cap
    ..arcToPoint(
      Offset(w - r, h - 0.5),
      radius: Radius.circular(r),
      clockwise: true,
    )
    // Bottom edge of capsule
    ..lineTo(pillLeft + r, h - 0.5)
    // Concave liquid surface-tension lower bridge pulling back into the icon
    ..cubicTo(
      pillLeft * 0.78,
      h - 0.5,
      pillLeft * 0.55,
      cy + neckPinch - 1.5 + wave,
      5.5,
      cy + neckPinch + wave * 0.35,
    )
    ..quadraticBezierTo(0, cy + tipHalfH, 0, cy + tipHalfH * 0.55)
    ..close();
}

class _LiquidWaterDropClipper extends CustomClipper<Path> {
  const _LiquidWaterDropClipper({
    required this.progress,
    required this.wavePhase,
  });

  final double progress;
  final double wavePhase;

  @override
  Path getClip(Size size) => _buildLiquidWaterDropPath(
    size,
    progress: progress,
    wavePhase: wavePhase,
  );

  @override
  bool shouldReclip(_LiquidWaterDropClipper oldClipper) =>
      oldClipper.progress != progress || oldClipper.wavePhase != wavePhase;
}

class _LiquidWaterDropPainter extends CustomPainter {
  const _LiquidWaterDropPainter({
    required this.progress,
    required this.wavePhase,
    required this.fillColor,
    required this.agave,
    required this.brass,
    required this.isDark,
    required this.isSelected,
  });

  final double progress;
  final double wavePhase;
  final Color fillColor;
  final Color agave;
  final Color brass;
  final bool isDark;
  final bool isSelected;

  @override
  void paint(Canvas canvas, Size size) {
    final path = _buildLiquidWaterDropPath(
      size,
      progress: progress,
      wavePhase: wavePhase,
    );

    // 1. Lightweight feathered depth rim (avoids expensive per-frame drawShadow).
    canvas.save();
    canvas.translate(0, 1.5);
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.30 : 0.08)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0,
    );
    canvas.restore();

    // 2. Frosted translucent liquid body fill.
    canvas.drawPath(
      path,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill,
    );

    // 3. Subtle refractive water tint gradient from icon meniscus to pill tip.
    final sheenShift = (math.sin(wavePhase) * 0.12);
    final liquidTint = Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, 0),
        Offset(size.width, size.height),
        [
          agave.withValues(alpha: isDark ? 0.24 : 0.16),
          agave.withValues(alpha: isDark ? 0.06 : 0.04),
          brass.withValues(alpha: isDark ? 0.14 : 0.09),
        ],
        [
          0.0,
          (0.48 + sheenShift).clamp(0.25, 0.75),
          1.0,
        ],
      );
    canvas.drawPath(path, liquidTint);

    // 4. Crisp upper specular water-surface highlight arc.
    final highlightRect = Rect.fromLTWH(20, 2.5, size.width - 36, 7);
    if (highlightRect.width > 8) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(highlightRect, const Radius.circular(6)),
        Paint()
          ..shader = ui.Gradient.linear(
            highlightRect.topLeft,
            highlightRect.bottomLeft,
            [
              Colors.white.withValues(alpha: isDark ? 0.18 : 0.65),
              Colors.white.withValues(alpha: 0.0),
            ],
          ),
      );
    }

    // 5. Luminous Agave Teal -> Antique Brass water-rim stroke.
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isSelected ? 1.45 : 1.15
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(size.width, size.height),
        [
          agave.withValues(alpha: isDark ? 0.72 : 0.56),
          brass.withValues(alpha: isDark ? 0.44 : 0.34),
        ],
      );
    canvas.drawPath(path, rimPaint);
  }

  @override
  bool shouldRepaint(_LiquidWaterDropPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.wavePhase != wavePhase ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.isSelected != isSelected ||
      oldDelegate.isDark != isDark;
}

class _LiquidIconRipplePainter extends CustomPainter {
  const _LiquidIconRipplePainter({
    required this.progress,
    required this.wavePhase,
    required this.agave,
    required this.brass,
    required this.isDark,
  });

  final double progress;
  final double wavePhase;
  final Color agave;
  final Color brass;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseR = size.shortestSide * 0.46;

    // Expanding primary water ripple from the icon on hover entry.
    final ring1Alpha = ((1.0 - progress) * (isDark ? 0.48 : 0.38)).clamp(
      0.0,
      1.0,
    );
    if (ring1Alpha > 0.01) {
      canvas.drawCircle(
        center,
        baseR * (0.72 + 0.68 * progress),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6 * (1.0 - progress * 0.5)
          ..color = agave.withValues(alpha: ring1Alpha),
      );
    }

    // Gentle living water-glow puddle around hovered icon.
    final pulse = 0.5 + 0.5 * math.sin(wavePhase);
    canvas.drawCircle(
      center,
      baseR * (0.88 + 0.10 * pulse),
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          baseR * 1.15,
          [
            agave.withValues(alpha: (isDark ? 0.22 : 0.14) * progress),
            brass.withValues(alpha: (isDark ? 0.08 : 0.05) * progress),
            Colors.transparent,
          ],
          const [0.0, 0.62, 1.0],
        ),
    );
  }

  @override
  bool shouldRepaint(_LiquidIconRipplePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.wavePhase != wavePhase ||
      oldDelegate.isDark != isDark;
}

class _NavBadgeIcon extends StatelessWidget {
  const _NavBadgeIcon({
    required this.icon,
    required this.badgeCount,
    required this.color,
    this.selectedOnBrand = false,
    this.size = 20,
  });

  final IconData icon;
  final int badgeCount;
  final Color color;
  final bool selectedOnBrand;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final baseIcon = Icon(icon, size: size, color: color);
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

/// Interactive PC header Profile pill with a frosted glass hover dropdown menu
/// offering Profile & Settings, Resto Profile, Theme toggle, and confirmation-
/// guarded Lock Terminal & Sign Out actions.
class _HeaderProfileHoverMenu extends StatefulWidget {
  const _HeaderProfileHoverMenu({
    required this.currentUser,
    required this.restaurantName,
    required this.isProfileActive,
    required this.showProfileName,
    this.onProfileTap,
    this.onRestaurantProfileTap,
    this.onToggleTheme,
    this.onLockTerminal,
    this.onLogout,
  });

  final UserAccount currentUser;
  final String restaurantName;
  final bool isProfileActive;
  final bool showProfileName;
  final VoidCallback? onProfileTap;
  final VoidCallback? onRestaurantProfileTap;
  final VoidCallback? onToggleTheme;
  final FutureOr<void> Function()? onLockTerminal;
  final FutureOr<void> Function()? onLogout;

  @override
  State<_HeaderProfileHoverMenu> createState() =>
      _HeaderProfileHoverMenuState();
}

class _HeaderProfileHoverMenuState extends State<_HeaderProfileHoverMenu>
    with SingleTickerProviderStateMixin {
  final OverlayPortalController _menuCtrl = OverlayPortalController();
  final LayerLink _link = LayerLink();
  late final AnimationController _anim;
  late final Animation<double> _curved;
  bool _triggerHovered = false;
  bool _menuHovered = false;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      reverseDuration: const Duration(milliseconds: 120),
    );
    _curved = CurvedAnimation(
      parent: _anim,
      curve: PgMotion.emphasizedDecelerate,
      reverseCurve: PgMotion.emphasizedAccelerate,
    );
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _anim.dispose();
    super.dispose();
  }

  bool get _isOpen => _triggerHovered || _menuHovered;

  void _syncHover() {
    _hideTimer?.cancel();
    if (_isOpen) {
      if (!_menuCtrl.isShowing) {
        _menuCtrl.show();
      }
      if (PgMotion.reduced(context)) {
        _anim.value = 1.0;
      } else {
        _anim.forward();
      }
    } else {
      final delay = PgMotion.isTestEnvironment
          ? Duration.zero
          : const Duration(milliseconds: 140);
      if (delay == Duration.zero) {
        _startHide();
      } else {
        _hideTimer = Timer(delay, _startHide);
      }
    }
  }

  void _startHide() {
    if (!mounted || _isOpen) return;
    if (PgMotion.reduced(context) || PgMotion.isTestEnvironment) {
      _anim.value = 0.0;
      if (_menuCtrl.isShowing) _menuCtrl.hide();
      return;
    }
    _anim.reverse().whenComplete(() {
      if (mounted && !_isOpen && _menuCtrl.isShowing) {
        _menuCtrl.hide();
      }
    });
  }

  void _closeImmediately() {
    _hideTimer?.cancel();
    _triggerHovered = false;
    _menuHovered = false;
    _anim.value = 0.0;
    if (_menuCtrl.isShowing) {
      _menuCtrl.hide();
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
    final brass = PgThemeRevealPalette.brassFor(isDark: tokens.isDark);
    final fastDur = PgMotion.duration(context, PgMotion.fast);
    final user = widget.currentUser;
    final activeOrOpen = widget.isProfileActive || _isOpen;

    return OverlayPortal(
      controller: _menuCtrl,
      overlayChildBuilder: (overlayCtx) {
        final overlayTokens = overlayCtx.pgTokens;
        final overlayAgave = PgThemeRevealPalette.agaveFor(
          isDark: overlayTokens.isDark,
        );
        final overlayBrass = PgThemeRevealPalette.brassFor(
          isDark: overlayTokens.isDark,
        );
        final glassFill = overlayTokens.isDark
            ? overlayTokens.surfaceCard.withValues(alpha: 0.94)
            : Colors.white.withValues(alpha: 0.96);

        return CompositedTransformFollower(
          link: _link,
          showWhenUnlinked: false,
          targetAnchor: Alignment.bottomRight,
          followerAnchor: Alignment.topRight,
          offset: Offset.zero,
          child: Align(
            alignment: Alignment.topRight,
            child: MouseRegion(
              onEnter: (_) {
                setState(() => _menuHovered = true);
                _syncHover();
              },
              onExit: (_) {
                setState(() => _menuHovered = false);
                _syncHover();
              },
              // Top padding bridges the gap from the pill so hover stays seamless.
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: AnimatedBuilder(
                  animation: _curved,
                  builder: (ctx, child) {
                    final v = _curved.value.clamp(0.0, 1.0);
                    return Opacity(
                      opacity: v,
                      child: Transform.translate(
                        offset: Offset(0, -6 * (1.0 - v)),
                        child: Transform.scale(
                          scale: 0.96 + 0.04 * v,
                          alignment: Alignment.topRight,
                          child: child,
                        ),
                      ),
                    );
                  },
                  child: Material(
                    key: const Key('header_profile_dropdown'),
                    type: MaterialType.transparency,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: BackdropFilter(
                        filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                        child: Container(
                          width: 252,
                          decoration: BoxDecoration(
                            color: glassFill,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: overlayTokens.isDark
                                  ? Colors.white.withValues(alpha: 0.13)
                                  : Colors.black.withValues(alpha: 0.09),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: overlayTokens.isDark ? 0.50 : 0.14,
                                ),
                                blurRadius: 24,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // Identity header
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  13,
                                  14,
                                  12,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 38,
                                      height: 38,
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: [
                                            overlayAgave.withValues(
                                              alpha: overlayTokens.isDark
                                                  ? 0.28
                                                  : 0.18,
                                            ),
                                            overlayBrass.withValues(
                                              alpha: overlayTokens.isDark
                                                  ? 0.18
                                                  : 0.12,
                                            ),
                                          ],
                                        ),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: overlayAgave.withValues(
                                            alpha: 0.42,
                                          ),
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        _shellUserInitials(user.displayName),
                                        style: AppTextStyles.label.copyWith(
                                          fontSize: 13,
                                          color: overlayAgave,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            user.displayName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTextStyles.bodyMedium
                                                .copyWith(
                                                  fontSize: 13.5,
                                                  color: overlayTokens
                                                      .textPrimary,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${user.role.label} · @${user.username}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTextStyles.caption
                                                .copyWith(
                                                  fontSize: 11,
                                                  color: overlayTokens
                                                      .textSecondary,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Divider(
                                height: 1,
                                color: overlayTokens.hairlineBorder,
                              ),
                              Padding(
                                padding: const EdgeInsets.all(6),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (widget.onProfileTap != null)
                                      _ProfileDropdownActionRow(
                                        key: const Key(
                                          'profile_menu_my_profile_btn',
                                        ),
                                        icon: LucideIcons.userCog,
                                        label: 'Profile & Settings',
                                        subtitle: 'Account, PIN & preferences',
                                        accent: overlayAgave,
                                        onTap: () {
                                          _closeImmediately();
                                          widget.onProfileTap!();
                                        },
                                      ),
                                    if (widget.onRestaurantProfileTap != null)
                                      _ProfileDropdownActionRow(
                                        key: const Key(
                                          'profile_menu_resto_profile_btn',
                                        ),
                                        icon: LucideIcons.store,
                                        label: 'Resto Profile',
                                        subtitle: widget.restaurantName,
                                        accent: overlayBrass,
                                        onTap: () {
                                          _closeImmediately();
                                          widget.onRestaurantProfileTap!();
                                        },
                                      ),
                                    if (widget.onToggleTheme != null)
                                      Builder(
                                        builder: (themeRowCtx) {
                                          final targetIsLight =
                                              overlayTokens.isDark;
                                          return _ProfileDropdownActionRow(
                                            key: const Key(
                                              'profile_menu_theme_btn',
                                            ),
                                            customIcon: PgThemeToggleIcon(
                                              isDark: overlayTokens.isDark,
                                              size: 15,
                                            ),
                                            label: targetIsLight
                                                ? 'Switch to Light Mode'
                                                : 'Switch to Dark Mode',
                                            accent:
                                                PgThemeRevealPalette.iconColorFor(
                                                  isDark: overlayTokens.isDark,
                                                ),
                                            onTap: () {
                                              final onToggle =
                                                  widget.onToggleTheme!;
                                              PgThemeReveal.trigger(
                                                themeRowCtx,
                                                targetBrightness: targetIsLight
                                                    ? Brightness.light
                                                    : Brightness.dark,
                                                onSwitchTheme: onToggle,
                                              );
                                              _closeImmediately();
                                            },
                                          );
                                        },
                                      ),
                                  ],
                                ),
                              ),
                              Divider(
                                height: 1,
                                color: overlayTokens.hairlineBorder,
                              ),
                              Padding(
                                padding: const EdgeInsets.all(6),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (widget.onLockTerminal != null)
                                      _ProfileDropdownActionRow(
                                        key: const Key('profile_menu_lock_btn'),
                                        icon: LucideIcons.lock,
                                        label: 'Lock Terminal',
                                        subtitle: 'Require PIN to resume',
                                        accent: overlayBrass,
                                        onTap: () {
                                          _closeImmediately();
                                          unawaited(
                                            Future.sync(widget.onLockTerminal!),
                                          );
                                        },
                                      ),
                                    if (widget.onLogout != null)
                                      _ProfileDropdownActionRow(
                                        key: const Key(
                                          'profile_menu_logout_btn',
                                        ),
                                        icon: LucideIcons.logOut,
                                        label: 'Sign Out',
                                        subtitle: 'End current staff session',
                                        accent: overlayTokens.danger,
                                        destructive: true,
                                        onTap: () {
                                          _closeImmediately();
                                          unawaited(
                                            Future.sync(widget.onLogout!),
                                          );
                                        },
                                      ),
                                  ],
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
            ),
          ),
        );
      },
      child: CompositedTransformTarget(
        link: _link,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) {
            setState(() => _triggerHovered = true);
            _syncHover();
          },
          onExit: (_) {
            setState(() => _triggerHovered = false);
            _syncHover();
          },
          child: PgAsyncInkWell(
            key: const Key('header_user_profile_btn'),
            onTap: () {
              _closeImmediately();
              widget.onProfileTap?.call();
            },
            borderRadius: AppRadius.pillBorder,
            hoverColor: agave.withValues(alpha: 0.10),
            showProgressBar: false,
            child: AnimatedContainer(
              duration: fastDur,
              padding: EdgeInsets.fromLTRB(
                4,
                4,
                widget.showProfileName ? 8 : 4,
                4,
              ),
              decoration: BoxDecoration(
                color: activeOrOpen
                    ? agave.withValues(alpha: tokens.isDark ? 0.22 : 0.13)
                    : tokens.surfaceCard,
                borderRadius: AppRadius.pillBorder,
                border: Border.all(
                  color: activeOrOpen
                      ? agave.withValues(alpha: 0.55)
                      : tokens.border,
                ),
                boxShadow: _isOpen
                    ? [
                        BoxShadow(
                          color: agave.withValues(
                            alpha: tokens.isDark ? 0.18 : 0.10,
                          ),
                          blurRadius: 10,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : const [],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          agave.withValues(alpha: tokens.isDark ? 0.28 : 0.18),
                          brass.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
                        ],
                      ),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      _shellUserInitials(user.displayName),
                      style: AppTextStyles.label.copyWith(
                        fontSize: 10,
                        color: agave,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
                  if (widget.showProfileName) ...[
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 82),
                      child: Text(
                        user.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 11.5,
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 3),
                    AnimatedRotation(
                      turns: _isOpen ? 0.5 : 0.0,
                      duration: fastDur,
                      curve: PgMotion.standardEasing,
                      child: Icon(
                        LucideIcons.chevronDown,
                        size: 12,
                        color: activeOrOpen ? agave : tokens.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileDropdownActionRow extends StatefulWidget {
  const _ProfileDropdownActionRow({
    super.key,
    required this.label,
    required this.accent,
    required this.onTap,
    this.icon,
    this.customIcon,
    this.subtitle,
    this.destructive = false,
  });

  final IconData? icon;
  final Widget? customIcon;
  final String label;
  final String? subtitle;
  final Color accent;
  final bool destructive;
  final VoidCallback onTap;

  @override
  State<_ProfileDropdownActionRow> createState() =>
      _ProfileDropdownActionRowState();
}

class _ProfileDropdownActionRowState extends State<_ProfileDropdownActionRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final hoverBg = widget.destructive
        ? tokens.danger.withValues(alpha: tokens.isDark ? 0.16 : 0.09)
        : widget.accent.withValues(alpha: tokens.isDark ? 0.14 : 0.09);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.instant),
          curve: PgMotion.standardEasing,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: _hovered ? hoverBg : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: widget.accent.withValues(
                    alpha: _hovered
                        ? (tokens.isDark ? 0.24 : 0.16)
                        : (tokens.isDark ? 0.15 : 0.10),
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child:
                    widget.customIcon ??
                    Icon(widget.icon, size: 14, color: widget.accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontSize: 12.5,
                        color: widget.destructive
                            ? tokens.danger
                            : tokens.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (widget.subtitle != null &&
                        widget.subtitle!.trim().isNotEmpty)
                      Text(
                        widget.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 10.5,
                          color: tokens.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
              AnimatedOpacity(
                opacity: _hovered ? 1.0 : 0.45,
                duration: PgMotion.duration(context, PgMotion.instant),
                child: Icon(
                  LucideIcons.chevronRight,
                  size: 13,
                  color: widget.destructive ? tokens.danger : tokens.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Clickable restaurant branding card anchored at the bottom of the PC sidebar.
class _SidebarRestaurantFooter extends StatefulWidget {
  const _SidebarRestaurantFooter({
    required this.restaurantName,
    required this.isActive,
    this.logoBase64,
    this.onTap,
  });

  final String restaurantName;
  final String? logoBase64;
  final bool isActive;
  final VoidCallback? onTap;

  @override
  State<_SidebarRestaurantFooter> createState() =>
      _SidebarRestaurantFooterState();
}

class _SidebarRestaurantFooterState extends State<_SidebarRestaurantFooter> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
    final clickable = widget.onTap != null;

    return Tooltip(
      message: clickable
          ? 'Open ${widget.restaurantName} · Resto Profile'
          : widget.restaurantName,
      child: MouseRegion(
        cursor: clickable ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: clickable ? (_) => setState(() => _hovered = true) : null,
        onExit: clickable ? (_) => setState(() => _hovered = false) : null,
        child: PgAsyncInkWell(
          key: const Key('sidebar_restaurant_profile_btn'),
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(12),
          hoverColor: Colors.transparent,
          showProgressBar: false,
          child: AnimatedContainer(
            duration: PgMotion.duration(context, PgMotion.fast),
            curve: PgMotion.standardEasing,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: widget.isActive
                  ? agave.withValues(alpha: tokens.isDark ? 0.18 : 0.11)
                  : (_hovered
                        ? tokens.surfaceHover.withValues(alpha: 0.72)
                        : (tokens.isDark
                              ? tokens.surfaceCard.withValues(alpha: 0.65)
                              : tokens.surfaceCard)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: widget.isActive
                    ? agave.withValues(alpha: 0.45)
                    : (_hovered
                          ? agave.withValues(
                              alpha: tokens.isDark ? 0.34 : 0.24,
                            )
                          : tokens.hairlineBorder),
              ),
            ),
            child: Row(
              children: [
                _SidebarRestaurantAvatar(
                  restaurantName: widget.restaurantName,
                  logoBase64: widget.logoBase64,
                  size: 32,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.restaurantName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontSize: 12.5,
                          color: widget.isActive ? agave : tokens.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        clickable ? 'Resto Profile' : 'Restaurant',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 10.5,
                          color: tokens.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (clickable) ...[
                  const SizedBox(width: 4),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 14,
                    color: _hovered || widget.isActive
                        ? agave
                        : tokens.textMuted,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarRestaurantAvatar extends StatelessWidget {
  const _SidebarRestaurantAvatar({
    required this.restaurantName,
    this.logoBase64,
    this.size = 32,
  });

  final String restaurantName;
  final String? logoBase64;
  final double size;

  Uint8List? _decodeLogo() {
    final raw = logoBase64?.trim();
    if (raw == null || raw.isEmpty) return null;
    try {
      final clean = raw.contains(',') ? raw.split(',').last : raw;
      return base64Decode(clean);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
    final brass = PgThemeRevealPalette.brassFor(isDark: tokens.isDark);
    final bytes = _decodeLogo();

    if (bytes != null && bytes.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: Image.memory(
          bytes,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) =>
              _fallbackBadge(tokens.isDark, agave, brass),
        ),
      );
    }
    return _fallbackBadge(tokens.isDark, agave, brass);
  }

  Widget _fallbackBadge(
    bool isDark,
    Color agave,
    Color brass,
  ) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            agave.withValues(alpha: isDark ? 0.22 : 0.14),
            brass.withValues(alpha: isDark ? 0.16 : 0.10),
          ],
        ),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: agave.withValues(alpha: isDark ? 0.34 : 0.24),
        ),
      ),
      alignment: Alignment.center,
      child: Icon(
        LucideIcons.store,
        size: size * 0.48,
        color: agave,
      ),
    );
  }
}

/// Pass-through host for [AdaptiveShell]'s routed body child.
///
/// NOTE: `GoRouter`'s `ShellRoute` supplies an inner `Navigator` carrying a
/// `GlobalObjectKey`. Wrapping that `Navigator` in an `AnimatedSwitcher` would
/// mount two instances simultaneously during exit animations and throw a
/// duplicate-GlobalKey error; instead, every `GoRoute` inside `ShellRoute` uses
/// [PgSharedAxisPage] so incoming and outgoing pages cross-fade and glide
/// smoothly inside the single `Navigator` overlay.
class _ShellRouteSwitcher extends StatelessWidget {
  const _ShellRouteSwitcher({
    required this.currentRoute,
    required this.child,
  });

  final String currentRoute;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return child;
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
                          border: currentMode == opt.$1
                              ? Border.all(
                                  color: (opt.$1 == ThemeMode.light
                                          ? PgThemeRevealPalette.brassFor(
                                              isDark: tokens.isDark,
                                            )
                                          : PgThemeRevealPalette.agaveFor(
                                              isDark: tokens.isDark,
                                            ))
                                      .withValues(alpha: tokens.isDark ? 0.42 : 0.32),
                                )
                              : null,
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
                                  ? (opt.$1 == ThemeMode.light
                                        ? PgThemeRevealPalette.brassFor(
                                            isDark: tokens.isDark,
                                          )
                                        : PgThemeRevealPalette.agaveFor(
                                            isDark: tokens.isDark,
                                          ))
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
    '/waiter/verify',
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
    '/cloud',
    '/lan',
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

class _GlobalSearchIntent extends Intent {
  const _GlobalSearchIntent();
}

class _SearchIntent extends Intent {
  const _SearchIntent();
}

class _PrintIntent extends Intent {
  const _PrintIntent();
}

