import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/branding/branding.dart';
import '../../../core/models/models.dart';
import '../../../core/theme/pg_motion.dart';
import '../../../core/widgets/pg_theme_reveal.dart';
import '../../../core/widgets/pg_theme_toggle_button.dart';

Duration _appleThemeSafeDuration(BuildContext context, Duration base) {
  if (PgThemeReveal.isTransitioningOf(context)) return Duration.zero;
  return PgMotion.duration(context, base);
}

/// Centralized Apple-inspired theme tokens and reusable primitives for the
/// Dawatos Staff Sign In experience (Light & Dark modes).
///
/// Built strictly on an 8px spacing grid, flat surfaces (zero decorative stars,
/// zero gradients, zero heavy shadows), >= 44px touch targets, and WCAG AA
/// contrast across every interactive state.
@immutable
class LoginAppleTokens {
  const LoginAppleTokens._({
    required this.isDark,
    required this.background,
    required this.card,
    required this.fill,
    required this.fillPressed,
    required this.text,
    required this.textSecondary,
    required this.primary,
    required this.primaryPressed,
    required this.primaryText,
    required this.primaryDisabledBg,
    required this.primaryDisabledFg,
    required this.offlineFg,
    required this.offlineBg,
    required this.onlineFg,
    required this.onlineBg,
    required this.errorFg,
    required this.errorBg,
    required this.hairline,
    required this.focusRing,
  });

  final bool isDark;
  final Color background;
  final Color card;
  final Color fill;
  final Color fillPressed;
  final Color text;
  final Color textSecondary;
  final Color primary;
  final Color primaryPressed;
  final Color primaryText;
  final Color primaryDisabledBg;
  final Color primaryDisabledFg;
  final Color offlineFg;
  final Color offlineBg;
  final Color onlineFg;
  final Color onlineBg;
  final Color errorFg;
  final Color errorBg;
  final Color hairline;
  final Color focusRing;

  // 8px spacing grid
  static const double sp8 = 8.0;
  static const double sp16 = 16.0;
  static const double sp24 = 24.0;
  static const double sp32 = 32.0;

  // Radii
  static const double radiusPanel = 32.0;
  static const double radiusCard = 20.0;
  static const double radiusButton = 16.0;
  static const double radiusControl = 14.0;
  static const double radiusKey = 16.0;
  static const double minTouch = 44.0;

  // Transitions (150-250ms ease-out)
  static const Duration fastDuration = Duration(milliseconds: 160);
  static const Duration normalDuration = Duration(milliseconds: 220);
  static const Curve easeOut = Curves.easeOutCubic;

  // Font stack: SF Pro -> Inter -> system sans
  static const String fontFamily = 'SF Pro Display';
  static const List<String> fontFallback = <String>[
    'SF Pro Text',
    'Inter',
    '-apple-system',
    'Segoe UI',
    'Roboto',
    'sans-serif',
  ];

  static const LoginAppleTokens light = LoginAppleTokens._(
    isDark: false,
    background: Color(0xFFF5F5F7),
    card: Color(0xFFFFFFFF),
    fill: Color(0xFFF0F0F3),
    fillPressed: Color(0xFFE3E3E9),
    text: Color(0xFF1D1D1F),
    textSecondary: Color(0xFF626267),
    primary: Color(0xFF0066CC),
    primaryPressed: Color(0xFF0055AA),
    primaryText: Color(0xFFFFFFFF),
    primaryDisabledBg: Color(0xFFE5E5EA),
    primaryDisabledFg: Color(0xFF626267),
    offlineFg: Color(0xFF8A4B00),
    offlineBg: Color(0xFFFFF1DC),
    onlineFg: Color(0xFF1B6E32),
    onlineBg: Color(0xFFE6F4EA),
    errorFg: Color(0xFFB42318),
    errorBg: Color(0xFFFDECEC),
    hairline: Color(0x12000000),
    focusRing: Color(0xFF0066CC),
  );

  static const LoginAppleTokens dark = LoginAppleTokens._(
    isDark: true,
    background: Color(0xFF000000),
    card: Color(0xFF1C1C1E),
    fill: Color(0xFF2C2C2E),
    fillPressed: Color(0xFF3A3A3C),
    text: Color(0xFFF5F5F7),
    textSecondary: Color(0xFFA1A1A6),
    primary: Color(0xFF0A6CD6),
    primaryPressed: Color(0xFF085AB5),
    primaryText: Color(0xFFFFFFFF),
    primaryDisabledBg: Color(0xFF2C2C2E),
    primaryDisabledFg: Color(0xFFA1A1A6),
    offlineFg: Color(0xFFFFB340),
    offlineBg: Color(0xFF33240A),
    onlineFg: Color(0xFF63D77F),
    onlineBg: Color(0xFF10301A),
    errorFg: Color(0xFFFF6961),
    errorBg: Color(0xFF3A1618),
    hairline: Color(0x1AFFFFFF),
    focusRing: Color(0xFF0A6CD6),
  );

  static LoginAppleTokens of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  TextStyle style({
    required double size,
    FontWeight weight = FontWeight.w400,
    Color? color,
    double? height,
    double? letterSpacing,
    bool tabular = false,
  }) {
    return TextStyle(
      fontFamily: fontFamily,
      fontFamilyFallback: fontFallback,
      fontSize: size,
      fontWeight: weight,
      color: color ?? text,
      height: height,
      letterSpacing: letterSpacing,
      fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
      decoration: TextDecoration.none,
    );
  }

