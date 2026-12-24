import 'dart:async';

import 'package:flutter/material.dart';

import '../../theme/plategrid_theme.dart';
import '../../utils/formatters.dart';
import '../pg_async_action.dart';
import '../pg_motion_widgets.dart';

/// Phone thumb-zone sticky pill bar pinned above the bottom navigation /
/// safe area whenever `totalItems > 0`.
///
/// Supports separate [onSummaryTap] (e.g., open cart review sheet) and
/// anti-double-click guarded [onActionTap] (e.g., `"SEND KOT →"` or
/// `"REVIEW & PAY →"`).
class PgFloatingCartBar extends StatelessWidget {
  const PgFloatingCartBar({
    super.key,
    required this.totalItems,
    required this.totalAmount,
    required this.actionLabel,
    this.currencySymbol = '₹',
    this.onSummaryTap,
    this.onActionTap,
    this.actionKey,
    this.actionButtonKey,
    this.guard,
    this.isBusy = false,
  });

  final int totalItems;
  final double totalAmount;
  final String actionLabel;
  final String currencySymbol;
  final VoidCallback? onSummaryTap;
  final FutureOr<void> Function()? onActionTap;
  final Object? actionKey;
  final Key? actionButtonKey;
  final PgActionGuard? guard;
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    final visible = totalItems > 0;
    final colors = context.pgColors;
    final tokens = context.pgTokens;
    final animDuration = PgMotion.duration(context, PgMotion.fast);
    final reducedMotion = PgMotion.reduced(context);

    final formattedTotal = PgFormatters.inr(
      totalAmount,
      symbol: currencySymbol,
      trimZeroDecimals: true,
    );
    final summaryText =
        '$totalItems ${totalItems == 1 ? 'Item' : 'Items'} • $formattedTotal';

    return SafeArea(
      top: false,
      child: AnimatedSize(
        duration: animDuration,
        curve: PgMotion.emphasizedDecelerate,
        alignment: Alignment.bottomCenter,
        child: !visible
            ? const SizedBox(width: double.infinity, height: 0)
            : Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.xs,
                  AppSpacing.md,
                  AppSpacing.sm + 2,
                ),
                child: PgFadeSlideIn(
                  duration: PgMotion.fast,
                  beginOffset: const Offset(0, 14),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.primary,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: tokens.subtleGlow(
                        colors.primary,
                        intensity: tokens.isDark ? 0.65 : 0.9,
                        reducedMotion: reducedMotion,
                      ),
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 54),
                      child: Row(
                        children: [
                          Expanded(
                            child: PgPressable(
                              enabled:
                                  !isBusy &&
                                  (onSummaryTap ?? onActionTap) != null,
                              pressedScale: 0.985,
                              enableHoverTint: false,
                              borderRadius: const BorderRadius.horizontal(
                                left: Radius.circular(16),
                              ),
                              onTap: isBusy
                                  ? null
                                  : (onSummaryTap ??
                                        (onActionTap != null
                                            ? () => onActionTap!()
                                            : null)),
                              child: Container(
                                constraints: const BoxConstraints(
                                  minHeight: 54,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.lg,
                                  vertical: AppSpacing.sm,
                                ),
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  summaryText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.monoMedium.copyWith(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: colors.onPrimary,
                                    fontFeatures: AppTextStyles.tabular,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: PgActionBuilder(
                              guard: guard,
                              guardKey: actionKey,
                              showSuccessState: false,
                              onAction: isBusy ? null : onActionTap,
                              builder: (
                                context,
                                actionState,
                                isLocked,
                                trigger,
                              ) {
                                final processing =
                                    isBusy ||
                                    actionState == PgActionState.processing;
                                final effectiveTap =
                                    (trigger ?? onSummaryTap);
                                return PgPressable(
                                  key: actionButtonKey,
                                  enabled: !processing && effectiveTap != null,
                                  pressedScale: 0.96,
                                  enableHoverTint: false,
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: processing ? null : effectiveTap,
                                  child: Container(
                                    constraints: const BoxConstraints(
                                      minHeight: AppSpacing.minTouchTarget,
                                      minWidth: AppSpacing.minTouchTarget,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppSpacing.md + 2,
                                      vertical: AppSpacing.sm,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colors.onPrimary.withValues(
                                        alpha: 0.16,
                                      ),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    alignment: Alignment.center,
                                    child: processing
                                        ? SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              valueColor:
                                                  AlwaysStoppedAnimation<Color>(
                                                    colors.onPrimary,
                                                  ),
                                            ),
                                          )
                                        : Text(
                                            actionLabel,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTextStyles.bodyMedium
                                                .copyWith(
                                                  fontWeight: FontWeight.w700,
                                                  color: colors.onPrimary,
                                                ),
                                          ),
                                  ),
                                );
                              },
                            ),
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
