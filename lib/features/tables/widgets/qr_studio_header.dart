import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';

/// Top header bar for the QR Studio with live LAN status, Web Preview,
/// Regenerate All, and dual-mode theme toggle.
class QrStudioHeader extends StatelessWidget {
  const QrStudioHeader({
    super.key,
    required this.isLanOnline,
    required this.onPreviewWebMenu,
    required this.onRegenerateAll,
    this.onTapLanOffline,
    this.compact = false,
  });

  final bool isLanOnline;
  final FutureOr<void> Function() onPreviewWebMenu;
  final FutureOr<void> Function() onRegenerateAll;
  final VoidCallback? onTapLanOffline;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;
    final statusColor = isLanOnline ? colors.primary : colors.secondary;

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'QR Studio',
          style: AppTextStyles.h1.copyWith(
            fontSize: compact ? 20 : 22,
            color: colors.onSurface,
          ),
        ),
        const SizedBox(height: 2),
        GestureDetector(
          onTap: isLanOnline ? null : onTapLanOffline,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: statusColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  isLanOnline
                      ? 'Table QR Designer & Printable Standees • LAN Ordering Active'
                      : 'Table QR Designer & Printable Standees • Start LAN Host to Accept Guest Scans',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(
                    color: isLanOnline
                        ? colors.onSurfaceVariant
                        : colors.secondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final actions = Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        PgButton(
          label: compact ? 'Preview' : 'Preview Web Menu',
          icon: LucideIcons.externalLink,
          variant: PgButtonVariant.outline,
          compact: true,
          actionKey: 'qr_preview_web',
          showSuccessFeedback: false,
          onPressedAsync: onPreviewWebMenu,
        ),
        PgButton(
          label: compact ? 'Regen All' : 'Regenerate All',
          icon: LucideIcons.refreshCw,
          variant: PgButtonVariant.outline,
          compact: true,
          actionKey: 'qr_regen_all',
          showSuccessFeedback: false,
          onPressedAsync: onRegenerateAll,
        ),
        const PgThemeToggleButton(compact: true),
      ],
    );

    if (compact) {
      return Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: colors.surfaceContainer,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: tokens.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: titleBlock),
                const SizedBox(width: AppSpacing.sm),
                const PgThemeToggleButton(compact: true),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                PgButton(
                  label: 'Preview Web Menu',
                  icon: LucideIcons.externalLink,
                  variant: PgButtonVariant.outline,
                  compact: true,
                  actionKey: 'qr_preview_web',
                  showSuccessFeedback: false,
                  onPressedAsync: onPreviewWebMenu,
                ),
                PgButton(
                  label: 'Regenerate All',
                  icon: LucideIcons.refreshCw,
                  variant: PgButtonVariant.outline,
                  compact: true,
                  actionKey: 'qr_regen_all',
                  showSuccessFeedback: false,
                  onPressedAsync: onRegenerateAll,
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.border),
      ),
      child: Row(
        children: [
          Expanded(child: titleBlock),
          const SizedBox(width: AppSpacing.md),
          actions,
        ],
      ),
    );
  }
}