  InputDecoration inputDecoration({
    required String labelText,
    required String hintText,
    Widget? prefixIcon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      labelText: labelText,
      hintText: hintText,
      labelStyle: style(size: 14, color: textSecondary),
      floatingLabelStyle: style(
        size: 13,
        weight: FontWeight.w600,
        color: primary,
      ),
      hintStyle: style(size: 15, color: textSecondary.withValues(alpha: 0.72)),
      filled: true,
      fillColor: fill,
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radiusControl),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radiusControl),
        borderSide: BorderSide(color: hairline, width: 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radiusControl),
        borderSide: BorderSide(color: focusRing, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radiusControl),
        borderSide: BorderSide(color: errorFg, width: 1.5),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radiusControl),
        borderSide: BorderSide(color: errorFg, width: 2),
      ),
      errorStyle: style(size: 12.5, weight: FontWeight.w500, color: errorFg),
    );
  }
}

/// Returns the restaurant dining service period name for [time].
String loginServicePeriodFor(DateTime time) {
  final mins = time.hour * 60 + time.minute;
  if (mins >= 300 && mins < 690) return 'Morning Service';
  if (mins >= 690 && mins < 960) return 'Lunch Service';
  if (mins >= 960 && mins < 1140) return 'Evening Service';
  if (mins >= 1140) return 'Dinner Service';
  return 'Late Night Service';
}

/// Full-quality transparent Dawatos sidebar lock-up (`DawatosEmblem` +
/// `DawatosWordmark`) that adapts cleanly between Light and Dark themes with
/// zero opaque card backing.
class LoginAppleBrandLockup extends StatelessWidget {
  const LoginAppleBrandLockup({
    super.key,
    this.emblemWidth = 48.0,
    this.wordmarkHeight = 26.0,
    this.gap = 10.0,
  });

  final double emblemWidth;
  final double wordmarkHeight;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final t = LoginAppleTokens.of(context);
    return Semantics(
      image: true,
      label: 'Dawatos',
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            DawatosEmblem(
              width: emblemWidth,
              inverted: t.isDark,
            ),
            SizedBox(width: gap),
            DawatosWordmark(
              height: wordmarkHeight,
              inverted: t.isDark,
            ),
          ],
        ),
      ),
    );
  }
}

/// Restaurant identity header placed at the top of the Sign-In panel: displays
/// the restaurant's custom logo image (if configured via [logoBase64]) or a
/// clean flat monogram badge, paired with the prominent restaurant name.
class LoginAppleRestaurantHeader extends StatefulWidget {
  const LoginAppleRestaurantHeader({
    super.key,
    required this.restaurantName,
    required this.badgeSize,
    required this.titleFontSize,
    this.logoBase64,
    this.gap = 12.0,
    this.horizontal = false,
  });

  final String restaurantName;
  final String? logoBase64;
  final double badgeSize;
  final double titleFontSize;
  final double gap;
  final bool horizontal;

  @override
  State<LoginAppleRestaurantHeader> createState() =>
      _LoginAppleRestaurantHeaderState();
}

class _LoginAppleRestaurantHeaderState
    extends State<LoginAppleRestaurantHeader> {
  String? _cachedRaw;
  Uint8List? _cachedBytes;

  @override
  void initState() {
    super.initState();
    _syncDecodedLogo();
  }

  @override
  void didUpdateWidget(covariant LoginAppleRestaurantHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.logoBase64 != widget.logoBase64) {
      _syncDecodedLogo();
    }
  }

  void _syncDecodedLogo() {
    final raw = widget.logoBase64?.trim();
    if (raw == _cachedRaw) return;
    _cachedRaw = raw;
    if (raw == null || raw.isEmpty) {
      _cachedBytes = null;
      return;
    }
    try {
      final clean = raw.contains(',') ? raw.split(',').last.trim() : raw;
      final decoded = base64Decode(clean);
      _cachedBytes = decoded.isNotEmpty ? decoded : null;
    } catch (_) {
      _cachedBytes = null;
    }
  }

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'R';
    if (parts.length == 1) {
      return parts.first
          .substring(0, math.min(2, parts.first.length))
          .toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final t = LoginAppleTokens.of(context);
    final bytes = _cachedBytes;
    final radius = widget.badgeSize * 0.24;
    final resolvedName = widget.restaurantName.trim().isEmpty
        ? 'Dawatos Bistro'
        : widget.restaurantName.trim();

    Widget emblem;
    if (bytes != null && bytes.isNotEmpty) {
      emblem = Container(
        key: const Key('login_restaurant_logo_image'),
        width: widget.badgeSize,
        height: widget.badgeSize,
        decoration: BoxDecoration(
          color: t.fill,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: t.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: Image.memory(
          bytes,
          width: widget.badgeSize,
          height: widget.badgeSize,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _fallbackBadge(t, radius, resolvedName),
        ),
      );
    } else {
      emblem = _fallbackBadge(t, radius, resolvedName);
    }

    final titleWidget = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        resolvedName,
        textAlign: widget.horizontal ? TextAlign.left : TextAlign.center,
        maxLines: 1,
        style: t.style(
          size: widget.titleFontSize,
          weight: FontWeight.w700,
          height: 1.12,
          letterSpacing: -0.8,
        ),
      ),
    );

    if (widget.horizontal) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          emblem,
          SizedBox(width: widget.gap),
          Flexible(child: titleWidget),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        emblem,
        SizedBox(height: widget.gap),
        titleWidget,
      ],
    );
  }

  Widget _fallbackBadge(LoginAppleTokens t, double radius, String name) {
    return Container(
      width: widget.badgeSize,
      height: widget.badgeSize,
      decoration: BoxDecoration(
        color: t.fill,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: t.hairline),
      ),
      alignment: Alignment.center,
      child: Text(
        _initials(name),
        style: t.style(
          size: (widget.badgeSize * 0.36).clamp(18.0, 42.0),
          weight: FontWeight.w700,
          letterSpacing: -0.6,
          color: t.text,
        ),
      ),
    );
  }
}

/// Original Dawatos rounded-square logo with proportional corner radius
/// (`96px -> 24px`, `48px -> 12px`).
class LoginAppleLogo extends StatelessWidget {
  const LoginAppleLogo({
    super.key,
    required this.size,
    this.radius,
  });

  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final resolvedRadius = radius ?? (size * 0.25);
    return Semantics(
      image: true,
      label: 'Dawatos logo',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(resolvedRadius),
        child: Image.asset(
          'assets/branding/app_icon.png',
          width: size,
          height: size,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
          gaplessPlayback: true,
        ),
      ),
    );
  }
}

