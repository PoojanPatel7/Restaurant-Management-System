import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import 'held_bills_sheet.dart';

/// Top header bar for Direct Bill featuring live next-bill numbering,
/// `Takeaway / Counter / Delivery` segmented switch, `Held (n)` trigger, and
/// [PgThemeToggleButton].
class DirectBillHeader extends StatelessWidget {
  const DirectBillHeader({
    super.key,
    required this.nextBillNumber,
    required this.channel,
    required this.heldCount,
    required this.isBusy,
    required this.onChannelChanged,
    required this.onOpenHeldBills,
  });

  final String nextBillNumber;
  final DirectBillOrderChannel channel;
  final int heldCount;
  final bool isBusy;
  final ValueChanged<DirectBillOrderChannel> onChannelChanged;
  final VoidCallback onOpenHeldBills;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final width = MediaQuery.sizeOf(context).width;
    final isPhone = width < 760;

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Direct Bill',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.h1.copyWith(
            fontSize: isPhone ? 20 : 22,
            fontWeight: FontWeight.w700,
            color: colors.onSurface,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Quick Counter & Takeaway Billing • Next Bill #$nextBillNumber',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.caption.copyWith(
            color: colors.onSurfaceVariant,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
      ],
    );

    final channelSwitch = _ChannelSegmentedSwitch(
      channel: channel,
      enabled: !isBusy,
      expandSegments: isPhone,
      onChanged: onChannelChanged,
    );

    final heldButton = _HeldBillsButton(
      heldCount: heldCount,
      enabled: !isBusy,
      compact: isPhone,
      onTap: onOpenHeldBills,
    );

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isPhone ? AppSpacing.md : AppSpacing.lg,
        vertical: isPhone ? AppSpacing.sm + 2 : AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: isPhone
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(child: titleBlock),
                    const SizedBox(width: AppSpacing.sm),
                    const PgThemeToggleButton(),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(child: channelSwitch),
                    const SizedBox(width: AppSpacing.sm),
                    heldButton,
                  ],
                ),
              ],
            )
          : Row(
              children: [
                Expanded(child: titleBlock),
                const SizedBox(width: AppSpacing.md),
                channelSwitch,
                const SizedBox(width: AppSpacing.sm),
                heldButton,
                const SizedBox(width: AppSpacing.sm),
                const PgThemeToggleButton(),
              ],
            ),
    );
  }
}

class _ChannelSegmentedSwitch extends StatelessWidget {
  const _ChannelSegmentedSwitch({
    required this.channel,
    required this.enabled,
    required this.expandSegments,
    required this.onChanged,
  });

  final DirectBillOrderChannel channel;
  final bool enabled;
  final bool expandSegments;
  final ValueChanged<DirectBillOrderChannel> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final duration = PgMotion.duration(context, PgMotion.fast);

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        mainAxisSize: expandSegments ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (final item in DirectBillOrderChannel.values)
            if (expandSegments)
              Expanded(child: _buildSegment(context, colors, duration, item))
            else
              _buildSegment(context, colors, duration, item),
        ],
      ),
    );
  }

  Widget _buildSegment(
    BuildContext context,
    ColorScheme colors,
    Duration duration,
    DirectBillOrderChannel item,
  ) {
    return PgPressable(
      enabled: enabled,
      pressedScale: 0.96,
      enableHoverTint: false,
      borderRadius: BorderRadius.circular(9),
      onTap: enabled ? () => onChanged(item) : null,
      child: AnimatedContainer(
        duration: duration,
        curve: PgMotion.standardEasing,
        constraints: const BoxConstraints(minHeight: 42),
        padding: EdgeInsets.symmetric(
          horizontal: expandSegments ? AppSpacing.xs + 2 : AppSpacing.md,
          vertical: AppSpacing.xs + 2,
        ),
        decoration: BoxDecoration(
          color: channel == item ? colors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        alignment: Alignment.center,
        child: Text(
          item.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.caption.copyWith(
            fontSize: expandSegments ? 12 : 12.5,
            fontWeight: channel == item ? FontWeight.w700 : FontWeight.w600,
            color: channel == item ? colors.onPrimary : colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _HeldBillsButton extends StatelessWidget {
  const _HeldBillsButton({
    required this.heldCount,
    required this.enabled,
    required this.compact,
    required this.onTap,
  });

  final int heldCount;
  final bool enabled;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final hasHeld = heldCount > 0;

    return PgPressable(
      key: const ValueKey('direct_bill_held_btn'),
      enabled: enabled,
      pressedScale: 0.97,
      borderRadius: AppRadius.controlBorder,
      onTap: enabled ? onTap : null,
      child: Container(
        constraints: const BoxConstraints(
          minHeight: AppSpacing.minTouchTarget,
        ),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? AppSpacing.sm + 2 : AppSpacing.md,
          vertical: AppSpacing.xs + 2,
        ),
        decoration: BoxDecoration(
          color: hasHeld ? colors.secondaryContainer : colors.surfaceContainer,
          borderRadius: AppRadius.controlBorder,
          border: Border.all(
            color: hasHeld
                ? colors.secondary.withValues(alpha: 0.55)
                : colors.outlineVariant,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.pauseCircle,
              size: 16,
              color: hasHeld ? colors.secondary : colors.onSurfaceVariant,
            ),
            const SizedBox(width: AppSpacing.xs + 2),
            Text(
              'Held ($heldCount)',
              style: AppTextStyles.caption.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: hasHeld ? colors.secondary : colors.onSurface,
                fontFeatures: AppTextStyles.tabular,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
