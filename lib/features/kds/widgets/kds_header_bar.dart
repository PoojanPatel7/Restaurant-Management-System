import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';
import '../kds_audio_chime.dart';

/// Top header bar for the Kitchen Display System (KDS).
///
/// Displays the bold screen title, an isolated live clock/sync subtitle that
/// does not rebuild the ticket grid, and anti-double-click guarded controls
/// for Recall Last, History, Audio Chime Mute, and Fullscreen Focus Mode.
class KdsHeaderBar extends StatelessWidget {
  const KdsHeaderBar({
    super.key,
    required this.activeStationLabel,
    required this.lanStatus,
    required this.nowListenable,
    required this.chime,
    required this.historyCount,
    required this.canRecall,
    required this.isFullscreen,
    required this.onRecallLast,
    required this.onOpenHistory,
    required this.onToggleFullscreen,
  });

  final String activeStationLabel;
  final LanStatus lanStatus;
  final ValueListenable<DateTime> nowListenable;
  final KdsAudioChime chime;
  final int historyCount;
  final bool canRecall;
  final bool isFullscreen;
  final FutureOr<void> Function() onRecallLast;
  final VoidCallback onOpenHistory;
  final VoidCallback onToggleFullscreen;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;
    final width = MediaQuery.sizeOf(context).width;
    final isCompact = width < 720;
    final stackHeader = width < 1040;

    final syncLabel = lanStatus.isOnline
        ? (lanStatus.mode == AppMode.client
              ? 'Client Sync Active'
              : 'Host Sync Active')
        : 'Local Mode';

    final titleBlock = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: colors.primary.withValues(alpha: tokens.isDark ? 0.14 : 0.10),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: colors.primary.withValues(alpha: 0.40),
            ),
          ),
          alignment: Alignment.center,
          child: Icon(
            LucideIcons.chefHat,
            size: 19,
            color: colors.primary,
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Kitchen Display System (KDS)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.h1.copyWith(
                  fontSize: isCompact ? 18 : 21,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              _KdsIsolatedClockSubtitle(
                activeStationLabel: activeStationLabel,
                syncLabel: syncLabel,
                isSyncOnline: lanStatus.isOnline,
                nowListenable: nowListenable,
              ),
            ],
          ),
        ),
      ],
    );

    final controls = Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _HeaderActionButton(
          key: const ValueKey('kds_recall_last'),
          guardKey: 'kds_recall_last',
          icon: LucideIcons.undo2,
          label: 'Recall Last',
          tooltip: canRecall
              ? 'Reopen most recently dispatched ticket (Ctrl+Z)'
              : 'No recently bumped tickets to recall',
          enabled: canRecall,
          onTap: canRecall ? onRecallLast : null,
        ),
        _HeaderActionButton(
          key: const ValueKey('kds_history_toggle'),
          guardKey: 'kds_history_toggle',
          icon: LucideIcons.history,
          label: 'History ($historyCount)',
          tooltip: 'View completed & voided KOT history',
          badgeColor: historyCount > 0 ? colors.primary : null,
          onTap: onOpenHistory,
        ),
        ListenableBuilder(
          listenable: chime,
          builder: (context, _) {
            final isMuted = chime.isMuted;
            return _HeaderActionButton(
              key: const ValueKey('kds_mute_toggle'),
              guardKey: 'kds_mute_toggle',
              icon: isMuted ? LucideIcons.volumeX : LucideIcons.volume2,
              label: isMuted ? 'Audio: Muted' : 'Audio: Chime On',
              tooltip: isMuted
                  ? 'Unmute incoming KOT audio chime'
                  : 'Mute incoming KOT audio chime',
              iconColor: isMuted ? colors.secondary : colors.primary,
              highlightBorderColor: isMuted
                  ? colors.secondary.withValues(alpha: 0.45)
                  : colors.primary.withValues(alpha: 0.45),
              debounceCooldown: Duration.zero,
              onTap: chime.toggleMute,
            );
          },
        ),
        _HeaderActionButton(
          key: const ValueKey('kds_fullscreen_toggle'),
          guardKey: 'kds_fullscreen_toggle',
          icon: isFullscreen ? LucideIcons.minimize2 : LucideIcons.maximize2,
          label: isFullscreen ? 'Exit Fullscreen' : 'Fullscreen',
          tooltip: isFullscreen
              ? 'Restore sidebar navigation (Esc)'
              : 'Enter Kitchen Focus Mode (F11)',
          iconColor: isFullscreen ? colors.primary : colors.onSurface,
          highlightBorderColor: isFullscreen
              ? colors.primary.withValues(alpha: 0.55)
              : null,
          debounceCooldown: Duration.zero,
          onTap: onToggleFullscreen,
        ),
      ],
    );

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: isCompact ? AppSpacing.md : AppSpacing.lg,
        vertical: isFullscreen ? AppSpacing.sm : AppSpacing.md,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: isFullscreen ? double.infinity : 1640,
          ),
          child: stackHeader
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    titleBlock,
                    const SizedBox(height: AppSpacing.sm),
                    controls,
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: titleBlock),
                    const SizedBox(width: AppSpacing.md),
                    Flexible(flex: 0, child: controls),
                  ],
                ),
        ),
      ),
    );
  }
}

