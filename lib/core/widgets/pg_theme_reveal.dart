import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/plategrid_theme.dart';

/// Strictly curated Agave Teal & Antique Brass palette for PlateGrid's
/// theme switcher controls and organic liquid wavefront halo.
///
/// Zero orange, zero purple.
abstract final class PgThemeRevealPalette {
  /// Agave Teal (Light Mode primary wave & Moon icon accent).
  static const Color agaveLight = Color(0xFF008771);

  /// Luminous Agave Teal (Dark Mode primary wave & active dark indicator).
  static const Color agaveDark = Color(0xFF00D6B4);

  /// Antique Brass (Light Mode secondary caustic rim & warm light accent).
  static const Color brassLight = Color(0xFFB68524);

  /// Luminous Antique Brass (Dark Mode secondary caustic rim & Sun icon accent).
  static const Color brassDark = Color(0xFFDCA52E);

  /// Returns the Agave Teal tone tuned for [isDark] surfaces.
  static Color agaveFor({required bool isDark}) =>
      isDark ? agaveDark : agaveLight;

  /// Returns the Antique Brass tone tuned for [isDark] surfaces.
  static Color brassFor({required bool isDark}) =>
      isDark ? brassDark : brassLight;

  /// Returns the toggle icon accent color for the current [isDark] state:
  /// - In Dark mode (showing Sun to switch to Light): Luminous Antique Brass.
  /// - In Light mode (showing Moon to switch to Dark): Deep Agave Teal.
  static Color iconColorFor({required bool isDark}) =>
      isDark ? brassDark : agaveLight;

  /// Subtle pill background tint matching the active Agave/Brass icon.
  static Color iconBadgeTintFor({required bool isDark}) =>
      iconColorFor(isDark: isDark).withValues(alpha: isDark ? 0.16 : 0.11);

  /// Subtle hairline border tint matching the active Agave/Brass icon.
  static Color borderTintFor({required bool isDark}) =>
      iconColorFor(isDark: isDark).withValues(alpha: isDark ? 0.34 : 0.26);
}

/// Computes the minimum radius centered at [origin] required to cover the
/// entire [viewportSize] rectangle (i.e., distance to the farthest corner).
double computeMaxRevealRadius(Offset origin, Size viewportSize) {
  if (!origin.isFinite ||
      !viewportSize.width.isFinite ||
      !viewportSize.height.isFinite) {
    return 0.0;
  }
  final double w = math.max(0.0, viewportSize.width);
  final double h = math.max(0.0, viewportSize.height);
  final double dx = math.max(origin.dx.abs(), (w - origin.dx).abs());
  final double dy = math.max(origin.dy.abs(), (h - origin.dy).abs());
  return math.sqrt(dx * dx + dy * dy);
}

/// Computes the smooth organic liquid-wavefront envelope in `[0.0, 1.0]`.
///
/// Opens cleanly out of the toggle button, sustains lush viscous curvature
/// through the mid-viewport flood, and smoothly resolves to `0.0` before
/// `progress == 1.0` so the farthest corner clears with zero clipped remnants.
double _liquidWaveEnvelope(double progress) {
  final double t = progress.clamp(0.0, 1.0);
  const double settleThreshold = 0.965;
  if (t <= 0.0 || t >= settleThreshold) {
    return 0.0;
  }
  final double u = t / settleThreshold;
  return math.pow(math.sin(u * math.pi), 0.78).toDouble();
}

