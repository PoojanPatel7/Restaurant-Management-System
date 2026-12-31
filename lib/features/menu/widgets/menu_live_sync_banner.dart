import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';

/// Prominent Apple HIG banner shown in Menu Manager whenever any menu change
/// (item added, edited, deleted, price/stock/category updated) is queued and
/// ready to be pushed to the Live Hosted Web Menu in a single click.
class MenuLiveSyncBanner extends StatelessWidget {
  const MenuLiveSyncBanner({
    super.key,
    required this.pendingChanges,
    required this.liveMenuVersion,
    required this.totalItems,
    required this.availableItems,
    required this.hostedUrl,
    required this.hideUnavailableOnWebMenu,
    required this.isPushing,
    required this.canEditMenu,
    required this.onPushAllChanges,
    required this.onToggleHideUnavailable,
    this.isCloudHybrid = false,
  });

  final List<String> pendingChanges;
  final int liveMenuVersion;
  final int totalItems;
  final int availableItems;
  final String hostedUrl;
  final bool hideUnavailableOnWebMenu;
  final bool isPushing;
  final bool canEditMenu;
  final Future<void> Function() onPushAllChanges;
  final Future<void> Function(bool value) onToggleHideUnavailable;
  final bool isCloudHybrid;

  bool get _shouldShow =>
      canEditMenu &&
      (isCloudHybrid ||
          pendingChanges.isNotEmpty ||
          (liveMenuVersion == 0 && totalItems > 0));

