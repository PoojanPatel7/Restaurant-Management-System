import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/plategrid_theme.dart';
import '../../core/widgets/pg_responsive_layout.dart';
import 'dawatos_splash_colors.dart';

/// Brand palette tokens for the DAWATOS mobile/tablet landing splash screen,
/// derived from the HTML Sample `01 · Signature Cloche Reveal` palette and
/// harmonized for both Light and Dark themes.
@immutable
class _MobileSplashPalette {
  const _MobileSplashPalette({
    required this.isDark,
    required this.bgTop,
    required this.bgMid,
    required this.bgBottom,
    required this.ambientHalo,
    required this.navy,
    required this.indigoMid,
    required this.indigoLight,
    required this.clocheHighlight,
    required this.amber,
    required this.amberLight,
    required this.titleInk,
    required this.taglineInk,
    required this.mutedInk,
    required this.hairlineRule,
    required this.trackBg,
  });

  final bool isDark;
  final Color bgTop;
  final Color bgMid;
  final Color bgBottom;
  final Color ambientHalo;
  final Color navy;
  final Color indigoMid;
  final Color indigoLight;
  final Color clocheHighlight;
  final Color amber;
  final Color amberLight;
  final Color titleInk;
  final Color taglineInk;
  final Color mutedInk;
  final Color hairlineRule;
  final Color trackBg;

  factory _MobileSplashPalette.of(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    if (isDark) {
      return const _MobileSplashPalette(
        isDark: true,
        bgTop: Color(0xFF050A14),
        bgMid: Color(0xFF070E1D),
        bgBottom: Color(0xFF0B162D),
        ambientHalo: Color(0x280071E3),
        navy: Color(0xFFF4F7FC),
        indigoMid: Color(0xFFD5E4FA),
        indigoLight: Color(0xFF9AC0F8),
        clocheHighlight: Color(0xFF0B1A36),
        amber: Color(0xFFE8963A),
        amberLight: Color(0xFFF3AE52),
        titleInk: Color(0xFFF4F7FC),
        taglineInk: Color(0xFFB3C5E2),
        mutedInk: Color(0xFF7289AD),
        hairlineRule: Color(0xFF4A628A),
        trackBg: Color(0x262997FF),
      );
    }
    return const _MobileSplashPalette(
      isDark: false,
      bgTop: Color(0xFFFFFFFF),
      bgMid: Color(0xFFF9FBFF),
      bgBottom: Color(0xFFF2F6FC),
      ambientHalo: Color(0xB8E5F1FF),
      navy: Color(0xFF0B1A36),
      indigoMid: Color(0xFF1A2E57),
      indigoLight: Color(0xFF2D4175),
      clocheHighlight: Color(0xFFFFFFFF),
      amber: Color(0xFFE8963A),
      amberLight: Color(0xFFF3AE52),
      titleInk: Color(0xFF0B1A36),
      taglineInk: Color(0xFF1E2D47),
      mutedInk: Color(0xFF607496),
      hairlineRule: Color(0xFF8D9FB5),
      trackBg: Color(0x1F0B1A36),
    );
  }
}

/// Mobile & tablet landing splash screen for **DAWATOS**, implementing the
/// choreographed **`01 · Signature Cloche Reveal`** intro animation:
/// 1. Expanding amber ring pulse & rotating 4-point intro sparkle burst.
/// 2. Precision vector stroke draw of the serving cloche dome, transitioning
///    into the rich gradient fill & specular highlight.
/// 3. Diagonal fork slide-in and 3 horizontal velocity pills with spring
///    overshoot.
/// 4. Twin warm-amber steam wisps rising into a gentle living float.
/// 5. Staggered `"Dawatos"` wordmark with custom notched `'D'` and spinning
///    amber sparkle `'o'` + living shimmer.
/// 6. Flanking hairline rules expanding around `"Smart Restaurant. Seamless Orders."`.
class DawatosMobileSplashScreen extends StatefulWidget {
  const DawatosMobileSplashScreen({
    super.key,
    this.statusLabel = 'Preparing smart dining workspace',
    this.errorMessage,
    this.onRetry,
    this.animateInTests = false,
  });

