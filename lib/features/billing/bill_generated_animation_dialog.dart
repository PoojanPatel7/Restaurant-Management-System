import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/widgets.dart';

/// Displays an Apple HIG "Bill Generated!" animation dialog before transitioning
/// automatically to the printable Receipt Preview dialog.
Future<void> showBillGeneratedAnimationDialog(
  BuildContext context, {
  required BillModel bill,
  required RestaurantConfig config,
  String? kotNumber,
}) {
  final tokens = context.pgTokens;
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withValues(alpha: tokens.isDark ? 0.68 : 0.45),
    builder: (_) => BillGeneratedAnimationDialog(
      bill: bill,
      config: config,
      kotNumber: kotNumber,
    ),
  );
}

/// Animated confirmation dialog shown immediately after generating a direct bill.
class BillGeneratedAnimationDialog extends StatefulWidget {
  const BillGeneratedAnimationDialog({
    super.key,
    required this.bill,
    required this.config,
    this.kotNumber,
  });

  final BillModel bill;
  final RestaurantConfig config;
  final String? kotNumber;

  @override
  State<BillGeneratedAnimationDialog> createState() =>
      _BillGeneratedAnimationDialogState();
}

class _BillGeneratedAnimationDialogState
    extends State<BillGeneratedAnimationDialog>
    with TickerProviderStateMixin {
  late final AnimationController _entranceCtrl;
  late final AnimationController _burstCtrl;
  late final AnimationController _autoAdvanceCtrl;
  Timer? _reducedDismissTimer;
  bool _popped = false;

  @override
  void initState() {
    super.initState();
    _entranceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 480),
    );
    _burstCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1050),
    );
    _autoAdvanceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1750),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _close();
        }
      });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (PgMotion.isTestEnvironment) {
        _entranceCtrl.value = 1.0;
        _burstCtrl.value = 1.0;
        _autoAdvanceCtrl.value = 0.0;
      } else if (PgMotion.reduced(context)) {
        _entranceCtrl.value = 1.0;
        _burstCtrl.value = 1.0;
        _autoAdvanceCtrl.value = 1.0;
        _reducedDismissTimer = Timer(
          const Duration(milliseconds: 900),
          _close,
        );
      } else {
        _entranceCtrl.forward();
        _burstCtrl.forward();
        _autoAdvanceCtrl.forward();
      }
    });
  }

  void _close() {
    if (_popped || !mounted) return;
    _popped = true;
    _reducedDismissTimer?.cancel();
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _reducedDismissTimer?.cancel();
    _entranceCtrl.dispose();
    _burstCtrl.dispose();
    _autoAdvanceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reduced = PgMotion.reduced(context);
    final insetBg = tokens.isDark
        ? tokens.surfaceElevated.withValues(alpha: 0.42)
        : tokens.canvas;

    final scaleAnim = CurvedAnimation(
      parent: _entranceCtrl,
      curve: Curves.easeOutBack,
    );
    final fadeAnim = CurvedAnimation(
      parent: _entranceCtrl,
      curve: const Interval(0.0, 0.65, curve: Curves.easeOut),
    );

    final activeItemsCount = widget.bill.items
        .where((item) => !item.isVoided)
        .fold<int>(0, (sum, item) => sum + item.qty);
    final isTakeaway = widget.bill.orderType == OrderType.takeaway;
    final hasKot = widget.kotNumber != null && widget.kotNumber!.isNotEmpty;
    final showChange =
        widget.bill.paymentMode == PaymentMode.cash &&
        widget.bill.changeDue > 0;

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(AppSpacing.lg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          child: FadeTransition(
            opacity: fadeAnim,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.88, end: 1.0).animate(scaleAnim),
              child: Container(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  AppSpacing.xl - 4,
                  AppSpacing.xl,
                  AppSpacing.lg + 4,
                ),
                decoration: BoxDecoration(
                  color: tokens.surfaceCard,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: tokens.border),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: tokens.isDark ? 0.45 : 0.14,
                      ),
                      blurRadius: 32,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    BillConfirmationCheckEmblem(
                      burstAnimation: _burstCtrl,
                      reducedMotion: reduced,
                    ),
                    const SizedBox(height: AppSpacing.md - 2),
                    Text(
                      'Bill Generated!',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.45,
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _ConfirmationPill(
                          icon: isTakeaway
                              ? LucideIcons.shoppingBag
                              : LucideIcons.store,
                          label: isTakeaway ? 'Takeaway' : 'Counter',
                          backgroundColor: insetBg,
                          foregroundColor: tokens.textSecondary,
                        ),
                        if (hasKot)
                          _ConfirmationPill(
                            icon: LucideIcons.chefHat,
                            label: 'KOT Sent • ${widget.kotNumber}',
                            backgroundColor: tokens.successTint,
                            foregroundColor: tokens.success,
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: insetBg,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Text(
                                  widget.bill.billNumber,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.monoSmall.copyWith(
                                    color: tokens.textSecondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Text(
                                '$activeItemsCount ${activeItemsCount == 1 ? 'item' : 'items'}',
                                style: AppTextStyles.caption.copyWith(
                                  color: tokens.textSecondary,
                                  fontWeight: FontWeight.w500,
                                  fontFeatures: AppTextStyles.tabular,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.sm + 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: PgAnimatedNumber(
                              value: widget.bill.grandTotal,
                              formatter: (v) => PgFormatters.inr(
                                v,
                                symbol: widget.config.currencySymbol,
                              ),
                              style: TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.6,
                                color: tokens.textPrimary,
                                fontFeatures: AppTextStyles.tabular,
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.sm + 2,
                            ),
                            child: Divider(
                              height: 1,
                              thickness: 1,
                              color: tokens.border,
                            ),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 7,
                                      height: 7,
                                      decoration: BoxDecoration(
                                        color: tokens.success,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        'Paid via ${widget.bill.paymentMode.label}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyles.caption.copyWith(
                                          color: tokens.textPrimary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (showChange) ...[
                                const SizedBox(width: AppSpacing.sm),
                                Text(
                                  'Change ${PgFormatters.inr(widget.bill.changeDue, symbol: widget.config.currencySymbol)}',
                                  style: AppTextStyles.monoSmall.copyWith(
                                    color: tokens.success,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md + 2),
                    _AutoAdvanceProgressBar(animation: _autoAdvanceCtrl),
                    const SizedBox(height: AppSpacing.md),
                    PgButton(
                      key: const ValueKey('bill_generated_view_print_btn'),
                      label: 'View & Print Bill',
                      icon: LucideIcons.printer,
                      expand: true,
                      antiDoubleClick: false,
                      showSuccessFeedback: false,
                      onPressed: _close,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Reusable animated checkmark emblem with expanding halo rings, vector stroke
/// draw-in, and subtle celebratory micro-particles.
class BillConfirmationCheckEmblem extends StatelessWidget {
  const BillConfirmationCheckEmblem({
    super.key,
    required this.burstAnimation,
    this.reducedMotion = false,
  });

  final Animation<double> burstAnimation;
  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final checkProgress = CurvedAnimation(
      parent: burstAnimation,
      curve: const Interval(0.10, 0.65, curve: Curves.easeOutCubic),
    );

    return SizedBox(
      width: 104,
      height: 104,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          if (!reducedMotion)
            Positioned(
              left: -52,
              right: -52,
              top: -32,
              bottom: -32,
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: burstAnimation,
                  builder: (context, _) => CustomPaint(
                    painter: _ConfirmationParticlesPainter(
                      progress: burstAnimation.value,
                      success: tokens.success,
                      primary: tokens.primary,
                      secondary: tokens.secondary,
                    ),
                  ),
                ),
              ),
            ),
          AnimatedBuilder(
            animation: burstAnimation,
            builder: (context, _) {
              final p = burstAnimation.value;
              final ring1Scale = 0.72 + (p * 0.56);
              final ring1Opacity = (1.0 - p).clamp(0.0, 1.0) * 0.45;
              final ring2Progress = ((p - 0.16) / 0.84).clamp(0.0, 1.0);
              final ring2Scale = 0.74 + (ring2Progress * 0.72);
              final ring2Opacity =
                  (1.0 - ring2Progress).clamp(0.0, 1.0) * 0.28;
              return Stack(
                alignment: Alignment.center,
                children: [
                  if (!reducedMotion) ...[
                    Transform.scale(
                      scale: ring1Scale,
                      child: Container(
                        width: 78,
                        height: 78,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: tokens.success.withValues(
                              alpha: ring1Opacity,
                            ),
                            width: 2.5,
                          ),
                        ),
                      ),
                    ),
                    Transform.scale(
                      scale: ring2Scale,
                      child: Container(
                        width: 78,
                        height: 78,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: tokens.success.withValues(
                              alpha: ring2Opacity,
                            ),
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                  ],
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: tokens.success,
                      boxShadow: [
                        BoxShadow(
                          color: tokens.success.withValues(
                            alpha: tokens.isDark ? 0.35 : 0.22,
                          ),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: AnimatedBuilder(
                      animation: checkProgress,
                      builder: (context, _) => CustomPaint(
                        size: const Size(34, 34),
                        painter: _AnimatedCheckmarkPainter(
                          progress: checkProgress.value,
                          color: tokens.onSuccess,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _AutoAdvanceProgressBar extends StatelessWidget {
  const _AutoAdvanceProgressBar({required this.animation});

  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final trackColor = tokens.isDark
        ? tokens.surfaceElevated
        : tokens.surfaceLowest;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Opening print preview...',
          style: AppTextStyles.caption.copyWith(
            color: tokens.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 3,
            width: double.infinity,
            child: Stack(
              children: [
                ColoredBox(
                  color: trackColor,
                  child: const SizedBox.expand(),
                ),
                AnimatedBuilder(
                  animation: animation,
                  builder: (context, _) => FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: animation.value.clamp(0.0, 1.0),
                    child: ColoredBox(
                      color: tokens.primary,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ConfirmationPill extends StatelessWidget {
  const _ConfirmationPill({
    required this.icon,
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final IconData icon;
  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: AppRadius.pillBorder,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: foregroundColor),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: foregroundColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _AnimatedCheckmarkPainter extends CustomPainter {
  const _AnimatedCheckmarkPainter({
    required this.progress,
    required this.color,
  });

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final path = Path()
      ..moveTo(size.width * 0.18, size.height * 0.52)
      ..lineTo(size.width * 0.41, size.height * 0.74)
      ..lineTo(size.width * 0.83, size.height * 0.28);

    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final metric = metrics.first;
    final extract = metric.extractPath(
      0,
      metric.length * progress.clamp(0.0, 1.0),
    );

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(extract, paint);
  }

  @override
  bool shouldRepaint(covariant _AnimatedCheckmarkPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.color != color;
  }
}

class _ConfirmationParticlesPainter extends CustomPainter {
  const _ConfirmationParticlesPainter({
    required this.progress,
    required this.success,
    required this.primary,
    required this.secondary,
  });

  final double progress;
  final Color success;
  final Color primary;
  final Color secondary;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final center = Offset(size.width / 2, size.height / 2);
    final colors = [success, primary, secondary];
    final fade = (1.0 - progress).clamp(0.0, 1.0);
    final eased = Curves.easeOutCubic.transform(progress);

    for (var i = 0; i < 14; i++) {
      final angle = (i / 14) * math.pi * 2 + 0.22;
      final dist = (42 + (i % 3) * 20) * eased;
      final dx = math.cos(angle) * dist;
      final dy = math.sin(angle) * dist + (eased * eased * 14);
      final pos = center + Offset(dx, dy);
      final paint = Paint()
        ..color = colors[i % colors.length].withValues(alpha: fade * 0.8)
        ..style = PaintingStyle.fill;
      final r = (i % 2 == 0) ? 3.5 : 2.5;
      if (i % 3 == 0) {
        canvas.save();
        canvas.translate(pos.dx, pos.dy);
        canvas.rotate(angle + progress * 2.2);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: r * 2.2, height: r),
            const Radius.circular(2),
          ),
          paint,
        );
        canvas.restore();
      } else {
        canvas.drawCircle(pos, r, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ConfirmationParticlesPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