  Future<void> _openReviewDialog(BuildContext context) async {
    final tokens = context.pgTokens;
    var localHideUnavailable = hideUnavailableOnWebMenu;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Dialog(
          backgroundColor: tokens.surfaceCard,
          insetPadding: const EdgeInsets.all(AppSpacing.lg),
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.cardBorder,
            side: BorderSide(color: tokens.hairlineBorder),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540, maxHeight: 620),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xl,
                    vertical: AppSpacing.lg,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surfaceLow,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(AppRadius.card),
                    ),
                    border: Border(
                      bottom: BorderSide(color: tokens.hairlineBorder),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: tokens.primaryTint,
                          borderRadius: AppRadius.controlBorder,
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          LucideIcons.globe,
                          size: 18,
                          color: tokens.primary,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Pending Live Web Menu Changes',
                              style: AppTextStyles.h3.copyWith(
                                color: tokens.textPrimary,
                              ),
                            ),
                            Text(
                              '$availableItems of $totalItems dishes currently available · $hostedUrl',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: Icon(
                          LucideIcons.x,
                          size: 18,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(AppSpacing.xl),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (pendingChanges.isEmpty)
                          Text(
                            'Your full menu ($totalItems dishes) has not been published to Live Web Hosting yet. Push now so guests scanning table QR codes see your live menu.',
                            style: AppTextStyles.body.copyWith(
                              color: tokens.textSecondary,
                            ),
                          )
                        else ...[
                          Text(
                            '${pendingChanges.length} queued change${pendingChanges.length == 1 ? '' : 's'} will go live immediately:',
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: tokens.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          for (final change in pendingChanges)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: tokens.primary,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(
                                    child: Text(
                                      change,
                                      style: AppTextStyles.body.copyWith(
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                        const SizedBox(height: AppSpacing.md),
                        Container(
                          decoration: BoxDecoration(
                            color: tokens.surfaceLow,
                            borderRadius: AppRadius.controlBorder,
                            border: Border.all(color: tokens.hairlineBorder),
                          ),
                          child: SwitchListTile.adaptive(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                              vertical: 2,
                            ),
                            activeThumbColor: tokens.primary,
                            title: Text(
                              'Hide Out-of-Stock Items on Web Menu',
                              style: AppTextStyles.bodyMedium.copyWith(
                                color: tokens.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              localHideUnavailable
                                  ? 'Unavailable dishes are completely hidden from guests.'
                                  : 'Unavailable dishes stay visible with a "Sold Out" badge.',
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.textSecondary,
                              ),
                            ),
                            value: localHideUnavailable,
                            onChanged: (v) {
                              setModalState(() => localHideUnavailable = v);
                              unawaited(onToggleHideUnavailable(v));
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xl,
                    vertical: AppSpacing.md,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surfaceLow,
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(AppRadius.card),
                    ),
                    border: Border(
                      top: BorderSide(color: tokens.hairlineBorder),
                    ),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      PgButton(
                        label: 'Later',
                        variant: PgButtonVariant.outline,
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                      PgButton(
                        label: 'Push All to Live Web',
                        icon: LucideIcons.cloudUpload,
                        isLoading: isPushing,
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          unawaited(onPushAllChanges());
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    return AnimatedSize(
      duration: PgMotion.duration(context, const Duration(milliseconds: 220)),
      curve: PgMotion.standardEasing,
      child: !_shouldShow
          ? const SizedBox.shrink()
          : isCloudHybrid
          ? Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Container(
                key: const Key('menu_cloud_live_indicator'),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: tokens.successTint,
                  borderRadius: AppRadius.controlBorder,
                  border: Border.all(
                    color: tokens.success.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.cloudCheck,
                      size: 16,
                      color: tokens.success,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'Synced live with Dawatos Cloud · $availableItems of $totalItems dishes live on QR menus',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Container(
                key: const Key('menu_live_sync_banner'),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.md,
                ),
                decoration: BoxDecoration(
                  color: pendingChanges.isNotEmpty
                      ? tokens.secondaryTint
                      : tokens.primaryTint,
                  borderRadius: AppRadius.cardBorder,
                  border: Border.all(
                    color: (pendingChanges.isNotEmpty
                            ? tokens.secondary
                            : tokens.primary)
                        .withValues(alpha: 0.45),
                  ),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isCompact = constraints.maxWidth < 740;
                    final accent = pendingChanges.isNotEmpty
                        ? tokens.secondary
                        : tokens.primary;
                    final headline = pendingChanges.isNotEmpty
                        ? '${pendingChanges.length} Menu Change${pendingChanges.length == 1 ? '' : 's'} Ready to Push to Live Web'
                        : 'Publish Menu to Live Web Hosting';
                    final previewText = pendingChanges.isNotEmpty
                        ? pendingChanges.reversed.take(2).join(' · ')
                        : '$availableItems of $totalItems dishes ready to go live on $hostedUrl';

                    final infoRow = Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: accent.withValues(
                              alpha: tokens.isDark ? 0.22 : 0.14,
                            ),
                            borderRadius: AppRadius.controlBorder,
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            LucideIcons.cloudUpload,
                            size: 18,
                            color: accent,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                headline,
                                style: AppTextStyles.bodyMedium.copyWith(
                                  color: tokens.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                previewText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.caption.copyWith(
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );

                    final actions = Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (pendingChanges.isNotEmpty)
                          PgButton(
                            key: const Key('menu_review_changes_btn'),
                            label: 'Review (${pendingChanges.length})',
                            icon: LucideIcons.listChecks,
                            variant: PgButtonVariant.outline,
                            compact: true,
                            onPressed: isPushing
                                ? null
                                : () => _openReviewDialog(context),
                          ),
                        PgButton(
                          key: const Key('menu_push_live_web_btn'),
                          label: pendingChanges.isNotEmpty
                              ? 'Push All Changes to Live Web (${pendingChanges.length})'
                              : 'Publish Menu to Live Web',
                          icon: LucideIcons.cloudUpload,
                          compact: true,
                          isLoading: isPushing,
                          onPressed: isPushing
                              ? null
                              : () {
                                  unawaited(onPushAllChanges());
                                },
                        ),
                      ],
                    );

                    if (isCompact) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          infoRow,
                          const SizedBox(height: AppSpacing.md),
                          actions,
                        ],
                      );
                    }

                    return Row(
                      children: [
                        Expanded(child: infoRow),
                        const SizedBox(width: AppSpacing.md),
                        actions,
                      ],
                    );
                  },
                ),
              ),
            ),
    );
  }
}