/// Builds a smooth, organic liquid-flooding closed [Path] centered at [origin].
///
/// Combines four gentle polar harmonics (directional surge, primary fluid
/// tongues, organic meniscus undulations, and capillary micro-ripples) joined
/// by a C1-smooth closed quadratic midpoint spline. Smoothly flattens to a
/// pure circle as [progress] approaches `1.0` so every corner of the viewport
/// is cleanly flooded.
Path buildLiquidWavePath({
  required Offset origin,
  required double baseRadius,
  required double progress,
  double maxRadius = 0.0,
  int waveSeed = 0,
  int sampleCount = 72,
  double radiusOffset = 0.0,
}) {
  final Path path = Path();
  if (!origin.isFinite || !baseRadius.isFinite || baseRadius <= 0.0) {
    return path;
  }

  final double t = progress.clamp(0.0, 1.0);
  final double envelope = _liquidWaveEnvelope(t);
  final double effectiveMax = maxRadius > 0.0 ? maxRadius : baseRadius;
  final double maxWaveAmp = math.min(
    baseRadius * 0.25,
    58.0 + (effectiveMax * 0.052),
  );
  final double amp = maxWaveAmp * envelope;
  final double seedPhase = waveSeed * 1.37;

  if (amp <= 0.35 || sampleCount < 8) {
    final double r = math.max(0.0, baseRadius + radiusOffset);
    if (r > 0.0) {
      path.addOval(Rect.fromCircle(center: origin, radius: r));
    }
    return path;
  }

  final double twoPiOverN = (2.0 * math.pi) / sampleCount;
  // Gentle fluid drift phases: lobes surge and breathe like liquid glass
  // instead of spinning mechanically.
  final double phaseA = (t * 1.45) + seedPhase;
  final double phaseB = -(t * 2.15) + (seedPhase * 1.31);
  final double phaseC = (t * 2.85) - (seedPhase * 0.73);
  final double phaseD = -(t * 1.90) + (seedPhase * 2.09);

  final List<Offset> points = List<Offset>.generate(sampleCount, (int i) {
    final double theta = i * twoPiOverN;
    final double wave =
        0.42 * math.sin(2.0 * theta + phaseA) +
        0.34 * math.sin(3.0 * theta + phaseB) +
        0.16 * math.cos(5.0 * theta + phaseC) +
        0.08 * math.sin(7.0 * theta + phaseD);
    final double r = math.max(0.0, baseRadius + radiusOffset + (amp * wave));
    return Offset(
      origin.dx + (r * math.cos(theta)),
      origin.dy + (r * math.sin(theta)),
    );
  }, growable: false);

  // Quadratic midpoint spline for C1-smooth organic liquid curvature.
  final Offset firstMid = Offset(
    (points.last.dx + points.first.dx) * 0.5,
    (points.last.dy + points.first.dy) * 0.5,
  );
  path.moveTo(firstMid.dx, firstMid.dy);
  for (int i = 0; i < points.length; i++) {
    final Offset curr = points[i];
    final Offset next = points[(i + 1) % points.length];
    final Offset mid = Offset(
      (curr.dx + next.dx) * 0.5,
      (curr.dy + next.dy) * 0.5,
    );
    path.quadraticBezierTo(curr.dx, curr.dy, mid.dx, mid.dy);
  }
  path.close();
  return path;
}

/// Inverted liquid-wavefront clipper using [PathFillType.evenOdd] so the
/// captured previous-theme snapshot is punched out inside the expanding organic
/// liquid flood, revealing the single live widget tree underneath with zero
/// state loss.
class PgThemeRevealClipper extends CustomClipper<Path> {
  const PgThemeRevealClipper({
    required this.origin,
    required this.radius,
    this.progress = 0.5,
    this.maxRadius = 0.0,
    this.waveSeed = 0,
    this.prebuiltWavePath,
  });

  final Offset origin;
  final double radius;
  final double progress;
  final double maxRadius;
  final int waveSeed;

  /// Optional pre-computed organic liquid contour shared with
  /// [PgThemeRevealHaloPainter] to avoid rebuilding the wave path twice per
  /// frame at 60/120 FPS.
  final Path? prebuiltWavePath;

  @override
  Path getClip(Size size) {
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    if (radius > 0.0 && radius.isFinite) {
      final wavePath =
          prebuiltWavePath ??
          buildLiquidWavePath(
            origin: origin,
            baseRadius: radius,
            progress: progress,
            maxRadius: maxRadius > 0.0 ? maxRadius : size.longestSide,
            waveSeed: waveSeed,
          );
      path.addPath(wavePath, Offset.zero);
    }
    return path;
  }

  @override
  bool shouldReclip(covariant PgThemeRevealClipper oldClipper) {
    return oldClipper.origin != origin ||
        oldClipper.radius != radius ||
        oldClipper.progress != progress ||
        oldClipper.maxRadius != maxRadius ||
        oldClipper.waveSeed != waveSeed ||
        !identical(oldClipper.prebuiltWavePath, prebuiltWavePath);
  }
}