/// Live ticking local clock supporting both the dramatic PC hero clock (up to
/// 152px) and compact tablet/mobile headers.
class LoginAppleClock extends StatefulWidget {
  const LoginAppleClock({
    super.key,
    required this.builder,
  });

  final Widget Function(
    BuildContext context,
    String timeText,
    String dateText,
    String servicePeriod,
  )
  builder;

  @override
  State<LoginAppleClock> createState() => _LoginAppleClockState();
}

class _LoginAppleClockState extends State<LoginAppleClock> {
  Timer? _timer;
  late DateTime _now;

  @override
  void initState() {
    super.initState();
    _now = DateTime.now();
    if (!PgMotion.isTestEnvironment) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        final next = DateTime.now();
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

  @override
  Widget build(BuildContext context) {
    final timeText = DateFormat('HH:mm').format(_now);
    final dateText = DateFormat('EEEE, d MMMM').format(_now);
    final period = loginServicePeriodFor(_now);
    return widget.builder(context, timeText, dateText, period);
  }
}

/// Single calm connectivity status banner/pill — never reveals server URLs on
/// the main screen.
class LoginAppleStatusCard extends StatelessWidget {
  const LoginAppleStatusCard({
    super.key,
    required this.cloudStatus,
    this.compact = false,
    this.onTap,
  });

  final CloudSyncStatus cloudStatus;
  final bool compact;
  final VoidCallback? onTap;

  bool get _isOnline =>
      cloudStatus.mode == AppMode.cloudOnline && cloudStatus.isOnline;

  @override
  Widget build(BuildContext context) {
    final t = LoginAppleTokens.of(context);
    final fg = _isOnline ? t.onlineFg : t.offlineFg;
    final bg = _isOnline ? t.onlineBg : t.offlineBg;

    final String message = _isOnline
        ? 'Online'
        : 'Offline. Billing still works. Orders sync when you reconnect.';

    final Widget content = _isOnline
        ? Container(
            key: const Key('login_status_online'),
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 12 : 16,
              vertical: compact ? 8 : 10,
            ),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(
                compact ? 14 : LoginAppleTokens.radiusCard,
              ),
            ),
            child: Row(
              mainAxisSize: compact ? MainAxisSize.max : MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: fg,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  message,
                  style: t.style(
                    size: compact ? 13.5 : 14,
                    weight: FontWeight.w600,
                    color: fg,
                  ),
                ),
                if (compact && onTap != null) ...[
                  const Spacer(),
                  Icon(LucideIcons.chevronRight, size: 16, color: fg),
                ],
              ],
            ),
          )
        : Container(
            key: const Key('login_status_offline'),
            width: double.infinity,
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 14 : 16,
              vertical: compact ? 10 : 14,
            ),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(
                compact ? 14 : LoginAppleTokens.radiusCard,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(
                  LucideIcons.wifiOff,
                  size: compact ? 16 : 18,
                  color: fg,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.style(
                      size: compact ? 13 : 14,
                      weight: FontWeight.w500,
                      color: fg,
                      height: 1.35,
                    ),
                  ),
                ),
                if (onTap != null) ...[
                  const SizedBox(width: 8),
                  Icon(LucideIcons.chevronRight, size: 16, color: fg),
                ],
              ],
            ),
          );

    if (onTap == null) {
      return Semantics(
        liveRegion: true,
        label: message,
        child: content,
      );
    }

    return Semantics(
      button: true,
      label: '$message. Open connection settings.',
      child: _ApplePressSurface(
        onTap: onTap,
        borderRadius: BorderRadius.circular(
          compact ? 14 : LoginAppleTokens.radiusCard,
        ),
        minHeight: LoginAppleTokens.minTouch,
        child: content,
      ),
    );
  }
}

/// Flat Apple metric card displaying live restaurant stats (Tables live, Open KOTs).
class LoginAppleMetricCard extends StatelessWidget {
  const LoginAppleMetricCard({
    super.key,
    required this.label,
    required this.value,
    this.compact = false,
  });

