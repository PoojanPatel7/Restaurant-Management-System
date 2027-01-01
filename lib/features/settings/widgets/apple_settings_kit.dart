import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/navigation/app_router.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';

/// Shared Apple-style `< Settings` navigation bar placed at the top of every
/// dedicated settings sub-page so users can return cleanly to `/settings`.
class AppleSettingsBackBar extends StatelessWidget {
  const AppleSettingsBackBar({
    super.key,
    required this.currentTitle,
    this.backLabel = 'Settings',
    this.backRoute = AppRoutes.settings,
    this.trailing,
    this.onBack,
  });

  final String currentTitle;
  final String backLabel;
  final String backRoute;
  final Widget? trailing;
  final VoidCallback? onBack;

  void _handleBack(BuildContext context) {
    if (onBack != null) {
      onBack!();
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(backRoute);
      return;
    }
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Row(
      children: [
        PgPressable(
          key: const Key('settings_back_btn'),
          onTap: () => _handleBack(context),
          borderRadius: AppRadius.pillBorder,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: tokens.surfaceCard,
              borderRadius: AppRadius.pillBorder,
              border: Border.all(color: tokens.hairlineBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.chevronLeft,
                  size: 16,
                  color: tokens.primary,
                ),
                const SizedBox(width: 4),
                Text(
                  backLabel,
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: tokens.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        Icon(
          LucideIcons.chevronRight,
          size: 13,
          color: tokens.textMuted,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            currentTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.caption.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: tokens.textSecondary,
            ),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          Flexible(fit: FlexFit.loose, child: trailing!),
        ],
      ],
    );
  }
}

/// Calm Apple-style hero header card with tinted squircle icon, crisp title,
/// subtitle, and optional status pills / action buttons.
class AppleSettingsHeroCard extends StatelessWidget {
  const AppleSettingsHeroCard({
    super.key,
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.subtitle,
    this.customLeading,
    this.badges = const [],
    this.actions = const [],
  });

  final IconData icon;
  final Color accentColor;
  final String title;
  final String subtitle;
  final Widget? customLeading;
  final List<Widget> badges;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 680;
        final leading = customLeading ??
            Container(
              width: compact ? 48 : 56,
              height: compact ? 48 : 56,
              decoration: BoxDecoration(
                color: accentColor.withValues(
                  alpha: tokens.isDark ? 0.22 : 0.12,
                ),
                borderRadius: BorderRadius.circular(compact ? 14 : 16),
                border: Border.all(
                  color: accentColor.withValues(alpha: 0.28),
                ),
              ),
              alignment: Alignment.center,
              child: Icon(
                icon,
                size: compact ? 22 : 26,
                color: accentColor,
              ),
            );

        final textBlock = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  title,
                  style: AppTextStyles.display.copyWith(
                    fontSize: compact ? 22 : 26,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                    color: tokens.textPrimary,
                  ),
                ),
                ...badges,
              ],
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: AppTextStyles.body.copyWith(
                fontSize: 13.5,
                height: 1.4,
                color: tokens.textSecondary,
              ),
            ),
          ],
        );

        return Container(
          padding: EdgeInsets.all(compact ? 18 : 22),
          decoration: BoxDecoration(
            color: tokens.surfaceCard,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: tokens.hairlineBorder),
          ),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        leading,
                        const SizedBox(width: 14),
                        Expanded(child: textBlock),
                      ],
                    ),
                    if (actions.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: actions,
                      ),
                    ],
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    leading,
                    const SizedBox(width: 18),
                    Expanded(child: textBlock),
                    if (actions.isNotEmpty) ...[
                      const SizedBox(width: 16),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: actions,
                      ),
                    ],
                  ],
                ),
        );
      },
    );
  }
}

/// Authentic iOS / macOS grouped inset card section with subtle uppercase
/// section header and rounded-20 surface.
class AppleSettingsGroup extends StatelessWidget {
  const AppleSettingsGroup({
    super.key,
    required this.title,
    this.footer,
    this.trailing,
    required this.children,
    this.padding,
    this.showDividers = true,
    this.dividerIndent = 58,
  });

