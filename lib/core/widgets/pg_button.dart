import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/plategrid_theme.dart';
import 'pg_async_action.dart';
import 'pg_motion_widgets.dart';

enum PgButtonVariant { primary, secondary, outline, danger, dangerOutline, ghost }

/// Standard PlateGrid button (`12px` radius, min `48dp` touch target) with
/// spring press detent, system-wide anti-double-click protection, and
/// `idle -> processing -> success` visual morphing.
class PgButton extends StatefulWidget {
  const PgButton({
    super.key,
    required this.label,
    this.onPressed,
    this.onPressedAsync,
    this.variant = PgButtonVariant.primary,
    this.icon,
    this.iconColor,
    this.trailingIcon,
    this.isLoading = false,
    this.isSuccess = false,
    this.expand = false,
    this.compact = false,
    this.enableHaptics = false,
    this.antiDoubleClick = true,
    this.debounceCooldown = const Duration(milliseconds: 250),
    this.showSuccessFeedback = true,
    this.loadingLabel,
    this.guard,
    this.guardKey,
    this.actionKey,
  });

  final String label;
  final FutureOr<void> Function()? onPressed;
  final FutureOr<void> Function()? onPressedAsync;
  final PgButtonVariant variant;
  final IconData? icon;
  final Color? iconColor;
  final IconData? trailingIcon;
  final bool isLoading;
  final bool isSuccess;
  final bool expand;
  final bool compact;
  final bool enableHaptics;
  final bool antiDoubleClick;
  final Duration debounceCooldown;
  final bool showSuccessFeedback;
  final String? loadingLabel;
  final PgActionGuard? guard;
  final Object? guardKey;
  final Object? actionKey;

  @override
  State<PgButton> createState() => _PgButtonState();
}

class _PgButtonState extends State<PgButton> {
  PgActionGuard? _ownedGuard;

  PgActionGuard get _guard => widget.guard ?? (_ownedGuard ??= PgActionGuard());
  FutureOr<void> Function()? get _effectiveCallback =>
      widget.onPressedAsync ?? widget.onPressed;
  Object? get _effectiveGuardKey => widget.actionKey ?? widget.guardKey;