  final String label;
  final String value;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = LoginAppleTokens.of(context);
    return Semantics(
      label: '$label: $value',
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 16 : 20,
          vertical: compact ? 12 : 16,
        ),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(LoginAppleTokens.radiusCard),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.style(
                size: compact ? 24 : 32,
                weight: FontWeight.w600,
                height: 1.1,
                letterSpacing: -0.6,
                tabular: true,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.style(
                size: compact ? 12.5 : 13.5,
                weight: FontWeight.w500,
                color: t.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Flat 3-segment Apple control (`PIN` / `Password` / `Owner`) powered by a
/// spring-driven magnetic sliding pill that glides smoothly between tabs,
/// subtly stretches during transit, leans gently toward pointer hover, and
/// supports horizontal drag-to-snap.
class LoginAppleSegmentedControl extends StatefulWidget {
  const LoginAppleSegmentedControl({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelect;

  static const _segments = <({Key key, String label})>[
    (key: Key('login_tab_pin'), label: 'PIN'),
    (key: Key('login_tab_password'), label: 'Password'),
    (key: Key('login_tab_owner'), label: 'Owner'),
  ];

  @override
  State<LoginAppleSegmentedControl> createState() =>
      _LoginAppleSegmentedControlState();
}

class _LoginAppleSegmentedControlState extends State<LoginAppleSegmentedControl>
    with SingleTickerProviderStateMixin {
  // Subtle magnetic spring-overshoot easing that terminates deterministically.
  static const Cubic _magneticCurve = Cubic(0.22, 1.16, 0.36, 1.0);

  late final AnimationController _slideCtrl;
  double _fromPos = 0.0;
  double _toPos = 0.0;
  double _dragPos = 0.0;
  double _hoverPullPx = 0.0;
  int? _hoveredIndex;
  bool _isDragging = false;

  @override
  void initState() {
    super.initState();
    _fromPos = widget.selectedIndex.toDouble();
    _toPos = _fromPos;
    _dragPos = _fromPos;
    _slideCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: 1.0,
    );
  }

  double get _currentPos {
    if (_isDragging) return _dragPos;
    final t = _magneticCurve.transform(_slideCtrl.value.clamp(0.0, 1.0));
    return _fromPos + (_toPos - _fromPos) * t;
  }

  @override
  void didUpdateWidget(covariant LoginAppleSegmentedControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex && !_isDragging) {
      _animateToIndex(widget.selectedIndex);
    }
  }

  void _animateToIndex(int index) {
    final target = index.toDouble().clamp(
      0.0,
      (LoginAppleSegmentedControl._segments.length - 1).toDouble(),
    );
    if (PgMotion.reduced(context)) {
      _slideCtrl.stop();
      _fromPos = target;
      _toPos = target;
      _slideCtrl.value = 1.0;
      return;
    }
    _fromPos = _currentPos;
    _toPos = target;
    _slideCtrl.forward(from: 0.0);
  }

  @override
  void dispose() {
    _slideCtrl.dispose();
    super.dispose();
  }

  void _updateHover(Offset localPosition, double totalWidth) {
    if (totalWidth <= 0 || PgMotion.reduced(context)) return;
    final count = LoginAppleSegmentedControl._segments.length;
    final segW = totalWidth / count;
    final activeCenter = (widget.selectedIndex + 0.5) * segW;
    final rawDelta = localPosition.dx - activeCenter;
    // Gentle magnetic pull (±4.5px max) toward the cursor position.
    final nextPull = (rawDelta / segW).clamp(-1.0, 1.0) * 4.5;
    final nextHovered = (localPosition.dx / segW).floor().clamp(0, count - 1);
    if ((nextPull - _hoverPullPx).abs() > 0.2 || nextHovered != _hoveredIndex) {
      setState(() {
        _hoverPullPx = nextPull;
        _hoveredIndex = nextHovered;
      });
    }
  }

  void _clearHover() {
    if (_hoverPullPx != 0.0 || _hoveredIndex != null) {
      setState(() {
        _hoverPullPx = 0.0;
        _hoveredIndex = null;
      });
    }
  }

  void _handleDragUpdate(DragUpdateDetails details, double totalWidth) {
    if (totalWidth <= 0) return;
    final count = LoginAppleSegmentedControl._segments.length;
    final segW = totalWidth / count;
    setState(() {
      _dragPos = (_dragPos + details.delta.dx / segW).clamp(
        -0.08,
        (count - 1) + 0.08,
      );
    });
  }

  void _handleDragEnd(DragEndDetails details) {
    final count = LoginAppleSegmentedControl._segments.length;
    final target = _dragPos.round().clamp(0, count - 1);
    setState(() {
      _fromPos = _dragPos;
      _toPos = target.toDouble();
      _isDragging = false;
    });
    if (PgMotion.reduced(context)) {
      _slideCtrl.value = 1.0;
    } else {
      _slideCtrl.forward(from: 0.0);
    }
    if (target != widget.selectedIndex) {
      HapticFeedback.selectionClick();
      widget.onSelect(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = LoginAppleTokens.of(context);
    final reduced = PgMotion.reduced(context);
    final count = LoginAppleSegmentedControl._segments.length;
    final dur = _appleThemeSafeDuration(context, LoginAppleTokens.fastDuration);

    return Container(
      key: const Key('login_magnetic_segmented_control'),
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: t.fill,
        borderRadius: BorderRadius.circular(LoginAppleTokens.radiusControl + 2),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final innerW = constraints.maxWidth;
          final innerH = constraints.maxHeight;
          final segW = innerW / count;

          return MouseRegion(
            onHover: (e) => _updateHover(e.localPosition, innerW),
            onExit: (_) => _clearHover(),
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: (_) {
                _dragPos = _currentPos;
                _isDragging = true;
                _slideCtrl.stop();
              },
              onHorizontalDragUpdate: (d) => _handleDragUpdate(d, innerW),
              onHorizontalDragEnd: _handleDragEnd,
              onHorizontalDragCancel: () {
                _isDragging = false;
                _animateToIndex(widget.selectedIndex);
              },
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _slideCtrl,
                  builder: (context, _) {
                    final pos = _currentPos.clamp(-0.08, (count - 1) + 0.08);
                    final travelDist = (_toPos - _fromPos).abs();
                    final midWave = _slideCtrl.isAnimating
                        ? math.sin(_slideCtrl.value * math.pi) *
                              travelDist.clamp(0.0, 1.5)
                        : 0.0;
                    // Liquid horizontal stretch while gliding between segments.
                    final stretch = reduced
                        ? 0.0
                        : (midWave * 0.055).clamp(0.0, 0.075);
                    final magneticOffset =
                        (_isDragging || reduced || _slideCtrl.isAnimating)
                        ? 0.0
                        : _hoverPullPx;
                    final pillLeft = (pos * segW + magneticOffset)
                        .clamp(0.0, math.max(0.0, innerW - segW))
                        .toDouble();

                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // Subtle magnetic hover ghost highlight under hovered inactive tab
                        if (_hoveredIndex != null &&
                            _hoveredIndex != widget.selectedIndex &&
                            !_isDragging)
                          AnimatedPositioned(
                            duration: dur,
                            curve: LoginAppleTokens.easeOut,
                            left: _hoveredIndex! * segW,
                            top: 0,
                            width: segW,
                            height: innerH,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: t.text.withValues(
                                    alpha: t.isDark ? 0.06 : 0.04,
                                  ),
                                  borderRadius: BorderRadius.circular(11),
                                ),
                              ),
                            ),
                          ),

                        // Magnetic sliding active pill
                        Positioned(
                          left: pillLeft,
                          top: 0,
                          width: segW,
                          height: innerH,
                          child: IgnorePointer(
                            child: Transform.scale(
                              scaleX: 1.0 + stretch,
                              scaleY: 1.0 - (stretch * 0.35),
                              child: Container(
                                key: const Key('login_magnetic_pill'),
                                decoration: BoxDecoration(
                                  color: t.card,
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(
                                    color: t.hairline,
                                    width: 0.8,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: t.isDark ? 0.28 : 0.07,
                                      ),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),

                        // Interactive tab labels
                        Row(
                          children: [
                            for (var i = 0; i < count; i++)
                              Expanded(
                                child: Semantics(
                                  button: true,
                                  selected: widget.selectedIndex == i,
                                  label:
                                      '${LoginAppleSegmentedControl._segments[i].label} sign in tab',
                                  child: _AppleFocusTap(
                                    key: LoginAppleSegmentedControl
                                        ._segments[i]
                                        .key,
                                    borderRadius: BorderRadius.circular(11),
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      widget.onSelect(i);
                                    },
                                    child: Center(
                                      child: Builder(
                                        builder: (context) {
                                          final closeness =
                                              (1.0 - (pos - i).abs()).clamp(
                                                0.0,
                                                1.0,
                                              );
                                          final labelColor = Color.lerp(
                                            t.textSecondary,
                                            t.text,
                                            closeness,
                                          )!;
                                          final labelScale =
                                              0.97 + (0.03 * closeness);
                                          return Transform.scale(
                                            scale: reduced ? 1.0 : labelScale,
                                            child: Text(
                                              LoginAppleSegmentedControl
                                                  ._segments[i]
                                                  .label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: t.style(
                                                size: 14,
                                                weight: closeness > 0.5
                                                    ? FontWeight.w600
                                                    : FontWeight.w500,
                                                color: labelColor,
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Adaptive 4–6 digit PIN dot indicator: renders 4 crisp dots by default and
/// smoothly reveals a 5th/6th dot when a longer 5–6 digit PIN is entered.
class LoginApplePinDots extends StatelessWidget {
  const LoginApplePinDots({
    super.key,
    required this.length,
    required this.hasError,
    required this.shakeAnimation,
    this.minDots = 4,
    this.maxLength = 6,
    this.onTap,
  });

  final int length;
  final bool hasError;
  final Animation<double> shakeAnimation;
  final int minDots;
  final int maxLength;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = LoginAppleTokens.of(context);
    final dur = _appleThemeSafeDuration(context, LoginAppleTokens.fastDuration);
    final reduced = PgMotion.reduced(context);
    final visibleDots = math.max(minDots, length.clamp(0, maxLength));

    return Semantics(
      label: '$length PIN digits entered ($minDots to $maxLength digits)',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedBuilder(
          animation: shakeAnimation,
          builder: (context, child) {
            final dx = reduced
                ? 0.0
                : math.sin(shakeAnimation.value * math.pi * 4) *
                      (1.0 - shakeAnimation.value) *
                      10.0;
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          child: AnimatedSize(
            duration: dur,
            curve: LoginAppleTokens.easeOut,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < visibleDots; i++) ...[
                  if (i > 0) const SizedBox(width: 18),
                  AnimatedContainer(
                    key: Key('login_pin_dot_$i'),
                    duration: dur,
                    curve: LoginAppleTokens.easeOut,
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < length
                          ? (hasError ? t.errorFg : t.text)
                          : Colors.transparent,
                      border: Border.all(
                        color: hasError
                            ? t.errorFg
                            : (i < length
                                  ? t.text
                                  : t.textSecondary.withValues(alpha: 0.42)),
                        width: 1.75,
                      ),
                    ),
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

/// 3x4 flat Apple PIN keypad (`1-9`, `Clear`, `0`, `Delete`) with 0.96 press
/// detent, hardware key flash feedback, visible focus rings, and >= 44px keys.
class LoginAppleKeypad extends StatelessWidget {
  const LoginAppleKeypad({
    super.key,
    required this.keyHeight,
    required this.gap,
    required this.enabled,
    required this.canClearOrDelete,
    required this.onDigit,
    required this.onClear,
    required this.onDelete,
    this.activeHardwareKey,
  });

  final double keyHeight;
  final double gap;
  final bool enabled;
  final bool canClearOrDelete;
  final ValueChanged<String> onDigit;
  final VoidCallback onClear;
  final VoidCallback onDelete;
  final String? activeHardwareKey;

  @override
  Widget build(BuildContext context) {
    final effectiveHeight = math.max(LoginAppleTokens.minTouch, keyHeight);
    final digitFontSize = (effectiveHeight * 0.38).clamp(20.0, 28.0);

    Widget digitKey(String d) => Expanded(
      child: _AppleKeypadKey(
        key: Key('pin_key_$d'),
        height: effectiveHeight,
        enabled: enabled,
        forcePressed: activeHardwareKey == d,
        semanticsLabel: 'Digit $d',
        onTap: () => onDigit(d),
        child: Text(
          d,
          style: LoginAppleTokens.of(context).style(
            size: digitFontSize,
            weight: FontWeight.w500,
            tabular: true,
          ),
        ),
      ),
    );

    final t = LoginAppleTokens.of(context);
    final actionEnabled = enabled && canClearOrDelete;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            digitKey('1'),
            SizedBox(width: gap),
            digitKey('2'),
            SizedBox(width: gap),
            digitKey('3'),
          ],
        ),
        SizedBox(height: gap),
        Row(
          children: [
            digitKey('4'),
            SizedBox(width: gap),
            digitKey('5'),
            SizedBox(width: gap),
            digitKey('6'),
          ],
        ),
        SizedBox(height: gap),
        Row(
          children: [
            digitKey('7'),
            SizedBox(width: gap),
            digitKey('8'),
            SizedBox(width: gap),
            digitKey('9'),
          ],
        ),
        SizedBox(height: gap),
        Row(
          children: [
            Expanded(
              child: _AppleKeypadKey(
                key: const Key('pin_key_clear'),
                height: effectiveHeight,
                enabled: actionEnabled,
                subtle: true,
                forcePressed: activeHardwareKey == 'clear',
                semanticsLabel: 'Clear PIN',
                onTap: onClear,
                child: Text(
                  'Clear',
                  style: t.style(
                    size: (effectiveHeight * 0.22).clamp(13.0, 15.5),
                    weight: FontWeight.w500,
                    color: actionEnabled
                        ? t.text
                        : t.textSecondary.withValues(alpha: 0.45),
                  ),
                ),
              ),
            ),
            SizedBox(width: gap),
            digitKey('0'),
            SizedBox(width: gap),
            Expanded(
              child: _AppleKeypadKey(
                key: const Key('pin_key_backspace'),
                height: effectiveHeight,
                enabled: actionEnabled,
                subtle: true,
                forcePressed: activeHardwareKey == 'backspace',
                semanticsLabel: 'Delete last digit',
                onTap: onDelete,
                child: Icon(
                  LucideIcons.delete,
                  size: (effectiveHeight * 0.30).clamp(18.0, 22.0),
                  color: actionEnabled
                      ? t.text
                      : t.textSecondary.withValues(alpha: 0.45),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _AppleKeypadKey extends StatefulWidget {
  const _AppleKeypadKey({
    super.key,
    required this.height,
    required this.enabled,
    required this.semanticsLabel,
    required this.onTap,
    required this.child,
    this.subtle = false,
    this.forcePressed = false,
  });

  final double height;
  final bool enabled;
  final String semanticsLabel;
  final VoidCallback onTap;
  final Widget child;
  final bool subtle;
  final bool forcePressed;

  @override
  State<_AppleKeypadKey> createState() => _AppleKeypadKeyState();
}

class _AppleKeypadKeyState extends State<_AppleKeypadKey> {
  bool _pressed = false;
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final t = LoginAppleTokens.of(context);
    final reduced = PgMotion.reduced(context);
    final isDown = (_pressed || widget.forcePressed) && widget.enabled;
    final dur = _appleThemeSafeDuration(context, LoginAppleTokens.fastDuration);

    final Color bg;
    if (widget.subtle) {
      bg = isDown
          ? t.fillPressed
          : (_hovered && widget.enabled ? t.fill : Colors.transparent);
    } else {
      bg = isDown
          ? t.fillPressed
          : (_hovered && widget.enabled
                ? Color.lerp(t.fill, t.fillPressed, 0.45)!
                : t.fill);
    }

    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: widget.semanticsLabel,
      child: Focus(
        onFocusChange: (f) => setState(() => _focused = f),
        onKeyEvent: (node, event) {
          if (!widget.enabled || event is! KeyDownEvent) {
            return KeyEventResult.ignored;
          }
          if (event.logicalKey == LogicalKeyboardKey.space ||
              event.logicalKey == LogicalKeyboardKey.enter) {
            widget.onTap();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: MouseRegion(
          cursor: widget.enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: widget.enabled
                ? (_) => setState(() => _pressed = true)
                : null,
            onTapUp: widget.enabled
                ? (_) => setState(() => _pressed = false)
                : null,
            onTapCancel: () => setState(() => _pressed = false),
            onTap: widget.enabled ? widget.onTap : null,
            child: AnimatedScale(
              scale: (isDown && !reduced) ? 0.96 : 1.0,
              duration: dur,
              curve: LoginAppleTokens.easeOut,
              child: AnimatedContainer(
                duration: dur,
                curve: LoginAppleTokens.easeOut,
                height: widget.height,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(
                    LoginAppleTokens.radiusKey,
                  ),
                  border: _focused
                      ? Border.all(color: t.focusRing, width: 2)
                      : null,
                ),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Full-width Apple Primary CTA button (`#0066CC` light / `#0A6CD6` dark) with
/// centered inline loading spinner and double-tap lock.
class LoginApplePrimaryButton extends StatefulWidget {
  const LoginApplePrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
    this.height = 52.0,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final double height;

  @override
  State<LoginApplePrimaryButton> createState() =>
      _LoginApplePrimaryButtonState();
}

class _LoginApplePrimaryButtonState extends State<LoginApplePrimaryButton> {
  bool _pressed = false;
  bool _focused = false;

  bool get _enabled => widget.onPressed != null && !widget.isLoading;

  @override
  Widget build(BuildContext context) {
    final t = LoginAppleTokens.of(context);
    final reduced = PgMotion.reduced(context);
    final dur = _appleThemeSafeDuration(context, LoginAppleTokens.fastDuration);
    final effectiveHeight = math.max(LoginAppleTokens.minTouch, widget.height);

    final Color bg;
    if (widget.isLoading) {
      bg = t.primary;
    } else if (!_enabled) {
      bg = t.primaryDisabledBg;
    } else {
      bg = _pressed ? t.primaryPressed : t.primary;
    }

    final Color fg = (_enabled || widget.isLoading)
        ? t.primaryText
        : t.primaryDisabledFg;

    return Semantics(
      button: true,
      enabled: _enabled,
      label: widget.isLoading ? '${widget.label}, loading' : widget.label,
      child: Focus(
        onFocusChange: (f) => setState(() => _focused = f),
        onKeyEvent: (node, event) {
          if (!_enabled || event is! KeyDownEvent) {
            return KeyEventResult.ignored;
          }
          if (event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.space) {
            widget.onPressed?.call();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: MouseRegion(
          cursor: _enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: _enabled ? (_) => setState(() => _pressed = true) : null,
            onTapUp: _enabled ? (_) => setState(() => _pressed = false) : null,
            onTapCancel: () => setState(() => _pressed = false),
            onTap: _enabled ? widget.onPressed : null,
            child: AnimatedScale(
              scale: (_pressed && _enabled && !reduced) ? 0.98 : 1.0,
              duration: dur,
              curve: LoginAppleTokens.easeOut,
              child: AnimatedContainer(
                duration: dur,
                curve: LoginAppleTokens.easeOut,
                height: effectiveHeight,
                width: double.infinity,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(
                    LoginAppleTokens.radiusButton,
                  ),
                  border: _focused
                      ? Border.all(
                          color: t.isDark ? Colors.white : t.text,
                          width: 2,
                        )
                      : null,
                ),
                child: widget.isLoading
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            t.primaryText,
                          ),
                        ),
                      )
                    : Text(
                        widget.label,
                        style: t.style(
                          size: 16,
                          weight: FontWeight.w600,
                          color: fg,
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

/// Flat calm utility button (`Connection`, Theme toggle) with >= 44px touch
/// target, 0.96 press scale, and keyboard focus ring.
class LoginAppleUtilityButton extends StatelessWidget {
  const LoginAppleUtilityButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.label,
    this.tooltip,
    this.semanticsLabel,
    this.useCardSurface = true,
  });

  final IconData icon;
  final String? label;
  final String? tooltip;
  final String? semanticsLabel;
  final VoidCallback onTap;
  final bool useCardSurface;

  @override
  Widget build(BuildContext context) {
    final t = LoginAppleTokens.of(context);
    final child = _ApplePressSurface(
      onTap: onTap,
      minHeight: LoginAppleTokens.minTouch,
      minWidth: LoginAppleTokens.minTouch,
      borderRadius: BorderRadius.circular(LoginAppleTokens.radiusControl),
      backgroundColor: useCardSurface ? t.card : t.fill,
      pressedColor: t.fillPressed,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: label != null ? 16 : 12,
          vertical: 10,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: t.text),
            if (label != null) ...[
              const SizedBox(width: 8),
              Text(
                label!,
                style: t.style(
                  size: 14,
                  weight: FontWeight.w500,
                  color: t.text,
                ),
              ),
            ],
          ],
        ),
      ),
    );

    final wrapped = Semantics(
      button: true,
      label: semanticsLabel ?? label ?? tooltip ?? 'Action button',
      child: child,
    );

    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: wrapped);
    }
    return wrapped;
  }
}

/// Signature Agave Teal & Antique Brass theme toggle button wired to
/// [PgThemeReveal] for smooth organic circular liquid light/dark transitions.
class LoginAppleThemeToggleButton extends StatelessWidget {
  const LoginAppleThemeToggleButton({
    super.key,
    required this.onToggle,
    this.showLabel = true,
  });

  final void Function({BuildContext? originContext}) onToggle;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final t = LoginAppleTokens.of(context);
    final badgeTint = PgThemeRevealPalette.iconBadgeTintFor(isDark: t.isDark);
    final borderTint = PgThemeRevealPalette.borderTintFor(isDark: t.isDark);
    final semantic = t.isDark
        ? 'Switch to light theme'
        : 'Switch to dark theme';

    return Tooltip(
      message: semantic,
      child: Semantics(
        button: true,
        label: semantic,
        child: Builder(
          builder: (btnCtx) => _ApplePressSurface(
            onTap: () => onToggle(originContext: btnCtx),
            minHeight: LoginAppleTokens.minTouch,
            minWidth: LoginAppleTokens.minTouch,
            borderRadius: BorderRadius.circular(LoginAppleTokens.radiusControl),
            backgroundColor: t.card,
            pressedColor: t.fillPressed,
            borderColor: borderTint,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: showLabel ? 12 : 8,
                vertical: 8,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: badgeTint,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: PgThemeToggleIcon(isDark: t.isDark, size: 15),
                  ),
                  if (showLabel) ...[
                    const SizedBox(width: 8),
                    Text(
                      t.isDark ? 'Light' : 'Dark',
                      style: t.style(
                        size: 14,
                        weight: FontWeight.w500,
                        color: t.text,
                      ),
                    ),
                    const SizedBox(width: 4),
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

/// Reusable press-scale + visible focus-ring wrapper.
class _ApplePressSurface extends StatefulWidget {
  const _ApplePressSurface({
    required this.child,
    required this.onTap,
    required this.borderRadius,
    this.minHeight = LoginAppleTokens.minTouch,
    this.minWidth = 0,
    this.backgroundColor,
    this.pressedColor,
    this.borderColor,
  });

  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius borderRadius;
  final double minHeight;
  final double minWidth;
  final Color? backgroundColor;
  final Color? pressedColor;
  final Color? borderColor;

  @override
  State<_ApplePressSurface> createState() => _ApplePressSurfaceState();
}

class _ApplePressSurfaceState extends State<_ApplePressSurface> {
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final t = LoginAppleTokens.of(context);
    final reduced = PgMotion.reduced(context);
    final dur = _appleThemeSafeDuration(context, LoginAppleTokens.fastDuration);
    final enabled = widget.onTap != null;

    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (node, event) {
        if (!enabled || event is! KeyDownEvent) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.space) {
          widget.onTap?.call();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
          onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: (_pressed && enabled && !reduced) ? 0.96 : 1.0,
            duration: dur,
            curve: LoginAppleTokens.easeOut,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: widget.minHeight,
                minWidth: widget.minWidth,
              ),
              child: AnimatedContainer(
                duration: dur,
                curve: LoginAppleTokens.easeOut,
                decoration: BoxDecoration(
                  color: _pressed && widget.pressedColor != null
                      ? widget.pressedColor
                      : widget.backgroundColor,
                  borderRadius: widget.borderRadius,
                  border: _focused
                      ? Border.all(color: t.focusRing, width: 2)
                      : (widget.borderColor != null
                            ? Border.all(color: widget.borderColor!)
                            : null),
                ),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AppleFocusTap extends StatefulWidget {
  const _AppleFocusTap({
    super.key,
    required this.child,
    required this.borderRadius,
    required this.onTap,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final VoidCallback onTap;

  @override
  State<_AppleFocusTap> createState() => _AppleFocusTapState();
}

class _AppleFocusTapState extends State<_AppleFocusTap> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final t = LoginAppleTokens.of(context);
    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.space) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: widget.borderRadius,
              border: _focused
                  ? Border.all(color: t.focusRing, width: 2)
                  : null,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Flat Apple inline error/lockout callout banner with WCAG AA contrast.
class LoginAppleMessageBanner extends StatelessWidget {
  const LoginAppleMessageBanner({
    super.key,
    required this.message,
    this.isLockout = false,
  });

  final String message;
  final bool isLockout;

  @override
  Widget build(BuildContext context) {
    final t = LoginAppleTokens.of(context);
    final fg = isLockout ? t.offlineFg : t.errorFg;
    final bg = isLockout ? t.offlineBg : t.errorBg;

    return Semantics(
      liveRegion: true,
      label: message,
      child: Container(
        key: isLockout ? const Key('login_lockout_banner') : null,
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(LoginAppleTokens.radiusControl),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isLockout ? LucideIcons.clock : LucideIcons.alertCircle,
              size: 16,
              color: fg,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: t.style(
                  size: 13.5,
                  weight: FontWeight.w500,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Flat Apple Connection Inspector displayed as a centered Dialog on PC/Tablet
/// and a Modal Bottom Sheet on Mobile.
///
/// Shows Server Address, Paired Outlet, Outbox Count, and a confirmation-guarded
/// Re-Pair action (plus Unpair when paired).
class LoginAppleConnectionModal extends StatelessWidget {
  const LoginAppleConnectionModal({
    super.key,
    required this.cloudStatus,
    required this.restaurantName,
    required this.onRePair,
    this.onUnpair,
    this.isBottomSheet = false,
  });

  final CloudSyncStatus cloudStatus;
  final String restaurantName;
  final VoidCallback onRePair;
  final VoidCallback? onUnpair;
  final bool isBottomSheet;

  bool get _isOnline =>
      cloudStatus.mode == AppMode.cloudOnline && cloudStatus.isOnline;

  @override
  Widget build(BuildContext context) {
    final t = LoginAppleTokens.of(context);
    final outletName = cloudStatus.isPaired
        ? (cloudStatus.restaurantName.trim().isNotEmpty
              ? cloudStatus.restaurantName.trim()
              : (cloudStatus.restaurantSlug.isNotEmpty
                    ? cloudStatus.restaurantSlug
                    : restaurantName))
        : '$restaurantName (Local)';
    final serverAddress = cloudStatus.isPaired
        ? cloudStatus.displayEndpoint
        : 'Not paired (Local offline storage)';
    final outboxLabel = cloudStatus.pendingOutboxCount == 0
        ? '0 pending'
        : '${cloudStatus.pendingOutboxCount} queued';

    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isBottomSheet) ...[
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: t.textSecondary.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        Row(
          children: [
            Expanded(
              child: Text(
                'Connection',
                style: t.style(
                  size: 22,
                  weight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
            ),
            LoginAppleUtilityButton(
              icon: LucideIcons.x,
              semanticsLabel: 'Close connection details',
              useCardSurface: false,
              onTap: () => Navigator.of(context).pop(),
            ),
          ],
        ),
        const SizedBox(height: 16),
        LoginAppleStatusCard(cloudStatus: cloudStatus),
        const SizedBox(height: 16),
        Container(
          decoration: BoxDecoration(
            color: t.fill,
            borderRadius: BorderRadius.circular(LoginAppleTokens.radiusCard),
          ),
          child: Column(
            children: [
              _ConnectionInfoRow(
                label: 'Server address',
                value: serverAddress,
                tabular: true,
              ),
              Divider(height: 1, color: t.hairline, indent: 16, endIndent: 16),
              _ConnectionInfoRow(
                label: 'Paired outlet',
                value: outletName,
              ),
              Divider(height: 1, color: t.hairline, indent: 16, endIndent: 16),
              _ConnectionInfoRow(
                label: 'Outbox count',
                value: outboxLabel,
                tabular: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        LoginApplePrimaryButton(
          key: const Key('cloud_dialog_pair_btn'),
          label: cloudStatus.isPaired ? 'Re-Pair Terminal' : 'Pair Terminal',
          onPressed: onRePair,
        ),
        if (cloudStatus.isPaired && onUnpair != null) ...[
          const SizedBox(height: 8),
          _ApplePressSurface(
            onTap: onUnpair,
            borderRadius: BorderRadius.circular(LoginAppleTokens.radiusButton),
            backgroundColor: t.errorBg,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Unpair Terminal',
                  style: t.style(
                    size: 15,
                    weight: FontWeight.w600,
                    color: t.errorFg,
                  ),
                ),
              ),
            ),
          ),
        ],
        if (_isOnline) const SizedBox(height: 4),
      ],
    );

    if (isBottomSheet) {
      return SafeArea(
        top: false,
        child: Container(
          key: const Key('login_connection_sheet'),
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          decoration: BoxDecoration(
            color: t.card,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(LoginAppleTokens.radiusPanel),
            ),
          ),
          child: SingleChildScrollView(child: body),
        ),
      );
    }

    return Dialog(
      key: const Key('login_connection_dialog'),
      backgroundColor: t.card,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LoginAppleTokens.radiusPanel),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: body,
        ),
      ),
    );
  }
}

class _ConnectionInfoRow extends StatelessWidget {
  const _ConnectionInfoRow({
    required this.label,
    required this.value,
    this.tabular = false,
  });

  final String label;
  final String value;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    final t = LoginAppleTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Text(
            label,
            style: t.style(
              size: 14,
              weight: FontWeight.w500,
              color: t.textSecondary,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.style(
                size: 14,
                weight: FontWeight.w600,
                color: t.text,
                tabular: tabular,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
