import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';

/// Contextual animated bar shown while `Bulk Edit` mode is active.
///
/// Every bulk mutation button is wrapped in anti-double-click [PgButton].
class MenuBulkActionBar extends StatelessWidget {
  const MenuBulkActionBar({
    super.key,
    required this.visible,
    required this.selectedCount,
    required this.totalVisibleCount,
    required this.onSelectAllVisible,
    required this.onClearSelection,
    required this.onMarkAvailable,
    required this.onMarkOutOfStock,
    required this.onMoveCategory,
    required this.onDone,
  });

  final bool visible;
  final int selectedCount;
  final int totalVisibleCount;
  final VoidCallback onSelectAllVisible;
  final VoidCallback onClearSelection;
  final FutureOr<void> Function() onMarkAvailable;
  final FutureOr<void> Function() onMarkOutOfStock;
  final FutureOr<void> Function() onMoveCategory;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final animDuration = PgMotion.duration(context, PgMotion.medium);

    return AnimatedSize(
      duration: animDuration,
      curve: PgMotion.emphasizedDecelerate,
      child: !visible
          ? const SizedBox.shrink()
          : Container(
              margin: const EdgeInsets.only(top: AppSpacing.sm),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.md,
              ),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: colors.primary.withValues(alpha: 0.45),
                ),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.sm,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primary.withValues(alpha: 0.16),
                          borderRadius: AppRadius.pillBorder,
                          border: Border.all(
                            color: colors.primary.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          '$selectedCount selected',
                          style: AppTextStyles.monoSmall.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w700,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      PgButton(
                        label: selectedCount == totalVisibleCount &&
                                totalVisibleCount > 0
                            ? 'Deselect All'
                            : 'Select All ($totalVisibleCount)',
                        variant: PgButtonVariant.ghost,
                        compact: true,
                        showSuccessFeedback: false,
                        onPressed: totalVisibleCount == 0
                            ? null
                            : (selectedCount == totalVisibleCount
                                  ? onClearSelection
                                  : onSelectAllVisible),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      PgButton(
                        label: 'Mark Available',
                        icon: LucideIcons.checkCircle2,
                        compact: true,
                        onPressed: selectedCount > 0 ? onMarkAvailable : null,
                      ),
                      PgButton(
                        label: 'Mark Out of Stock',
                        icon: LucideIcons.pauseCircle,
                        variant: PgButtonVariant.danger,
                        compact: true,
                        onPressed: selectedCount > 0 ? onMarkOutOfStock : null,
                      ),
                      PgButton(
                        label: 'Move Category',
                        icon: LucideIcons.folderInput,
                        variant: PgButtonVariant.outline,
                        compact: true,
                        showSuccessFeedback: false,
                        onPressed: selectedCount > 0 ? onMoveCategory : null,
                      ),
                      PgButton(
                        label: 'Done',
                        icon: LucideIcons.check,
                        variant: PgButtonVariant.outline,
                        compact: true,
                        showSuccessFeedback: false,
                        onPressed: onDone,
                      ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }
}