  @override
  void didUpdateWidget(covariant PgButton oldWidget) {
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
    final cb = _effectiveCallback;
    if (cb == null) return;
    if (!widget.antiDoubleClick) {
      cb();
      return;
    }
    _guard.run<void>(
      cb,
      key: _effectiveGuardKey,
      debounceCooldown: widget.debounceCooldown,
      showSuccessState: widget.showSuccessFeedback,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final colors = context.pgColors;
    final reducedMotion = PgMotion.reduced(context);
    final guard = _guard;
    final activeGuardKey = _effectiveGuardKey;
    final callback = _effectiveCallback;

    return ListenableBuilder(
      listenable: guard,
      builder: (context, _) {
        final isMine =
            activeGuardKey == null || guard.activeKey == activeGuardKey;
        final guardProcessing = guard.isProcessing && isMine;
        final guardSuccess =
            widget.showSuccessFeedback && guard.isSuccess && isMine;
        final effectiveLoading = widget.isLoading || guardProcessing;
        final effectiveSuccess =
            !effectiveLoading && (widget.isSuccess || guardSuccess);
        final locked =
            effectiveLoading ||
            effectiveSuccess ||
            (widget.antiDoubleClick && guard.isLockedForKey(activeGuardKey));
        final effectiveOnPressed =
            (callback == null || locked) ? null : _handleTap;
        final animDuration = PgMotion.duration(context, PgMotion.fast);

        Color bg;
        Color pressedBg;
        Color fg;
        BorderSide side = BorderSide.none;

        switch (widget.variant) {
          case PgButtonVariant.primary:
            bg = tokens.primary;
            pressedBg = tokens.primaryPressed;
            fg = tokens.onPrimary;
          case PgButtonVariant.secondary:
            bg = tokens.secondary;
            pressedBg = tokens.secondaryPressed;
            fg = tokens.onSecondary;
          case PgButtonVariant.danger:
            bg = tokens.danger;
            pressedBg = tokens.dangerPressed;
            fg = tokens.onDanger;
          case PgButtonVariant.dangerOutline:
            bg = tokens.surfaceCard;
            pressedBg = tokens.danger.withValues(alpha: 0.12);
            fg = tokens.danger;
            side = BorderSide(
              color: effectiveLoading
                  ? tokens.primary
                  : tokens.danger.withValues(alpha: 0.65),
              width: effectiveLoading ? 1.5 : 1,
            );
          case PgButtonVariant.outline:
            bg = tokens.surfaceCard;
            pressedBg = tokens.surfaceElevated;
            fg = tokens.textPrimary;
            side = BorderSide(
              color: effectiveLoading ? tokens.primary : tokens.border,
              width: effectiveLoading ? 1.5 : 1,
            );
          case PgButtonVariant.ghost:
            bg = Colors.transparent;
            pressedBg = tokens.surfaceElevated;
            fg = tokens.textSecondary;
            if (effectiveLoading) {
              side = BorderSide(color: tokens.primary.withValues(alpha: 0.45));
            }
        }

        if (effectiveSuccess && widget.variant != PgButtonVariant.secondary) {
          bg = tokens.primary;
          fg = tokens.onPrimary;
          side = BorderSide.none;
        }

        final style = ButtonStyle(
          minimumSize: WidgetStatePropertyAll(
            Size(widget.expand ? double.infinity : 0, AppSpacing.minTouchTarget),
          ),
          padding: WidgetStatePropertyAll(
            EdgeInsets.symmetric(
              horizontal: widget.compact ? AppSpacing.md : AppSpacing.lg,
              vertical: AppSpacing.md,
            ),
          ),
          elevation: const WidgetStatePropertyAll(0),
          animationDuration: animDuration,
          shape: WidgetStateProperty.resolveWith((states) {
            final focused = states.contains(WidgetState.focused);
            return RoundedRectangleBorder(
              borderRadius: AppRadius.controlBorder,
              side: focused
                  ? BorderSide(
                      color: widget.variant == PgButtonVariant.primary
                          ? colors.onSurface
                          : tokens.primary,
                      width: 2,
                    )
                  : side,
            );
          }),
          overlayColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.hovered)) {
              return fg.withValues(alpha: 0.09);
            }
            if (states.contains(WidgetState.focused)) {
              return fg.withValues(alpha: 0.14);
            }
            return null;
          }),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled) &&
                !effectiveLoading &&
                !effectiveSuccess) {
              return tokens.surfaceHover;
            }
            if (effectiveLoading) {
              return (widget.variant == PgButtonVariant.outline ||
                      widget.variant == PgButtonVariant.dangerOutline ||
                      widget.variant == PgButtonVariant.ghost)
                  ? tokens.primaryTint
                  : bg.withValues(alpha: 0.88);
            }
            if (states.contains(WidgetState.pressed)) return pressedBg;
            return bg;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled) &&
                !effectiveLoading &&
                !effectiveSuccess) {
              return tokens.textMuted;
            }
            return fg;
          }),
          shadowColor: WidgetStatePropertyAll(
            widget.variant == PgButtonVariant.primary && !reducedMotion
                ? tokens.primary.withValues(alpha: 0.28)
                : Colors.transparent,
          ),
          textStyle: WidgetStatePropertyAll(
            AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w700),
          ),
        );

        final Widget leadingWidget;
        if (effectiveLoading) {
          leadingWidget = SizedBox(
            key: const ValueKey('pg_btn_loading'),
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(fg),
            ),
          );
        } else if (effectiveSuccess) {
          leadingWidget = PgAnimatedCheckmark(
            key: const ValueKey('pg_btn_success'),
            color: fg,
            size: 18,
            strokeWidth: 2.3,
          );
        } else if (widget.icon != null) {
          leadingWidget = Icon(
            widget.icon,
            key: ValueKey('pg_btn_icon_${widget.icon!.codePoint}'),
            size: 18,
            color: widget.iconColor,
          );
        } else {
          leadingWidget = const SizedBox.shrink(key: ValueKey('pg_btn_empty'));
        }

        final hasLeading =
            effectiveLoading || effectiveSuccess || widget.icon != null;
        final displayLabel =
            (effectiveLoading && widget.loadingLabel != null)
            ? widget.loadingLabel!
            : widget.label;

        final content = AnimatedSize(
          duration: animDuration,
          curve: PgMotion.emphasizedDecelerate,
          child: Row(
            mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedSwitcher(
                duration: PgMotion.duration(context, PgMotion.instant),
                child: hasLeading
                    ? Padding(
                        padding: const EdgeInsets.only(right: AppSpacing.sm),
                        child: leadingWidget,
                      )
                    : const SizedBox.shrink(),
              ),
              Flexible(
                child: Text(
                  displayLabel,
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ),
              if (!effectiveLoading &&
                  !effectiveSuccess &&
                  widget.trailingIcon != null) ...[
                const SizedBox(width: AppSpacing.sm),
                Icon(widget.trailingIcon, size: 18),
              ],
            ],
          ),
        );

        final button = PgPressable(
          enabled: effectiveOnPressed != null,
          passThroughPointers: true,
          enableHoverTint: false,
          enableHaptics: widget.enableHaptics,
          borderRadius: AppRadius.controlBorder,
          child: ElevatedButton(
            onPressed: effectiveOnPressed,
            style: style,
            child: content,
          ),
        );

        return widget.expand
            ? SizedBox(width: double.infinity, child: button)
            : button;
      },
    );
  }
}
