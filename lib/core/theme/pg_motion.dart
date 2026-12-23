import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Centralized Material 3 physics & motion token system for PlateGrid Local.
///
/// Provides consistent durations, spring physics descriptors, easing curves,
/// bounded list stagger helpers, and accessibility/test-safe motion guards.
abstract final class PgMotion {
  // --- Durations ---

  /// Micro-feedback (hover tint, icon swap, press detent settle).
  static const Duration instant = Duration(milliseconds: 80);

  /// Fast UI transitions (chips, badges, exit animations, focus rings).
  static const Duration fast = Duration(milliseconds: 150);

  /// Standard spatial transitions (cards, dialogs, sheets, toast enter, numbers).
  static const Duration medium = Duration(milliseconds: 260);

  /// Large structural transitions (sidebar collapse/expand, drawer, panel splits).
  static const Duration slow = Duration(milliseconds: 380);

  /// Per-item stagger step for lists/grids.
  static const Duration staggerStep = Duration(milliseconds: 35);

  /// Hard cap on cumulative stagger delay so long POS catalogs never feel sluggish.
  static const Duration maxStagger = Duration(milliseconds: 280);

  // --- Spring Physics ---

  /// Snappy spring for buttons, chips, switches, and quantity steppers.
  static final SpringDescription spatialFast =
      SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: 800,
        ratio: 0.72,
      );

  /// Balanced spring for sheets, dialogs, card expansions, and toast stack reflow.
  static final SpringDescription spatialDefault =
      SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: 380,
        ratio: 0.82,
      );

  /// Weighted spring for shell drawer, panel splits, and full-view transitions.
  static final SpringDescription spatialSlow =
      SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: 220,
        ratio: 0.86,
      );

  /// Critically damped fast spring for opacity, color, and border tint.
  static final SpringDescription effectsFast =
      SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: 1200,
        ratio: 1.0,
      );

  /// Critically damped default spring for surface/state color transitions.
  static final SpringDescription effectsDefault =
      SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: 520,
        ratio: 1.0,
      );

  // --- Curves ---

  static const Curve standardEasing = Curves.easeOutCubic;

  /// M3 emphasized decelerate for entering elements.
  static const Curve emphasizedDecelerate = Cubic(0.05, 0.7, 0.1, 1.0);

  /// M3 emphasized accelerate for exiting elements.
  static const Curve emphasizedAccelerate = Cubic(0.3, 0.0, 0.8, 0.15);

  /// Spring-backed curves for implicit animated widgets (`AnimatedContainer`, etc.).
  static final Curve springFastCurve = PgSpringCurve(
    spatialFast,
    settleSeconds: 0.36,
  );
  static final Curve springDefaultCurve = PgSpringCurve(
    spatialDefault,
    settleSeconds: 0.48,
  );

  // --- Helpers & Accessibility Guards ---

  /// Returns `true` when the user or platform requests reduced motion.
  static bool reduced(BuildContext context) {
    return MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  /// Returns `Duration.zero` when reduced motion is enabled; otherwise [d].
  static Duration duration(BuildContext context, Duration d) {
    return reduced(context) ? Duration.zero : d;
  }

  /// Bounded stagger delay for list/grid item entrances, clamped to [maxStagger].
  static Duration staggerDelay(
    int index, {
    Duration step = staggerStep,
    Duration maxDelay = maxStagger,
  }) {
    if (index <= 0) return Duration.zero;
    final rawMs = index * step.inMilliseconds;
    final clampedMs = rawMs.clamp(0, maxDelay.inMilliseconds);
    return Duration(milliseconds: clampedMs);
  }

  /// Returns `true` when running inside `flutter_test`'s test binding.
  static bool get isTestEnvironment {
    final bindingName = WidgetsBinding.instance.runtimeType.toString();
    return bindingName.contains('TestWidgetsFlutterBinding');
  }

  /// Whether infinite/ambient pulse or shimmer tickers should animate.
  ///
  /// Disabled in widget tests (so `pumpAndSettle()` never hangs), when
  /// [TickerMode] is disabled, or when reduced motion is requested.
  static bool shouldAnimateAmbient(BuildContext context) {
    if (isTestEnvironment) return false;
    if (reduced(context)) return false;
    return TickerMode.valuesOf(context).enabled;
  }
}

/// Adapts a [SpringDescription] into a Flutter [Curve] over a bounded settle window.
class PgSpringCurve extends Curve {
  PgSpringCurve(
    this.spring, {
    this.settleSeconds = 0.45,
  }) : _simulation = SpringSimulation(spring, 0.0, 1.0, 0.0);

  final SpringDescription spring;
  final double settleSeconds;
  final SpringSimulation _simulation;

  @override
  double transformInternal(double t) {
    if (t <= 0.0) return 0.0;
    if (t >= 1.0) return 1.0;
    final endVal = _simulation.x(settleSeconds);
    final val = _simulation.x(t * settleSeconds);
    if (endVal.abs() < 1e-6) return val;
    return val / endVal;
  }
}
