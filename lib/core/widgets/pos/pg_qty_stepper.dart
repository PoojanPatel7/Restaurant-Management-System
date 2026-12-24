import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/plategrid_theme.dart';
import '../pg_motion_widgets.dart';

/// Compact pill-bordered `- qty +` quantity stepper with tabular center digit
/// and minimum `48dp` touch height on phone/tablet (`36dp` on desktop).
class PgQtyStepper extends StatelessWidget {
  const PgQtyStepper({
    super.key,
    required this.value,
    required this.onDecrement,
    required this.onIncrement,
    this.compact = false,
    this.decrementKey,
    this.incrementKey,
    this.decrementTooltip = 'Decrease quantity',
    this.incrementTooltip = 'Increase quantity',
  });

  final int value;
  final VoidCallback? onDecrement;
  final VoidCallback? onIncrement;
  final bool compact;
  final Key? decrementKey;
  final Key? incrementKey;
  final String decrementTooltip;
  final String incrementTooltip;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final isTouch = MediaQuery.sizeOf(context).width < 1024;
    final double targetHeight = isTouch
        ? AppSpacing.minTouchTarget
        : (compact ? 36.0 : 40.0);
    final double buttonWidth = isTouch
        ? AppSpacing.minTouchTarget
        : (compact ? 34.0 : 38.0);
    final animDuration = PgMotion.duration(context, PgMotion.fast);

    return Container(
      height: targetHeight,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StepperButton(
            key: decrementKey,
            tooltip: decrementTooltip,
            icon: LucideIcons.minus,
            width: buttonWidth,
            height: targetHeight,
            iconColor: onDecrement != null
                ? colors.onSurface
                : colors.onSurfaceVariant.withValues(alpha: 0.45),
            onTap: onDecrement,
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 26),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: AnimatedSwitcher(
                duration: animDuration,
                transitionBuilder: (child, anim) => ScaleTransition(
                  scale: CurvedAnimation(
                    parent: anim,
                    curve: PgMotion.springFastCurve,
                  ),
                  child: FadeTransition(opacity: anim, child: child),
                ),
                child: Text(
                  '$value',
                  key: ValueKey<int>(value),
                  textAlign: TextAlign.center,
                  style: AppTextStyles.monoSmall.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
              ),
            ),
          ),
          _StepperButton(
            key: incrementKey,
            tooltip: incrementTooltip,
            icon: LucideIcons.plus,
            width: buttonWidth,
            height: targetHeight,
            iconColor: onIncrement != null
                ? colors.primary
                : colors.onSurfaceVariant.withValues(alpha: 0.45),
            onTap: onIncrement,
          ),
        ],
      ),
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.width,
    required this.height,
    required this.iconColor,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final double width;
  final double height;
  final Color iconColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: PgPressable(
        enabled: onTap != null,
        pressedScale: 0.92,
        borderRadius: BorderRadius.circular(9),
        enableHoverTint: onTap != null,
        onTap: onTap,
        child: SizedBox(
          width: width,
          height: height,
          child: Center(
            child: Icon(icon, size: 15, color: iconColor),
          ),
        ),
      ),
    );
  }
}
