import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../theme/plategrid_theme.dart';

/// Tactile spring press-detent and desktop hover wrapper.
///
/// Scales down to [pressedScale] on press using [PgMotion.spatialFast] spring
/// physics and adds a subtle hover surface tint on desktop/web pointers.
///
/// When [onTap] and [onLongPress] are omitted (or [passThroughPointers] is
/// `true`), it observes pointer down/up via a [Listener] so inner buttons or
/// [InkWell]s keep full gesture, focus, and semantics ownership.
class PgPressable extends StatefulWidget {
  const PgPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.97,
    this.borderRadius = AppRadius.controlBorder,
    this.enableHaptics = false,
    this.enableHoverTint = true,
    this.hoverColor,
    this.enabled = true,
    this.passThroughPointers = false,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final BorderRadius borderRadius;
  final bool enableHaptics;
  final bool enableHoverTint;
  final Color? hoverColor;
  final bool enabled;
  final bool passThroughPointers;
  final HitTestBehavior behavior;

  @override
  State<PgPressable> createState() => _PgPressableState();
}

class _PgPressableState extends State<PgPressable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scaleCtrl;
  bool _isHovered = false;
  bool _isPressed = false;

  @override
  void initState() {
    super.initState();
    _scaleCtrl = AnimationController.unbounded(
      vsync: this,
      value: 1.0,
    );
  }

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  void _animateScale(double target) {
    if (!mounted) return;
    if (PgMotion.reduced(context)) {
      _scaleCtrl.value = target;
      return;
    }
    final sim = SpringSimulation(
      PgMotion.spatialFast,
      _scaleCtrl.value,
      target,
      0.0,
    );
    _scaleCtrl.animateWith(sim);
  }

  void _handlePressStart() {
    if (!widget.enabled) return;
    if (!_isPressed) {
      setState(() => _isPressed = true);
      if (widget.enableHaptics) {
        HapticFeedback.selectionClick();
      }
      _animateScale(widget.pressedScale);
    }
  }

  void _handlePressEnd() {
    if (_isPressed) {
      setState(() => _isPressed = false);
      _animateScale(1.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isInteractive =
        widget.enabled &&
        (widget.passThroughPointers ||
            widget.onTap != null ||
            widget.onLongPress != null);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tintBase =
        widget.hoverColor ??
        (isDark ? AppColors.pureSurface : AppColors.obsidianSlate);
    final hoverAlpha = isDark ? 0.055 : 0.035;

    Widget content = AnimatedBuilder(
      animation: _scaleCtrl,
      builder: (context, child) {
        return Transform.scale(
          scale: _scaleCtrl.value.clamp(0.90, 1.03),
          alignment: Alignment.center,
          child: child,
        );
      },
      child: widget.enableHoverTint && isInteractive
          ? Stack(
              fit: StackFit.passthrough,
              children: [
                widget.child,
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedContainer(
                      duration: PgMotion.duration(context, PgMotion.instant),
                      curve: PgMotion.standardEasing,
                      decoration: BoxDecoration(
                        borderRadius: widget.borderRadius,
                        color: _isHovered
                            ? tintBase.withValues(alpha: hoverAlpha)
                            : Colors.transparent,
                      ),
                    ),
                  ),
                ),
              ],
            )
          : widget.child,
    );

    if (widget.passThroughPointers ||
        (widget.onTap == null && widget.onLongPress == null)) {
      content = Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: isInteractive ? (_) => _handlePressStart() : null,
        onPointerUp: isInteractive ? (_) => _handlePressEnd() : null,
        onPointerCancel: isInteractive ? (_) => _handlePressEnd() : null,
        child: content,
      );
    } else {
      content = GestureDetector(
        behavior: widget.behavior,
        onTapDown: isInteractive ? (_) => _handlePressStart() : null,
        onTapUp: isInteractive ? (_) => _handlePressEnd() : null,
        onTapCancel: isInteractive ? _handlePressEnd : null,
        onTap: isInteractive ? widget.onTap : null,
        onLongPress: isInteractive ? widget.onLongPress : null,
        child: content,
      );
    }

    if (!widget.enableHoverTint && !isInteractive) {
      return content;
    }

    return MouseRegion(
      cursor: isInteractive ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: isInteractive ? (_) => setState(() => _isHovered = true) : null,
      onExit: isInteractive ? (_) => setState(() => _isHovered = false) : null,
      child: content,
    );
  }
}

/// Lightweight fade + slide entrance wrapper with clamped stagger delay.
///
/// Uses a single finite [AnimationController] with an [Interval] curve (no
/// `Timer`s), ensuring deterministic completion in widget tests and instant
/// presentation when reduced motion is enabled.
class PgFadeSlideIn extends StatefulWidget {
  const PgFadeSlideIn({
    super.key,
    required this.child,
    this.index = 0,
    this.beginOffset = const Offset(0, 10),
    this.duration = PgMotion.medium,
    this.delay,
    this.animate = true,
  });

