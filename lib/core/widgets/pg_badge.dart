import 'package:flutter/material.dart';

import '../theme/plategrid_theme.dart';

enum PgBadgeTone { neutral, brand, success, warning, danger, rush }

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

    final (Color bg, Color fg, Color border) = switch (tone) {
      PgBadgeTone.brand => (
        tokens.electricApricot.withValues(alpha: tokens.isDark ? 0.18 : 0.12),
        tokens.electricApricot,
        tokens.electricApricot.withValues(alpha: 0.42),
      ),
      PgBadgeTone.success => (
        tokens.neonCyan.withValues(alpha: tokens.isDark ? 0.16 : 0.12),
        tokens.neonCyan,
        tokens.neonCyan.withValues(alpha: 0.40),
      ),
      PgBadgeTone.warning => (
        tokens.amberWarn.withValues(alpha: tokens.isDark ? 0.18 : 0.14),
        tokens.amberWarn,
        tokens.amberWarn.withValues(alpha: 0.42),
      ),
      PgBadgeTone.danger => (
        tokens.dangerRed.withValues(alpha: tokens.isDark ? 0.18 : 0.12),
        tokens.dangerRed,
        tokens.dangerRed.withValues(alpha: 0.42),
      ),
      PgBadgeTone.rush => (
        tokens.cyberViolet.withValues(alpha: tokens.isDark ? 0.24 : 0.12),
        tokens.isDark ? const Color(0xFFD6C2FF) : tokens.cyberViolet,
        tokens.cyberViolet.withValues(alpha: 0.55),
      ),
      PgBadgeTone.neutral => (
        tokens.surfaceHigh,
        tokens.textSecondary,
        tokens.hairlineBorder,
      ),
    };

    final textStyle = (monospace ? AppTextStyles.monoSmall : AppTextStyles.label)
        .copyWith(color: fg, fontWeight: FontWeight.w600);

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
        border: Border.all(color: border),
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
  AnimationController? _ctrl;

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
    if (animate && _ctrl == null) {
      _ctrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1100),
      )..repeat(reverse: true);
    } else if (!animate && _ctrl != null) {
      _ctrl?.dispose();
      _ctrl = null;
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _ctrl;
    final coreDot = Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
    );
    if (ctrl == null) return coreDot;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: ctrl,
        builder: (context, child) {
          final t = ctrl.value;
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
