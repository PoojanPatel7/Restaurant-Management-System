import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';

/// Shared Apple HIG color, icon, and visual components for Stock Management.
abstract final class StockUiKit {
  static Color statusColor(StockHealthStatus status, PgDesignTokens tokens) {
    return switch (status) {
      StockHealthStatus.outOfStock => tokens.danger,
      StockHealthStatus.lowStock =>
        tokens.isDark ? const Color(0xFFFF9F0A) : const Color(0xFFD97706),
      StockHealthStatus.inStock => tokens.success,
    };
  }

  static Color movementColor(StockMovementType type, double delta, PgDesignTokens tokens) {
    if (type == StockMovementType.waste) return tokens.danger;
    if (type == StockMovementType.returnSupplier) {
      return tokens.isDark ? const Color(0xFFAF52DE) : const Color(0xFF7C3AED);
    }
    if (delta > 0) return tokens.success;
    if (delta < 0) {
      return tokens.isDark ? const Color(0xFFFF9F0A) : const Color(0xFFD97706);
    }
    return tokens.primary;
  }

  static IconData movementIcon(StockMovementType type, double delta) {
    return switch (type) {
      StockMovementType.stockIn => LucideIcons.arrowDownLeft,
      StockMovementType.stockOut || StockMovementType.saleDeduct =>
        LucideIcons.arrowUpRight,
      StockMovementType.waste => LucideIcons.trash2,
      StockMovementType.returnSupplier => LucideIcons.undo2,
      StockMovementType.auditAdjust =>
        delta >= 0 ? LucideIcons.slidersHorizontal : LucideIcons.slidersHorizontal,
    };
  }

  static Color categoryAccent(String category) {
    final lower = category.toLowerCase();
    if (lower.contains('dairy') || lower.contains('cheese')) {
      return const Color(0xFF007AFF);
    }
    if (lower.contains('produce') || lower.contains('veg')) {
      return const Color(0xFF34C759);
    }
    if (lower.contains('meat') || lower.contains('poultry')) {
      return const Color(0xFFFF3B30);
    }
    if (lower.contains('grain') || lower.contains('flour')) {
      return const Color(0xFFD97706);
    }
    if (lower.contains('spice') || lower.contains('oil')) {
      return const Color(0xFFFF9500);
    }
    if (lower.contains('beverage') || lower.contains('coffee')) {
      return const Color(0xFF5856D6);
    }
    if (lower.contains('bakery') || lower.contains('frozen')) {
      return const Color(0xFFAF52DE);
    }
    if (lower.contains('pack') || lower.contains('suppl')) {
      return const Color(0xFF008771);
    }
    return const Color(0xFF0071E3);
  }

  static IconData categoryIcon(String category) {
    final lower = category.toLowerCase();
    if (lower.contains('dairy') || lower.contains('cheese')) {
      return LucideIcons.milk;
    }
    if (lower.contains('produce') || lower.contains('veg')) {
      return LucideIcons.leaf;
    }
    if (lower.contains('meat') || lower.contains('poultry')) {
      return LucideIcons.drumstick;
    }
    if (lower.contains('grain') || lower.contains('flour')) {
      return LucideIcons.wheat;
    }
    if (lower.contains('spice') || lower.contains('oil')) {
      return LucideIcons.flame;
    }
    if (lower.contains('beverage') || lower.contains('coffee')) {
      return LucideIcons.coffee;
    }
    if (lower.contains('bakery') || lower.contains('frozen')) {
      return LucideIcons.snowflake;
    }
    if (lower.contains('pack') || lower.contains('suppl')) {
      return LucideIcons.box;
    }
    return LucideIcons.package;
  }

  static String formatShortAgo(DateTime dt, {DateTime? now}) {
    final ref = (now ?? DateTime.now()).toUtc();
    final diff = ref.difference(dt.toUtc());
    if (diff.isNegative || diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${dt.toLocal().day}/${dt.toLocal().month}';
  }

  /// Generates a clean SKU code such as `STK-DRY-019`.
  static String suggestSku(String category, int existingCount) {
    final clean = category.replaceAll(RegExp(r'[^A-Za-z]'), '').toUpperCase();
    final prefix = clean.length >= 3
        ? clean.substring(0, 3)
        : clean.padRight(3, 'X');
    return 'STK-$prefix-${(existingCount + 1).toString().padLeft(3, '0')}';
  }
}

/// Crisp Apple horizontal fill gauge displaying current stock level vs Par target.
class StockLevelBar extends StatelessWidget {
  const StockLevelBar({
    super.key,
    required this.ratio,
    required this.color,
    this.height = 6,
  });

  final double ratio;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final clamped = ratio.clamp(0.0, 1.0);
    final track = tokens.isDark ? tokens.surfaceElevated : tokens.surfaceLowest;
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            ColoredBox(color: track, child: const SizedBox.expand()),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(end: clamped),
              duration: PgMotion.duration(
                context,
                const Duration(milliseconds: 340),
              ),
              curve: Curves.easeOutCubic,
              builder: (context, val, _) => FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: val.clamp(0.0, 1.0),
                child: Container(
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact tactile Apple `−` / `+` circular micro-stepper button for direct stock ops.
class StockQuickStepButton extends StatelessWidget {
  const StockQuickStepButton({
    super.key,
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onTap,
    this.size = 30,
    this.disabled = false,
  });

  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback? onTap;
  final double size;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final effectiveColor = disabled ? tokens.textMuted : color;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: disabled ? null : onTap,
          borderRadius: BorderRadius.circular(999),
          child: AnimatedContainer(
            duration: PgMotion.duration(
              context,
              const Duration(milliseconds: 140),
            ),
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: effectiveColor.withValues(
                alpha: disabled ? 0.08 : (tokens.isDark ? 0.22 : 0.12),
              ),
              shape: BoxShape.circle,
              border: Border.all(
                color: effectiveColor.withValues(
                  alpha: disabled ? 0.16 : 0.34,
                ),
              ),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: size * 0.48, color: effectiveColor),
          ),
        ),
      ),
    );
  }
}
