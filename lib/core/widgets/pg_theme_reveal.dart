import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/plategrid_theme.dart';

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

/// Builds a smooth, organic liquid-flooding closed [Path] centered at [origin].
///
/// Uses multi-harmonic polar wave lobes that ripple and drift as [progress]
/// advances from `0.0` to `1.0`, then smoothly flatten as [progress] reaches
/// `1.0` so every corner of the viewport is cleanly flooded.
Path buildLiquidWavePath({
  required Offset origin,
  required double baseRadius,
  required double progress,
  double maxRadius = 0.0,
  int waveSeed = 0,
  int sampleCount = 48,
  double radiusOffset = 0.0,
}) {
  final Path path = Path();
  if (!origin.isFinite || !baseRadius.isFinite || baseRadius <= 0.0) {
    return path;
  }

  final double t = progress.clamp(0.0, 1.0);
  // Smooth bell envelope: 0 at start & end, lush liquid lobes mid-flood.
  final double envelope = math.sin(t * math.pi);
  final double effectiveMax = maxRadius > 0.0 ? maxRadius : baseRadius;
  final double maxWaveAmp = math.min(
    baseRadius * 0.26,
    62.0 + (effectiveMax * 0.058),
  );
  final double amp = maxWaveAmp * envelope;
  final double phase = waveSeed * 1.37;

  if (amp <= 0.35) {
    final double r = math.max(0.0, baseRadius + radiusOffset);
    if (r > 0.0) {
      path.addOval(Rect.fromCircle(center: origin, radius: r));
    }
    return path;
  }

  final double twoPiOverN = (2.0 * math.pi) / sampleCount;
  final double phaseA = (t * 2.6) + phase;
  final double phaseB = -(t * 3.8) + (phase * 1.3);
  final double phaseC = (t * 5.1) - (phase * 0.6);

  final List<Offset> points = List<Offset>.generate(sampleCount, (int i) {
    final double theta = i * twoPiOverN;
    final double wave =
        0.55 * math.sin(3.0 * theta + phaseA) +
        0.30 * math.cos(4.0 * theta + phaseB) +
        0.15 * math.sin(6.0 * theta + phaseC);
    final double r = math.max(0.0, baseRadius + radiusOffset + (amp * wave));
    return Offset(
      origin.dx + (r * math.cos(theta)),
      origin.dy + (r * math.sin(theta)),
    );
  });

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
  });

  final Offset origin;
  final double radius;
  final double progress;
  final double maxRadius;
  final int waveSeed;

  @override
  Path getClip(Size size) {
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    if (radius > 0.0 && radius.isFinite) {
      final wavePath = buildLiquidWavePath(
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
        oldClipper.waveSeed != waveSeed;
  }
}

/// Paints a smooth, GPU-friendly 3D Agave Teal & Antique Brass leading-edge
/// liquid wave halo along the expanding organic flood perimeter.
///
/// Uses concentric layered strokes and transform-reused path geometry (zero
/// offscreen `MaskFilter.blur` passes) so 60/120 FPS stays locked even on 4K
/// desktop and mobile GPUs.
class PgThemeRevealHaloPainter extends CustomPainter {
  const PgThemeRevealHaloPainter({
    required this.origin,
    required this.radius,
    required this.progress,
    required this.targetIsDark,
    this.maxRadius = 0.0,
    this.waveSeed = 0,
  });

  final Offset origin;
  final double radius;
  final double progress;
  final bool targetIsDark;
  final double maxRadius;
  final int waveSeed;

  void _drawScaledPath(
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
    final double envelope = math.sin(clamped * math.pi);
    if (!radius.isFinite || radius <= 0.5 || envelope <= 0.001) {
      return;
    }

    final Color agave =
        targetIsDark ? AppColors.darkPrimary : AppColors.lightPrimary;
    final Color brass =
        targetIsDark ? AppColors.darkSecondary : AppColors.lightSecondary;
    final Color agaveSpecular = Color.lerp(agave, Colors.white, 0.58)!;
    final Color brassCaustic = Color.lerp(brass, Colors.white, 0.35)!;
    final double resolvedMax = maxRadius > 0.0 ? maxRadius : size.longestSide;

    // Build the organic liquid path ONCE per frame and reuse via fast matrix transforms.
    final Path crestPath = buildLiquidWavePath(
      origin: origin,
      baseRadius: radius,
      progress: clamped,
      maxRadius: resolvedMax,
      waveSeed: waveSeed,
    );

    // 1. 3D Cast Drop-Shadow onto receding surface (softened with dual-width strokes, zero blur passes).
    final double shadowScale = (radius + 5.5 * envelope) / radius;
    final Offset shadowShift = Offset(2.5 * envelope, 4.5 * envelope);
    final double shadowBaseAlpha = (targetIsDark ? 0.30 : 0.16) * envelope;
    _drawScaledPath(
      canvas,
      crestPath,
      shadowScale,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 28.0 + (10.0 * envelope)
        ..color = Colors.black.withValues(alpha: shadowBaseAlpha * 0.45),
      translation: shadowShift,
    );
    _drawScaledPath(
      canvas,
      crestPath,
      shadowScale,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 14.0 + (6.0 * envelope)
        ..color = Colors.black.withValues(alpha: shadowBaseAlpha),
      translation: shadowShift,
    );

    // 2. Translucent 3D Liquid Swell Body (feathered Agave Teal fluid depth).
    canvas.drawPath(
      crestPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 36.0 + (14.0 * envelope)
        ..color = agave.withValues(alpha: (targetIsDark ? 0.08 : 0.07) * envelope),
    );
    canvas.drawPath(
      crestPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 18.0 + (8.0 * envelope)
        ..color = agave.withValues(alpha: (targetIsDark ? 0.16 : 0.13) * envelope),
    );

    // 3. Leading-edge Agave Teal & Antique Brass dual-tone liquid crest.
    final Rect shaderRect =
        Rect.fromCircle(center: origin, radius: radius + 48.0);
    final double edgeAlpha = (targetIsDark ? 0.68 : 0.54) * envelope;
    canvas.drawPath(
      crestPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 3.6
        ..shader = SweepGradient(
          center: Alignment.center,
          transform: GradientRotation(clamped * 1.4),
          colors: [
            agave.withValues(alpha: edgeAlpha),
            brass.withValues(alpha: edgeAlpha),
            agave.withValues(alpha: edgeAlpha * 0.90),
            brass.withValues(alpha: edgeAlpha),
            agave.withValues(alpha: edgeAlpha),
          ],
          stops: const [0.0, 0.28, 0.52, 0.78, 1.0],
        ).createShader(shaderRect),
    );

    // 4. Raised 3D Glossy Specular Ridge just behind the meniscus lip.
    if (radius > 5.0) {
      final double specScale = (radius - 3.6) / radius;
      _drawScaledPath(
        canvas,
        crestPath,
        specScale,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 1.9
          ..color = agaveSpecular.withValues(
            alpha: (targetIsDark ? 0.56 : 0.62) * envelope,
          ),
      );
    }

    // 5. Inner Antique Brass Caustic Rim (subsurface refraction glow).
    if (radius > 11.0) {
      final double causticScale = (radius - 9.5) / radius;
      _drawScaledPath(
        canvas,
        crestPath,
        causticScale,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 1.5
          ..color = brassCaustic.withValues(
            alpha: (targetIsDark ? 0.34 : 0.28) * envelope,
          ),
      );
    }

    // 6. Secondary Trailing Liquid Ripple (phase-rotated echo swell behind main crest).
    final double rippleInset = 26.0 * (0.35 + 0.65 * envelope);
    if (radius > rippleInset + 8.0) {
      final double rippleScale = (radius - rippleInset) / radius;
      _drawScaledPath(
        canvas,
        crestPath,
        rippleScale,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 1.7
          ..color = agave.withValues(
            alpha: (targetIsDark ? 0.22 : 0.17) * envelope,
          ),
        rotationRadians: 0.22,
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
        oldDelegate.waveSeed != waveSeed;
  }
}

/// Optional snapshot capture override signature for testing or custom pipelines.
typedef PgSnapshotCaptureCallback = Future<ui.Image?> Function(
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
    required super.child,
  });

  final PgThemeRevealController controller;

  @override
  bool updateShouldNotify(covariant _PgThemeRevealScope oldWidget) {
    return controller != oldWidget.controller;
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
    this.duration = const Duration(milliseconds: 780),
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
      // Cap snapshot pixelRatio at 1.5 so HiDPI/4K screens capture & blit
      // smoothly without GPU texture stalls during the <1s flood transition.
      final double dpr = (View.maybeOf(context)?.devicePixelRatio ??
              MediaQuery.maybeDevicePixelRatioOf(context) ??
              1.0)
          .clamp(1.0, 1.5);

      for (int attempt = 0; attempt < 3 && boundary.debugNeedsPaint; attempt++) {
        WidgetsBinding.instance.ensureVisualUpdate();
        await WidgetsBinding.instance.endOfFrame;
        if (_disposed || !mounted) {
          _isTransitioning = false;
          return;
        }
      }

      if (widget.snapshotCapture != null) {
        captured = await widget.snapshotCapture!(boundary, dpr);
      } else {
        captured = await boundary.toImage(pixelRatio: dpr);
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
    // Slight 4% over-flood ensures every wave trough clears the farthest corner.
    _maxRadius = maxRadius * 1.04;
    _targetIsDark = targetIsDark;
    _waveSeed = (_waveSeed + 1) % 16;

    onSwitchTheme();
    if (_disposed || !mounted) {
      _disposeAllSnapshotsImmediate();
      _isTransitioning = false;
      return;
    }

    setState(() {});
    _animController.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final TextDirection textDir =
        Directionality.maybeOf(context) ?? TextDirection.ltr;

    final Widget liveTree = _PgThemeRevealScope(
      controller: _controllerHandle,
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
                        ),
                        child: snapshotChild,
                      ),
                      CustomPaint(
                        painter: PgThemeRevealHaloPainter(
                          origin: _origin,
                          radius: radius,
                          progress: t,
                          targetIsDark: _targetIsDark,
                          maxRadius: _maxRadius,
                          waveSeed: _waveSeed,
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
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(covariant _SnapshotImagePainter oldDelegate) {
    return !identical(oldDelegate.image, image);
  }
}
