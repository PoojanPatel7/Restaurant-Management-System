import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/pg_motion.dart';
import 'dawatos_emblem.dart';
import 'dawatos_wordmark_metrics.dart';

const String kDawatosWordmarkAsset = 'assets/branding/wordmark.png';
const String kDawatosAppIconAsset = 'assets/branding/app_icon.png';
const String kDawatosMarkAsset = 'assets/branding/mark.png';
const String kDawatosTagline = 'Smart Restaurant. Seamless Orders.';

/// The real "Dawatos" word-mark (extracted from the brand master) split into
/// its seven letters so each can rise in with a stagger, plus the amber
/// sparkle that lives inside the "o".
class DawatosWordmark extends StatelessWidget {
  const DawatosWordmark({
    super.key,
    required this.height,
    this.time,
    this.inverted = false,
    this.startAt = 1.5,
    this.stagger = 0.07,
    this.sparkleAt = 2.05,
    this.idle = true,
  });

  final double height;
  final Animation<double>? time;
  final bool inverted;
  final double startAt;
  final double stagger;
  final double sparkleAt;
  final bool idle;

  double get width => height * kDawatosWordmarkAspect;

  @override
  Widget build(BuildContext context) {
    final double w = width;
    final double h = height;
    final Color ink = inverted ? Colors.white : DawatosColors.navy;
    final int letters = kDawatosLetterBounds.length - 1;

    return SizedBox(
      width: w,
      height: h,
      child: RepaintBoundary(
        child: DawatosClock(
          time: time,
          idle: idle,
          builder: (context, t) {
            final children = <Widget>[];
            double x = 0;
            for (var i = 0; i < letters; i++) {
              final double b0 = kDawatosLetterBounds[i];
              final double b1 = kDawatosLetterBounds[i + 1];
              final double sliceW = w * (b1 - b0);
              final double p = dawatosSeg(
                t,
                startAt + i * stagger,
                0.5,
                kDawatosEaseOut,
              );
              children.add(
                Positioned(
                  left: x,
                  top: 0,
                  width: sliceW,
                  height: h,
                  child: Opacity(
                    opacity: p,
                    child: Transform.translate(
                      offset: Offset(0, h * 0.30 * (1 - p)),
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.centerLeft,
                          minWidth: w,
                          maxWidth: w,
                          minHeight: h,
                          maxHeight: h,
                          child: Transform.translate(
                            offset: Offset(-b0 * w, 0),
                            child: Image.asset(
                              kDawatosWordmarkAsset,
                              width: w,
                              height: h,
                              fit: BoxFit.fill,
                              color: ink,
                              colorBlendMode: BlendMode.srcIn,
                              filterQuality: FilterQuality.high,
                              gaplessPlayback: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
              x += sliceW;
            }

            // Amber sparkle inside the "o".
            final double pop = dawatosSeg(t, sparkleAt, 0.65, kDawatosPop);
            if (pop > 0) {
              double scale = pop;
              double rot = -math.pi * (1 - pop);
              if (t > sparkleAt + 0.75) {
                final double u = ((t - (sparkleAt + 0.75)) % 2.5) / 2.5;
                final double wave = (1 - math.cos(u * 2 * math.pi)) / 2;
                scale = 1 + 0.14 * wave;
                rot = (12 * math.pi / 180) * wave;
              }
              final double sz = h * 0.31;
              children.add(
                Positioned(
                  left: kDawatosSparkleX * w - sz / 2,
                  top: kDawatosSparkleY * h - sz / 2,
                  width: sz,
                  height: sz,
                  child: Opacity(
                    opacity: pop.clamp(0.0, 1.0),
                    child: Transform.rotate(
                      angle: rot,
                      child: Transform.scale(
                        scale: scale,
                        child: const CustomPaint(painter: DawatosSparklePainter()),
                      ),
                    ),
                  ),
                ),
              );
            }
            return Stack(clipBehavior: Clip.none, children: children);
          },
        ),
      ),
    );
  }
}

/// Four-point amber sparkle.
class DawatosSparklePainter extends CustomPainter {
  const DawatosSparklePainter({this.color = DawatosColors.amber});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.shortestSide / 24;
    final Path p = Path()
      ..moveTo(12, 1)
      ..cubicTo(13.3, 8, 16, 10.7, 23, 12)
      ..cubicTo(16, 13.3, 13.3, 16, 12, 23)
      ..cubicTo(10.7, 16, 8, 13.3, 1, 12)
      ..cubicTo(8, 10.7, 10.7, 8, 12, 1)
      ..close();
    canvas.save();
    canvas.scale(s);
    canvas.drawPath(p, Paint()..color = color..isAntiAlias = true);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant DawatosSparklePainter old) => old.color != color;
}

/// `── Smart Restaurant. Seamless Orders. ──` tagline row.
class DawatosTagline extends StatelessWidget {
  const DawatosTagline({
    super.key,
    this.fontSize = 15,
    this.time,
    this.startAt = 2.2,
    this.inverted = false,
    this.maxWidth = 560,
  });

  final double fontSize;
  final Animation<double>? time;
  final double startAt;
  final bool inverted;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final Color line = inverted
        ? Colors.white.withValues(alpha: 0.35)
        : DawatosColors.slate;
    final Color text = inverted
        ? Colors.white.withValues(alpha: 0.86)
        : DawatosColors.tagline;

    return DawatosClock(
      time: time,
      idle: false,
      builder: (context, t) {
        final double lineP = dawatosSeg(t, startAt, 0.6, kDawatosEaseOut);
        final double textP = dawatosSeg(t, startAt, 0.65, Curves.easeOut);
        final double ruleWidth = (fontSize * 3.2).clamp(24.0, 56.0);
        return ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Transform.scale(
                  alignment: Alignment.centerRight,
                  scaleX: lineP,
                  child: Container(
                    width: ruleWidth,
                    height: 1.5,
                    decoration: BoxDecoration(
                      color: line,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                SizedBox(width: fontSize * 0.85),
                Opacity(
                  opacity: textP,
                  child: Text(
                    kDawatosTagline,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: fontSize,
                      fontWeight: FontWeight.w500,
                      color: text,
                      letterSpacing: fontSize * (0.03 + 0.08 * textP),
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
                SizedBox(width: fontSize * 0.85),
                Transform.scale(
                  alignment: Alignment.centerLeft,
                  scaleX: lineP,
                  child: Container(
                    width: ruleWidth,
                    height: 1.5,
                    decoration: BoxDecoration(
                      color: line,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Owns one shared clock so an emblem + word-mark + tagline assemble in sync
/// (plays the intro timeline once on mount, then keeps the idle micro-motion
/// going). Falls back to a fully-assembled logo for reduced motion / tests.
class DawatosTimeline extends StatefulWidget {
  const DawatosTimeline({super.key, required this.builder, this.play = true});

  final bool play;
  final Widget Function(BuildContext context, Animation<double> time) builder;

  @override
  State<DawatosTimeline> createState() => _DawatosTimelineState();
}

class _DawatosTimelineState extends State<DawatosTimeline>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;
  static const Animation<double> _settled =
      AlwaysStoppedAnimation<double>(kDawatosSettledTime);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool animate = widget.play && PgMotion.shouldAnimateAmbient(context);
    if (animate && _ctrl == null) {
      _ctrl = AnimationController(
        vsync: this,
        lowerBound: 0,
        upperBound: 3600,
        duration: const Duration(seconds: 3600),
      )..forward();
    } else if (!animate && _ctrl != null) {
      _ctrl!.dispose();
      _ctrl = null;
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _ctrl ?? _settled);
}

/// Emblem + word-mark lock-up for in-app headers.
class DawatosLockup extends StatelessWidget {
  const DawatosLockup({
    super.key,
    this.height = 56,
    this.inverted = false,
    this.stacked = false,
    this.play = true,
  });

  /// Height of the emblem.
  final double height;
  final bool inverted;
  final bool stacked;
  final bool play;

  @override
  Widget build(BuildContext context) {
    final double emblemW = height * DawatosEmblem.aspect;
    final double wmH = height * 0.58;
    return DawatosTimeline(
      play: play,
      builder: (context, time) {
        final emblem = DawatosEmblem(width: emblemW, inverted: inverted, time: time);
        final word = DawatosWordmark(
          height: wmH,
          inverted: inverted,
          time: time,
        );
        if (stacked) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [emblem, SizedBox(height: height * 0.2), word],
          );
        }
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [emblem, SizedBox(width: height * 0.18), word],
        );
      },
    );
  }
}

/// The rounded-square Dawatos app icon as a widget (works on light and dark
/// surfaces because the tile itself is light).
class DawatosAppIcon extends StatelessWidget {
  const DawatosAppIcon({super.key, this.size = 56, this.shadow = true});

  final double size;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.255),
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: DawatosColors.navy.withValues(alpha: 0.22),
                  blurRadius: size * 0.34,
                  offset: Offset(0, size * 0.12),
                ),
              ]
            : null,
      ),
      child: Image.asset(
        kDawatosAppIconAsset,
        width: size,
        height: size,
        filterQuality: FilterQuality.high,
        gaplessPlayback: true,
      ),
    );
  }
}