class _KdsIsolatedClockSubtitle extends StatelessWidget {
  const _KdsIsolatedClockSubtitle({
    required this.activeStationLabel,
    required this.syncLabel,
    required this.isSyncOnline,
    required this.nowListenable,
  });

  static final DateFormat _dateFormat = DateFormat('EEE, MMM d, y');

  final String activeStationLabel;
  final String syncLabel;
  final bool isSyncOnline;
  final ValueListenable<DateTime> nowListenable;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    return RepaintBoundary(
      child: ValueListenableBuilder<DateTime>(
        valueListenable: nowListenable,
        builder: (context, currentNow, _) {
          final local = currentNow.toLocal();
          final dateStr = _dateFormat.format(local);
          final timeStr = PgFormatters.time24(local);
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: isSyncOnline ? colors.primary : colors.secondary,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: AppSpacing.xs + 2),
              Flexible(
                child: Text(
                  '$activeStationLabel • $dateStr • $timeStr • $syncLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _HeaderActionButton extends StatelessWidget {
  const _HeaderActionButton({
    super.key,
    required this.guardKey,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.enabled = true,
    this.iconColor,
    this.highlightBorderColor,
    this.badgeColor,
    this.debounceCooldown = const Duration(milliseconds: 250),
  });

  final Object guardKey;
  final IconData icon;
  final String label;
  final String tooltip;
  final FutureOr<void> Function()? onTap;
  final bool enabled;
  final Color? iconColor;
  final Color? highlightBorderColor;
  final Color? badgeColor;
  final Duration debounceCooldown;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final radius = BorderRadius.circular(10);

    return Tooltip(
      message: tooltip,
      child: PgActionBuilder(
        guardKey: guardKey,
        debounceCooldown: debounceCooldown,
        showSuccessState: false,
        onAction: enabled ? onTap : null,
        builder: (context, actionState, isLocked, trigger) {
          final isProcessing = actionState == PgActionState.processing;
          final effectiveEnabled = enabled && trigger != null;
          final fg = effectiveEnabled
              ? colors.onSurface
              : colors.onSurfaceVariant.withValues(alpha: 0.55);
          final effectiveIconColor = effectiveEnabled
              ? (iconColor ?? colors.onSurface)
              : fg;
          final borderColor = isProcessing
              ? colors.primary
              : (effectiveEnabled
                    ? (highlightBorderColor ?? colors.outlineVariant)
                    : colors.outlineVariant.withValues(alpha: 0.55));

          return Material(
            color: colors.surfaceContainer,
            borderRadius: radius,
            child: InkWell(
              onTap: trigger,
              borderRadius: radius,
              child: Container(
                constraints: const BoxConstraints(minHeight: 40),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xs + 3,
                ),
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: borderColor,
                    width: isProcessing ? 1.5 : 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isProcessing)
                      SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            colors.primary,
                          ),
                        ),
                      )
                    else
                      Icon(icon, size: 15, color: effectiveIconColor),
                    const SizedBox(width: AppSpacing.xs + 2),
                    Text(
                      label,
                      style: AppTextStyles.caption.copyWith(
                        color: fg,
                        fontWeight: FontWeight.w600,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                    ),
                    if (badgeColor != null) ...[
                      const SizedBox(width: AppSpacing.xs),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: badgeColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
