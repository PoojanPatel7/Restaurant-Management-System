import 'package:flutter/material.dart';

import '../theme/plategrid_theme.dart';
import 'pg_motion_widgets.dart';

/// Surface card following PlateGrid geometry (`14px` radius, `1px` border)
/// with desktop hover elevation contrast and spring tap detent when interactive.
class PgCard extends StatefulWidget {
  const PgCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.onTap,
    this.borderColor,
    this.backgroundColor,
    this.isDark,
    this.isSelected = false,
    this.enableHover = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? borderColor;
  final Color? backgroundColor;
  final bool? isDark;
  final bool isSelected;
  final bool enableHover;

  @override
  State<PgCard> createState() => _PgCardState();
}

class _PgCardState extends State<PgCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final dark = widget.isDark ?? tokens.isDark;
    final bg =
        widget.backgroundColor ??
        (dark ? tokens.surfaceDefault : AppColors.lightSurface);
    final baseBorder =
        widget.borderColor ??
        (widget.isSelected
            ? tokens.electricApricot
            : (dark ? tokens.hairlineBorder : AppColors.lightHairline));
    final interactive = widget.onTap != null;
    final effectiveBorder = (_hovered && interactive && !widget.isSelected)
        ? (dark
              ? tokens.focusBorder
              : AppColors.lightInkMuted.withValues(alpha: 0.55))
        : baseBorder;

    final card = AnimatedContainer(
      duration: PgMotion.duration(context, PgMotion.fast),
      curve: PgMotion.standardEasing,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(
          color: effectiveBorder,
          width: widget.isSelected ? 1.5 : 1,
        ),
        boxShadow: (_hovered && interactive)
            ? [
                if (dark)
                  BoxShadow(
                    color: (widget.isSelected
                            ? tokens.electricApricot
                            : tokens.focusBorder)
                        .withValues(alpha: 0.14),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  )
                else
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
              ]
            : null,
      ),
      child: Padding(padding: widget.padding, child: widget.child),
    );

    if (!interactive) {
      return card;
    }

    return MouseRegion(
      onEnter: widget.enableHover
          ? (_) => setState(() => _hovered = true)
          : null,
      onExit: widget.enableHover
          ? (_) => setState(() => _hovered = false)
          : null,
      child: PgPressable(
        enabled: true,
        passThroughPointers: true,
        enableHoverTint: false,
        borderRadius: AppRadius.cardBorder,
        pressedScale: 0.985,
        child: Material(
          color: Colors.transparent,
          borderRadius: AppRadius.cardBorder,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: AppRadius.cardBorder,
            child: card,
          ),
        ),
      ),
    );
  }
}
