import 'package:flutter/material.dart';

import '../theme/plategrid_theme.dart';

enum PgBadgeTone { neutral, brand, success, warning, danger, info, rush }

/// Pill status badge (`999px` radius) with optional leading indicator dot.
class PgBadge extends StatelessWidget {
  const PgBadge({
    super.key,
    required this.label,
    this.tone = PgBadgeTone.neutral,
    this.showDot = false,
    this.pulseDot = false,
    this.icon,
    this.monospace = false,
  });

  final String label;
  final PgBadgeTone tone;
  final bool showDot;
  final bool pulseDot;
  final IconData? icon;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final animDuration = PgMotion.duration(context, PgMotion.fast);

    final (Color bg, Color fg) = switch (tone) {
      PgBadgeTone.brand => (tokens.primaryTint, tokens.primary),
      PgBadgeTone.success => (tokens.successTint, tokens.success),
      PgBadgeTone.warning => (tokens.secondaryTint, tokens.secondary),
      PgBadgeTone.danger || PgBadgeTone.rush => (
        tokens.danger.withValues(alpha: tokens.isDark ? 0.18 : 0.11),
        tokens.danger,
      ),
      PgBadgeTone.info => (
        tokens.info.withValues(alpha: tokens.isDark ? 0.18 : 0.11),
        tokens.info,
      ),
      PgBadgeTone.neutral => (
        tokens.isDark ? tokens.surfaceElevated : tokens.surfaceLowest,
        tokens.textSecondary,
      ),
    };

    final textStyle = (monospace ? AppTextStyles.monoSmall : AppTextStyles.label)
        .copyWith(color: fg, fontWeight: FontWeight.w600, letterSpacing: 0.2);

    return AnimatedContainer(
      duration: animDuration,
      curve: PgMotion.standardEasing,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md - 2,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppRadius.pillBorder,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            _PgBadgeDot(color: fg, pulse: pulseDot),
            const SizedBox(width: AppSpacing.xs + 2),
          ] else if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: AppSpacing.xs),
          ],
          Flexible(
            child: Text(
              label,
              style: textStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _PgBadgeDot extends StatefulWidget {
  const _PgBadgeDot({required this.color, required this.pulse});

  final Color color;
  final bool pulse;

  @override
  State<_PgBadgeDot> createState() => _PgBadgeDotState();
}

class _PgBadgeDotState extends State<_PgBadgeDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _animating = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant _PgBadgeDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pulse != widget.pulse) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    final animate = widget.pulse && PgMotion.shouldAnimateAmbient(context);
    if (animate && !_animating) {
      _animating = true;
      _ctrl.repeat(reverse: true);
    } else if (!animate && _animating) {
      _animating = false;
      _ctrl.stop();
      _ctrl.value = 0.0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final coreDot = Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
    );
    if (!_animating) return coreDot;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, child) {
          final t = _ctrl.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              Transform.scale(
                scale: 1.0 + (t * 0.85),
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: widget.color.withValues(alpha: (1.0 - t) * 0.42),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              child!,
            ],
          );
        },
        child: coreDot,
      ),
    );
  }
}