  final String title;
  final String? footer;
  final Widget? trailing;
  final List<Widget> children;
  final EdgeInsetsGeometry? padding;
  final bool showDividers;
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title.toUpperCase(),
                  style: AppTextStyles.label.copyWith(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.75,
                    color: tokens.textMuted,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
        ),
        Container(
          padding: padding,
          decoration: BoxDecoration(
            color: tokens.surfaceCard,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: tokens.hairlineBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                children[i],
                if (showDividers && i < children.length - 1)
                  Divider(
                    height: 1,
                    indent: dividerIndent,
                    endIndent: 16,
                    color: tokens.hairlineBorder,
                  ),
              ],
            ],
          ),
        ),
        if (footer != null && footer!.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 7, 8, 0),
            child: Text(
              footer!,
              style: AppTextStyles.caption.copyWith(
                fontSize: 12,
                color: tokens.textMuted,
                height: 1.35,
              ),
            ),
          ),
      ],
    );
  }
}

/// Interactive iOS/macOS Settings navigation row with colorful squircle icon,
/// title, subtitle, optional trailing value/status badge, and chevron.
class AppleSettingsLinkTile extends StatefulWidget {
  const AppleSettingsLinkTile({
    super.key,
    required this.icon,
    required this.iconBg,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailingValue,
    this.trailingBadge,
    this.showAttentionDot = false,
  });

  final IconData icon;
  final Color iconBg;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? trailingValue;
  final Widget? trailingBadge;
  final bool showAttentionDot;

  @override
  State<AppleSettingsLinkTile> createState() => _AppleSettingsLinkTileState();
}

class _AppleSettingsLinkTileState extends State<AppleSettingsLinkTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: PgMotion.duration(context, const Duration(milliseconds: 140)),
          curve: Curves.easeOutCubic,
          color: _hovered
              ? tokens.surfaceLowest.withValues(alpha: tokens.isDark ? 0.65 : 0.85)
              : Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: widget.iconBg,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    alignment: Alignment.center,
                    child: Icon(widget.icon, size: 17, color: Colors.white),
                  ),
                  if (widget.showAttentionDot)
                    Positioned(
                      right: -3,
                      top: -3,
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFF9500),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: tokens.surfaceCard,
                            width: 1.8,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 12.2,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.trailingBadge != null) ...[
                const SizedBox(width: 10),
                widget.trailingBadge!,
              ] else if (widget.trailingValue != null &&
                  widget.trailingValue!.isNotEmpty) ...[
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Text(
                    widget.trailingValue!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: tokens.textMuted,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 8),
              Icon(
                LucideIcons.chevronRight,
                size: 16,
                color: tokens.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact Apple pill badge for legal status, sync health, or feature flags.
class AppleStatusPill extends StatelessWidget {
  const AppleStatusPill({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.showDot = false,
  });

  final String label;
  final Color color;
  final IconData? icon;
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: tokens.isDark ? 0.22 : 0.12),
        borderRadius: AppRadius.pillBorder,
        border: Border.all(
          color: color.withValues(alpha: tokens.isDark ? 0.42 : 0.28),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
          ] else if (icon != null) ...[
            Icon(icon, size: 12.5, color: color),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                fontSize: 11.8,
                fontWeight: FontWeight.w700,
                color: color,
                fontFeatures: AppTextStyles.tabular,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact rounded-18 metric card for settings dashboards.
class AppleSettingsMetricTile extends StatelessWidget {
  const AppleSettingsMetricTile({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.accentColor,
    this.subtitle,
  });

  final String label;
  final String value;
  final IconData? icon;
  final Color? accentColor;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final color = accentColor ?? tokens.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: tokens.isDark ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 13, color: color),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.h2.copyWith(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: tokens.textPrimary,
              fontFeatures: AppTextStyles.tabular,
            ),
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                fontSize: 11.5,
                color: tokens.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Clean Apple switch row for inset grouped settings panels.
class AppleSettingsSwitchRow extends StatelessWidget {
  const AppleSettingsSwitchRow({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: tokens.isDark ? 0.22 : 0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 17, color: iconColor),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 12,
                    color: tokens.textSecondary,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch.adaptive(
            value: value,
            activeTrackColor: tokens.primary,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}
