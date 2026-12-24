import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../providers/app_providers.dart';
import '../theme/plategrid_theme.dart';
import 'pg_async_action.dart';
import 'pg_theme_reveal.dart';

/// Compact Light/Dark theme switcher wired to [PgThemeReveal.trigger] and
/// [themeModeProvider] for zero-jank circular liquid reveal transitions.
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
    final iconColor = isDark ? colors.secondary : colors.primary;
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
          showProgressBar: false,
          child: Container(
            constraints: BoxConstraints(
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
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  isDark ? LucideIcons.sun : LucideIcons.moon,
                  size: 18,
                  color: iconColor,
                ),
                if (!compact) ...[
                  const SizedBox(width: AppSpacing.xs + 2),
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
