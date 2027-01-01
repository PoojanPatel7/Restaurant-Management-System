part of 'adaptive_shell.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Mobile & tablet navigation chrome (Apple-style, header-less)
//
//  • Phone  (<600px): no app bar. Content is full-bleed; navigation lives in a
//    floating, rounded "dock" tab bar. Secondary destinations, account,
//    LAN status, appearance and sign-out live in an iOS grouped "More" sheet.
//  • Tablet (600–1023px): no top bar. A floating vertical dock rail on the
//    leading edge, same "More" sheet.
//  • Desktop (>=1024px) keeps the existing sidebar + top bar (unchanged).
// ─────────────────────────────────────────────────────────────────────────────

/// Short, tab-bar friendly labels for long destination names.
String _dockLabel(String label) {
  return switch (label) {
    'Waiter POS' => 'Waiter',
    'Scan & Order' => 'Scan QR',
    'Kitchen KDS' => 'Kitchen',
    'Reports & P&L' => 'Reports',
    'Staff & RBAC' => 'Staff',
    'LAN & Backups' => 'LAN',
    _ => label,
  };
}

/// Splits visible destinations into dock tabs and overflow ("More") items.
class _MobileNavModel {
  _MobileNavModel({
    required List<PgNavItem> visible,
    required String currentRoute,
    required int maxTabs,
  }) {
    final primaries = visible.where((i) => i.isPrimary).toList();
    final source = primaries.length >= 2 ? primaries : visible;
    tabs = source.take(maxTabs).toList();
    final tabRoutes = tabs.map((e) => e.route).toSet();
    overflow = visible.where((i) => !tabRoutes.contains(i.route)).toList();
    activeTab = tabs
        .where((i) => _isNavItemActive(currentRoute, i, visible))
        .firstOrNull;
    overflowActive = activeTab != null
        ? null
        : overflow
              .where((i) => _isNavItemActive(currentRoute, i, visible))
              .firstOrNull;
  }

  late final List<PgNavItem> tabs;
  late final List<PgNavItem> overflow;
  late final PgNavItem? activeTab;
  late final PgNavItem? overflowActive;

  int get overflowBadge => overflow.fold(0, (sum, i) => sum + i.badgeCount);
}

/// Data for one dock button.
class _DockEntry {
  const _DockEntry({
    required this.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge = 0,
    this.dotColor,
  });

  final Key key;
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badge;
  final Color? dotColor;
}

/// Frosted, floating, rounded surface used by the dock bar and rail.
class _GlassPanel extends StatelessWidget {
  const _GlassPanel({
    required this.child,
    this.radius = 28,
    this.width,
    this.height,
  });

  final Widget child;
  final double radius;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final borderRadius = BorderRadius.circular(radius);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: tokens.isDark ? 0.5 : 0.10),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: tokens.isDark ? 0.3 : 0.05),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: tokens.isDark
                  ? tokens.surfaceCard.withValues(alpha: 0.78)
                  : Colors.white.withValues(alpha: 0.84),
              borderRadius: borderRadius,
              border: Border.all(
                color: tokens.isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: 0.07),
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// One tab: tinted capsule + icon above a small label, with press feedback.
class _DockButton extends StatefulWidget {
  const _DockButton({required this.entry, this.isCenterAccent = false});

  final _DockEntry entry;
  final bool isCenterAccent;

  @override
  State<_DockButton> createState() => _DockButtonState();
}

class _DockButtonState extends State<_DockButton> {
  bool _pressed = false;

