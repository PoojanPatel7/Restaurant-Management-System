import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/pg_motion.dart';
import '../theme/landing_theme.dart';
import 'landing_animations.dart';

/// 5-second, Apple-style, White-Theme Multi-Scene launch animation for Dawatos.
///
/// Choreographed seamlessly across 4 distinct scenes:
/// - **Scene 1 (0.00s – 1.35s)**: Pure white studio brand reveal with official
///   `assets/images/dawatos_logo.png`, SF Pro wordmark, and tagline.
/// - **Scene 2 (1.35s – 2.55s)**: *Order* — tactile QR card with live scan line.
/// - **Scene 3 (2.55s – 3.75s)**: *Cook* — dark forest (`#04291D`) kitchen
///   ticket rows ticking in sequentially.
/// - **Scene 4 (3.75s – 5.00s)**: *Bill* — total counting up + green `Settle`
///   button transforming into a check, leading straight into the landing page.
class DawatosAppleIntroScreen extends StatefulWidget {
  const DawatosAppleIntroScreen({
    super.key,
    this.duration = const Duration(seconds: 5),
    this.onFinished,
    this.onSkip,
    this.errorMessage,
    this.onRetry,
    this.animateInTests = false,
  });

  final Duration duration;
  final VoidCallback? onFinished;
  final VoidCallback? onSkip;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final bool animateInTests;

  @override
  State<DawatosAppleIntroScreen> createState() =>
      _DawatosAppleIntroScreenState();
}

