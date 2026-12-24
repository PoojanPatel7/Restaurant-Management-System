import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/plategrid_theme.dart';
import 'pg_async_action.dart';
import 'pg_motion_widgets.dart';

/// Surface card following PlateGrid geometry (`14px` radius, `1px` border)
/// with desktop hover elevation contrast, spring tap detent, and built-in
/// anti-double-click + processing bar support when interactive.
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
    this.isProcessing = false,
    this.antiDoubleClick = true,
    this.debounceCooldown = const Duration(milliseconds: 250),
    this.guard,
    this.guardKey,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final FutureOr<void> Function()? onTap;
  final Color? borderColor;
  final Color? backgroundColor;
  final bool? isDark;
  final bool isSelected;
  final bool enableHover;
  final bool isProcessing;
  final bool antiDoubleClick;
  final Duration debounceCooldown;
  final PgActionGuard? guard;
  final Object? guardKey;

  @override
  State<PgCard> createState() => _PgCardState();
}

class _PgCardState extends State<PgCard> {
  bool _hovered = false;
  PgActionGuard? _ownedGuard;

  PgActionGuard get _guard => widget.guard ?? (_ownedGuard ??= PgActionGuard());

  @override
  void didUpdateWidget(covariant PgCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.guard == null && widget.guard != null) {
      _ownedGuard?.dispose();
      _ownedGuard = null;
    }
  }

  @override
  void dispose() {
    _ownedGuard?.dispose();
    super.dispose();
  }

  void _handleTap() {
    final cb = widget.onTap;
    if (cb == null) return;
    if (!widget.antiDoubleClick) {
      cb();
      return;
    }
    _guard.run<void>(
      cb,
      key: widget.guardKey,
      debounceCooldown: widget.debounceCooldown,
      showSuccessState: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final dark = widget.isDark ?? tokens.isDark;
    final bg = widget.backgroundColor ?? tokens.surfaceCard;
    final baseBorder =
        widget.borderColor ??
        (widget.isSelected ? tokens.primary : tokens.border);
    final interactive = widget.onTap != null;

    return ListenableBuilder(
      listenable: _guard,
      builder: (context, _) {
        final isMine =
            widget.guardKey == null || _guard.activeKey == widget.guardKey;
        final processing =
            widget.isProcessing || (_guard.isProcessing && isMine);
        final locked =
            widget.isProcessing ||
            (widget.antiDoubleClick && _guard.isLockedForKey(widget.guardKey));
        final effectiveBorder = processing
            ? tokens.primary
            : ((_hovered && interactive && !widget.isSelected)
                  ? tokens.borderStrong
                  : baseBorder);

        final card = AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.fast),
          curve: PgMotion.standardEasing,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: AppRadius.cardBorder,
            border: Border.all(
              color: effectiveBorder,
              width: (widget.isSelected || processing) ? 1.5 : 1,
            ),
            boxShadow: (_hovered && interactive)
                ? tokens.subtleGlow(
                    widget.isSelected ? tokens.primary : tokens.borderStrong,
                    intensity: dark ? 0.45 : 0.75,
                    reducedMotion: PgMotion.reduced(context),
                  )
                : null,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.card - 1),
            child: Stack(
              children: [
                Padding(padding: widget.padding, child: widget.child),
                if (processing)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: PgLinearProcessingBar(
                      isProcessing: true,
                      color: tokens.primary,
                    ),
                  ),
              ],
            ),
          ),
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
            enabled: !locked,
            passThroughPointers: true,
            enableHoverTint: false,
            borderRadius: AppRadius.cardBorder,
            pressedScale: 0.985,
            child: Material(
              color: Colors.transparent,
              borderRadius: AppRadius.cardBorder,
              child: InkWell(
                onTap: locked ? null : _handleTap,
                borderRadius: AppRadius.cardBorder,
                child: card,
              ),
            ),
          ),
        );
      },
    );
  }
}