  void _setPressed(bool v) {
    if (_pressed != v) setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final e = widget.entry;
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
    final isCenter = widget.isCenterAccent;
    final color = isCenter
        ? (e.selected ? Colors.white : agave)
        : (e.selected ? tokens.primary : tokens.textSecondary);
    final labelColor = isCenter
        ? agave
        : (e.selected ? tokens.primary : tokens.textSecondary);
    final fast = PgMotion.duration(context, PgMotion.fast);

    Widget icon = _NavBadgeIcon(
      icon: e.icon,
      badgeCount: e.badge,
      color: color,
      size: 22,
    );
    if (e.dotColor != null) {
      icon = Stack(
        clipBehavior: Clip.none,
        children: [
          icon,
          Positioned(
            right: -3,
            top: -2,
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: e.dotColor,
                shape: BoxShape.circle,
                border: Border.all(
                  color: tokens.isDark ? tokens.surfaceCard : Colors.white,
                  width: 1.5,
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Semantics(
      button: true,
      selected: e.selected,
      label: e.label,
      child: GestureDetector(
        key: e.key,
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _setPressed(true),
        onTapCancel: () => _setPressed(false),
        onTapUp: (_) => _setPressed(false),
        onTap: () {
          HapticFeedback.selectionClick();
          e.onTap();
        },
        child: AnimatedScale(
          scale: _pressed ? 0.90 : 1.0,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: fast,
                curve: PgMotion.standardEasing,
                width: isCenter ? 56 : 54,
                height: isCenter ? 32 : 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isCenter
                      ? (e.selected
                            ? agave
                            : agave.withValues(
                                alpha: tokens.isDark ? 0.18 : 0.13,
                              ))
                      : (e.selected ? tokens.primaryTint : Colors.transparent),
                  borderRadius: BorderRadius.circular(16),
                  border: isCenter && !e.selected
                      ? Border.all(
                          color: agave.withValues(
                            alpha: tokens.isDark ? 0.42 : 0.30,
                          ),
                        )
                      : null,
                ),
                child: icon,
              ),
              const SizedBox(height: 3),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 72),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: AnimatedDefaultTextStyle(
                    duration: fast,
                    style: AppTextStyles.label.copyWith(
                      fontSize: 10.5,
                      letterSpacing: 0.1,
                      color: labelColor,
                      fontWeight:
                          (e.selected || isCenter)
                              ? FontWeight.w700
                              : FontWeight.w500,
                    ),
                    child: Text(e.label, maxLines: 1),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Phone: floating bottom dock with an optional detached accessory pill.
class _FloatingTabBar extends StatelessWidget {
  const _FloatingTabBar({
    required this.entries,
    this.centerKey,
    this.accessories = const [],
  });

  final List<_DockEntry> entries;
  final Key? centerKey;
  final List<Widget> accessories;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final centerIdx = centerKey == null
        ? -1
        : entries.indexWhere((e) => e.key == centerKey);
    final Widget dockRow;
    if (centerIdx >= 0 && entries.length >= 2) {
      final leftEntries = entries.sublist(0, centerIdx);
      final centerEntry = entries[centerIdx];
      final rightEntries = entries.sublist(centerIdx + 1);
      dockRow = Row(
        children: [
          Expanded(
            child: Row(
              children: [
                for (final e in leftEntries)
                  Expanded(child: Center(child: _DockButton(entry: e))),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: _DockButton(entry: centerEntry, isCenterAccent: true),
          ),
          Expanded(
            child: Row(
              children: [
                for (final e in rightEntries)
                  Expanded(child: Center(child: _DockButton(entry: e))),
              ],
            ),
          ),
        ],
      );
    } else {
      dockRow = Row(
        children: [
          for (final e in entries)
            Expanded(child: Center(child: _DockButton(entry: e))),
        ],
      );
    }
    return Padding(
      key: const ValueKey('shell_phone_bottom_bar'),
      padding: EdgeInsets.fromLTRB(
        14,
        6,
        14,
        math.max(bottomInset - 6, 10),
      ),
      child: Row(
        children: [
          Expanded(
            child: _GlassPanel(
              height: 66,
              radius: 30,
              child: dockRow,
            ),
          ),
          if (accessories.isNotEmpty) ...[
            const SizedBox(width: 8),
            _GlassPanel(
              height: 66,
              radius: 30,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: accessories,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Tablet: floating vertical dock on the leading edge.
class _FloatingRail extends StatelessWidget {
  const _FloatingRail({
    required this.entries,
    required this.cloudStatus,
    this.accessories = const [],
    this.onCloudTap,
    this.onSearchTap,
  });

  final List<_DockEntry> entries;
  final CloudSyncStatus cloudStatus;
  final List<Widget> accessories;
  final VoidCallback? onCloudTap;
  final VoidCallback? onSearchTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final mq = MediaQuery.of(context);
    final statusColor = cloudStatus.isOnline
        ? tokens.lanOnlineColor
        : (cloudStatus.isPaired
              ? tokens.lanWarningColor
              : tokens.lanOfflineColor);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        mq.viewPadding.left + 10,
        mq.viewPadding.top + 10,
        2,
        math.max(mq.viewPadding.bottom, 10),
      ),
      child: _GlassPanel(
        width: 82,
        radius: 30,
        child: Column(
          children: [
            const SizedBox(height: 14),
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: tokens.primary,
                borderRadius: BorderRadius.circular(11),
              ),
              alignment: Alignment.center,
              child: Icon(
                LucideIcons.grid,
                size: 18,
                color: tokens.onPrimary,
              ),
            ),
            if (onSearchTap != null) ...[
              const SizedBox(height: 10),
              Tooltip(
                message: 'Spotlight Search (Ctrl+K)',
                child: InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onSearchTap!();
                  },
                  borderRadius: AppRadius.pillBorder,
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: PgThemeRevealPalette.agaveFor(
                        isDark: tokens.isDark,
                      ).withValues(alpha: tokens.isDark ? 0.16 : 0.11),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: PgThemeRevealPalette.agaveFor(
                          isDark: tokens.isDark,
                        ).withValues(alpha: tokens.isDark ? 0.36 : 0.26),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      LucideIcons.search,
                      size: 17,
                      color: PgThemeRevealPalette.agaveFor(
                        isDark: tokens.isDark,
                      ),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final e in entries)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: _DockButton(entry: e),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            for (final a in accessories)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: a,
              ),
            Tooltip(
              message: switch (cloudStatus.mode) {
                AppMode.cloudOnline => 'Cloud Sync Live',
                AppMode.offlineCounter => 'Offline Counter Mode',
                AppMode.unpaired => 'Local Standalone Mode',
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onCloudTap,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: _LanPulseDot(
                    color: statusColor,
                    active: cloudStatus.isOnline,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }
}

/// Insets page content for header-less layouts: pads the status bar area and
/// strips consumed safe-area padding so screens don't double-inset.
class _MobileContentInset extends StatelessWidget {
  const _MobileContentInset({
    required this.child,
    this.removeBottom = false,
    this.removeLeft = false,
  });

  final Widget child;
  final bool removeBottom;
  final bool removeLeft;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    EdgeInsets strip(EdgeInsets p) => p.copyWith(
      top: 0,
      bottom: removeBottom ? 0 : p.bottom,
      left: removeLeft ? 0 : p.left,
    );
    return Padding(
      padding: EdgeInsets.only(top: mq.padding.top),
      child: MediaQuery(
        data: mq.copyWith(
          padding: strip(mq.padding),
          viewPadding: strip(mq.viewPadding),
        ),
        child: child,
      ),
    );
  }
}

SystemUiOverlayStyle _systemOverlayFor(bool isDark) {
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
    statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness:
        isDark ? Brightness.light : Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );
}

/// Scroll-morphing Apple-style floating header for Phone & Tablet viewports
/// (renders zero `AppBar` widgets, continuous smooth glass morph).
///
/// Phone layout:
/// - **Top Left**: Profile avatar/logo button + Dark/Light Mode toggle button.
/// - **Center**: Clean page / restaurant title.
/// - **Top Right**: Spotlight Search icon button.
class _MobileFloatingHeader extends StatelessWidget {
  const _MobileFloatingHeader({
    required this.scrollProgress,
    required this.onSearchTap,
    this.title,
    this.showTitle = false,
    this.isPhone = false,
    this.currentUser,
    this.isProfileActive = false,
    this.onProfileTap,
    this.onQuickBillTap,
    this.onToggleTheme,
    this.activeTablesCount = 0,
    this.totalTablesCount = 0,
    this.onQuickTablesTap,
  });

  final double scrollProgress;
  final VoidCallback onSearchTap;
  final String? title;
  final bool showTitle;
  final bool isPhone;
  final UserAccount? currentUser;
  final bool isProfileActive;
  final VoidCallback? onProfileTap;
  final VoidCallback? onQuickBillTap;
  final VoidCallback? onToggleTheme;
  final int activeTablesCount;
  final int totalTablesCount;
  final VoidCallback? onQuickTablesTap;

  Widget _buildProfileLogoButton(BuildContext context) {
    final tokens = context.pgTokens;
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
    final brass = PgThemeRevealPalette.brassFor(isDark: tokens.isDark);
    final initials = currentUser != null
        ? _shellUserInitials(currentUser!.displayName)
        : null;

    return Tooltip(
      message: currentUser != null
          ? '${currentUser!.displayName} · Profile & Settings'
          : 'Profile & Settings',
      child: PgAsyncInkWell(
        key: const Key('mobile_header_profile_btn'),
        onTap: onProfileTap,
        borderRadius: AppRadius.pillBorder,
        hoverColor: agave.withValues(alpha: 0.12),
        showProgressBar: false,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                agave.withValues(
                  alpha: isProfileActive
                      ? (tokens.isDark ? 0.34 : 0.24)
                      : (tokens.isDark ? 0.22 : 0.14),
                ),
                brass.withValues(alpha: tokens.isDark ? 0.18 : 0.12),
              ],
            ),
            shape: BoxShape.circle,
            border: Border.all(
              color: isProfileActive
                  ? agave.withValues(alpha: 0.72)
                  : agave.withValues(alpha: tokens.isDark ? 0.42 : 0.30),
              width: isProfileActive ? 1.5 : 1.0,
            ),
          ),
          alignment: Alignment.center,
          child: initials != null
              ? Text(
                  initials,
                  style: AppTextStyles.label.copyWith(
                    fontSize: 11.5,
                    color: agave,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0,
                  ),
                )
              : Icon(LucideIcons.user, size: 16, color: agave),
        ),
      ),
    );
  }

  Widget _buildThemeButton(BuildContext context) {
    final tokens = context.pgTokens;
    return Tooltip(
      message: tokens.isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
      child: Builder(
        builder: (btnCtx) => PgAsyncInkWell(
          key: const Key('mobile_shell_theme_toggle_btn'),
          onTap: () => PgThemeReveal.trigger(
            btnCtx,
            targetBrightness: tokens.isDark
                ? Brightness.light
                : Brightness.dark,
            onSwitchTheme: onToggleTheme!,
          ),
          debounceCooldown: Duration.zero,
          borderRadius: AppRadius.pillBorder,
          showProgressBar: false,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: PgThemeRevealPalette.iconBadgeTintFor(
                isDark: tokens.isDark,
              ),
              shape: BoxShape.circle,
              border: Border.all(
                color: PgThemeRevealPalette.borderTintFor(
                  isDark: tokens.isDark,
                ),
              ),
            ),
            alignment: Alignment.center,
            child: PgThemeToggleIcon(isDark: tokens.isDark, size: 16),
          ),
        ),
      ),
    );
  }

  Widget _buildMobileSearchIconButton(BuildContext context) {
    final tokens = context.pgTokens;
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
    return Tooltip(
      message: 'Search across system',
      child: PgAsyncInkWell(
        key: const Key('mobile_global_search_trigger'),
        onTap: () {
          HapticFeedback.selectionClick();
          onSearchTap();
        },
        borderRadius: AppRadius.pillBorder,
        hoverColor: agave.withValues(alpha: 0.12),
        showProgressBar: false,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: agave.withValues(alpha: tokens.isDark ? 0.18 : 0.11),
            shape: BoxShape.circle,
            border: Border.all(
              color: agave.withValues(alpha: tokens.isDark ? 0.40 : 0.28),
            ),
          ),
          alignment: Alignment.center,
          child: Icon(LucideIcons.search, size: 16, color: agave),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
    final t = scrollProgress.clamp(0.0, 1.0);
    final isFloating = t > 0.25;
    final radius = ui.lerpDouble(0.0, 24.0, t)!;
    final blurSigma = ui.lerpDouble(0.0, 22.0, t)!;

    return SizedBox(
      height: 56,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final Widget content;

          if (isPhone) {
            content = Row(
              children: [
                // Top Left: Profile logo + Dark/Light Mode toggle
                _buildProfileLogoButton(context),
                if (onToggleTheme != null) ...[
                  const SizedBox(width: 8),
                  _buildThemeButton(context),
                ],
                // Center: Clean restaurant / page title
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: title != null && title!.trim().isNotEmpty
                        ? Text(
                            title!,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: tokens.textPrimary,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
                // Top Right: Search button
                _buildMobileSearchIconButton(context),
              ],
            );
          } else {
            final showBillBtn = onQuickBillTap != null && w >= 352;
            final showTablesChip =
                showTitle &&
                onQuickTablesTap != null &&
                totalTablesCount > 0 &&
                w >= 620;

            content = Row(
              children: [
                if (showTitle && title != null && w >= 520) ...[
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: w >= 720 ? 220 : 150),
                    child: Text(
                      title!,
                      style: AppTextStyles.h3.copyWith(
                        color: tokens.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: PgMobileSpotlightTrigger(
                    onTap: onSearchTap,
                    isFloating: isFloating,
                    placeholder: w < 360
                        ? 'Search...'
                        : 'Search menu, tables, bills...',
                  ),
                ),
                if (showTablesChip) ...[
                  const SizedBox(width: 8),
                  _HeaderQuickActionPill(
                    tooltip:
                        'Floor Plan ($activeTablesCount/$totalTablesCount active)',
                    icon: LucideIcons.grid,
                    label: '$activeTablesCount/$totalTablesCount',
                    accentColor: activeTablesCount > 0
                        ? tokens.success
                        : tokens.textSecondary,
                    highlight: activeTablesCount > 0,
                    onTap: onQuickTablesTap!,
                  ),
                ],
                if (showBillBtn) ...[
                  const SizedBox(width: 8),
                  Tooltip(
                    message: 'Quick Direct Bill',
                    child: PgAsyncInkWell(
                      key: const Key('mobile_quick_bill_btn'),
                      onTap: onQuickBillTap,
                      borderRadius: AppRadius.pillBorder,
                      hoverColor: agave.withValues(alpha: 0.12),
                      showProgressBar: false,
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: agave.withValues(
                            alpha: tokens.isDark ? 0.18 : 0.11,
                          ),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: agave.withValues(
                              alpha: tokens.isDark ? 0.40 : 0.28,
                            ),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          LucideIcons.receipt,
                          size: 16,
                          color: agave,
                        ),
                      ),
                    ),
                  ),
                ],
                if (onToggleTheme != null) ...[
                  const SizedBox(width: 8),
                  _buildThemeButton(context),
                ],
              ],
            );
          }

          final glassFill = tokens.isDark
              ? tokens.surfaceCard.withValues(alpha: 0.80)
              : Colors.white.withValues(alpha: 0.86);
          final glassBorder = tokens.isDark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.black.withValues(alpha: 0.08);

          final bar = Container(
            key: const Key('shell_mobile_header_surface'),
            padding: EdgeInsets.lerp(
              const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              t,
            ),
            decoration: BoxDecoration(
              color: Color.lerp(
                isPhone ? tokens.canvas : tokens.surfaceLow,
                glassFill,
                t,
              ),
              borderRadius: BorderRadius.circular(radius),
              border: t > 0.05
                  ? Border.all(
                      color: Color.lerp(Colors.transparent, glassBorder, t)!,
                    )
                  : (isPhone
                        ? null
                        : Border(
                            bottom: BorderSide(color: tokens.hairlineBorder),
                          )),
            ),
            child: content,
          );

          final blurred = blurSigma > 0.25
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(
                      sigmaX: blurSigma,
                      sigmaY: blurSigma,
                    ),
                    child: bar,
                  ),
                )
              : bar;

          return Padding(
            padding: EdgeInsets.lerp(
              EdgeInsets.zero,
              const EdgeInsets.fromLTRB(12, 5, 12, 5),
              t,
            )!,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
                boxShadow: t > 0.02
                    ? [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: (tokens.isDark ? 0.44 : 0.10) * t,
                          ),
                          blurRadius: 20 * t,
                          offset: Offset(0, 6 * t),
                        ),
                      ]
                    : const [],
              ),
              child: blurred,
            ),
          );
        },
      ),
    );
  }
}

extension on _AdaptiveShellState {
  List<_DockEntry> _dockEntries(
    BuildContext context,
    _MobileNavModel model,
    List<PgNavItem> visible,
  ) {
    final tokens = context.pgTokens;
    final cloud = widget.cloudStatus;
    final cloudDot = cloud.isOnline
        ? null
        : (cloud.isPaired ? tokens.lanWarningColor : tokens.lanOfflineColor);
    final moreItem = model.overflowActive;
    return [
      for (final item in model.tabs)
        _DockEntry(
          key: item.route == '/waiter/verify' &&
                  widget.currentUser?.role == UserRole.waiter
              ? const Key('mobile_center_scan_qr_btn')
              : ValueKey('shell_tab_${item.route}'),
          icon: item.icon,
          label: _dockLabel(item.label),
          badge: item.badgeCount,
          selected: model.activeTab == item,
          onTap: () {
            if (model.activeTab != item) widget.onNavigate(item.route);
          },
        ),
      _DockEntry(
        key: const ValueKey('shell_tab_more'),
        icon: moreItem?.icon ?? LucideIcons.layoutGrid,
        label: moreItem != null ? _dockLabel(moreItem.label) : 'More',
        badge: model.overflowBadge,
        dotColor: cloudDot,
        selected: moreItem != null,
        onTap: () => _openMoreSheet(context, visible, model),
      ),
    ];
  }

  Future<void> _openMoreSheet(
    BuildContext context,
    List<PgNavItem> visible,
    _MobileNavModel model,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.38),
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheetCtx) => _MoreSheet(
        items: model.overflow,
        currentRoute: widget.currentRoute,
        currentUser: widget.currentUser,
        restaurantName: widget.restaurantName,
        cloudStatus: widget.cloudStatus,
        cloudEndpointOverride: widget.cloudEndpointOverride,
        themeMode: widget.themeMode,
        onSelectThemeMode: widget.onSelectThemeMode,
        onNavigate: widget.onNavigate,
        onLogout: () async {
          if (!mounted) return;
          final confirmed = await PgConfirmDialog.confirmLogout(
            context,
            userName: widget.currentUser?.displayName,
          );
          if (confirmed && mounted) {
            await widget.onLogout();
          }
        },
        onLockTerminal: widget.onLockTerminal == null
            ? null
            : () async {
                if (!mounted) return;
                final confirmed = await PgConfirmDialog.confirmLockTerminal(
                  context,
                  userName: widget.currentUser?.displayName,
                );
                if (confirmed && mounted) {
                  await widget.onLockTerminal!();
                }
              },
        onCloudPillTap: widget.onCloudPillTap,
        onProfileTap: widget.onProfileTap,
      ),
    );
  }

  Widget _buildPhoneScaffold(
    BuildContext context,
    List<PgNavItem> visible,
    String activeTitle,
  ) {
    final tokens = context.pgTokens;
    final model = _MobileNavModel(
      visible: visible,
      currentRoute: widget.currentRoute,
      maxTabs: 4,
    );
    final mq = MediaQuery.of(context);
    final keyboardOpen = mq.viewInsets.bottom > 0;
    final showBar = !widget.fullscreenFocusMode && !keyboardOpen;
    final hasScanCenter = model.tabs.any((t) => t.route == '/waiter/verify');
    final centerKey = hasScanCenter
        ? (widget.currentUser?.role == UserRole.waiter
              ? const Key('mobile_center_scan_qr_btn')
              : const ValueKey('shell_tab_/waiter/verify'))
        : null;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _systemOverlayFor(tokens.isDark),
      child: Scaffold(
        body: _MobileContentInset(
          removeBottom: showBar,
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: _scrollProgress),
            duration: PgMotion.duration(
              context,
              const Duration(milliseconds: 220),
            ),
            curve: Curves.easeOutCubic,
            builder: (context, smoothT, bodyChild) {
              const double headerH = 56.0;
              final double topOffset = widget.fullscreenFocusMode
                  ? 0.0
                  : (_canRevealBehindHeader
                        ? ui.lerpDouble(headerH, 0.0, smoothT)!
                        : headerH);
              return Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fill(
                    top: topOffset,
                    child: MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        padding: MediaQuery.of(context).padding.copyWith(
                          bottom: showBar
                              ? MediaQuery.of(context).padding.bottom + 84
                              : MediaQuery.of(context).padding.bottom,
                        ),
                      ),
                      child: bodyChild!,
                    ),
                  ),
                  if (!widget.fullscreenFocusMode)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: _MobileFloatingHeader(
                        scrollProgress: smoothT,
                        title: activeTitle,
                        isPhone: true,
                        currentUser: widget.currentUser,
                        isProfileActive: _matchesShellRoute(
                          widget.currentRoute,
                          '/my-profile',
                        ),
                        onProfileTap:
                            widget.onProfileTap ??
                            () => _openMoreSheet(context, visible, model),
                        onSearchTap: () =>
                            _openMobileSearchSheet(context, visible),
                        onQuickBillTap: widget.onDirectBillShortcut,
                        onToggleTheme: widget.onToggleTheme,
                      ),
                    ),
                  if (showBar)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: _FloatingTabBar(
                        entries: _dockEntries(context, model, visible),
                        centerKey: centerKey,
                        accessories: widget.trailingActions,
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
      ),
    );
  }

  Widget _buildTabletScaffold(
    BuildContext context,
    List<PgNavItem> visible,
    String activeTitle,
  ) {
    final tokens = context.pgTokens;
    final model = _MobileNavModel(
      visible: visible,
      currentRoute: widget.currentRoute,
      maxTabs: 5,
    );
    final showRail = !widget.fullscreenFocusMode;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _systemOverlayFor(tokens.isDark),
      child: Scaffold(
        body: Row(
          children: [
            if (showRail)
              _FloatingRail(
                entries: _dockEntries(context, model, visible),
                cloudStatus: widget.cloudStatus,
                accessories: widget.trailingActions,
                onSearchTap: () => _openMobileSearchSheet(context, visible),
                onCloudTap: widget.onCloudPillTap == null
                    ? () => _openMoreSheet(context, visible, model)
                    : () => widget.onCloudPillTap!.call(),
              ),
            Expanded(
              child: _MobileContentInset(
                removeLeft: showRail,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: _scrollProgress),
                  duration: PgMotion.duration(
                    context,
                    const Duration(milliseconds: 220),
                  ),
                  curve: Curves.easeOutCubic,
                  builder: (context, smoothT, bodyChild) {
                    const double headerH = 56.0;
                    final double topOffset = widget.fullscreenFocusMode
                        ? 0.0
                        : (_canRevealBehindHeader
                              ? ui.lerpDouble(headerH, 0.0, smoothT)!
                              : headerH);
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        Positioned.fill(top: topOffset, child: bodyChild!),
                        if (!widget.fullscreenFocusMode)
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: _MobileFloatingHeader(
                              scrollProgress: smoothT,
                              title: activeTitle,
                              showTitle: true,
                              onSearchTap: () =>
                                  _openMobileSearchSheet(context, visible),
                              onQuickBillTap: widget.onDirectBillShortcut,
                              onToggleTheme: widget.onToggleTheme,
                              activeTablesCount: widget.activeTablesCount,
                              totalTablesCount: widget.totalTablesCount,
                              onQuickTablesTap: widget.onQuickTablesTap,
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
            ),
          ],
        ),
      ),
    );
  }
}

