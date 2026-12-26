import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/plategrid_theme.dart';
import 'dawatos_splash_colors.dart';
import 'widgets/dawatos_operations_illustration.dart';

/// Full-window responsive desktop splash screen for DAWATOS.
///
/// Keeps the visual composition calm, minimal, and richly animated:
/// - Prominent unmodified official DAWATOS logo (with its embedded
///   "Smart Restaurant. Seamless Orders." tagline).
/// - Precision-animated loader bar with `"Preparing your workspace..."`.
/// - Live choreographed restaurant-operations illustration on the right.
class DawatosSplashScreen extends StatefulWidget {
  const DawatosSplashScreen({
    super.key,
    this.progress,
    this.statusText = 'Preparing your workspace...',
    this.sequenceDuration = const Duration(seconds: 5),
    this.animateTimelineInTests = false,
    this.errorMessage,
    this.onRetry,
  });

  /// Official unmodified DAWATOS desktop logo asset path.
  static const String logoAssetPath = 'assets/images/dawatos_desktop_logo.png';

  /// Optional normalized workspace preparation progress (`0.0` to `1.0`).
  /// When `null`, runs smoothly over [sequenceDuration].
  final double? progress;

  /// Concise status line rendered beneath the progress track.
  final String statusText;

  /// Total duration of the choreographed launch animation sequence.
  final Duration sequenceDuration;

  /// Enables full timeline animation inside `flutter_test` when verifying
  /// animated progress and workflow beats.
  final bool animateTimelineInTests;

  /// Optional fatal startup error message (renders inline recovery only on failure).
  final String? errorMessage;

  /// Optional retry callback shown only when [errorMessage] is non-null.
  final VoidCallback? onRetry;

  @override
  State<DawatosSplashScreen> createState() => _DawatosSplashScreenState();
}