/// Paints a refined Agave Teal & Antique Brass leading-edge liquid wavefront
/// halo along the expanding organic flood perimeter.
///
/// Strictly uses [PgThemeRevealPalette] (`#008771`/`#00D6B4` Agave Teal and
/// `#B68524`/`#DCA52E` Antique Brass) with zero blur filters so 60/120 FPS
/// frame budgets remain effortless on desktop, mobile, and Web CanvasKit.
class PgThemeRevealHaloPainter extends CustomPainter {
  const PgThemeRevealHaloPainter({
    required this.origin,
    required this.radius,
    required this.progress,
    required this.targetIsDark,
    this.maxRadius = 0.0,
    this.waveSeed = 0,
    this.prebuiltWavePath,
  });

  final Offset origin;
  final double radius;
  final double progress;
  final bool targetIsDark;
  final double maxRadius;
  final int waveSeed;

  /// Optional pre-computed organic liquid contour shared with
  /// [PgThemeRevealClipper].
  final Path? prebuiltWavePath;

  void _drawTransformedPath(
    Canvas canvas,
    Path path,
    double scale,
    Paint paint, {
    Offset translation = Offset.zero,
    double rotationRadians = 0.0,
  }) {
    canvas.save();
    canvas.translate(origin.dx + translation.dx, origin.dy + translation.dy);
    if (rotationRadians != 0.0) {
      canvas.rotate(rotationRadians);
    }
    if (scale != 1.0) {
      canvas.scale(scale, scale);
    }
    canvas.translate(-origin.dx, -origin.dy);
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double clamped = progress.clamp(0.0, 1.0);
    final double haloEnvelope = math.sin(clamped * math.pi);
    if (!radius.isFinite || radius <= 0.5 || haloEnvelope <= 0.001) {
      return;
    }

    final Color agave = PgThemeRevealPalette.agaveFor(isDark: targetIsDark);
    final Color brass = PgThemeRevealPalette.brassFor(isDark: targetIsDark);
    final Color agaveSpecular = Color.lerp(agave, Colors.white, 0.70)!;
    final Color brassCaustic = Color.lerp(brass, Colors.white, 0.42)!;
    final double resolvedMax = maxRadius > 0.0 ? maxRadius : size.longestSide;

    // Reuse the shared organic contour built for the clipper (zero double trig).
    final Path crestPath =
        prebuiltWavePath ??
        buildLiquidWavePath(
          origin: origin,
          baseRadius: radius,
          progress: clamped,
          maxRadius: resolvedMax,
          waveSeed: waveSeed,
        );

    // 1. Translucent Agave Teal liquid swell body (feathered fluid aura,
    // zero MaskFilter blur and zero nested clipPath so Skia/CanvasKit stays
    // locked at 60/120 FPS).
    canvas.drawPath(
      crestPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 38.0 + (14.0 * haloEnvelope)
        ..color = agave.withValues(
          alpha: (targetIsDark ? 0.11 : 0.085) * haloEnvelope,
        ),
    );
    canvas.drawPath(
      crestPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 18.0 + (7.0 * haloEnvelope)
        ..color = agave.withValues(
          alpha: (targetIsDark ? 0.22 : 0.17) * haloEnvelope,
        ),
    );

    // 3. Leading-edge Agave Teal & Antique Brass dual-tone liquid meniscus crest.
    final Rect shaderRect = Rect.fromCircle(
      center: origin,
      radius: radius + 48.0,
    );
    final double edgeAlpha = (targetIsDark ? 0.86 : 0.74) * haloEnvelope;
    canvas.drawPath(
      crestPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 3.8
        ..shader = SweepGradient(
          center: Alignment.center,
          transform: GradientRotation(clamped * 1.15),
          colors: [
            agave.withValues(alpha: edgeAlpha),
            brass.withValues(alpha: edgeAlpha),
            agave.withValues(alpha: edgeAlpha * 0.92),
            brass.withValues(alpha: edgeAlpha),
            agave.withValues(alpha: edgeAlpha),
          ],
          stops: const [0.0, 0.27, 0.52, 0.77, 1.0],
        ).createShader(shaderRect),
    );

    // 4. Raised wet-glass Agave specular filament riding behind the lip.
    if (radius > 5.0) {
      final double specScale = (radius - 2.8) / radius;
      _drawTransformedPath(
        canvas,
        crestPath,
        specScale,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 1.65
          ..color = agaveSpecular.withValues(
            alpha: (targetIsDark ? 0.58 : 0.66) * haloEnvelope,
          ),
      );
    }

    // 5. Inner Antique Brass subsurface caustic refraction rim.
    if (radius > 11.0) {
      final double causticScale = (radius - 8.5) / radius;
      _drawTransformedPath(
        canvas,
        crestPath,
        causticScale,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 1.35
          ..color = brassCaustic.withValues(
            alpha: (targetIsDark ? 0.38 : 0.30) * haloEnvelope,
          ),
      );
    }

    // 6. Secondary phase-shifted trailing liquid wake ripple behind the crest.
    final double rippleInset = 24.0 * (0.35 + 0.65 * haloEnvelope);
    if (radius > rippleInset + 8.0) {
      final double rippleScale = (radius - rippleInset) / radius;
      _drawTransformedPath(
        canvas,
        crestPath,
        rippleScale,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 1.5
          ..color = agave.withValues(
            alpha: (targetIsDark ? 0.22 : 0.16) * haloEnvelope,
          ),
        rotationRadians: 0.18,
      );
    }

    // 7. Tactile origin surface-tension bloom ring right at the clicked button
    // during the opening 38% of the transition.
    if (clamped < 0.38) {
      final double bloomT = (clamped / 0.38).clamp(0.0, 1.0);
      final double easedBloom = Curves.easeOutCubic.transform(bloomT);
      final double bloomAlpha = (1.0 - bloomT) * (targetIsDark ? 0.44 : 0.36);
      final double bloomRadius = 14.0 + (easedBloom * 76.0);
      canvas.drawCircle(
        origin,
        bloomRadius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0 * (1.0 - bloomT * 0.55)
          ..color = Color.lerp(
            brass,
            agave,
            easedBloom,
          )!.withValues(alpha: bloomAlpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant PgThemeRevealHaloPainter oldDelegate) {
    return oldDelegate.origin != origin ||
        oldDelegate.radius != radius ||
        oldDelegate.progress != progress ||
        oldDelegate.targetIsDark != targetIsDark ||
        oldDelegate.maxRadius != maxRadius ||
        oldDelegate.waveSeed != waveSeed ||
        !identical(oldDelegate.prebuiltWavePath, prebuiltWavePath);
  }
}

/// Optional snapshot capture override signature for testing or custom pipelines.
typedef PgSnapshotCaptureCallback =
    Future<ui.Image?> Function(
      RenderRepaintBoundary boundary,
      double pixelRatio,
    );

/// Controller exposed by [PgThemeRevealHost] via [PgThemeReveal.of] /
/// [PgThemeReveal.maybeOf].
class PgThemeRevealController {
  const PgThemeRevealController._(this._state);

  final _PgThemeRevealHostState _state;

  /// Whether a theme reveal transition is currently in flight.
  bool get isTransitioning => _state.isTransitioning;

  /// Triggers a liquid-flooding theme reveal expanding from the center of
  /// [originContext]'s render box, invoking [onSwitchTheme] once the previous
  /// frame snapshot has been captured.
  Future<void> revealFromContext(
    BuildContext originContext, {
    required VoidCallback onSwitchTheme,
    Brightness? targetBrightness,
  }) {
    return _state._triggerFromContext(
      originContext,
      onSwitchTheme: onSwitchTheme,
      targetBrightness: targetBrightness,
    );
  }

  /// Triggers a liquid-flooding theme reveal from an explicit [globalOrigin]
  /// coordinate, falling back to an immediate switch when animations are
  /// disabled or snapshot capture is unavailable.
  Future<void> revealFromOffset(
    Offset globalOrigin, {
    required VoidCallback onSwitchTheme,
    Brightness? targetBrightness,
    bool disableAnimations = false,
  }) {
    return _state._triggerFromGlobalOffset(
      globalOrigin,
      onSwitchTheme: onSwitchTheme,
      targetBrightness: targetBrightness,
      disableAnimations: disableAnimations,
    );
  }
}

/// Convenience lookup and trigger helpers for [PgThemeRevealHost].
abstract final class PgThemeReveal {
  /// Returns the nearest [PgThemeRevealController], or `null` if no
  /// [PgThemeRevealHost] is an ancestor.
  static PgThemeRevealController? maybeOf(BuildContext context) {
    return context
        .getInheritedWidgetOfExactType<_PgThemeRevealScope>()
        ?.controller;
  }

  /// Returns the nearest [PgThemeRevealController], throwing if absent.
  static PgThemeRevealController of(BuildContext context) {
    final ctrl = maybeOf(context);
    assert(ctrl != null, 'No PgThemeRevealHost found in ancestor widget tree.');
    return ctrl!;
  }

  /// Returns `true` while an enclosing [PgThemeRevealHost] is actively running
  /// a liquid circular theme transition. Descendant `AnimatedContainer`
  /// surfaces can snap immediately behind the frozen snapshot when this is
  /// `true` so colors never lag behind the expanding wavefront.
  static bool isTransitioningOf(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<_PgThemeRevealScope>()
            ?.isTransitioning ??
        false;
  }

  /// Triggers a liquid-flooding reveal from [originContext] when a
  /// [PgThemeRevealHost] is mounted above; otherwise invokes [onSwitchTheme]
  /// immediately.
  static void trigger(
    BuildContext originContext, {
    required VoidCallback onSwitchTheme,
    Brightness? targetBrightness,
  }) {
    final host = maybeOf(originContext);
    if (host == null) {
      onSwitchTheme();
      return;
    }
    unawaited(
      host.revealFromContext(
        originContext,
        onSwitchTheme: onSwitchTheme,
        targetBrightness: targetBrightness,
      ),
    );
  }
}

class _PgThemeRevealScope extends InheritedWidget {
  const _PgThemeRevealScope({
    required this.controller,
    required this.isTransitioning,
    required super.child,
  });

  final PgThemeRevealController controller;
  final bool isTransitioning;

  @override
  bool updateShouldNotify(covariant _PgThemeRevealScope oldWidget) {
    return controller != oldWidget.controller ||
        isTransitioning != oldWidget.isTransitioning;
  }
}

/// Single-live-tree liquid-flooding theme reveal host.
///
/// Captures a GPU-backed [ui.Image] snapshot of the root [RepaintBoundary]
/// right before [onSwitchTheme] mutates theme state, then floods the live
/// updated theme tree underneath via [PgThemeRevealClipper] (`evenOdd` fill)
/// and [PgThemeRevealHaloPainter], preserving 100% of app state.
class PgThemeRevealHost extends StatefulWidget {
  const PgThemeRevealHost({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 760),
    this.curve = const Cubic(0.22, 0.61, 0.36, 1.0),
    this.enableInTests = false,
    this.snapshotCapture,
  });

  final Widget child;
  final Duration duration;
  final Curve curve;

  /// When `false` (default), headless `flutter_test` environments skip raster
  /// snapshot capture and apply theme switches immediately so existing tests
  /// and rapid-tap harnesses remain instant and deterministic.
  final bool enableInTests;

  /// Optional override for raster snapshot capture (primarily for testing).
  final PgSnapshotCaptureCallback? snapshotCapture;

  @override
  State<PgThemeRevealHost> createState() => _PgThemeRevealHostState();
}

class _PgThemeRevealHostState extends State<PgThemeRevealHost>
    with SingleTickerProviderStateMixin {
  final GlobalKey _boundaryKey = GlobalKey();
  late final PgThemeRevealController _controllerHandle =
      PgThemeRevealController._(this);
  late final AnimationController _animController;
  late CurvedAnimation _curved;

  ui.Image? _snapshot;
  ui.Image? _retiredSnapshot;
  bool _isTransitioning = false;
  Offset _origin = Offset.zero;
  double _maxRadius = 0.0;
  bool _targetIsDark = true;
  int _waveSeed = 0;
  bool _disposed = false;

  bool get isTransitioning => _isTransitioning;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    _curved = CurvedAnimation(
      parent: _animController,
      curve: widget.curve,
    );
    _animController.addStatusListener(_handleAnimationStatus);
  }

  @override
  void didUpdateWidget(covariant PgThemeRevealHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _animController.duration = widget.duration;
    }
    if (oldWidget.curve != widget.curve) {
      _curved.dispose();
      _curved = CurvedAnimation(
        parent: _animController,
        curve: widget.curve,
      );
    }
  }

