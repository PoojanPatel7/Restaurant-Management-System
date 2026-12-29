import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/pg_motion.dart';
import 'dawatos_emblem.dart';
import 'dawatos_wordmark.dart';

/// Total running time of intro animation "01 · Signature Cloche Reveal".
const double kDawatosIntroSeconds = 3.7;

/// White-theme landing intro (phone + desktop): an amber ring pulses and a
/// star pops, the cloche outline draws itself and fills, the fork and speed
/// lines glide in, steam rises, "Dawatos" assembles letter by letter, the
/// sparkle lands inside the "o" and the tagline expands.
class DawatosIntro extends StatefulWidget {
  const DawatosIntro({super.key, this.onFinished, this.onSkip});

  final VoidCallback? onFinished;
  final VoidCallback? onSkip;

  @override
  State<DawatosIntro> createState() => _DawatosIntroState();
}

class _DawatosIntroState extends State<DawatosIntro>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _clock = AnimationController(
      vsync: this,
      lowerBound: 0,
      upperBound: kDawatosIntroSeconds,
      duration: Duration(milliseconds: (kDawatosIntroSeconds * 1000).round()),
    )..addStatusListener((s) {
        if (s == AnimationStatus.completed) widget.onFinished?.call();
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Warm the brand bitmaps so the very first frame is already crisp.
    unawaited(
      Future.wait([
        precacheImage(const AssetImage(kDawatosWordmarkAsset), context),
        precacheImage(const AssetImage(kDawatosAppIconAsset), context),
      ]).catchError((Object _) => <void>[]).whenComplete(() {
        if (mounted) _clock.forward();
      }),
    );
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.white,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onSkip,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.08),
              radius: 0.95,
              colors: [Colors.white, DawatosColors.alabaster],
            ),
          ),
          child: LayoutBuilder(
            builder: (context, c) => _buildStage(context, c.biggest),
          ),
        ),
      ),
    );
  }

  Widget _buildStage(BuildContext context, Size size) {
    final bool narrow = size.width < 640 || size.height > size.width * 1.1;
    final double w = size.width;

    late final double emblemW;
    late final double wordH;
    late final double tagSize;
    late final double gap;
    if (narrow) {
      emblemW = math.min(w * 0.46, 190.0);
      final double wordW = math.min(w * 0.76, 360.0);
      wordH = wordW / 5.79375;
      tagSize = (w * 0.034).clamp(11.0, 15.0);
      gap = emblemW * 0.16;
    } else {
      final double k = (w / 1100).clamp(0.85, 1.6);
      emblemW = 150 * k;
      wordH = 74 * k;
      tagSize = 16 * k;
      gap = 22 * k;
    }
    final double emblemH = emblemW / DawatosEmblem.aspect;
    final Widget emblem = DawatosEmblem(width: emblemW, time: _clock);
    final Widget word = DawatosWordmark(height: wordH, time: _clock);
    final double wordW = wordH * 5.79375;

    final Widget lockup = narrow
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [emblem, SizedBox(height: gap), word],
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [emblem, SizedBox(width: gap), word],
          );
    final double lockupW = narrow ? math.max(emblemW, wordW) : emblemW + gap + wordW;

    final double burstRadius = emblemH * 0.62;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Ring pulse + star pop (centred behind the lock-up).
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _clock,
              builder: (context, _) => CustomPaint(
                painter: _IntroBurstPainter(
                  t: _clock.value,
                  baseRadius: burstRadius,
                  centerShift: Offset(0, -tagSize * 1.1),
                ),
              ),
            ),
          ),
        ),
        Center(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                lockup,
                SizedBox(height: tagSize * 1.5),
                SizedBox(
                  width: math.min(lockupW, w - 32),
                  child: Center(
                    child: DawatosTagline(
                      fontSize: tagSize,
                      time: _clock,
                      maxWidth: math.min(lockupW, w - 32),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        // Slim progress line + hint at the bottom.
        Positioned(
          left: 0,
          right: 0,
          bottom: math.max(28.0, MediaQuery.paddingOf(context).bottom + 18),
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _clock,
              builder: (context, _) {
                final double p =
                    (_clock.value / kDawatosIntroSeconds).clamp(0.0, 1.0);
                final double fade = dawatosSeg(_clock.value, 0.9, 0.5);
                return Opacity(
                  opacity: fade,
                  child: Center(
                    child: Container(
                      width: 120,
                      height: 3,
                      decoration: BoxDecoration(
                        color: DawatosColors.slate.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: p,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [
                                DawatosColors.amber,
                                DawatosColors.amberLight,
                              ],
                            ),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _IntroBurstPainter extends CustomPainter {
  _IntroBurstPainter({
    required this.t,
    required this.baseRadius,
    required this.centerShift,
  });

  final double t;
  final double baseRadius;
  final Offset centerShift;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = size.center(Offset.zero) + centerShift;

    // Amber ring: scale 0.2 → 3.4, opacity 0 → .85 → 0.
    final double rp = dawatosSeg(t, 0.05, 1.15, kDawatosEaseOut);
    if (rp > 0 && rp < 1) {
      final double scale = 0.2 + (3.4 - 0.2) * rp;
      final double opacity = rp < 0.35 ? (rp / 0.35) * 0.85 : 0.85 * (1 - (rp - 0.35) / 0.65);
      canvas.drawCircle(
        c,
        baseRadius * scale,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = DawatosColors.amber.withValues(alpha: opacity.clamp(0.0, 1.0)),
      );
    }

    // Star pop: 0 → 1.25 → 0 while spinning −90° → 90°.
    final double sp = dawatosSeg(t, 0.0, 0.9);
    if (sp > 0 && sp < 1) {
      final double eased = sp < 0.45
          ? kDawatosPop.transform(sp / 0.45) * 1.25
          : 1.25 * (1 - Curves.easeInOut.transform((sp - 0.45) / 0.55));
      final double angle = (-90 + 180 * sp) * math.pi / 180;
      final double size0 = baseRadius * 0.58;
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(angle);
      canvas.scale(math.max(0.0, eased));
      canvas.translate(-size0 / 2, -size0 / 2);
      const DawatosSparklePainter().paint(canvas, Size(size0, size0));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _IntroBurstPainter old) => old.t != t;
}

/// Wraps the app and overlays [DawatosIntro] once per cold start, then fades
/// it away to reveal the live app underneath. Descendants may call
/// [DawatosIntroGate.replay] to replay the white-theme intro animation on demand.
class DawatosIntroGate extends StatefulWidget {
  const DawatosIntroGate({super.key, required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  /// Replays the white-theme landing intro if a [DawatosIntroGate] ancestor
  /// is mounted.
  static void replay(BuildContext context) {
    context
        .findAncestorStateOfType<_DawatosIntroGateState>()
        ?._replay();
  }

  @override
  State<DawatosIntroGate> createState() => _DawatosIntroGateState();
}

class _DawatosIntroGateState extends State<DawatosIntroGate>
    with SingleTickerProviderStateMixin {
  late final AnimationController _exit;
  bool _visible = true;
  bool _exiting = false;
  bool _decided = false;
  int _playCount = 0;

  @override
  void initState() {
    super.initState();
    _exit = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    )..addStatusListener((s) {
        if (s == AnimationStatus.completed && mounted) {
          setState(() => _visible = false);
        }
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_decided) return;
    _decided = true;
    if (!widget.enabled ||
        PgMotion.isTestEnvironment ||
        PgMotion.reduced(context)) {
      _visible = false;
    }
  }

  @override
  void dispose() {
    _exit.dispose();
    super.dispose();
  }

  void _replay() {
    if (!mounted) return;
    _exit.stop();
    _exit.value = 0;
    setState(() {
      _playCount++;
      _exiting = false;
      _visible = true;
    });
  }

  void _finish() {
    if (_exiting || !mounted) return;
    _exiting = true;
    _exit.forward();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return widget.child;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _exit,
            builder: (context, child) {
              final double p = Curves.easeInCubic.transform(_exit.value);
              return IgnorePointer(
                ignoring: _exiting && p > 0.6,
                child: Opacity(
                  opacity: 1 - p,
                  child: Transform.scale(scale: 1 + 0.06 * p, child: child),
                ),
              );
            },
            child: Material(
              color: Colors.white,
              child: DawatosIntro(
                key: ValueKey<int>(_playCount),
                onFinished: _finish,
                onSkip: _finish,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
