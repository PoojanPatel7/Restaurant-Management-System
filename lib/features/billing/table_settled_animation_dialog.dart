import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/widgets.dart';

/// Displays a celebratory "Table Settled!" animation before transitioning to the
/// printable bill preview dialog.
Future<void> showTableSettledAnimationDialog(
  BuildContext context, {
  required String tableCode,
  required BillModel bill,
  required RestaurantConfig config,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    builder: (_) => TableSettledAnimationDialog(
      tableCode: tableCode,
      bill: bill,
      config: config,
    ),
  );
}

/// Animated confirmation dialog shown immediately after settling a table bill.
class TableSettledAnimationDialog extends StatefulWidget {
  const TableSettledAnimationDialog({
    super.key,
    required this.tableCode,
    required this.bill,
    required this.config,
  });

  final String tableCode;
  final BillModel bill;
  final RestaurantConfig config;

  @override
  State<TableSettledAnimationDialog> createState() =>
      _TableSettledAnimationDialogState();
}

class _TableSettledAnimationDialogState
    extends State<TableSettledAnimationDialog>
    with TickerProviderStateMixin {
  late final AnimationController _entranceCtrl;
  late final AnimationController _burstCtrl;
  Timer? _autoDismissTimer;
  bool _popped = false;

  @override
  void initState() {
    super.initState();
    _entranceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    );
    _burstCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final isFast = PgMotion.reduced(context) || PgMotion.isTestEnvironment;
      if (isFast) {
        _entranceCtrl.value = 1.0;
        _burstCtrl.value = 1.0;
      } else {
        _entranceCtrl.forward();
        _burstCtrl.forward();
        _autoDismissTimer = Timer(const Duration(milliseconds: 1900), _close);
      }
    });
  }

  void _close() {
    if (_popped || !mounted) return;
    _popped = true;
    _autoDismissTimer?.cancel();
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _autoDismissTimer?.cancel();
    _entranceCtrl.dispose();
    _burstCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reduced = PgMotion.reduced(context);
    final accent = tokens.neonCyan;

    final scaleAnim = CurvedAnimation(
      parent: _entranceCtrl,
      curve: Curves.easeOutBack,
    );
    final fadeAnim = CurvedAnimation(
      parent: _entranceCtrl,
      curve: const Interval(0.0, 0.65, curve: Curves.easeOut),
    );

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(AppSpacing.xl),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: FadeTransition(
          opacity: fadeAnim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.86, end: 1.0).animate(scaleAnim),
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (!reduced)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _burstCtrl,
                        builder: (context, _) => CustomPaint(
                          painter: _SettledParticlesPainter(
                            progress: _burstCtrl.value,
                            primary: tokens.neonCyan,
                            secondary: tokens.electricApricot,
                            tertiary: tokens.cyberViolet,
                          ),
                        ),
                      ),
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  decoration: BoxDecoration(
                    color: tokens.surfaceHigh,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.55),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.24),
                        blurRadius: 36,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Animated ripple + check emblem
                      SizedBox(
                        width: 108,
                        height: 108,
                        child: AnimatedBuilder(
                          animation: _burstCtrl,
                          builder: (context, child) {
                            final p = _burstCtrl.value;
                            final ring1Scale = 0.72 + (p * 0.55);
                            final ring1Opacity = (1.0 - p).clamp(0.0, 1.0) * 0.55;
                            final ring2Progress = ((p - 0.18) / 0.82).clamp(
                              0.0,
                              1.0,
                            );
                            final ring2Scale = 0.72 + (ring2Progress * 0.72);
                            final ring2Opacity =
                                (1.0 - ring2Progress).clamp(0.0, 1.0) * 0.35;
                            return Stack(
                              alignment: Alignment.center,
                              children: [
                                Transform.scale(
                                  scale: ring1Scale,
                                  child: Container(
                                    width: 84,
                                    height: 84,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: accent.withValues(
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
                                    width: 84,
                                    height: 84,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: tokens.electricApricot
                                            .withValues(alpha: ring2Opacity),
                                        width: 2,
                                      ),
                                    ),
                                  ),
                                ),
                                child!,
                              ],
                            );
                          },
                          child: Container(
                            width: 74,
                            height: 74,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  accent,
                                  Color.lerp(
                                    accent,
                                    const Color(0xFF10B981),
                                    0.45,
                                  )!,
                                ],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: accent.withValues(alpha: 0.45),
                                  blurRadius: 18,
                                ),
                              ],
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              LucideIcons.check,
                              size: 38,
                              color: AppColors.carbonInk,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        'Table ${widget.tableCode} Settled!',
                        textAlign: TextAlign.center,
                        style: AppTextStyles.h1.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      // Status transition pill
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: AppRadius.pillBorder,
                          border: Border.all(
                            color: accent.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'OCCUPIED',
                              style: AppTextStyles.monoSmall.copyWith(
                                fontSize: 10.5,
                                color: tokens.textMuted,
                                decoration: TextDecoration.lineThrough,
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              child: Icon(
                                LucideIcons.arrowRight,
                                size: 13,
                                color: accent,
                              ),
                            ),
                            Text(
                              'FREE',
                              style: AppTextStyles.monoSmall.copyWith(
                                fontSize: 11,
                                color: accent,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(AppSpacing.md),
                        decoration: BoxDecoration(
                          color: tokens.surfaceDefault,
                          borderRadius: AppRadius.controlBorder,
                          border: Border.all(color: tokens.hairlineBorder),
                        ),
                        child: Column(
                          children: [
                            Text(
                              widget.bill.billNumber,
                              style: AppTextStyles.monoSmall.copyWith(
                                color: tokens.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            PgAnimatedNumber(
                              value: widget.bill.grandTotal,
                              formatter: (v) => PgFormatters.inr(
                                v,
                                symbol: widget.config.currencySymbol,
                              ),
                              style: AppTextStyles.display.copyWith(
                                fontSize: 30,
                                color: tokens.electricApricot,
                                fontWeight: FontWeight.w800,
                                fontFeatures: AppTextStyles.tabular,
                              ),
                            ),
                            const SizedBox(height: 6),
                            PgBadge(
                              label: 'Paid via ${widget.bill.paymentMode.label}',
                              tone: PgBadgeTone.success,
                              showDot: true,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      PgButton(
                        key: const ValueKey('settled_view_print_bill_btn'),
                        label: 'View & Print Bill',
                        icon: LucideIcons.printer,
                        expand: true,
                        onPressed: _close,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SettledParticlesPainter extends CustomPainter {
  const _SettledParticlesPainter({
    required this.progress,
    required this.primary,
    required this.secondary,
    required this.tertiary,
  });

  final double progress;
  final Color primary;
  final Color secondary;
  final Color tertiary;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final center = Offset(size.width / 2, size.height * 0.25);
    final colors = [primary, secondary, tertiary, const Color(0xFF10B981)];
    final fade = (1.0 - progress).clamp(0.0, 1.0);
    final eased = Curves.easeOutCubic.transform(progress);

    for (var i = 0; i < 18; i++) {
      final angle = (i / 18) * math.pi * 2 + 0.17;
      final dist = (54 + (i % 3) * 32) * eased;
      final dx = math.cos(angle) * dist;
      final dy = math.sin(angle) * dist + (eased * eased * 28);
      final pos = center + Offset(dx, dy);
      final paint = Paint()
        ..color = colors[i % colors.length].withValues(alpha: fade * 0.85)
        ..style = PaintingStyle.fill;
      final r = (i % 2 == 0) ? 4.5 : 3.2;
      if (i % 3 == 0) {
        canvas.save();
        canvas.translate(pos.dx, pos.dy);
        canvas.rotate(angle + progress * 2.5);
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
  bool shouldRepaint(covariant _SettledParticlesPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