/// iOS-style grouped "More" sheet: account, LAN, destinations, appearance,
/// lock & sign-out.
class _MoreSheet extends StatelessWidget {
  const _MoreSheet({
    required this.items,
    required this.currentRoute,
    required this.currentUser,
    required this.restaurantName,
    required this.cloudStatus,
    required this.onNavigate,
    required this.onLogout,
    this.cloudEndpointOverride,
    this.themeMode,
    this.onSelectThemeMode,
    this.onLockTerminal,
    this.onCloudPillTap,
    this.onProfileTap,
  });

  final List<PgNavItem> items;
  final String currentRoute;
  final UserAccount? currentUser;
  final String restaurantName;
  final CloudSyncStatus cloudStatus;
  final String? cloudEndpointOverride;
  final ThemeMode? themeMode;
  final ValueChanged<ThemeMode>? onSelectThemeMode;
  final ValueChanged<String> onNavigate;
  final FutureOr<void> Function() onLogout;
  final FutureOr<void> Function()? onLockTerminal;
  final FutureOr<void> Function()? onCloudPillTap;
  final VoidCallback? onProfileTap;

  static Color _accentFor(String route) {
    return switch (route) {
      '/dashboard' => const Color(0xFF0A84FF),
      '/tables' => const Color(0xFFFF9F0A),
      '/waiter' => const Color(0xFF30B455),
      '/waiter/verify' => const Color(0xFF30B455),
      '/kds' => const Color(0xFFFF453A),
      '/direct-bill' => const Color(0xFF5E5CE6),
      '/bills' => const Color(0xFF32ADE6),
      '/menu' => const Color(0xFFFF375F),
      '/qr-studio' => const Color(0xFFBF5AF2),
      '/reports' => const Color(0xFF30B0C7),
      '/accounts' => const Color(0xFF5E5CE6),
      '/logs' => const Color(0xFF8E8E93),
      '/cloud' => const Color(0xFF0A84FF),
      '/web-menu' => const Color(0xFF0A84FF),
      '/profile' => const Color(0xFFFF9F0A),
      '/lan' => const Color(0xFF0A84FF),
      _ => const Color(0xFF8E8E93),
    };
  }

