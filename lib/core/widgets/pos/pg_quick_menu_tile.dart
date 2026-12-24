import 'package:flutter/material.dart';

import '../../models/menu_models.dart';
import '../../theme/plategrid_theme.dart';
import '../../utils/formatters.dart';
import '../pg_motion_widgets.dart';
import '../pg_veg_indicator.dart';

/// Photo-free architectural quick-tap POS menu tile shared across Direct Bill
/// and Waiter POS screens.
///
/// Enforces a strict 3-part layout:
/// 1. Top row: [PgVegIndicator] + muted SKU/code + active quantity badge or status pill
/// 2. Middle: Dish name (`w600`, max 2 lines)
/// 3. Bottom: Bold tabular price
class PgQuickMenuTile extends StatelessWidget {
  const PgQuickMenuTile({
    super.key,
    required this.item,
    required this.cartQty,
    this.currencySymbol = '₹',
    this.onTap,
    this.onLongPress,
    this.enableHaptics = false,
  });

  final MenuItem item;
  final int cartQty;
  final String currencySymbol;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool enableHaptics;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;
    final isAvailable = item.isAvailable;
    final inCart = cartQty > 0;
    final hasOptions = item.variants.isNotEmpty || item.addOns.isNotEmpty;
    final animDuration = PgMotion.duration(
      context,
      const Duration(milliseconds: 180),
    );

    final Color surfaceColor = inCart
        ? Color.alphaBlend(
            colors.primary.withValues(alpha: 0.09),
            colors.surfaceContainer,
          )
        : (isAvailable
            ? colors.surfaceContainer
            : colors.surfaceContainerLowest);
    final Color borderColor =
        inCart ? colors.primary : colors.outlineVariant;
    final double borderWidth = inCart ? 1.6 : 1.0;

    final skuLabel = item.sku.trim().isNotEmpty
        ? item.sku.trim()
        : (hasOptions ? 'OPTS' : '');

    return Opacity(
      opacity: isAvailable ? 1.0 : 0.55,
      child: PgPressable(
        enabled: isAvailable && onTap != null,
        pressedScale: 0.97,
        enableHaptics: enableHaptics,
        enableHoverTint: isAvailable,
        borderRadius: AppRadius.cardBorder,
        onTap: isAvailable ? onTap : null,
        onLongPress: isAvailable ? onLongPress : null,
        child: AnimatedContainer(
          duration: animDuration,
          curve: PgMotion.standardEasing,
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: surfaceColor,
            borderRadius: AppRadius.cardBorder,
            border: Border.all(color: borderColor, width: borderWidth),
            boxShadow: inCart
                ? tokens.subtleGlow(
                    colors.primary,
                    intensity: tokens.isDark ? 0.25 : 0.35,
                    reducedMotion: PgMotion.reduced(context),
                  )
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Top row: Veg indicator + muted SKU + floating circular qty badge
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  PgVegIndicator(dietaryType: item.dietaryType, size: 15),
                  if (skuLabel.isNotEmpty) ...[
                    const SizedBox(width: AppSpacing.xs + 2),
                    Expanded(
                      child: Text(
                        skuLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.monoSmall.copyWith(
                          fontSize: 11,
                          color: colors.onSurfaceVariant,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                      ),
                    ),
                  ] else
                    const Spacer(),
                  if (inCart)
                    AnimatedSwitcher(
                      duration: animDuration,
                      transitionBuilder: (child, anim) => ScaleTransition(
                        scale: CurvedAnimation(
                          parent: anim,
                          curve: PgMotion.springFastCurve,
                        ),
                        child: child,
                      ),
                      child: Container(
                        key: ValueKey<int>(cartQty),
                        constraints: const BoxConstraints(
                          minWidth: 24,
                          minHeight: 24,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.primary,
                          shape: cartQty < 10
                              ? BoxShape.circle
                              : BoxShape.rectangle,
                          borderRadius:
                              cartQty < 10 ? null : AppRadius.pillBorder,
                        ),
                        child: Text(
                          '$cartQty',
                          style: AppTextStyles.monoSmall.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.onPrimary,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                        ),
                      ),
                    )
                  else if (!isAvailable)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colors.errorContainer,
                        borderRadius: AppRadius.pillBorder,
                        border: Border.all(
                          color: colors.error.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        'Out',
                        style: AppTextStyles.label.copyWith(
                          fontSize: 10,
                          color: colors.error,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),

              // 2. Middle: Bold dish name (max 2 lines)
              Expanded(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                      height: 1.25,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),

              // 3. Bottom: Bold tabular price (+ subtle options cue when applicable)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Flexible(
                    child: Text(
                      PgFormatters.inr(
                        item.price,
                        symbol: currencySymbol,
                        trimZeroDecimals: true,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.monoMedium.copyWith(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                    ),
                  ),
                  if (hasOptions && isAvailable)
                    Padding(
                      padding: const EdgeInsets.only(left: AppSpacing.xs),
                      child: Text(
                        'Custom',
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 10.5,
                          color: inCart
                              ? colors.primary
                              : colors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