  /// Subtle status caption rendered beneath the bottom loading indicator.
  final String statusLabel;

  /// Optional initialization error surfaced with a clean retry action.
  final String? errorMessage;

  /// Callback invoked when the user taps Retry after an initialization error.
  final VoidCallback? onRetry;

  /// Allows widget tests to pump through the full intro animation timeline.
  final bool animateInTests;

  static const String logoAssetPath = 'assets/images/dawatos_mobile_logo.png';
  static const String brandTitle = 'Dawatos';
  static const String brandTagline = 'Smart Restaurant. Seamless Orders.';

  @override
  State<DawatosMobileSplashScreen> createState() =>
      _DawatosMobileSplashScreenState();
}

class _DawatosMobileSplashScreenState extends State<DawatosMobileSplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _introCtrl;
  late final AnimationController _ambientCtrl;
  late final AnimationController _loaderCtrl;

  bool _animationsStarted = false;

  @override
  void initState() {
    super.initState();
    // Matches the ~2.9s choreographed reveal in Sample 01.
    _introCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2850),
    );
    _ambientCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    );
    _loaderCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1450),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_animationsStarted) return;
    _animationsStarted = true;

    final skipIntro =
        PgMotion.reduced(context) ||
        (PgMotion.isTestEnvironment && !widget.animateInTests);
    if (skipIntro) {
      _introCtrl.value = 1.0;
    } else {
      _introCtrl.forward();
    }

    if (PgMotion.shouldAnimateAmbient(context)) {
      _ambientCtrl.repeat(reverse: true);
      _loaderCtrl.repeat();
    } else {
      _ambientCtrl.value = 0.0;
      _loaderCtrl.value = 0.45;
    }
  }

  @override
  void dispose() {
    _introCtrl.dispose();
    _ambientCtrl.dispose();
    _loaderCtrl.dispose();
    super.dispose();
  }

  double _interval(double t, double start, double end, [Curve curve = Curves.easeOutCubic]) {
    if (t <= start) return 0.0;
    if (t >= end) return 1.0;
    final norm = ((t - start) / (end - start)).clamp(0.0, 1.0);
    return curve.transform(norm);
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final palette = _MobileSplashPalette.of(brightness);
    final overlayStyle = palette.isDark
        ? SystemUiOverlayStyle.light.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: palette.bgBottom,
            systemNavigationBarIconBrightness: Brightness.light,
          )
        : SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: palette.bgBottom,
            systemNavigationBarIconBrightness: Brightness.dark,
          );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: Scaffold(
        backgroundColor: palette.bgMid,
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.48, 1.0],
              colors: [palette.bgTop, palette.bgMid, palette.bgBottom],
            ),
          ),
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final height = constraints.maxHeight;
                final isCompactHeight = height < 520;
                final isWideRow = width >= 600;
                final isTablet = width >= PgBreakpoints.tabletMin;

                final clocheWidth = isCompactHeight
                    ? 90.0
                    : isTablet
                    ? 136.0
                    : width < PgBreakpoints.compactPhoneMax
                    ? 96.0
                    : 112.0;
                final clocheHeight = clocheWidth * (106.0 / 132.0);
                final wordmarkSize = isCompactHeight
                    ? 36.0
                    : isTablet
                    ? 58.0
                    : width < PgBreakpoints.compactPhoneMax
                    ? 40.0
                    : 48.0;
                final taglineSize = isCompactHeight
                    ? 11.5
                    : isTablet
                    ? 14.5
                    : 12.5;

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    // Subtle radial ambient glow behind centerpiece
                    Positioned.fill(
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              center: const Alignment(0, -0.06),
                              radius: isTablet ? 0.62 : 0.78,
                              colors: [
                                palette.ambientHalo,
                                palette.ambientHalo.withValues(alpha: 0.0),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Signature Cloche Reveal Stage + Footer
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: width < PgBreakpoints.compactPhoneMax
                            ? 16
                            : 24,
                      ),
                      child: Column(
                        children: [
                          Spacer(flex: isCompactHeight ? 2 : 3),

                          AnimatedBuilder(
                            animation: Listenable.merge([
                              _introCtrl,
                              _ambientCtrl,
                            ]),
                            builder: (context, _) {
                              final t = _introCtrl.value;
                              final ambient = _ambientCtrl.value;

                              // Beat 1: Expanding ring & intro star
                              final ringT = _interval(t, 0.02, 0.42, Curves.easeOutCubic);
                              final starT = _interval(t, 0.00, 0.32, Curves.easeInOutCubic);

                              // Beat 7: Tagline & flanking hairline rules
                              final tlLineT = _interval(t, 0.77, 0.98, Curves.easeOutCubic);
                              final tlTextT = _interval(t, 0.77, 1.00, Curves.easeOutCubic);

                              final clocheWidget = SizedBox(
                                width: clocheWidth,
                                height: clocheHeight,
                                child: CustomPaint(
                                  painter: _SignatureClochePainter(
                                    palette: palette,
                                    introT: t,
                                    ambientT: ambient,
                                  ),
                                ),
                              );

                              final wordmarkWidget = _SignatureWordmark(
                                fontSize: wordmarkSize,
                                palette: palette,
                                introT: t,
                                ambientT: ambient,
                              );

                              return Stack(
                                alignment: Alignment.center,
                                clipBehavior: Clip.none,
                                children: [
                                  // Expanding amber pulse ring (01 · s01-ring)
                                  if (ringT > 0.001 && ringT < 0.999)
                                    IgnorePointer(
                                      child: Opacity(
                                        opacity: ringT < 0.35
                                            ? (ringT / 0.35) * 0.85
                                            : ((1.0 - ringT) / 0.65) * 0.85,
                                        child: Transform.scale(
                                          scale: 0.2 + (ringT * 3.1),
                                          child: Container(
                                            width: 112,
                                            height: 112,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: palette.amber,
                                                width: 2.0,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),

                                  // Intro rotating 4-point amber star (01 · s01-star-intro)
                                  if (starT > 0.001 && starT < 0.999)
                                    IgnorePointer(
                                      child: Opacity(
                                        opacity: starT < 0.45
                                            ? (starT / 0.45)
                                            : ((1.0 - starT) / 0.55),
                                        child: Transform.rotate(
                                          angle: (-math.pi / 2) + (starT * math.pi),
                                          child: Transform.scale(
                                            scale: starT < 0.45
                                                ? Curves.easeOutBack.transform(starT / 0.45) * 1.25
                                                : (1.0 - ((starT - 0.45) / 0.55)) * 1.25,
                                            child: CustomPaint(
                                              size: const Size(34, 34),
                                              painter: _FourPointSparklePainter(
                                                color: palette.amber,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),

                                  // Main Logo Lockup + Tagline
                                  Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (isWideRow)
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.center,
                                          children: [
                                            clocheWidget,
                                            const SizedBox(width: 16),
                                            wordmarkWidget,
                                          ],
                                        )
                                      else
                                        Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            clocheWidget,
                                            SizedBox(
                                              height: isCompactHeight ? 8 : 12,
                                            ),
                                            wordmarkWidget,
                                          ],
                                        ),
                                      SizedBox(height: isCompactHeight ? 12 : 18),
                                      _TaglineLockup(
                                        tagline: DawatosMobileSplashScreen
                                            .brandTagline,
                                        fontSize: taglineSize,
                                        palette: palette,
                                        lineProgress: tlLineT,
                                        textProgress: tlTextT,
                                      ),
                                    ],
                                  ),
                                ],
                              );
                            },
                          ),

                          Spacer(flex: isCompactHeight ? 2 : 3),

                          // Bottom loading indicator or error recovery
                          AnimatedBuilder(
                            animation: _introCtrl,
                            builder: (context, child) {
                              final footerT = _interval(
                                _introCtrl.value,
                                0.35,
                                0.78,
                              );
                              return Opacity(
                                opacity: widget.errorMessage != null
                                    ? 1.0
                                    : footerT,
                                child: child,
                              );
                            },
                            child: Padding(
                              padding: EdgeInsets.only(
                                bottom: isCompactHeight ? 16 : 32,
                              ),
                              child: widget.errorMessage != null
                                  ? _SplashErrorState(
                                      message: widget.errorMessage!,
                                      palette: palette,
                                      onRetry: widget.onRetry,
                                    )
                                  : _SplashLoadingFooter(
                                      loaderAnimation: _loaderCtrl,
                                      statusLabel: widget.statusLabel,
                                      palette: palette,
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints the exact `01 · Signature Cloche Reveal` vector emblem:
/// - Cloche outline stroke draw (`0.16..0.47`) + fade out (`0.45..0.58`)
/// - Solid gradient Cloche dome, knob & highlight arc (`0.36..0.56`)
/// - Diagonal fork slide-in (`0.40..0.63`)
/// - 3 motion/speed pills (`0.47..0.69`)
/// - Twin amber steam wisps (`0.56..0.78`) + living idle float
class _SignatureClochePainter extends CustomPainter {
  const _SignatureClochePainter({
    required this.palette,
    required this.introT,
    required this.ambientT,
  });

  final _MobileSplashPalette palette;
  final double introT;
  final double ambientT;

  double _seg(double start, double end, [Curve curve = Curves.easeOutCubic]) {
    if (introT <= start) return 0.0;
    if (introT >= end) return 1.0;
    return curve.transform(((introT - start) / (end - start)).clamp(0.0, 1.0));
  }

  static Path _buildClocheDomePath() {
    return Path()
      ..moveTo(46, 42)
      ..cubicTo(49, 27, 62, 21, 76, 21)
      ..cubicTo(99, 21, 118, 39, 118, 61)
      ..cubicTo(118, 82, 101, 96, 78, 96)
      ..lineTo(52, 96)
      ..cubicTo(57, 90, 62, 84, 70, 81)
      ..lineTo(78, 81)
      ..cubicTo(92, 81, 102, 72, 102, 60)
      ..cubicTo(102, 47, 92, 38, 78, 38)
      ..lineTo(52, 38)
      ..cubicTo(48, 38, 45, 40, 46, 42)
      ..close();
  }

  static Path _buildHighlightPath() {
    return Path()
      ..moveTo(82, 28)
      ..cubicTo(93, 30, 102, 37, 107, 47);
  }

  static Path _buildForkPath() {
    return Path()
      ..moveTo(36, 96)
      ..cubicTo(34, 94, 35, 90, 39, 86)
      ..lineTo(62, 67)
      ..cubicTo(63, 63, 66, 59, 70, 56)
      ..lineTo(84, 46)
      ..cubicTo(85.5, 45, 87.5, 46, 86.5, 47.8)
      ..lineTo(75, 57.5)
      ..lineTo(77.5, 60)
      ..lineTo(89, 50.5)
      ..cubicTo(90.5, 49.5, 92.5, 50.8, 91.2, 52.5)
      ..lineTo(79.5, 62)
      ..lineTo(81.8, 64.5)
      ..lineTo(93.2, 55.5)
      ..cubicTo(94.8, 54.4, 96.5, 56, 95, 57.6)
      ..lineTo(80.5, 70)
      ..cubicTo(75.5, 74, 70.5, 74.5, 66, 72.5)
      ..lineTo(42, 94.5)
      ..cubicTo(39, 97, 37, 97, 36, 96)
      ..close();
  }

  static Path _buildSteam1Path() {
    return Path()
      ..moveTo(88, 21)
      ..cubicTo(94, 17, 97, 10, 94, 3)
      ..cubicTo(101, 7, 102, 16, 94, 22)
      ..close();
  }

  static Path _buildSteam2Path() {
    return Path()
      ..moveTo(98, 25)
      ..cubicTo(103, 22, 106, 16, 105, 11)
      ..cubicTo(110, 15, 109, 22, 102, 26)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final sx = size.width / 132.0;
    final sy = size.height / 106.0;

    canvas.save();
    canvas.scale(sx, sy);

    final clocheShader = LinearGradient(
      begin: const Alignment(-0.4, -0.8),
      end: const Alignment(0.7, 0.9),
      colors: [palette.navy, palette.indigoMid, palette.indigoLight],
      stops: const [0.0, 0.58, 1.0],
    ).createShader(const Rect.fromLTWH(28, 18, 92, 80));

    final steamShader = LinearGradient(
      begin: Alignment.bottomLeft,
      end: Alignment.topRight,
      colors: [palette.amber, palette.amberLight],
    ).createShader(const Rect.fromLTWH(88, 3, 22, 24));

    final domePath = _buildClocheDomePath();

    // 1. Cloche Outline Stroke Draw -> Fade out
    final drawT = _seg(0.16, 0.47, Curves.easeOutCubic);
    final outlineFadeOut = _seg(0.45, 0.58, Curves.easeInOut);
    final outlineOpacity = (1.0 - outlineFadeOut).clamp(0.0, 1.0);
    if (drawT > 0.0 && outlineOpacity > 0.01) {
      final outlinePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.1
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = palette.indigoLight.withValues(alpha: outlineOpacity);
      for (final metric in domePath.computeMetrics()) {
        final segment = metric.extractPath(0, metric.length * drawT);
        canvas.drawPath(segment, outlinePaint);
      }
    }

    // 2. Solid Cloche Fill + Knob + Highlight Arc
    final fillT = _seg(0.36, 0.56, Curves.easeOut);
    if (fillT > 0.0) {
      canvas.saveLayer(
        const Rect.fromLTWH(-10, -10, 160, 130),
        Paint()..color = Color.fromRGBO(255, 255, 255, fillT),
      );
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(76, 21), width: 13, height: 9),
        Paint()..color = palette.navy,
      );
      canvas.drawPath(domePath, Paint()..shader = clocheShader);
      canvas.drawPath(
        _buildHighlightPath(),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round
          ..color = palette.clocheHighlight.withValues(alpha: 0.92),
      );
      canvas.restore();
    }

    // 3. Motion / Speed Lines (staggered with overshoot)
    void drawSpeedPill(double start, double end, double initialDx, VoidCallback draw) {
      final p = _seg(start, end, Curves.easeOutBack);
      if (p <= 0.001) return;
      final opacity = (p * 1.4).clamp(0.0, 1.0);
      final dx = initialDx * (1.0 - p);
      canvas.save();
      canvas.translate(dx, 0);
      canvas.saveLayer(
        const Rect.fromLTWH(-45, 35, 100, 50),
        Paint()..color = Color.fromRGBO(255, 255, 255, opacity),
      );
      draw();
      canvas.restore();
      canvas.restore();
    }

    final pillPaint = Paint()..shader = clocheShader;
    drawSpeedPill(0.47, 0.63, -34, () {
      canvas.drawRRect(
        RRect.fromLTRBR(14, 42, 41, 50, const Radius.circular(4)),
        pillPaint,
      );
    });
    drawSpeedPill(0.50, 0.66, -40, () {
      canvas.drawRRect(
        RRect.fromLTRBR(3, 55, 13, 63, const Radius.circular(4)),
        pillPaint,
      );
      canvas.drawRRect(
        RRect.fromLTRBR(16, 55, 42, 63, const Radius.circular(4)),
        pillPaint,
      );
    });
    drawSpeedPill(0.53, 0.69, -30, () {
      canvas.drawRRect(
        RRect.fromLTRBR(18, 68, 41, 76, const Radius.circular(4)),
        pillPaint,
      );
    });

    // 4. Diagonal Fork Slide-In
    final forkT = _seg(0.40, 0.63, Curves.easeOutCubic);
    if (forkT > 0.001) {
      canvas.save();
      canvas.translate(-28.0 * (1.0 - forkT), 24.0 * (1.0 - forkT));
      canvas.drawPath(
        _buildForkPath(),
        Paint()..color = palette.navy.withValues(alpha: forkT),
      );
      canvas.restore();
    }

    // 5. Twin Warm Amber Steam Wisps + gentle living float
    void drawSteam(Path path, double start, double end, double phaseOffset) {
      final st = _seg(start, end, Curves.easeOutCubic);
      if (st <= 0.001) return;
      final idleWave = introT >= 0.78
          ? math.sin((ambientT * math.pi) + phaseOffset)
          : 0.0;
      final dy = (10.0 * (1.0 - st)) - (idleWave * 1.8);
      final alpha = (st * (0.91 + idleWave * 0.09)).clamp(0.0, 1.0);

      canvas.save();
      canvas.translate(0, dy);
      canvas.saveLayer(
        const Rect.fromLTWH(80, -4, 38, 36),
        Paint()..color = Color.fromRGBO(255, 255, 255, alpha),
      );
      canvas.drawPath(path, Paint()..shader = steamShader);
      canvas.restore();
      canvas.restore();
    }

    drawSteam(_buildSteam1Path(), 0.56, 0.74, 0.0);
    drawSteam(_buildSteam2Path(), 0.60, 0.78, 0.8);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SignatureClochePainter oldDelegate) {
    return oldDelegate.palette != palette ||
        oldDelegate.introT != introT ||
        oldDelegate.ambientT != ambientT;
  }
}

/// Renders the custom `"Dawatos"` wordmark with notched `'D'`, staggered letter
/// ascent, and the `'o'` ring containing the animated 4-point amber sparkle.
class _SignatureWordmark extends StatelessWidget {
  const _SignatureWordmark({
    required this.fontSize,
    required this.palette,
    required this.introT,
    required this.ambientT,
  });

  final double fontSize;
  final _MobileSplashPalette palette;
  final double introT;
  final double ambientT;

  double _charT(int index) {
    final start = 0.54 + (index * 0.025);
    final end = (start + 0.17).clamp(0.0, 1.0);
    if (introT <= start) return 0.0;
    if (introT >= end) return 1.0;
    return Curves.easeOutCubic.transform(
      ((introT - start) / (end - start)).clamp(0.0, 1.0),
    );
  }

  Widget _staggerChar(int index, Widget child) {
    final t = _charT(index);
    return Opacity(
      opacity: t,
      child: Transform.translate(
        offset: Offset(0, 18.0 * (1.0 - t)),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final letterStyle = TextStyle(
      fontFamily: AppTextStyles.uiFontFamily,
      fontFamilyFallback: AppTextStyles.uiFallback,
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
      height: 1.0,
      letterSpacing: -0.5,
      color: palette.titleInk,
    );

    // Sparkle inside 'o' animation (0.72 -> 0.94) + subtle living shimmer
    final sparkleNorm = introT <= 0.72
        ? 0.0
        : introT >= 0.94
        ? 1.0
        : Curves.easeOutBack.transform(
            ((introT - 0.72) / 0.22).clamp(0.0, 1.0),
          );
    final shimmerWave = introT >= 0.94 ? math.sin(ambientT * math.pi) : 0.0;
    final sparkleScale = sparkleNorm * (1.0 + shimmerWave * 0.10);
    final sparkleAngle = (-math.pi * (1.0 - sparkleNorm)) + (shimmerWave * 0.18);

    final dHeight = fontSize * 0.82;
    final dWidth = dHeight * (46.0 / 54.0);
    final oSize = fontSize * 0.68;

    return Semantics(
      label: DawatosMobileSplashScreen.brandTitle,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _staggerChar(
              0,
              Padding(
                padding: const EdgeInsets.only(right: 1),
                child: CustomPaint(
                  size: Size(dWidth, dHeight),
                  painter: _NotchedDCapPainter(color: palette.titleInk),
                ),
              ),
            ),
            _staggerChar(1, Text('a', style: letterStyle)),
            _staggerChar(2, Text('w', style: letterStyle)),
            _staggerChar(3, Text('a', style: letterStyle)),
            _staggerChar(4, Text('t', style: letterStyle)),
            _staggerChar(
              5,
              Padding(
                padding: EdgeInsets.only(
                  left: 1.5,
                  right: 1.5,
                  top: fontSize * 0.06,
                ),
                child: SizedBox(
                  width: oSize,
                  height: oSize,
                  child: CustomPaint(
                    painter: _SparkleOPainter(
                      ringColor: palette.titleInk,
                      sparkleColor: palette.amber,
                      sparkleScale: sparkleScale,
                      sparkleAngle: sparkleAngle,
                      sparkleOpacity: sparkleNorm.clamp(0.0, 1.0),
                    ),
                  ),
                ),
              ),
            ),
            _staggerChar(6, Text('s', style: letterStyle)),
          ],
        ),
      ),
    );
  }
}

class _NotchedDCapPainter extends CustomPainter {
  const _NotchedDCapPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 46.0;
    final sy = size.height / 54.0;
    canvas.save();
    canvas.scale(sx, sy);

    final path = Path()
      ..moveTo(6, 48)
      ..lineTo(6, 22)
      ..cubicTo(6, 11, 14, 4, 24, 4)
      ..cubicTo(36, 4, 44, 13, 44, 26)
      ..cubicTo(44, 40, 35, 49, 23, 49)
      ..lineTo(15, 49)
      ..cubicTo(15, 44, 18, 40, 23, 40)
      ..cubicTo(30, 40, 35, 34, 35, 26)
      ..cubicTo(35, 18, 30, 13, 23, 13)
      ..cubicTo(18, 13, 15, 17, 15, 23)
      ..lineTo(15, 40)
      ..cubicTo(15, 45, 11, 49, 6, 48)
      ..close();

    canvas.drawPath(path, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _NotchedDCapPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _SparkleOPainter extends CustomPainter {
  const _SparkleOPainter({
    required this.ringColor,
    required this.sparkleColor,
    required this.sparkleScale,
    required this.sparkleAngle,
    required this.sparkleOpacity,
  });

  final Color ringColor;
  final Color sparkleColor;
  final double sparkleScale;
  final double sparkleAngle;
  final double sparkleOpacity;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 46.0;
    final sy = size.height / 46.0;
    canvas.save();
    canvas.scale(sx, sy);

    canvas.drawCircle(
      const Offset(23, 23),
      17.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8.5
        ..color = ringColor,
    );

    if (sparkleOpacity > 0.01 && sparkleScale > 0.01) {
      canvas.save();
      canvas.translate(23, 23);
      canvas.rotate(sparkleAngle);
      canvas.scale(sparkleScale);
      canvas.translate(-23, -23);

      final sparklePath = Path()
        ..moveTo(23, 11.5)
        ..cubicTo(24.2, 18.2, 27.8, 21.8, 34.5, 23)
        ..cubicTo(27.8, 24.2, 24.2, 27.8, 23, 34.5)
        ..cubicTo(21.8, 27.8, 18.2, 24.2, 11.5, 23)
        ..cubicTo(18.2, 21.8, 21.8, 18.2, 23, 11.5)
        ..close();

      canvas.drawPath(
        sparklePath,
        Paint()..color = sparkleColor.withValues(alpha: sparkleOpacity),
      );
      canvas.restore();
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SparkleOPainter oldDelegate) {
    return oldDelegate.ringColor != ringColor ||
        oldDelegate.sparkleColor != sparkleColor ||
        oldDelegate.sparkleScale != sparkleScale ||
        oldDelegate.sparkleAngle != sparkleAngle ||
        oldDelegate.sparkleOpacity != sparkleOpacity;
  }
}

class _FourPointSparklePainter extends CustomPainter {
  const _FourPointSparklePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 24.0;
    final sy = size.height / 24.0;
    canvas.save();
    canvas.scale(sx, sy);

    final star = Path()
      ..moveTo(12, 1)
      ..cubicTo(13.3, 8, 16, 10.7, 23, 12)
      ..cubicTo(16, 13.3, 13.3, 16, 12, 23)
      ..cubicTo(10.7, 16, 8, 13.3, 1, 12)
      ..cubicTo(8, 10.7, 10.7, 8, 12, 1)
      ..close();

    canvas.drawPath(star, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FourPointSparklePainter oldDelegate) =>
      oldDelegate.color != color;
}

class _TaglineLockup extends StatelessWidget {
  const _TaglineLockup({
    required this.tagline,
    required this.fontSize,
    required this.palette,
    required this.lineProgress,
    required this.textProgress,
  });

  final String tagline;
  final double fontSize;
  final _MobileSplashPalette palette;
  final double lineProgress;
  final double textProgress;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Align(
              alignment: Alignment.centerRight,
              child: Transform.scale(
                scaleX: lineProgress,
                alignment: Alignment.centerRight,
                child: Container(
                  height: 1.5,
                  constraints: const BoxConstraints(minWidth: 14, maxWidth: 48),
                  decoration: BoxDecoration(
                    color: palette.hairlineRule,
                    borderRadius: AppRadius.pillBorder,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            flex: 9,
            child: Opacity(
              opacity: textProgress,
              child: Text(
                tagline,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTextStyles.uiFontFamily,
                  fontFamilyFallback: AppTextStyles.uiFallback,
                  fontSize: fontSize,
                  fontWeight: FontWeight.w500,
                  letterSpacing: lerpDouble(0.2, 1.4, textProgress) ?? 1.4,
                  height: 1.35,
                  color: palette.taglineInk,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Transform.scale(
                scaleX: lineProgress,
                alignment: Alignment.centerLeft,
                child: Container(
                  height: 1.5,
                  constraints: const BoxConstraints(minWidth: 14, maxWidth: 48),
                  decoration: BoxDecoration(
                    color: palette.hairlineRule,
                    borderRadius: AppRadius.pillBorder,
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

class _SplashLoadingFooter extends StatelessWidget {
  const _SplashLoadingFooter({
    required this.loaderAnimation,
    required this.statusLabel,
    required this.palette,
  });

  final Animation<double> loaderAnimation;
  final String statusLabel;
  final _MobileSplashPalette palette;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 136,
          height: 4,
          child: ClipRRect(
            borderRadius: AppRadius.pillBorder,
            child: DecoratedBox(
              decoration: BoxDecoration(color: palette.trackBg),
              child: AnimatedBuilder(
                animation: loaderAnimation,
                builder: (context, _) {
                  final eased =
                      0.5 - 0.5 * math.cos(loaderAnimation.value * 2 * math.pi);
                  final leftFraction = -0.18 + (eased * 0.72);
                  return LayoutBuilder(
                    builder: (context, box) {
                      final barWidth = box.maxWidth * 0.46;
                      final dx = leftFraction * box.maxWidth;
                      return Stack(
                        children: [
                          Positioned(
                            left: dx,
                            top: 0,
                            bottom: 0,
                            width: barWidth,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: AppRadius.pillBorder,
                                gradient: LinearGradient(
                                  colors: [
                                    palette.navy,
                                    palette.indigoLight,
                                    palette.amber,
                                    palette.amberLight,
                                  ],
                                  stops: const [0.0, 0.45, 0.80, 1.0],
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          statusLabel,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: AppTextStyles.uiFontFamily,
            fontFamilyFallback: AppTextStyles.uiFallback,
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.3,
            color: palette.mutedInk,
          ),
        ),
      ],
    );
  }
}

class _SplashErrorState extends StatelessWidget {
  const _SplashErrorState({
    required this.message,
    required this.palette,
    this.onRetry,
  });

  final String message;
  final _MobileSplashPalette palette;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppTextStyles.caption.copyWith(
              color: palette.isDark
                  ? const Color(0xFFFF6961)
                  : DawatosSplashColors.brandDanger,
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            FilledButton(
              onPressed: onRetry,
              style: FilledButton.styleFrom(
                backgroundColor: palette.amber,
                foregroundColor: Colors.white,
                minimumSize: const Size(120, 44),
              ),
              child: const Text('Retry'),
            ),
          ],
        ],
      ),
    );
  }
}