class _DawatosSplashScreenState extends State<DawatosSplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _entranceCtrl;
  late final AnimationController _storyCtrl;
  late final AnimationController _sheenCtrl;
  late final AnimationController _pulseCtrl;
  bool _initialized = false;
  bool _pulseRunning = false;

  @override
  void initState() {
    super.initState();
    _entranceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1050),
    );
    _storyCtrl = AnimationController(
      vsync: this,
      duration: widget.sequenceDuration <= Duration.zero
          ? const Duration(milliseconds: 1)
          : widget.sequenceDuration,
    );
    _sheenCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1450),
    );
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = PgMotion.reduced(context);
    final skipTimeline =
        reduced ||
        (PgMotion.isTestEnvironment && !widget.animateTimelineInTests) ||
        widget.sequenceDuration <= Duration.zero;

    if (!_initialized) {
      _initialized = true;
      if (skipTimeline) {
        _entranceCtrl.value = 1.0;
        _storyCtrl.value = 1.0;
        _sheenCtrl.value = 1.0;
      } else {
        _entranceCtrl.forward();
        _storyCtrl.forward();
        unawaited(
          Future<void>.delayed(const Duration(milliseconds: 380), () {
            if (mounted) _sheenCtrl.forward();
          }),
        );
      }
    }

    final shouldPulse = PgMotion.shouldAnimateAmbient(context);
    if (shouldPulse && !_pulseRunning) {
      _pulseRunning = true;
      _pulseCtrl.repeat();
    } else if (!shouldPulse && _pulseRunning) {
      _pulseRunning = false;
      _pulseCtrl.stop();
    }
  }

  @override
  void didUpdateWidget(covariant DawatosSplashScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sequenceDuration != widget.sequenceDuration &&
        widget.sequenceDuration > Duration.zero) {
      _storyCtrl.duration = widget.sequenceDuration;
    }
  }

  @override
  void dispose() {
    _entranceCtrl.dispose();
    _storyCtrl.dispose();
    _sheenCtrl.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = DawatosSplashColors.of(context);
    final reduced = PgMotion.reduced(context);

    final logoAnim = CurvedAnimation(
      parent: _entranceCtrl,
      curve: const Interval(0.0, 0.62, curve: PgMotion.emphasizedDecelerate),
    );
    final loaderAnim = CurvedAnimation(
      parent: _entranceCtrl,
      curve: const Interval(0.24, 0.88, curve: PgMotion.emphasizedDecelerate),
    );
    final sceneAnim = CurvedAnimation(
      parent: _entranceCtrl,
      curve: const Interval(0.10, 1.0, curve: PgMotion.emphasizedDecelerate),
    );

    return Scaffold(
      backgroundColor: palette.canvas,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [palette.canvas, palette.canvasTint],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final height = constraints.maxHeight;
              final isWideDesktop = width >= 900 && height >= 540;
              final horizontalPad = (width * 0.055).clamp(24.0, 76.0);
              final verticalPad = (height * 0.055).clamp(20.0, 56.0);

              if (!isWideDesktop) {
                return Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: horizontalPad,
                      vertical: verticalPad,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 540),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _MinimalBrandColumn(
                            palette: palette,
                            logoWidth: (width - horizontalPad * 2).clamp(
                              250.0,
                              400.0,
                            ),
                            logoAnim: logoAnim,
                            loaderAnim: loaderAnim,
                            storyAnim: _storyCtrl,
                            sheenAnim: _sheenCtrl,
                            pulseAnim: _pulseCtrl,
                            pulseActive: _pulseRunning,
                            reducedMotion: reduced,
                            explicitProgress: widget.progress,
                            statusText: widget.statusText,
                            errorMessage: widget.errorMessage,
                            onRetry: widget.onRetry,
                            compact: true,
                          ),
                          if (height >= 600) ...[
                            const SizedBox(height: 28),
                            AnimatedBuilder(
                              animation: Listenable.merge([
                                sceneAnim,
                                _storyCtrl,
                              ]),
                              builder: (context, _) {
                                return DawatosOperationsIllustration(
                                  palette: palette,
                                  entranceProgress: sceneAnim.value,
                                  storyProgress: _storyCtrl.value,
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              }

              final contentMaxWidth = width >= 1600 ? 1320.0 : 1200.0;
              final gutter = (width * 0.045).clamp(36.0, 68.0);
              final leftColumnLogoWidth = ((width - horizontalPad * 2) * 0.36)
                  .clamp(310.0, 460.0);

              return Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPad,
                    vertical: verticalPad,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: contentMaxWidth,
                      maxHeight: (height - verticalPad * 2).clamp(360.0, 760.0),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          flex: 42,
                          child: _MinimalBrandColumn(
                            palette: palette,
                            logoWidth: leftColumnLogoWidth,
                            logoAnim: logoAnim,
                            loaderAnim: loaderAnim,
                            storyAnim: _storyCtrl,
                            sheenAnim: _sheenCtrl,
                            pulseAnim: _pulseCtrl,
                            pulseActive: _pulseRunning,
                            reducedMotion: reduced,
                            explicitProgress: widget.progress,
                            statusText: widget.statusText,
                            errorMessage: widget.errorMessage,
                            onRetry: widget.onRetry,
                            compact: false,
                          ),
                        ),
                        SizedBox(width: gutter),
                        Expanded(
                          flex: 58,
                          child: AnimatedBuilder(
                            animation: Listenable.merge([
                              sceneAnim,
                              _storyCtrl,
                            ]),
                            builder: (context, _) {
                              final slideOffset = reduced
                                  ? Offset.zero
                                  : Offset((1.0 - sceneAnim.value) * 18.0, 0.0);
                              return Opacity(
                                opacity: sceneAnim.value.clamp(0.0, 1.0),
                                child: Transform.translate(
                                  offset: slideOffset,
                                  child: Align(
                                    alignment: Alignment.centerRight,
                                    child: DawatosOperationsIllustration(
                                      palette: palette,
                                      entranceProgress: sceneAnim.value,
                                      storyProgress: _storyCtrl.value,
                                    ),
                                  ),
                                ),
                              );
                            },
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
    );
  }
}

class _MinimalBrandColumn extends StatelessWidget {
  const _MinimalBrandColumn({
    required this.palette,
    required this.logoWidth,
    required this.logoAnim,
    required this.loaderAnim,
    required this.storyAnim,
    required this.sheenAnim,
    required this.pulseAnim,
    required this.pulseActive,
    required this.reducedMotion,
    required this.explicitProgress,
    required this.statusText,
    required this.errorMessage,
    required this.onRetry,
    required this.compact,
  });

  final DawatosSplashColors palette;
  final double logoWidth;
  final Animation<double> logoAnim;
  final Animation<double> loaderAnim;
  final Animation<double> storyAnim;
  final Animation<double> sheenAnim;
  final Animation<double> pulseAnim;
  final bool pulseActive;
  final bool reducedMotion;
  final double? explicitProgress;
  final String statusText;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Official unmodified DAWATOS logo plinth with smooth entrance & light sweep
        AnimatedBuilder(
          animation: Listenable.merge([logoAnim, sheenAnim]),
          builder: (context, child) {
            final t = logoAnim.value.clamp(0.0, 1.0);
            final dy = reducedMotion ? 0.0 : (1.0 - t) * 16.0;
            final scale = reducedMotion ? 1.0 : 0.95 + (0.05 * t);
            final sheenPos =
                -1.4 + Curves.easeInOutCubic.transform(sheenAnim.value) * 2.8;
            final showSheen =
                !reducedMotion &&
                sheenAnim.value > 0.01 &&
                sheenAnim.value < 0.99;

            return Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(0, dy),
                child: Transform.scale(
                  scale: scale,
                  alignment: Alignment.centerLeft,
                  child: Stack(
                    children: [
                      child!,
                      if (showSheen)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment(sheenPos - 0.5, -0.6),
                                    end: Alignment(sheenPos + 0.5, 0.6),
                                    colors: [
                                      Colors.white.withValues(alpha: 0.0),
                                      palette.primarySoft.withValues(
                                        alpha: 0.28,
                                      ),
                                      Colors.white.withValues(alpha: 0.0),
                                    ],
                                    stops: const [0.0, 0.5, 1.0],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
          child: Semantics(
            label: 'DAWATOS — Smart Restaurant. Seamless Orders.',
            image: true,
            child: Container(
              width: logoWidth,
              decoration: BoxDecoration(
                color: palette.logoPlinth,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: palette.isDark ? palette.borderStrong : palette.border,
                ),
                boxShadow: [
                  BoxShadow(
                    color: palette.shadowColor,
                    blurRadius: palette.isDark ? 28 : 22,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Align(
                alignment: const Alignment(0, -0.065),
                heightFactor: 0.56,
                child: Image.asset(
                  DawatosSplashScreen.logoAssetPath,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: compact ? 28 : 36),

        // Precision loader bar or inline error recovery
        AnimatedBuilder(
          animation: loaderAnim,
          builder: (context, child) {
            final t = loaderAnim.value.clamp(0.0, 1.0);
            final dy = reducedMotion ? 0.0 : (1.0 - t) * 10.0;
            return Opacity(
              opacity: t,
              child: Transform.translate(offset: Offset(0, dy), child: child),
            );
          },
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: logoWidth),
            child: errorMessage != null
                ? _SplashErrorBlock(
                    palette: palette,
                    message: errorMessage!,
                    onRetry: onRetry,
                  )
                : AnimatedBuilder(
                    animation: Listenable.merge([storyAnim, pulseAnim]),
                    builder: (context, _) {
                      final easedStory = Curves.easeInOutCubic.transform(
                        storyAnim.value,
                      );
                      final resolvedProgress =
                          explicitProgress ?? (0.04 + easedStory * 0.96);
                      return _PrecisionSplashLoader(
                        palette: palette,
                        progress: resolvedProgress,
                        shimmerPhase: pulseActive
                            ? pulseAnim.value
                            : storyAnim.value,
                        statusText: statusText,
                        reducedMotion: reducedMotion,
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

class _PrecisionSplashLoader extends StatelessWidget {
  const _PrecisionSplashLoader({
    required this.palette,
    required this.progress,
    required this.shimmerPhase,
    required this.statusText,
    required this.reducedMotion,
  });

  final DawatosSplashColors palette;
  final double progress;
  final double shimmerPhase;
  final String statusText;
  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    final clamped = progress.clamp(0.0, 1.0);
    final isComplete = clamped >= 0.98;
    final statusDotColor = isComplete ? palette.success : palette.orangeAccent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 16,
          child: CustomPaint(
            painter: _PrecisionLoaderPainter(
              palette: palette,
              progress: clamped,
              shimmerPhase: shimmerPhase,
              reducedMotion: reducedMotion,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            AnimatedContainer(
              duration: reducedMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 280),
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: statusDotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                statusText,
                style: AppTextStyles.caption.copyWith(
                  color: palette.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '${(clamped * 100).round()}%',
              style: AppTextStyles.monoSmall.copyWith(
                color: palette.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PrecisionLoaderPainter extends CustomPainter {
  const _PrecisionLoaderPainter({
    required this.palette,
    required this.progress,
    required this.shimmerPhase,
    required this.reducedMotion,
  });

  final DawatosSplashColors palette;
  final double progress;
  final double shimmerPhase;
  final bool reducedMotion;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    const barHeight = 6.0;
    final barTop = (size.height - barHeight) * 0.5;
    final trackRect = Rect.fromLTWH(0, barTop, size.width, barHeight);
    final trackRRect = RRect.fromRectAndRadius(
      trackRect,
      const Radius.circular(999),
    );

    // Subtle recessed track with crisp hairline contour.
    canvas.drawRRect(trackRRect, Paint()..color = palette.primarySoft);
    canvas.drawRRect(
      trackRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = palette.border.withValues(alpha: 0.7),
    );

    final fillWidth = (size.width * progress).clamp(barHeight, size.width);
    final fillRect = Rect.fromLTWH(0, barTop, fillWidth, barHeight);
    final fillRRect = RRect.fromRectAndRadius(
      fillRect,
      const Radius.circular(999),
    );

    // Primary smooth gradient fill.
    final baseGradient = LinearGradient(
      colors: [
        palette.primaryDark,
        palette.primary,
        const Color(0xFF2D96FF),
      ],
      stops: const [0.0, 0.65, 1.0],
    );
    canvas.drawRRect(
      fillRRect,
      Paint()..shader = baseGradient.createShader(fillRect),
    );

    // Smooth traveling specular highlight across the filled segment.
    if (!reducedMotion && fillWidth > 18) {
      canvas.save();
      canvas.clipRRect(fillRRect);
      final sheenX = -40.0 + (fillWidth + 80.0) * shimmerPhase;
      final sheenRect = Rect.fromLTWH(sheenX - 28, barTop, 56, barHeight);
      canvas.drawRect(
        sheenRect,
        Paint()
          ..shader = LinearGradient(
            colors: [
              Colors.white.withValues(alpha: 0.0),
              Colors.white.withValues(alpha: 0.42),
              Colors.white.withValues(alpha: 0.0),
            ],
          ).createShader(sheenRect),
      );
      canvas.restore();
    }

    // Soft glowing leading cap at the progress tip.
    if (progress > 0.02 && progress < 0.995) {
      final tipCenter = Offset(fillWidth - 2.0, size.height * 0.5);
      final pulseScale = reducedMotion
          ? 1.0
          : 0.85 + 0.35 * math.sin(shimmerPhase * 2 * math.pi);
      canvas.drawCircle(
        tipCenter,
        6.5 * pulseScale,
        Paint()..color = palette.primary.withValues(alpha: 0.24),
      );
      canvas.drawCircle(
        tipCenter,
        2.6,
        Paint()..color = Colors.white.withValues(alpha: 0.92),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PrecisionLoaderPainter oldDelegate) {
    return oldDelegate.palette != palette ||
        oldDelegate.progress != progress ||
        oldDelegate.shimmerPhase != shimmerPhase ||
        oldDelegate.reducedMotion != reducedMotion;
  }
}

class _SplashErrorBlock extends StatelessWidget {
  const _SplashErrorBlock({
    required this.palette,
    required this.message,
    required this.onRetry,
  });

  final DawatosSplashColors palette;
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: palette.stageSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.danger.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: palette.danger,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: AppTextStyles.caption.copyWith(
                color: palette.textPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(width: 12),
            TextButton(
              onPressed: onRetry,
              child: const Text('Retry'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Hosts the DAWATOS splash screen above the mounted workspace and performs a
/// smooth cross-fade + subtle scale release once startup preparation finishes.
class DawatosSplashGate extends StatefulWidget {
  const DawatosSplashGate({
    super.key,
    required this.child,
    this.enabled = true,
    this.minimumDisplayDuration = const Duration(seconds: 5),
    this.onPrepareWorkspace,
  });

  /// Live router / workspace widget rendered underneath.
  final Widget child;

  /// When `false`, renders [child] immediately with zero splash overlay.
  final bool enabled;

  /// Minimum time the splash remains visible for the choreographed sequence.
  final Duration minimumDisplayDuration;

  /// Optional extra async initialization callback awaited before dismissal.
  final Future<void> Function()? onPrepareWorkspace;

  @override
  State<DawatosSplashGate> createState() => _DawatosSplashGateState();
}

class _DawatosSplashGateState extends State<DawatosSplashGate>
    with SingleTickerProviderStateMixin {
  late final AnimationController _exitCtrl;
  bool _started = false;
  bool _isExiting = false;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    _exitCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    if (!widget.enabled) {
      _dismissed = true;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.enabled || _started || _dismissed) return;
    _started = true;
    unawaited(_runStartupSequence());
  }

  Future<void> _runStartupSequence() async {
    final reduced = PgMotion.reduced(context);
    final effectiveMinDuration = reduced
        ? Duration(
            milliseconds: widget.minimumDisplayDuration.inMilliseconds.clamp(
              0,
              450,
            ),
          )
        : widget.minimumDisplayDuration;

    final precacheFuture = PgMotion.isTestEnvironment
        ? Future<void>.value()
        : precacheImage(
            const AssetImage(DawatosSplashScreen.logoAssetPath),
            context,
          ).catchError((_) {});

    final customPrep = widget.onPrepareWorkspace?.call() ?? Future<void>.value();

    await Future.wait<void>([
      precacheFuture,
      customPrep,
      Future<void>.delayed(effectiveMinDuration),
    ]);

    if (!mounted) return;
    setState(() {
      _isExiting = true;
    });

    if (reduced) {
      if (mounted) setState(() => _dismissed = true);
      return;
    }

    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (!mounted) return;
    await _exitCtrl.forward();
    if (!mounted) return;
    setState(() {
      _dismissed = true;
    });
  }

  @override
  void dispose() {
    _exitCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || _dismissed) {
      return widget.child;
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        IgnorePointer(
          ignoring: _isExiting,
          child: AnimatedBuilder(
            animation: _exitCtrl,
            builder: (context, child) {
              final t = PgMotion.emphasizedDecelerate.transform(_exitCtrl.value);
              return Opacity(
                opacity: (1.0 - t).clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: 1.0 + (0.018 * t),
                  child: child,
                ),
              );
            },
            child: DawatosSplashScreen(
              sequenceDuration: widget.minimumDisplayDuration,
            ),
          ),
        ),
      ],
    );
  }
}
