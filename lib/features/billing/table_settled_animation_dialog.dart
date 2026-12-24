import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/widgets.dart';
import 'bill_generated_animation_dialog.dart';

/// Displays an Apple HIG "Table Settled!" animation before transitioning to the
/// printable bill preview dialog.
Future<void> showTableSettledAnimationDialog(
  BuildContext context, {
  required String tableCode,
  required BillModel bill,
  required RestaurantConfig config,
}) {
  final tokens = context.pgTokens;
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withValues(alpha: tokens.isDark ? 0.68 : 0.45),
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
      duration: const Duration(milliseconds: 1850),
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
    final trackColor = tokens.isDark
        ? tokens.surfaceElevated
        : tokens.surfaceLowest;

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
                      'Table ${widget.tableCode} Settled!',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.45,
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.successTint,
                        borderRadius: AppRadius.pillBorder,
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
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Icon(
                              LucideIcons.arrowRight,
                              size: 13,
                              color: tokens.success,
                            ),
                          ),
                          Text(
                            'FREE',
                            style: AppTextStyles.monoSmall.copyWith(
                              fontSize: 11,
                              color: tokens.success,
                              fontWeight: FontWeight.w700,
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
                        color: insetBg,
                        borderRadius: BorderRadius.circular(14),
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
                          const SizedBox(height: 6),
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
                                color: tokens.textPrimary,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.6,
                                fontFeatures: AppTextStyles.tabular,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          PgBadge(
                            label: 'Paid via ${widget.bill.paymentMode.label}',
                            tone: PgBadgeTone.success,
                            showDot: true,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md + 2),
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
                              animation: _autoAdvanceCtrl,
                              builder: (context, _) => FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: _autoAdvanceCtrl.value.clamp(
                                  0.0,
                                  1.0,
                                ),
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
                    const SizedBox(height: AppSpacing.md),
                    PgButton(
                      key: const ValueKey('settled_view_print_bill_btn'),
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
