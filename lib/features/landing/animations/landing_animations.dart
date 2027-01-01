import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../../core/theme/pg_motion.dart';
import '../theme/landing_theme.dart';

/// Returns `true` when the landing page should render a calm, still layout
/// (accessibility reduced motion or explicit static override).
bool landingShouldBeStill(BuildContext context, {bool forceStill = false}) {
  return forceStill || MediaQuery.disableAnimationsOf(context);
}

/// Hero entrance stagger using `flutter_animate`:
/// fades in and rises `24px`, `100ms` stagger per index, `700ms`,
/// `Curves.easeOutCubic`. Renders statically when animations are disabled.
class LandingHeroStagger extends StatelessWidget {
  const LandingHeroStagger({
    super.key,
    required this.index,
    required this.child,
    this.forceStill = false,
  });

  final int index;
  final Widget child;
  final bool forceStill;

  @override
  Widget build(BuildContext context) {
    final still = landingShouldBeStill(context, forceStill: forceStill);
    if (still || PgMotion.isTestEnvironment) {
      return child;
    }
    return RepaintBoundary(
      child: child
          .animate(delay: Duration(milliseconds: index * 100))
          .fadeIn(
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
          )
          .moveY(
            begin: 24.0,
            end: 0.0,
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
          ),
    );
  }
}

/// First-view reveal wrapper using `visibility_detector` + `flutter_animate`:
/// scales `0.96 -> 1.0` and fades in once on first view with
/// `Curves.easeOutCubic`. Shows a still widget immediately when animations are
/// disabled.
class LandingRevealOnView extends StatefulWidget {
  const LandingRevealOnView({
    super.key,
    required this.id,
    required this.child,
    this.delay = Duration.zero,
    this.forceStill = false,
  });

  final String id;
  final Widget child;
  final Duration delay;
  final bool forceStill;

  @override
  State<LandingRevealOnView> createState() => _LandingRevealOnViewState();
}

class _LandingRevealOnViewState extends State<LandingRevealOnView> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    final still = landingShouldBeStill(context, forceStill: widget.forceStill);
    if (still || PgMotion.isTestEnvironment) {
      return RepaintBoundary(child: widget.child);
    }

    return VisibilityDetector(
      key: ValueKey<String>('landing_reveal_${widget.id}'),
      onVisibilityChanged: (info) {
        if (!_revealed && info.visibleFraction > 0.12 && mounted) {
          setState(() => _revealed = true);
        }
      },
      child: RepaintBoundary(
        child: widget.child
            .animate(target: _revealed ? 1.0 : 0.0, delay: widget.delay)
            .fadeIn(
              duration: const Duration(milliseconds: 620),
              curve: Curves.easeOutCubic,
            )
            .scale(
              begin: const Offset(0.96, 0.96),
              end: const Offset(1.0, 1.0),
              duration: const Duration(milliseconds: 620),
              curve: Curves.easeOutCubic,
            ),
      ),
    );
  }
}

/// Borderless Apple-style landing tile (`radius: 28`, `#F5F5F7` or `#04291D`)
/// wrapped in a `RepaintBoundary` that scales smoothly to `1.02` with a soft
/// ambient shadow on PC hover (`Curves.easeOutCubic`).
class LandingHoverTile extends StatefulWidget {
  const LandingHoverTile({
    super.key,
    required this.child,
    this.backgroundColor = LandingColors.tile,
    this.padding = const EdgeInsets.all(32),
    this.borderRadius = LandingMetrics.tileRadius,
    this.onTap,
    this.forceStill = false,
  });

  final Widget child;
  final Color backgroundColor;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final VoidCallback? onTap;
  final bool forceStill;

  @override
  State<LandingHoverTile> createState() => _LandingHoverTileState();
}