  final Widget child;
  final int index;
  final Offset beginOffset;
  final Duration duration;
  final Duration? delay;
  final bool animate;

  @override
  State<PgFadeSlideIn> createState() => _PgFadeSlideInState();
}

class _PgFadeSlideInState extends State<PgFadeSlideIn>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;
  Animation<double>? _curved;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;

    if (!widget.animate || PgMotion.reduced(context)) {
      return;
    }

    final stagger = widget.delay ?? PgMotion.staggerDelay(widget.index);
    final totalMs = math.max(
      1,
      widget.duration.inMilliseconds + stagger.inMilliseconds,
    );
    final startFraction = (stagger.inMilliseconds / totalMs).clamp(0.0, 0.85);

    final ctrl = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: totalMs),
    );
    _ctrl = ctrl;
    _curved = CurvedAnimation(
      parent: ctrl,
      curve: Interval(
        startFraction,
        1.0,
        curve: PgMotion.emphasizedDecelerate,
      ),
    );
    ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final anim = _curved;
    if (anim == null || PgMotion.reduced(context)) {
      return widget.child;
    }

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: anim,
        builder: (context, child) {
          final t = anim.value.clamp(0.0, 1.0);
          final dx = widget.beginOffset.dx * (1.0 - t);
          final dy = widget.beginOffset.dy * (1.0 - t);
          return Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(dx, dy),
              child: child,
            ),
          );
        },
        child: widget.child,
      ),
    );
  }
}

/// Smooth animated number roller for currency totals, item counts, and KPIs.
class PgAnimatedNumber extends StatelessWidget {
  const PgAnimatedNumber({
    super.key,
    required this.value,
    required this.formatter,
    this.style,
    this.duration = PgMotion.medium,
    this.curve = PgMotion.emphasizedDecelerate,
    this.textAlign,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
  });

  final double value;
  final String Function(double value) formatter;
  final TextStyle? style;
  final Duration duration;
  final Curve curve;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    final effectiveDuration = PgMotion.duration(context, duration);
    final resolvedStyle = (style ?? AppTextStyles.mono).copyWith(
      fontFeatures: style?.fontFeatures ?? AppTextStyles.tabular,
    );

    if (effectiveDuration == Duration.zero) {
      return Text(
        formatter(value),
        style: resolvedStyle,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
      );
    }

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value),
      duration: effectiveDuration,
      curve: curve,
      builder: (context, animatedValue, _) {
        return Text(
          formatter(animatedValue),
          style: resolvedStyle,
          textAlign: textAlign,
          maxLines: maxLines,
          overflow: overflow,
        );
      },
    );
  }
}

/// GPU-friendly shimmer loading placeholder that respects reduced motion & tests.
class PgShimmerSkeleton extends StatefulWidget {
  const PgShimmerSkeleton({
    super.key,
    this.width,
    this.height = 16,
    this.borderRadius = AppRadius.controlBorder,
  });

  final double? width;
  final double height;
  final BorderRadius borderRadius;

  @override
  State<PgShimmerSkeleton> createState() => _PgShimmerSkeletonState();
}

class _PgShimmerSkeletonState extends State<PgShimmerSkeleton>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shouldAnimate = PgMotion.shouldAnimateAmbient(context);
    if (shouldAnimate && _ctrl == null) {
      _ctrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1350),
      )..repeat();
    } else if (!shouldAnimate && _ctrl != null) {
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = isDark
        ? AppColors.subtleDarkFill
        : AppColors.subtleLightFill;
    final highlightColor = isDark
        ? AppColors.borderDark
        : AppColors.borderLight.withValues(alpha: 0.75);

    final ctrl = _ctrl;
    if (ctrl == null) {
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: baseColor,
          borderRadius: widget.borderRadius,
        ),
      );
    }

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: ctrl,
        builder: (context, _) {
          final slide = (ctrl.value * 2.4) - 1.2;
          return Container(
            width: widget.width,
            height: widget.height,
            decoration: BoxDecoration(
              borderRadius: widget.borderRadius,
              gradient: LinearGradient(
                begin: Alignment(slide - 0.6, -0.2),
                end: Alignment(slide + 0.6, 0.2),
                colors: [baseColor, highlightColor, baseColor],
                stops: const [0.1, 0.5, 0.9],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Pre-composed card shimmer skeleton for initial loads and LAN sync states.
class PgSkeletonCard extends StatelessWidget {
  const PgSkeletonCard({
    super.key,
    this.height = 112,
    this.lines = 3,
  });

  final double height;
  final int lines;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      height: height,
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: isDark ? AppColors.elevatedObsidian : AppColors.pureSurface,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(
          color: isDark ? AppColors.borderDark : AppColors.borderLight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const PgShimmerSkeleton(width: 120, height: 14),
          if (lines >= 2) const PgShimmerSkeleton(width: 180, height: 22),
          if (lines >= 3) const PgShimmerSkeleton(width: 96, height: 12),
        ],
      ),
    );
  }
}

/// Pre-composed list tile shimmer skeleton for menu, bills, and log queues.
class PgSkeletonListTile extends StatelessWidget {
  const PgSkeletonListTile({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: isDark ? AppColors.elevatedObsidian : AppColors.pureSurface,
        borderRadius: AppRadius.controlBorder,
        border: Border.all(
          color: isDark ? AppColors.borderDark : AppColors.borderLight,
        ),
      ),
      child: const Row(
        children: [
          PgShimmerSkeleton(
            width: 36,
            height: 36,
            borderRadius: AppRadius.controlBorder,
          ),
          SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PgShimmerSkeleton(width: 160, height: 14),
                SizedBox(height: AppSpacing.xs + 2),
                PgShimmerSkeleton(width: 100, height: 11),
              ],
            ),
          ),
          SizedBox(width: AppSpacing.md),
          PgShimmerSkeleton(width: 64, height: 16),
        ],
      ),
    );
  }
}