  void _handleAnimationStatus(AnimationStatus status) {
    // Only finish when the forward flood actually reaches completion.
    // Listening to `dismissed` would prematurely cancel subsequent runs when
    // `forward(from: 0.0)` resets `value` from 1.0 -> 0.0!
    if (status == AnimationStatus.completed) {
      _finishTransition();
    }
  }

  void _finishTransition() {
    if (_disposed) {
      _disposeAllSnapshotsImmediate();
      return;
    }
    _retireSnapshotAfterFrame();
    if (!_isTransitioning && _snapshot == null) return;
    setState(() {
      _isTransitioning = false;
    });
  }

  void _retireSnapshotAfterFrame() {
    final old = _snapshot;
    _snapshot = null;
    if (old == null) return;
    _retiredSnapshot?.dispose();
    _retiredSnapshot = old;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (identical(_retiredSnapshot, old)) {
        _retiredSnapshot = null;
        old.dispose();
      }
    });
  }

  void _disposeAllSnapshotsImmediate() {
    _snapshot?.dispose();
    _snapshot = null;
    _retiredSnapshot?.dispose();
    _retiredSnapshot = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _animController.removeStatusListener(_handleAnimationStatus);
    _curved.dispose();
    _animController.dispose();
    _disposeAllSnapshotsImmediate();
    super.dispose();
  }

  bool _shouldSkipAnimation({
    BuildContext? originContext,
    bool explicitDisableAnimations = false,
  }) {
    if (explicitDisableAnimations) return true;
    if (PgMotion.isTestEnvironment && !widget.enableInTests) return true;
    if (!TickerMode.valuesOf(context).enabled) return true;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return true;
    if (originContext != null && originContext.mounted) {
      if (MediaQuery.maybeDisableAnimationsOf(originContext) ?? false) {
        return true;
      }
    }
    if (WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations) {
      return true;
    }
    return false;
  }

  RenderRepaintBoundary? _resolveBoundary() {
    final renderObj = _boundaryKey.currentContext?.findRenderObject();
    if (renderObj is! RenderRepaintBoundary ||
        !renderObj.attached ||
        !renderObj.hasSize ||
        renderObj.size.isEmpty) {
      return null;
    }
    return renderObj;
  }

  Future<void> _triggerFromContext(
    BuildContext originContext, {
    required VoidCallback onSwitchTheme,
    Brightness? targetBrightness,
  }) async {
    if (_isTransitioning || _disposed) return;

    final bool resolvedTargetIsDark = targetBrightness != null
        ? targetBrightness == Brightness.dark
        : (originContext.mounted
              ? Theme.of(originContext).brightness == Brightness.light
              : true);

    if (_shouldSkipAnimation(originContext: originContext)) {
      onSwitchTheme();
      return;
    }

    final boundary = _resolveBoundary();
    if (boundary == null) {
      onSwitchTheme();
      return;
    }

    final Offset localOrigin = _resolveLocalOriginFromContext(
      originContext,
      boundary,
    );

    await _runReveal(
      boundary: boundary,
      localOrigin: localOrigin,
      onSwitchTheme: onSwitchTheme,
      targetIsDark: resolvedTargetIsDark,
    );
  }

  Future<void> _triggerFromGlobalOffset(
    Offset globalOrigin, {
    required VoidCallback onSwitchTheme,
    Brightness? targetBrightness,
    bool disableAnimations = false,
  }) async {
    if (_isTransitioning || _disposed) return;

    if (_shouldSkipAnimation(explicitDisableAnimations: disableAnimations)) {
      onSwitchTheme();
      return;
    }

    final boundary = _resolveBoundary();
    if (boundary == null) {
      onSwitchTheme();
      return;
    }

    final Offset localOrigin = globalOrigin.isFinite
        ? boundary.globalToLocal(globalOrigin)
        : boundary.size.center(Offset.zero);

    await _runReveal(
      boundary: boundary,
      localOrigin: localOrigin,
      onSwitchTheme: onSwitchTheme,
      targetIsDark: targetBrightness == Brightness.dark,
    );
  }

  Offset _resolveLocalOriginFromContext(
    BuildContext originContext,
    RenderRepaintBoundary boundary,
  ) {
    if (originContext.mounted) {
      final ro = originContext.findRenderObject();
      if (ro is RenderBox && ro.attached && ro.hasSize) {
        final center = ro.size.center(Offset.zero);
        final local = ro.localToGlobal(center, ancestor: boundary);
        if (local.isFinite) return local;
      }
    }
    return boundary.size.center(Offset.zero);
  }

  Future<void> _runReveal({
    required RenderRepaintBoundary boundary,
    required Offset localOrigin,
    required VoidCallback onSwitchTheme,
    required bool targetIsDark,
  }) async {
    _isTransitioning = true;
    ui.Image? captured;
    try {
      // Cap snapshot pixelRatio for zero-stall GPU readback:
      // 1.0 in Web debug / 1.5 in Web release / 2.0 on native desktop & mobile.
      final double maxDpr = kIsWeb ? (kDebugMode ? 1.0 : 1.5) : 2.0;
      final double dpr = (View.maybeOf(context)?.devicePixelRatio ??
              MediaQuery.maybeDevicePixelRatioOf(context) ??
              1.0)
          .clamp(1.0, maxDpr);

      // IMPORTANT: RenderObject.debugNeedsPaint only initializes its `late bool`
      // inside `assert(...)` and throws LateInitializationError in release AOT
      // builds! Gate strictly behind compile-time `kDebugMode` so release builds
      // never touch it.
      if (kDebugMode) {
        for (
          int attempt = 0;
          attempt < 3 && boundary.debugNeedsPaint;
          attempt++
        ) {
          WidgetsBinding.instance.ensureVisualUpdate();
          await WidgetsBinding.instance.endOfFrame;
          if (_disposed || !mounted) {
            _isTransitioning = false;
            return;
          }
        }
      }

      if (widget.snapshotCapture != null) {
        captured = await widget.snapshotCapture!(boundary, dpr);
      } else {
        try {
          captured = await boundary.toImage(pixelRatio: dpr);
        } catch (_) {
          if (PgMotion.isTestEnvironment) rethrow;
          // In release builds, if the root layer had not yet completed its
          // paint pass, flush one frame and retry once before falling back.
          WidgetsBinding.instance.ensureVisualUpdate();
          await WidgetsBinding.instance.endOfFrame;
          if (_disposed || !mounted) {
            _isTransitioning = false;
            return;
          }
          captured = await boundary.toImage(pixelRatio: dpr);
        }
      }
    } catch (_) {
      captured?.dispose();
      captured = null;
    }

    if (_disposed || !mounted) {
      captured?.dispose();
      _isTransitioning = false;
      return;
    }

    if (captured == null) {
      _isTransitioning = false;
      onSwitchTheme();
      return;
    }

    final Size viewportSize = boundary.size;
    final double maxRadius = computeMaxRevealRadius(localOrigin, viewportSize);
    if (maxRadius <= 0.0) {
      captured.dispose();
      _isTransitioning = false;
      onSwitchTheme();
      return;
    }

    _disposeAllSnapshotsImmediate();
    _snapshot = captured;
    _origin = localOrigin;
    // Slight 5% over-flood guarantees complete clearance past the farthest corner.
    _maxRadius = maxRadius * 1.05;
    _targetIsDark = targetIsDark;
    _waveSeed = (_waveSeed + 1) % 16;
    _animController.value = 0.0;

    try {
      onSwitchTheme();
    } catch (_) {
      _disposeAllSnapshotsImmediate();
      _isTransitioning = false;
      rethrow;
    }

    if (_disposed || !mounted) {
      _disposeAllSnapshotsImmediate();
      _isTransitioning = false;
      return;
    }

    setState(() {});

    if (PgMotion.isTestEnvironment) {
      _animController.forward(from: 0.0);
    } else {
      // Wait for the heavy single-frame theme rebuild to paint completely behind
      // the opaque snapshot (radius == 0), then launch the forward clock cleanly
      // at t = 0.000 so frame 1 expands smoothly out of the button with zero jump.
      final ui.Image activeShot = captured;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_disposed ||
            !mounted ||
            !_isTransitioning ||
            !identical(_snapshot, activeShot)) {
          return;
        }
        _animController.forward(from: 0.0);
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextDirection textDir =
        Directionality.maybeOf(context) ?? TextDirection.ltr;

    final Widget liveTree = _PgThemeRevealScope(
      controller: _controllerHandle,
      isTransitioning: _isTransitioning,
      child: RepaintBoundary(
        key: _boundaryKey,
        child: widget.child,
      ),
    );

    final ui.Image? snapshot = _snapshot;
    return Stack(
      fit: StackFit.expand,
      textDirection: textDir,
      children: [
        liveTree,
        if (snapshot != null)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _curved,
                builder: (context, snapshotChild) {
                  final double t = _curved.value.clamp(0.0, 1.0);
                  final double radius = _maxRadius * t;
                  final Path? sharedWave = radius > 0.0
                      ? buildLiquidWavePath(
                          origin: _origin,
                          baseRadius: radius,
                          progress: t,
                          maxRadius: _maxRadius,
                          waveSeed: _waveSeed,
                        )
                      : null;
                  return Stack(
                    fit: StackFit.expand,
                    textDirection: textDir,
                    children: [
                      ClipPath(
                        clipper: PgThemeRevealClipper(
                          origin: _origin,
                          radius: radius,
                          progress: t,
                          maxRadius: _maxRadius,
                          waveSeed: _waveSeed,
                          prebuiltWavePath: sharedWave,
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          textDirection: textDir,
                          children: [
                            snapshotChild!,
                            if (sharedWave != null)
                              CustomPaint(
                                painter: _RecedingMeniscusShadowPainter(
                                  origin: _origin,
                                  radius: radius,
                                  progress: t,
                                  targetIsDark: _targetIsDark,
                                  wavePath: sharedWave,
                                ),
                              ),
                          ],
                        ),
                      ),
                      CustomPaint(
                        painter: PgThemeRevealHaloPainter(
                          origin: _origin,
                          radius: radius,
                          progress: t,
                          targetIsDark: _targetIsDark,
                          maxRadius: _maxRadius,
                          waveSeed: _waveSeed,
                          prebuiltWavePath: sharedWave,
                        ),
                      ),
                    ],
                  );
                },
                child: RepaintBoundary(
                  child: SizedBox.expand(
                    child: CustomPaint(
                      painter: _SnapshotImagePainter(snapshot),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _RecedingMeniscusShadowPainter extends CustomPainter {
  const _RecedingMeniscusShadowPainter({
    required this.origin,
    required this.radius,
    required this.progress,
    required this.targetIsDark,
    required this.wavePath,
  });

  final Offset origin;
  final double radius;
  final double progress;
  final bool targetIsDark;
  final Path wavePath;

  @override
  void paint(Canvas canvas, Size size) {
    final double clamped = progress.clamp(0.0, 1.0);
    final double envelope = math.sin(clamped * math.pi);
    final double shadowAlpha = (targetIsDark ? 0.26 : 0.14) * envelope;
    if (!radius.isFinite || radius <= 0.5 || shadowAlpha <= 0.005) {
      return;
    }

    final double shadowScale = (radius + 3.5 * envelope) / radius;
    canvas.save();
    canvas.translate(
      origin.dx + (1.8 * envelope),
      origin.dy + (3.2 * envelope),
    );
    canvas.scale(shadowScale, shadowScale);
    canvas.translate(-origin.dx, -origin.dy);
    canvas.drawPath(
      wavePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 26.0 + (10.0 * envelope)
        ..color = Colors.black.withValues(alpha: shadowAlpha * 0.42),
    );
    canvas.drawPath(
      wavePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 12.0 + (5.0 * envelope)
        ..color = Colors.black.withValues(alpha: shadowAlpha),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RecedingMeniscusShadowPainter oldDelegate) {
    return oldDelegate.origin != origin ||
        oldDelegate.radius != radius ||
        oldDelegate.progress != progress ||
        oldDelegate.targetIsDark != targetIsDark ||
        !identical(oldDelegate.wavePath, wavePath);
  }
}

class _SnapshotImagePainter extends CustomPainter {
  const _SnapshotImagePainter(this.image);

  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final dst = Offset.zero & size;
    canvas.drawImageRect(
      image,
      src,
      dst,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(covariant _SnapshotImagePainter oldDelegate) {
    return !identical(oldDelegate.image, image);
  }
}