class _LandingHoverTileState extends State<LandingHoverTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final still = landingShouldBeStill(context, forceStill: widget.forceStill);
    final isDarkSurface = widget.backgroundColor == LandingColors.darkTile;
    final dur = still ? Duration.zero : const Duration(milliseconds: 240);

    Widget surface = AnimatedScale(
      scale: (_hovered && !still) ? 1.02 : 1.0,
      duration: dur,
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
        duration: dur,
        curve: Curves.easeOutCubic,
        padding: widget.padding,
        decoration: BoxDecoration(
          color: widget.backgroundColor,
          borderRadius: BorderRadius.circular(widget.borderRadius),
          // Strictly zero borders on tiles per design spec; soft ambient shadow on PC hover.
          boxShadow: _hovered && !still
              ? [
                  BoxShadow(
                    color: isDarkSurface
                        ? const Color(0x2804291D)
                        : const Color(0x1604291D),
                    blurRadius: 34,
                    spreadRadius: -4,
                    offset: const Offset(0, 18),
                  ),
                ]
              : const <BoxShadow>[],
        ),
        child: widget.child,
      ),
    );

    if (widget.onTap != null) {
      surface = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: surface,
      );
    }

    return RepaintBoundary(
      child: MouseRegion(
        cursor: widget.onTap != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: (_) {
          if (!_hovered) setState(() => _hovered = true);
        },
        onExit: (_) {
          if (_hovered) setState(() => _hovered = false);
        },
        child: surface,
      ),
    );
  }
}

/// Orange dot (`#8F5600`) gliding smoothly across `Order > Cook > Bill`,
/// looping every 6 seconds with `Curves.easeOutCubic`. Renders a calm still
/// state when animations are disabled.
class FlowOrangeDotIndicator extends StatefulWidget {
  const FlowOrangeDotIndicator({
    super.key,
    this.forceStill = false,
    this.activeStepOverride,
  });

  final bool forceStill;

  /// Optional external step index (`0..2`) to pin the dot deterministically.
  final int? activeStepOverride;

  @override
  State<FlowOrangeDotIndicator> createState() => _FlowOrangeDotIndicatorState();
}

