import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/models.dart';
import '../theme/plategrid_theme.dart';
import 'pg_async_action.dart';
import 'pg_badge.dart';
import 'pg_theme_reveal.dart';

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