class _DawatosAppleIntroScreenState extends State<DawatosAppleIntroScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _started = false;

  static const _sceneTitles = <String>['Dawatos', 'Order', 'Cook', 'Bill'];

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: widget.duration <= Duration.zero
          ? const Duration(milliseconds: 1)
          : widget.duration,
    )..addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        widget.onFinished?.call();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final still =
        MediaQuery.disableAnimationsOf(context) ||
        (PgMotion.isTestEnvironment && !widget.animateInTests) ||
        widget.duration <= Duration.zero;
    if (still) {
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

  double _seg(double t, double start, double end) {
    if (t <= start) return 0.0;
    if (t >= end) return 1.0;
    return Curves.easeOutCubic.transform(
      ((t - start) / (end - start)).clamp(0.0, 1.0),
    );
  }

  /// Computes smooth cross-dissolve opacity for a scene spanning [start..end].
  double _sceneOpacity(
    double t, {
    required double start,
    required double end,
    bool fadeIn = true,
    bool fadeOut = true,
  }) {
    const fadeWindow = 0.055;
    if (t < start - fadeWindow || t > end + fadeWindow) return 0.0;
    double alpha = 1.0;
    if (fadeIn && t < start + fadeWindow) {
      alpha = math.min(
        alpha,
        Curves.easeOutCubic.transform(
          ((t - (start - fadeWindow)) / (fadeWindow * 2)).clamp(0.0, 1.0),
        ),
      );
    }
    if (fadeOut && t > end - fadeWindow) {
      alpha = math.min(
        alpha,
        1.0 -
            Curves.easeOutCubic.transform(
              ((t - (end - fadeWindow)) / (fadeWindow * 2)).clamp(0.0, 1.0),
            ),
      );
    }
    return alpha.clamp(0.0, 1.0);
  }

  int _activeSceneIndex(double t) {
    if (t < 0.27) return 0;
    if (t < 0.51) return 1;
    if (t < 0.75) return 2;
    return 3;
  }

  @override
  Widget build(BuildContext context) {
    final still =
        MediaQuery.disableAnimationsOf(context) ||
        (PgMotion.isTestEnvironment && !widget.animateInTests);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: LandingColors.background,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: LandingColors.background,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final height = constraints.maxHeight;
              final isCompact = width < 600 || height < 620;

              return Stack(
                fit: StackFit.expand,
                children: [
                  // Animated 4-scene stage
                  AnimatedBuilder(
                    animation: _ctrl,
                    builder: (context, _) {
                      final t = still ? 0.18 : _ctrl.value;
                      return _buildScenesStack(
                        context,
                        t: t,
                        width: width,
                        height: height,
                        isCompact: isCompact,
                      );
                    },
                  ),

                  // Top-right calm Skip pill (when callback is wired)
                  if (widget.onSkip != null && widget.errorMessage == null)
                    Positioned(
                      top: isCompact ? 12 : 20,
                      right: isCompact ? 16 : 28,
                      child: AnimatedBuilder(
                        animation: _ctrl,
                        builder: (context, child) {
                          final alpha = still ? 1.0 : _seg(_ctrl.value, 0.08, 0.16);
                          return Opacity(opacity: alpha, child: child);
                        },
                        child: TextButton(
                          key: const Key('intro_skip_btn'),
                          onPressed: widget.onSkip,
                          style: TextButton.styleFrom(
                            backgroundColor: LandingColors.tile,
                            foregroundColor: LandingColors.text,
                            minimumSize: const Size(76, 40),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                LandingMetrics.pillRadius,
                              ),
                            ),
                          ),
                          child: Text(
                            'Skip ›',
                            style: LandingTypography.body(
                              size: 13.5,
                              weight: FontWeight.w600,
                              color: LandingColors.text,
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Bottom chapter timeline or startup error card
                  Positioned(
                    left: 20,
                    right: 20,
                    bottom: isCompact ? 20 : 32,
                    child: widget.errorMessage != null
                        ? Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 440),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 16,
                                ),
                                decoration: BoxDecoration(
                                  color: LandingColors.tile,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        widget.errorMessage!,
                                        style: LandingTypography.body(
                                          size: 14,
                                          weight: FontWeight.w500,
                                          color: LandingColors.text,
                                        ),
                                      ),
                                    ),
                                    if (widget.onRetry != null) ...[
                                      const SizedBox(width: 12),
                                      TextButton(
                                        onPressed: widget.onRetry,
                                        style: TextButton.styleFrom(
                                          backgroundColor: LandingColors.green,
                                          foregroundColor: LandingColors.white,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              LandingMetrics.pillRadius,
                                            ),
                                          ),
                                        ),
                                        child: const Text('Retry'),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          )
                        : AnimatedBuilder(
                            animation: _ctrl,
                            builder: (context, _) {
                              final t = still ? 1.0 : _ctrl.value;
                              final activeScene = _activeSceneIndex(t);
                              return _AppleSceneProgressBar(
                                progress: t,
                                activeScene: activeScene,
                                labels: _sceneTitles,
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildScenesStack(
    BuildContext context, {
    required double t,
    required double width,
    required double height,
    required bool isCompact,
  }) {
    final s1Alpha = _sceneOpacity(t, start: 0.0, end: 0.27, fadeIn: false);
    final s2Alpha = _sceneOpacity(t, start: 0.27, end: 0.51);
    final s3Alpha = _sceneOpacity(t, start: 0.51, end: 0.75);
    final s4Alpha = _sceneOpacity(t, start: 0.75, end: 1.0, fadeOut: false);

    return Stack(
      fit: StackFit.expand,
      children: [
        // SCENE 1 (0.00s - 1.35s): Pure White Apple Brand Reveal
        if (s1Alpha > 0.01)
          Opacity(
            opacity: s1Alpha,
            child: _IntroBrandScene(
              progress: _seg(t, 0.0, 0.24),
              isCompact: isCompact,
            ),
          ),

        // SCENE 2 (1.35s - 2.55s): Order — QR Scan Card
        if (s2Alpha > 0.01)
          Opacity(
            opacity: s2Alpha,
            child: _IntroFeatureScene(
              sceneKey: const Key('intro_scene_order'),
              stepNumber: '01',
              eyebrow: 'Order',
              headline: 'Scan. Tap. Straight to the table.',
              isCompact: isCompact,
              enterProgress: _seg(t, 0.24, 0.36),
              cardBackground: LandingColors.tile,
              card: AnimatedQrScanCard(
                progressOverride: _seg(t, 0.27, 0.49),
              ),
            ),
          ),

        // SCENE 3 (2.55s - 3.75s): Cook — Dark Forest Kitchen Ticket
        if (s3Alpha > 0.01)
          Opacity(
            opacity: s3Alpha,
            child: _IntroFeatureScene(
              sceneKey: const Key('intro_scene_cook'),
              stepNumber: '02',
              eyebrow: 'Cook',
              headline: 'Every kitchen ticket, live.',
              isCompact: isCompact,
              enterProgress: _seg(t, 0.48, 0.60),
              cardBackground: LandingColors.darkTile,
              card: AnimatedKitchenTicketCard(
                progressOverride: _seg(t, 0.51, 0.73),
              ),
            ),
          ),

        // SCENE 4 (3.75s - 5.00s): Bill — Count Up + Settle Check
        if (s4Alpha > 0.01)
          Opacity(
            opacity: s4Alpha,
            child: _IntroFeatureScene(
              sceneKey: const Key('intro_scene_bill'),
              stepNumber: '03',
              eyebrow: 'Bill',
              headline: 'From table to bill. Beautifully simple.',
              isCompact: isCompact,
              enterProgress: _seg(t, 0.72, 0.84),
              cardBackground: LandingColors.tile,
              card: AnimatedBillSettleCard(
                progressOverride: _seg(t, 0.75, 0.96),
              ),
            ),
          ),
      ],
    );
  }
}

class _IntroBrandScene extends StatelessWidget {
  const _IntroBrandScene({required this.progress, required this.isCompact});

  final double progress;
  final bool isCompact;

  @override
  Widget build(BuildContext context) {
    final logoScale = 0.86 + (0.14 * progress);
    final logoRise = (1.0 - progress) * 20.0;
    final wordProgress = Curves.easeOutCubic.transform(
      ((progress - 0.18) / 0.82).clamp(0.0, 1.0),
    );
    final tagProgress = Curves.easeOutCubic.transform(
      ((progress - 0.38) / 0.62).clamp(0.0, 1.0),
    );
    final logoSize = isCompact ? 104.0 : 136.0;

    return Center(
      key: const Key('intro_scene_brand'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 84),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Transform.translate(
              offset: Offset(0, logoRise),
              child: Transform.scale(
                scale: logoScale,
                child: RepaintBoundary(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Soft expanding emerald studio aura
                      Container(
                        width: logoSize * (1.2 + 0.3 * progress),
                        height: logoSize * (1.2 + 0.3 * progress),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: LandingColors.green.withValues(
                            alpha: 0.06 * (1.0 - progress * 0.4),
                          ),
                        ),
                      ),
                      Semantics(
                        image: true,
                        label: 'Dawatos',
                        child: Image.asset(
                          kDawatosLandingLogoAsset,
                          width: logoSize,
                          height: logoSize,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.high,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SizedBox(height: isCompact ? 18 : 24),
            Opacity(
              opacity: wordProgress,
              child: Transform.translate(
                offset: Offset(0, (1.0 - wordProgress) * 18.0),
                child: Text(
                  'Dawatos',
                  textAlign: TextAlign.center,
                  style: LandingTypography.display(
                    size: isCompact ? 42 : 60,
                    weight: FontWeight.w700,
                    color: LandingColors.text,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Opacity(
              opacity: tagProgress,
              child: Transform.translate(
                offset: Offset(0, (1.0 - tagProgress) * 14.0),
                child: Text(
                  'Smart Restaurant. Seamless Orders.',
                  textAlign: TextAlign.center,
                  style: LandingTypography.body(
                    size: isCompact ? 15 : 19,
                    weight: FontWeight.w500,
                    color: LandingColors.secondary,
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

class _IntroFeatureScene extends StatelessWidget {
  const _IntroFeatureScene({
    required this.sceneKey,
    required this.stepNumber,
    required this.eyebrow,
    required this.headline,
    required this.isCompact,
    required this.enterProgress,
    required this.cardBackground,
    required this.card,
  });

  final Key sceneKey;
  final String stepNumber;
  final String eyebrow;
  final String headline;
  final bool isCompact;
  final double enterProgress;
  final Color cardBackground;
  final Widget card;

  @override
  Widget build(BuildContext context) {
    final dy = (1.0 - enterProgress) * 22.0;
    final scale = 0.96 + (0.04 * enterProgress);

    return Center(
      key: sceneKey,
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(24, isCompact ? 48 : 32, 24, 92),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(
              scale: scale,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        stepNumber,
                        style: LandingTypography.body(
                          size: 13,
                          weight: FontWeight.w700,
                          color: LandingColors.orange,
                          tabular: true,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 4,
                        height: 4,
                        decoration: const BoxDecoration(
                          color: LandingColors.orange,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        eyebrow,
                        style: LandingTypography.eyebrow(
                          size: 14,
                          color: LandingColors.orange,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    headline,
                    textAlign: TextAlign.center,
                    style: LandingTypography.display(
                      size: isCompact ? 26 : 36,
                      weight: FontWeight.w700,
                      height: 1.12,
                    ),
                  ),
                  SizedBox(height: isCompact ? 20 : 28),
                  RepaintBoundary(
                    child: Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxWidth: 380),
                      padding: EdgeInsets.all(isCompact ? 18 : 24),
                      decoration: BoxDecoration(
                        color: cardBackground,
                        borderRadius: BorderRadius.circular(
                          LandingMetrics.tileRadius,
                        ),
                      ),
                      child: card,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AppleSceneProgressBar extends StatelessWidget {
  const _AppleSceneProgressBar({
    required this.progress,
    required this.activeScene,
    required this.labels,
  });

  final double progress;
  final int activeScene;
  final List<String> labels;

  static const _sceneStarts = <double>[0.0, 0.27, 0.51, 0.75];
  static const _sceneEnds = <double>[0.27, 0.51, 0.75, 1.0];

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                for (var i = 0; i < labels.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          labels[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: LandingTypography.body(
                            size: 11.5,
                            weight: activeScene == i
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: activeScene == i
                                ? LandingColors.text
                                : LandingColors.secondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            height: 3.5,
                            color: LandingColors.text.withValues(alpha: 0.10),
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor:
                                  ((progress - _sceneStarts[i]) /
                                          (_sceneEnds[i] - _sceneStarts[i]))
                                      .clamp(0.0, 1.0),
                              child: Container(
                                color: i == activeScene
                                    ? LandingColors.orange
                                    : LandingColors.green,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