class _FlowOrangeDotIndicatorState extends State<FlowOrangeDotIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _running = false;

  static const _steps = <String>['Order', 'Cook', 'Bill'];

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant FlowOrangeDotIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  void _syncAnimation() {
    final shouldRun =
        widget.activeStepOverride == null &&
        !landingShouldBeStill(context, forceStill: widget.forceStill) &&
        !PgMotion.isTestEnvironment;
    if (shouldRun && !_running) {
      _running = true;
      _ctrl.repeat();
    } else if (!shouldRun && _running) {
      _running = false;
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  double _dotTrackProgress(double rawT) {
    if (widget.activeStepOverride != null) {
      return (widget.activeStepOverride!.clamp(0, 2)) / 2.0;
    }
    // 6-second cycle: dwell on Order (0..0.24), glide to Cook (0.24..0.38),
    // dwell on Cook (0.38..0.60), glide to Bill (0.60..0.74), dwell on Bill
    // (0.74..0.92), smooth return to Order (0.92..1.0).
    if (rawT < 0.24) return 0.0;
    if (rawT < 0.38) {
      return Curves.easeOutCubic.transform((rawT - 0.24) / 0.14) * 0.5;
    }
    if (rawT < 0.60) return 0.5;
    if (rawT < 0.74) {
      return 0.5 + Curves.easeOutCubic.transform((rawT - 0.60) / 0.14) * 0.5;
    }
    if (rawT < 0.92) return 1.0;
    return 1.0 - Curves.easeOutCubic.transform((rawT - 0.92) / 0.08);
  }

  @override
  Widget build(BuildContext context) {
    final still =
        landingShouldBeStill(context, forceStill: widget.forceStill) ||
        PgMotion.isTestEnvironment;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final progress = still && widget.activeStepOverride == null
              ? 0.0
              : _dotTrackProgress(_ctrl.value);
          final activeIdx = (progress * 2.0).round().clamp(0, 2);

          return Container(
            key: const Key('landing_flow_indicator'),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: LandingColors.tile,
              borderRadius: BorderRadius.circular(LandingMetrics.pillRadius),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < _steps.length; i++) ...[
                      if (i > 0)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Icon(
                            LucideIcons.chevronRight,
                            size: 14,
                            color: LandingColors.secondary.withValues(
                              alpha: 0.6,
                            ),
                          ),
                        ),
                      Text(
                        _steps[i],
                        style: LandingTypography.body(
                          size: 13.5,
                          weight: activeIdx == i
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: activeIdx == i
                              ? LandingColors.orange
                              : LandingColors.secondary,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: 164,
                  height: 10,
                  child: CustomPaint(
                    painter: _OrangeDotTrackPainter(progress: progress),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _OrangeDotTrackPainter extends CustomPainter {
  const _OrangeDotTrackPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height * 0.5;
    final startX = 6.0;
    final endX = size.width - 6.0;

    // Subtle track rail
    canvas.drawLine(
      Offset(startX, cy),
      Offset(endX, cy),
      Paint()
        ..color = LandingColors.text.withValues(alpha: 0.10)
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );

    // 3 quiet station stops
    for (final stop in const [0.0, 0.5, 1.0]) {
      final sx = startX + (endX - startX) * stop;
      canvas.drawCircle(
        Offset(sx, cy),
        2.5,
        Paint()..color = LandingColors.text.withValues(alpha: 0.16),
      );
    }

    // Active orange dot (#8F5600) with subtle warm halo
    final dotX = startX + (endX - startX) * progress.clamp(0.0, 1.0);
    canvas.drawCircle(
      Offset(dotX, cy),
      7.0,
      Paint()..color = LandingColors.orange.withValues(alpha: 0.18),
    );
    canvas.drawCircle(
      Offset(dotX, cy),
      4.2,
      Paint()..color = LandingColors.orange,
    );
  }

  @override
  bool shouldRepaint(covariant _OrangeDotTrackPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// Interactive QR card visual with a smooth sweeping scan beam (`Curves.easeOutCubic`).
class AnimatedQrScanCard extends StatefulWidget {
  const AnimatedQrScanCard({
    super.key,
    this.tableLabel = 'Table 04',
    this.forceStill = false,
    this.progressOverride,
  });

  final String tableLabel;
  final bool forceStill;
  final double? progressOverride;

  @override
  State<AnimatedQrScanCard> createState() => _AnimatedQrScanCardState();
}

class _AnimatedQrScanCardState extends State<AnimatedQrScanCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant AnimatedQrScanCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final shouldRun =
        widget.progressOverride == null &&
        !landingShouldBeStill(context, forceStill: widget.forceStill) &&
        !PgMotion.isTestEnvironment;
    if (shouldRun && !_running) {
      _running = true;
      _ctrl.repeat(reverse: true);
    } else if (!shouldRun && _running) {
      _running = false;
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still =
        widget.progressOverride == null &&
        (landingShouldBeStill(context, forceStill: widget.forceStill) ||
            PgMotion.isTestEnvironment);

    return RepaintBoundary(
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: LandingColors.white,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: LandingColors.greenSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      widget.tableLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LandingTypography.body(
                        size: 12,
                        weight: FontWeight.w600,
                        color: LandingColors.green,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Scan to order',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: LandingTypography.body(
                      size: 12,
                      weight: FontWeight.w500,
                      color: LandingColors.secondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: 132,
              height: 132,
              child: AnimatedBuilder(
                animation: _ctrl,
                builder: (context, _) {
                  final raw =
                      widget.progressOverride ?? (still ? 0.52 : _ctrl.value);
                  final sweep = Curves.easeOutCubic.transform(
                    raw.clamp(0.0, 1.0),
                  );
                  return CustomPaint(
                    painter: _QrWithScanBeamPainter(sweep: sweep),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: LandingColors.green,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    'Instant table menu',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LandingTypography.body(
                      size: 12.5,
                      weight: FontWeight.w600,
                      color: LandingColors.text,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _QrWithScanBeamPainter extends CustomPainter {
  const _QrWithScanBeamPainter({required this.sweep});

  final double sweep;

  static const List<List<int>> _matrix = <List<int>>[
    [1, 1, 1, 0, 1, 0, 1, 1, 1],
    [1, 0, 1, 0, 0, 1, 1, 0, 1],
    [1, 1, 1, 0, 1, 0, 1, 1, 1],
    [0, 0, 0, 1, 0, 1, 0, 0, 0],
    [1, 0, 1, 1, 1, 0, 1, 0, 1],
    [0, 1, 0, 0, 1, 1, 0, 1, 0],
    [1, 1, 1, 0, 1, 0, 1, 0, 1],
    [1, 0, 1, 0, 0, 1, 0, 1, 1],
    [1, 1, 1, 0, 1, 1, 1, 0, 1],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final pad = 12.0;
    final gridSize = size.width - pad * 2;
    final cell = gridSize / _matrix.length;
    final darkPaint = Paint()..color = LandingColors.text;

    for (var r = 0; r < _matrix.length; r++) {
      for (var c = 0; c < _matrix[r].length; c++) {
        if (_matrix[r][c] == 1) {
          final rect = Rect.fromLTWH(
            pad + c * cell + 1,
            pad + r * cell + 1,
            cell - 2,
            cell - 2,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(2.5)),
            darkPaint,
          );
        }
      }
    }

    // Viewfinder corner brackets
    final bracketPaint = Paint()
      ..color = LandingColors.green
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    const bLen = 16.0;
    void drawCorner(Offset origin, double dx, double dy) {
      final path = Path()
        ..moveTo(origin.dx + dx * bLen, origin.dy)
        ..lineTo(origin.dx, origin.dy)
        ..lineTo(origin.dx, origin.dy + dy * bLen);
      canvas.drawPath(path, bracketPaint);
    }

    drawCorner(const Offset(2, 2), 1, 1);
    drawCorner(Offset(size.width - 2, 2), -1, 1);
    drawCorner(Offset(2, size.height - 2), 1, -1);
    drawCorner(Offset(size.width - 2, size.height - 2), -1, -1);

    // Sweeping emerald scan beam
    final beamY = 8.0 + (size.height - 16.0) * sweep;
    final glowRect = Rect.fromLTWH(4, beamY - 14, size.width - 8, 28);
    canvas.drawRect(
      glowRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            LandingColors.green.withValues(alpha: 0.0),
            LandingColors.green.withValues(alpha: 0.24),
            LandingColors.green.withValues(alpha: 0.0),
          ],
        ).createShader(glowRect),
    );
    canvas.drawLine(
      Offset(6, beamY),
      Offset(size.width - 6, beamY),
      Paint()
        ..color = LandingColors.green
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _QrWithScanBeamPainter oldDelegate) =>
      oldDelegate.sweep != sweep;
}

/// Kitchen ticket widget for the dark `#04291D` Cook tile where dish rows tick
/// in one by one with crisp checkmarks.
class AnimatedKitchenTicketCard extends StatefulWidget {
  const AnimatedKitchenTicketCard({
    super.key,
    this.forceStill = false,
    this.progressOverride,
  });

  final bool forceStill;
  final double? progressOverride;

  @override
  State<AnimatedKitchenTicketCard> createState() =>
      _AnimatedKitchenTicketCardState();
}

class _AnimatedKitchenTicketCardState extends State<AnimatedKitchenTicketCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _running = false;

  static const _rows = <({String qty, String dish, String station})>[
    (qty: '2×', dish: 'Paneer Tikka', station: 'Tandoor'),
    (qty: '3×', dish: 'Garlic Naan', station: 'Oven'),
    (qty: '1×', dish: 'Dal Makhani', station: 'Curry'),
  ];

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4200),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant AnimatedKitchenTicketCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final shouldRun =
        widget.progressOverride == null &&
        !landingShouldBeStill(context, forceStill: widget.forceStill) &&
        !PgMotion.isTestEnvironment;
    if (shouldRun && !_running) {
      _running = true;
      _ctrl.repeat();
    } else if (!shouldRun && _running) {
      _running = false;
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still =
        widget.progressOverride == null &&
        (landingShouldBeStill(context, forceStill: widget.forceStill) ||
            PgMotion.isTestEnvironment);

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final t = widget.progressOverride ?? (still ? 0.85 : _ctrl.value);
          // Thresholds for ticking rows 0, 1, 2 in sequentially then holding before loop.
          const thresholds = <double>[0.18, 0.42, 0.66];
          final tickedCount = thresholds.where((th) => t >= th).length;

          return Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: LandingColors.darkTileSurface,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'KOT #104 · Table 04',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: LandingTypography.body(
                          size: 12.5,
                          weight: FontWeight.w700,
                          color: LandingColors.white,
                          tabular: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: tickedCount == _rows.length
                            ? LandingColors.green
                            : LandingColors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        tickedCount == _rows.length ? 'Ready' : 'Cooking',
                        maxLines: 1,
                        style: LandingTypography.body(
                          size: 11.5,
                          weight: FontWeight.w600,
                          color: LandingColors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                for (var i = 0; i < _rows.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  _KitchenRowItem(
                    qty: _rows[i].qty,
                    dish: _rows[i].dish,
                    station: _rows[i].station,
                    checked: t >= thresholds[i],
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _KitchenRowItem extends StatelessWidget {
  const _KitchenRowItem({
    required this.qty,
    required this.dish,
    required this.station,
    required this.checked,
  });

  final String qty;
  final String dish;
  final String station;
  final bool checked;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: checked
            ? LandingColors.green.withValues(alpha: 0.35)
            : LandingColors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: checked
                  ? LandingColors.green
                  : LandingColors.white.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: checked
                ? const Icon(
                    LucideIcons.check,
                    size: 13,
                    color: LandingColors.white,
                  )
                : const SizedBox.shrink(),
          ),
          const SizedBox(width: 10),
          Text(
            qty,
            style: LandingTypography.body(
              size: 13,
              weight: FontWeight.w700,
              color: LandingColors.darkTileSecondary,
              tabular: true,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              dish,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: LandingTypography.body(
                size: 13.5,
                weight: FontWeight.w600,
                color: LandingColors.white,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            station,
            style: LandingTypography.body(
              size: 11.5,
              color: LandingColors.darkTileSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Bill summary card where the total counts up smoothly and the `#0F5C43`
/// `Settle` pill transitions into a crisp checkmark confirmation.
class AnimatedBillSettleCard extends StatefulWidget {
  const AnimatedBillSettleCard({
    super.key,
    this.forceStill = false,
    this.progressOverride,
  });

  final bool forceStill;
  final double? progressOverride;

  @override
  State<AnimatedBillSettleCard> createState() => _AnimatedBillSettleCardState();
}

class _AnimatedBillSettleCardState extends State<AnimatedBillSettleCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _running = false;

  static const int _targetAmount = 1240;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4400),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant AnimatedBillSettleCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final shouldRun =
        widget.progressOverride == null &&
        !landingShouldBeStill(context, forceStill: widget.forceStill) &&
        !PgMotion.isTestEnvironment;
    if (shouldRun && !_running) {
      _running = true;
      _ctrl.repeat();
    } else if (!shouldRun && _running) {
      _running = false;
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String _formatInr(int amount) {
    final s = amount.toString();
    if (s.length <= 3) return '₹$s';
    final head = s.substring(0, s.length - 3);
    final tail = s.substring(s.length - 3);
    return '₹$head,$tail';
  }

  @override
  Widget build(BuildContext context) {
    final still =
        widget.progressOverride == null &&
        (landingShouldBeStill(context, forceStill: widget.forceStill) ||
            PgMotion.isTestEnvironment);

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final t = widget.progressOverride ?? (still ? 0.85 : _ctrl.value);
          // Count up cleanly over 0.0 -> 0.56, then show Settled checkmark from 0.62 -> 0.94.
          final countFrac = Curves.easeOutCubic.transform(
            (t / 0.56).clamp(0.0, 1.0),
          );
          final shownAmount = (_targetAmount * countFrac).round();
          final settled = t >= 0.62;

          return Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: LandingColors.white,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Table 04 · Bill',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: LandingTypography.body(
                          size: 13,
                          weight: FontWeight.w600,
                          color: LandingColors.text,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'UPI / Card',
                      maxLines: 1,
                      style: LandingTypography.body(
                        size: 12,
                        color: LandingColors.secondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Total due',
                  style: LandingTypography.body(
                    size: 12,
                    weight: FontWeight.w500,
                    color: LandingColors.secondary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _formatInr(math.max(0, shownAmount)),
                  style: LandingTypography.display(
                    size: 36,
                    weight: FontWeight.w700,
                    color: LandingColors.text,
                    height: 1.08,
                    letterSpacing: -1.2,
                  ).copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 18),
                Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: settled ? LandingColors.darkTile : LandingColors.green,
                    borderRadius: BorderRadius.circular(
                      LandingMetrics.pillRadius,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (settled) ...[
                        const Icon(
                          LucideIcons.check,
                          size: 16,
                          color: LandingColors.white,
                        ),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        settled ? 'Settled' : 'Settle',
                        style: LandingTypography.body(
                          size: 14,
                          weight: FontWeight.w600,
                          color: LandingColors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
