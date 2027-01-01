import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../providers/app_providers.dart';
import '../theme/plategrid_theme.dart';
import 'pg_async_action.dart';
import 'pg_theme_reveal.dart';

/// Animated Sun ↔ Moon icon glyph styled strictly in PlateGrid's
/// Agave Teal (`#008771`/`#00D6B4`) & Antique Brass (`#B68524`/`#DCA52E`)
/// palette. Settles cleanly with zero infinite tickers.
class PgThemeToggleIcon extends StatelessWidget {
  const PgThemeToggleIcon({
    super.key,
    required this.isDark,
    this.size = 16,
  });

  final bool isDark;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = PgThemeRevealPalette.iconColorFor(isDark: isDark);
    final duration = PgMotion.duration(context, PgMotion.medium);

    final icon = Icon(
      isDark ? LucideIcons.sun : LucideIcons.moon,
      key: ValueKey<bool>(isDark),
      size: size,
      color: color,
    );

    if (duration == Duration.zero) {
      return icon;
    }

    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: PgMotion.emphasizedDecelerate,
      switchOutCurve: PgMotion.emphasizedAccelerate,
      transitionBuilder: (child, animation) {
        final turns = Tween<double>(
          begin: isDark ? -0.18 : 0.18,
          end: 0.0,
        ).animate(animation);
        final scale = Tween<double>(begin: 0.72, end: 1.0).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: RotationTransition(
            turns: turns,
            child: ScaleTransition(scale: scale, child: child),
          ),
        );
      },
      child: icon,
    );
  }
}

/// Compact Light/Dark theme switcher wired to [PgThemeReveal.trigger] and
/// [themeModeProvider] for silky 60/120 FPS liquid circular reveal transitions.
class PgThemeToggleButton extends ConsumerWidget {
  const PgThemeToggleButton({
    super.key,
    this.compact = true,
    this.onToggleOverride,
  });

  /// When `true` (default), renders a `48x48` icon-only pill button.
  /// When `false`, includes a short `"Light"` / `"Dark"` label.
  final bool compact;

  /// Optional custom toggle callback (defaults to toggling [themeModeProvider]).
  final VoidCallback? onToggleOverride;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;
    final isDark = tokens.isDark;
    final accentColor = PgThemeRevealPalette.iconColorFor(isDark: isDark);
    final badgeTint = PgThemeRevealPalette.iconBadgeTintFor(isDark: isDark);
    final borderTint = PgThemeRevealPalette.borderTintFor(isDark: isDark);
    final label = isDark ? 'Light' : 'Dark';

    void performToggle() {
      if (onToggleOverride != null) {
        onToggleOverride!();
        return;
      }
      ref
          .read(themeModeProvider.notifier)
          .toggle(platformBrightness: MediaQuery.platformBrightnessOf(context));
    }

    return Tooltip(
      message: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
      child: Builder(
        builder: (btnCtx) => PgAsyncInkWell(
          onTap: () => PgThemeReveal.trigger(
            btnCtx,
            targetBrightness: isDark ? Brightness.light : Brightness.dark,
            onSwitchTheme: performToggle,
          ),
          debounceCooldown: Duration.zero,
          borderRadius: AppRadius.pillBorder,
          hoverColor: accentColor.withValues(alpha: 0.10),
          showProgressBar: false,
          child: Container(
            constraints: const BoxConstraints(
              minWidth: AppSpacing.minTouchTarget,
              minHeight: AppSpacing.minTouchTarget,
            ),
            padding: EdgeInsets.symmetric(
              horizontal: compact ? AppSpacing.sm + 2 : AppSpacing.md,
              vertical: AppSpacing.xs + 2,
            ),
            decoration: BoxDecoration(
              color: colors.surfaceContainer,
              borderRadius: AppRadius.pillBorder,
              border: Border.all(color: borderTint),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: badgeTint,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: PgThemeToggleIcon(isDark: isDark, size: 16),
                ),
                if (!compact) ...[
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    label,
                    style: AppTextStyles.caption.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