  void _run(BuildContext context, VoidCallback action) {
    Navigator.of(context).pop();
    action();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final sections = _groupSidebarItems(items);

    final statusColor = cloudStatus.isOnline
        ? tokens.lanOnlineColor
        : (cloudStatus.isPaired
              ? tokens.lanWarningColor
              : tokens.lanOfflineColor);
    final cloudTitle = switch (cloudStatus.mode) {
      AppMode.cloudOnline => 'Cloud Sync Live',
      AppMode.offlineCounter =>
        cloudStatus.isPaired ? 'Offline Counter Outbox' : 'Local Standalone Mode',
      AppMode.unpaired => 'Local Standalone Mode',
    };
    final cloudEndpoint = cloudEndpointOverride ?? cloudStatus.displayEndpoint;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.82,
      minChildSize: 0.5,
      maxChildSize: 0.96,
      snap: true,
      snapSizes: const [0.82, 0.96],
      builder: (context, controller) {
        return DecoratedBox(
          decoration: BoxDecoration(
            color: tokens.canvas,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(30),
            ),
          ),
          child: Column(
            children: [
              const SizedBox(height: 8),
              Container(
                width: 38,
                height: 5,
                decoration: BoxDecoration(
                  color: tokens.borderStrong,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              Expanded(
                child: ListView(
                  controller: controller,
                  padding: EdgeInsets.fromLTRB(
                    16,
                    16,
                    16,
                    24 + MediaQuery.viewPaddingOf(context).bottom,
                  ),
                  children: [
                    // Profile
                    _InsetGroup(
                      children: [
                        InkWell(
                          onTap: onProfileTap == null
                              ? null
                              : () => _run(context, onProfileTap!),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Container(
                                  width: 52,
                                  height: 52,
                                  decoration: BoxDecoration(
                                    color: tokens.primaryTint,
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    _shellUserInitials(
                                      currentUser?.displayName,
                                    ),
                                    style: AppTextStyles.h2.copyWith(
                                      color: tokens.primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        currentUser?.displayName ??
                                            'Signed out',
                                        style: AppTextStyles.h2.copyWith(
                                          color: tokens.textPrimary,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        [
                                          if (currentUser != null)
                                            currentUser!.role.label,
                                          restaurantName,
                                        ].join(' · '),
                                        style: AppTextStyles.caption.copyWith(
                                          color: tokens.textSecondary,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                                if (onProfileTap != null)
                                  Icon(
                                    LucideIcons.chevronRight,
                                    size: 18,
                                    color: tokens.textMuted,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Cloud status
                    _InsetGroup(
                      children: [
                        _MoreRow(
                          leading: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            alignment: Alignment.center,
                            child: _LanPulseDot(
                              color: statusColor,
                              active: cloudStatus.isOnline,
                            ),
                          ),
                          title: cloudTitle,
                          subtitle: cloudEndpoint,
                          trailing: cloudStatus.pendingOutboxCount > 0
                              ? _CountPill(
                                  count: cloudStatus.pendingOutboxCount,
                                  color: statusColor,
                                )
                              : null,
                          showChevron: onCloudPillTap != null,
                          onTap: onCloudPillTap == null
                              ? null
                              : () => _run(
                                    context,
                                    () => onCloudPillTap!.call(),
                                  ),
                        ),
                      ],
                    ),

                    // Destinations
                    for (final section in sections) ...[
                      _GroupHeader(section.title),
                      _InsetGroup(
                        children: [
                          for (final item in section.items)
                            _MoreRow(
                              leading: _IconTile(
                                icon: item.icon,
                                color: _accentFor(item.route),
                              ),
                              title: item.label,
                              selected: _matchesShellRoute(
                                currentRoute,
                                item.route,
                              ),
                              trailing: item.badgeCount > 0
                                  ? _CountPill(
                                      count: item.badgeCount,
                                      color: tokens.danger,
                                      solid: true,
                                    )
                                  : null,
                              onTap: () => _run(
                                context,
                                () => onNavigate(item.route),
                              ),
                            ),
                        ],
                      ),
                    ],

                    // Appearance
                    if (themeMode != null && onSelectThemeMode != null) ...[
                      const _GroupHeader('APPEARANCE'),
                      _InsetGroup(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: _ThemeModeSegmentedPill(
                              key: const Key('shell_theme_mode_selector'),
                              currentMode: themeMode!,
                              onSelect: onSelectThemeMode!,
                            ),
                          ),
                        ],
                      ),
                    ],

                    // Session
                    const _GroupHeader('SESSION'),
                    _InsetGroup(
                      children: [
                        if (onLockTerminal != null)
                          _MoreRow(
                            leading: const _IconTile(
                              icon: LucideIcons.lock,
                              color: Color(0xFFFF9F0A),
                            ),
                            title: 'Lock terminal',
                            showChevron: false,
                            onTap: () => _run(
                              context,
                              () => onLockTerminal!.call(),
                            ),
                          ),
                        _MoreRow(
                          leading: const _IconTile(
                            icon: LucideIcons.logOut,
                            color: Color(0xFFFF453A),
                          ),
                          title: 'Sign out',
                          destructive: true,
                          showChevron: false,
                          onTap: () => _run(context, () => onLogout()),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Center(
                      child: Text(
                        'Dawatos',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 8),
      child: Text(
        text,
        style: AppTextStyles.label.copyWith(
          color: context.pgTokens.textSecondary,
          fontSize: 12,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

/// Rounded "inset grouped" card with hairline separators between children.
class _InsetGroup extends StatelessWidget {
  const _InsetGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(20),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 0.5,
                indent: 58,
                color: tokens.border,
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: 17, color: Colors.white),
    );
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill({
    required this.count,
    required this.color,
    this.solid = false,
  });

  final int count;
  final Color color;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: solid ? color : color.withValues(alpha: 0.16),
        borderRadius: AppRadius.pillBorder,
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: AppTextStyles.monoSmall.copyWith(
          color: solid ? Colors.white : color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _MoreRow extends StatelessWidget {
  const _MoreRow({
    required this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.selected = false,
    this.destructive = false,
    this.showChevron = true,
    this.onTap,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool selected;
  final bool destructive;
  final bool showChevron;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final titleColor = destructive
        ? tokens.danger
        : (selected ? tokens.primary : tokens.textPrimary);

    return InkWell(
      onTap: onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              onTap!();
            },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              leading,
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: AppTextStyles.body.copyWith(
                        fontSize: 16,
                        color: titleColor,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: AppTextStyles.monoSmall.copyWith(
                          color: tokens.textSecondary,
                          fontSize: 12,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing!,
              ],
              if (selected) ...[
                const SizedBox(width: 8),
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: tokens.primary,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
              if (showChevron) ...[
                const SizedBox(width: 6),
                Icon(
                  LucideIcons.chevronRight,
                  size: 17,
                  color: tokens.textMuted,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