/// Vector checkmark painted progressively via `PathMetric.extractPath`.
class PgAnimatedCheckmark extends StatefulWidget {
  const PgAnimatedCheckmark({
    super.key,
    this.color = AppColors.deepTeal,
    this.size = 20,
    this.strokeWidth = 2.4,
    this.duration = PgMotion.medium,
    this.animate = true,
  });

  final Color color;
  final double size;
  final double strokeWidth;
  final Duration duration;
  final bool animate;

  @override
  State<PgAnimatedCheckmark> createState() => _PgAnimatedCheckmarkState();
}

class _PgAnimatedCheckmarkState extends State<PgAnimatedCheckmark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _progress;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    _progress = CurvedAnimation(
      parent: _ctrl,
      curve: PgMotion.emphasizedDecelerate,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!widget.animate || PgMotion.reduced(context)) {
      _ctrl.value = 1.0;
    } else {
      _ctrl.forward();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _progress,
        builder: (context, _) {
          return CustomPaint(
            size: Size.square(widget.size),
            painter: _CheckmarkPainter(
              progress: _progress.value.clamp(0.0, 1.0),
              color: widget.color,
              strokeWidth: widget.strokeWidth,
            ),
          );
        },
      ),
    );
  }
}

class _CheckmarkPainter extends CustomPainter {
  _CheckmarkPainter({
    required this.progress,
    required this.color,
    required this.strokeWidth,
  });

  final double progress;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.0) return;

    final path = Path()
      ..moveTo(size.width * 0.22, size.height * 0.53)
      ..lineTo(size.width * 0.42, size.height * 0.73)
      ..lineTo(size.width * 0.78, size.height * 0.30);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final metric = metrics.first;
    final extracted = metric.extractPath(0.0, metric.length * progress);
    canvas.drawPath(extracted, paint);
  }

  @override
  bool shouldRepaint(_CheckmarkPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}

/// Reusable modal dialog presenter with fade + spring scale (`0.94 -> 1.0`)
/// and subtle backdrop blur on tablet/desktop viewports.
Future<T?> showPgModalDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  String? barrierLabel,
}) {
  final reduced = PgMotion.reduced(context);
  final useBlur = !reduced && MediaQuery.sizeOf(context).width >= 600;
  final duration = reduced ? Duration.zero : PgMotion.medium;
  final resolvedLabel =
      barrierLabel ?? MaterialLocalizations.of(context).modalBarrierDismissLabel;

  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: resolvedLabel,
    barrierColor: Colors.black.withValues(alpha: 0.46),
    transitionDuration: duration,
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      return Builder(builder: builder);
    },
    transitionBuilder: (dialogContext, animation, secondaryAnimation, child) {
      if (reduced) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: PgMotion.emphasizedDecelerate,
        reverseCurve: PgMotion.emphasizedAccelerate,
      );
      final scale = Tween<double>(begin: 0.94, end: 1.0).evaluate(curved);
      final opacity = curved.value.clamp(0.0, 1.0);
      final dialogWidget = FadeTransition(
        opacity: AlwaysStoppedAnimation<double>(opacity),
        child: Transform.scale(
          scale: scale,
          child: child,
        ),
      );

      if (!useBlur || opacity <= 0.02) return dialogWidget;

      final sigma = 3.5 * opacity;
      return Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
              child: const SizedBox.expand(),
            ),
          ),
          dialogWidget,
        ],
      );
    },
  );
}

/// Reusable bottom-sheet presenter with smooth slide-up, rounded top corners,
/// and drag-handle pill.
Future<T?> showPgBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useSafeArea = true,
  bool showDragHandle = true,
  Color? backgroundColor,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final bg =
      backgroundColor ??
      (isDark ? AppColors.elevatedObsidian : AppColors.pureSurface);

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    showDragHandle: showDragHandle,
    backgroundColor: bg,
    barrierColor: Colors.black.withValues(alpha: 0.48),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.card)),
    ),
    builder: builder,
  );
}
