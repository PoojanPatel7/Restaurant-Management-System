import 'package:flutter/material.dart';

import '../theme/plategrid_theme.dart';

/// Surface card following PlateGrid geometry (`14px` radius, `1px` border).
class PgCard extends StatelessWidget {
  const PgCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.onTap,
    this.borderColor,
    this.backgroundColor,
    this.isDark,
    this.isSelected = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? borderColor;
  final Color? backgroundColor;
  final bool? isDark;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final dark = isDark ?? Theme.of(context).brightness == Brightness.dark;
    final bg =
        backgroundColor ??
        (dark ? AppColors.elevatedObsidian : AppColors.pureSurface);
    final effectiveBorder =
        borderColor ??
        (isSelected
            ? AppColors.burntSaffron
            : (dark ? AppColors.borderDark : AppColors.borderLight));

    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(
          color: effectiveBorder,
          width: isSelected ? 1.5 : 1,
        ),
      ),
      child: Padding(padding: padding, child: child),
    );

    if (onTap == null) return card;

    return Material(
      color: Colors.transparent,
      borderRadius: AppRadius.cardBorder,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.cardBorder,
        child: card,
      ),
    );
  }
}
