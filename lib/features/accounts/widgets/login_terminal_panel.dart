import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';

/// Left-hand terminal identity & live cloud telemetry panel for wide
/// desktop/tablet split-screen login, paired with a compact header for narrow
/// viewports.
class LoginTerminalPanel extends StatelessWidget {
  const LoginTerminalPanel({
    super.key,
    required this.restaurantName,
    required this.stationName,
    required this.cloudStatus,
    required this.activeTablesCount,
    required this.totalTablesCount,
    required this.openKotsCount,
    required this.onCloudPillTap,
    required this.onPairTerminalTap,
    required this.onRePairTap,
  });

  final String restaurantName;
  final String stationName;
  final CloudSyncStatus cloudStatus;
  final int activeTablesCount;
  final int totalTablesCount;
  final int openKotsCount;
  final VoidCallback onCloudPillTap;
  final VoidCallback onPairTerminalTap;
  final VoidCallback onRePairTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final isCloudLive =
        cloudStatus.mode == AppMode.cloudOnline && cloudStatus.isOnline;
    final isPairedOffline = cloudStatus.isPaired && !isCloudLive;
    final endpointText = cloudStatus.isPaired
        ? cloudStatus.displayEndpoint
        : 'Local Standalone Store';

    final statusColor = isCloudLive
        ? tokens.lanOnlineColor
        : (cloudStatus.isPaired
              ? tokens.lanWarningColor
              : tokens.lanOfflineColor);

    final String statusHeadline;
    final String statusSublabel;
    if (isCloudLive) {
      statusHeadline = 'Cloud Sync Live • $endpointText';
      final restLabel = cloudStatus.restaurantName.trim().isNotEmpty
          ? cloudStatus.restaurantName.trim()
          : restaurantName;
      statusSublabel = '$restLabel • Encrypted SQLite WAL Synced';
    } else if (isPairedOffline) {
      statusHeadline = 'Offline Counter Outbox • $endpointText';
      statusSublabel = cloudStatus.pendingOutboxCount > 0
          ? '${cloudStatus.pendingOutboxCount} Offline Event(s) Queued for Cloud'
          : 'Terminal Paired • Offline Counter Billing Ready';
    } else {
      statusHeadline = 'Terminal Unpaired • Local Standalone Mode';
      statusSublabel = 'Pair once with Cloud Code or QR before Cloud Sign-In';
    }

    return Container(
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: tokens.isDark
              ? tokens.border
              : tokens.border.withValues(alpha: 0.75),
        ),
        boxShadow: tokens.cardShadow(
          elevated: true,
          reducedMotion: PgMotion.reduced(context),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Top: Brand identity + Crisp shift clock
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: tokens.surfaceLow,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: tokens.hairlineBorder),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Image.asset(
                      'assets/images/dawatos_mobile_logo.png',
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'DAWAT OS',
                              style: AppTextStyles.label.copyWith(
                                color: tokens.primary,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.1,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.surfaceLow,
                                borderRadius: AppRadius.pillBorder,
                                border: Border.all(
                                  color: tokens.hairlineBorder,
                                ),
                              ),
                              child: Text(
                                'POS v1.1',
                                style: AppTextStyles.monoSmall.copyWith(
                                  color: tokens.textMuted,
                                  fontSize: 9.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          restaurantName,
                          style: AppTextStyles.h2.copyWith(
                            color: tokens.textPrimary,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          stationName.trim().isEmpty
                              ? 'Main Counter • Hybrid Terminal'
                              : '$stationName • Hybrid Terminal',
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              Divider(color: tokens.hairlineBorder, height: 1),
              const SizedBox(height: AppSpacing.lg),
              const LoginShiftClock(),
            ],
          ),

          // Middle: Terminal & Cloud status card + clean metric tiles
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  decoration: BoxDecoration(
                    color: tokens.surfaceLow,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: tokens.hairlineBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            isCloudLive
                                ? LucideIcons.cloud
                                : (cloudStatus.isPaired
                                      ? LucideIcons.cloudOff
                                      : LucideIcons.hardDrive),
                            size: 14,
                            color: statusColor,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              'Terminal & Cloud Status',
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          InkWell(
                            onTap: onCloudPillTap,
                            borderRadius: AppRadius.pillBorder,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              child: Text(
                                'Inspect',
                                style: AppTextStyles.caption.copyWith(
                                  color: tokens.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: _LiveStatusDot(
                              color: statusColor,
                              animate: isCloudLive,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm + 2),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  statusHeadline,
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    color: tokens.textPrimary,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: AppTextStyles.tabular,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  statusSublabel,
                                  style: AppTextStyles.caption.copyWith(
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Divider(color: tokens.hairlineBorder, height: 1),
                      const SizedBox(height: AppSpacing.md),
                      Row(
                        children: [
                          Expanded(
                            child: _TelemetryMetricTile(
                              value: '$activeTablesCount/$totalTablesCount',
                              label: 'Tables Live',
                              dotColor: tokens.secondary,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: _TelemetryMetricTile(
                              value: '$openKotsCount',
                              label: 'Open KOTs',
                              dotColor: tokens.primary,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: _TelemetryMetricTile(
                              value: isCloudLive
                                  ? 'Synced'
                                  : (cloudStatus.isPaired ? 'Outbox' : 'Local'),
                              label: isCloudLive
                                  ? 'Cloud WSS'
                                  : (cloudStatus.isPaired
                                        ? 'SQLite WAL'
                                        : 'DB Ready'),
                              dotColor: isCloudLive
                                  ? tokens.success
                                  : (cloudStatus.isPaired
                                        ? tokens.lanWarningColor
                                        : tokens.info),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (cloudStatus.isPaired) ...[
                  const SizedBox(height: AppSpacing.md),
                  LoginPairedCloudBanner(
                    endpoint: endpointText,
                    restaurantSlug: cloudStatus.restaurantSlug,
                    onRePair: onRePairTap,
                  ),
                ],
              ],
            ),
          ),

          // Bottom: Mode badge & cloud pairing action anchored cleanly
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Divider(color: tokens.hairlineBorder, height: 1),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  _TerminalModeBadge(cloudStatus: cloudStatus),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: !cloudStatus.isPaired
                            ? OutlinedButton.icon(
                                key: const Key('login_pair_terminal_btn'),
                                onPressed: onPairTerminalTap,
                                icon: const Icon(LucideIcons.link2, size: 15),
                                label: const Text('Pair Terminal'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: tokens.textPrimary,
                                  side: BorderSide(color: tokens.hairlineBorder),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.md,
                                    vertical: AppSpacing.sm + 2,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: AppRadius.controlBorder,
                                  ),
                                ),
                              )
                            : OutlinedButton.icon(
                                onPressed: onCloudPillTap,
                                icon: const Icon(
                                  LucideIcons.slidersHorizontal,
                                  size: 14,
                                ),
                                label: const Text('Cloud Status'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: tokens.textSecondary,
                                  side: BorderSide(color: tokens.hairlineBorder),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.md,
                                    vertical: AppSpacing.sm + 2,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: AppRadius.controlBorder,
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LiveStatusDot extends StatefulWidget {
  const _LiveStatusDot({required this.color, required this.animate});

  final Color color;
  final bool animate;

  @override
  State<_LiveStatusDot> createState() => _LiveStatusDotState();
}

class _LiveStatusDotState extends State<_LiveStatusDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant _LiveStatusDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    final active = widget.animate && PgMotion.shouldAnimateAmbient(context);
    if (active && !_running) {
      _running = true;
      _ctrl.repeat(reverse: true);
    } else if (!active && _running) {
      _running = false;
      _ctrl.stop();
      _ctrl.value = 0.0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_running) {
      return Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
      );
    }
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final alpha = 0.55 + (0.45 * _ctrl.value);
        return Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: widget.color.withValues(alpha: alpha),
            shape: BoxShape.circle,
          ),
        );
      },
    );
  }
}

class _TelemetryMetricTile extends StatelessWidget {
  const _TelemetryMetricTile({
    required this.value,
    required this.label,
    required this.dotColor,
  });

  final String value;
  final String label;
  final Color dotColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  value,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: tokens.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: tokens.textSecondary,
              fontSize: 10.5,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// Compact identity + live telemetry strip used on viewports narrower than
/// `960px` so the PIN pad remains immediately accessible.
class LoginCompactTerminalHeader extends StatelessWidget {
  const LoginCompactTerminalHeader({
    super.key,
    required this.restaurantName,
    required this.cloudStatus,
    required this.activeTablesCount,
    required this.totalTablesCount,
    required this.openKotsCount,
    required this.onCloudPillTap,
    required this.onToggleTheme,
  });

  final String restaurantName;
  final CloudSyncStatus cloudStatus;
  final int activeTablesCount;
  final int totalTablesCount;
  final int openKotsCount;
  final VoidCallback onCloudPillTap;
  final VoidCallback onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final endpoint = cloudStatus.isPaired
        ? cloudStatus.displayEndpoint
        : 'Local SQLite';

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: AppRadius.controlBorder,
                child: Image.asset(
                  'assets/images/dawatos_mobile_logo.png',
                  width: 40,
                  height: 40,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'DAWAT OS',
                      style: AppTextStyles.label.copyWith(
                        color: tokens.primary,
                        fontSize: 10.5,
                        letterSpacing: 1.0,
                      ),
                    ),
                    Text(
                      restaurantName,
                      style: AppTextStyles.h3.copyWith(
                        color: tokens.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Builder(
                builder: (btnCtx) => PgAsyncIconButton(
                  key: const Key('login_theme_toggle_btn'),
                  onPressed: () => PgThemeReveal.trigger(
                    btnCtx,
                    targetBrightness: tokens.isDark
                        ? Brightness.light
                        : Brightness.dark,
                    onSwitchTheme: onToggleTheme,
                  ),
                  debounceCooldown: Duration.zero,
                  showSuccessFeedback: false,
                  tooltip: tokens.isDark
                      ? 'Switch to Light Mode'
                      : 'Switch to Dark Mode',
                  icon: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: PgThemeRevealPalette.iconBadgeTintFor(
                        isDark: tokens.isDark,
                      ),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: PgThemeRevealPalette.borderTintFor(
                          isDark: tokens.isDark,
                        ),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: PgThemeToggleIcon(isDark: tokens.isDark, size: 17),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              CloudStatusPill(
                status: cloudStatus,
                compact: false,
                endpointOverride: endpoint,
                onTap: onCloudPillTap,
              ),
              _TelemetryPill(
                label: '$activeTablesCount/$totalTablesCount Tables Live',
                color: tokens.secondary,
              ),
              _TelemetryPill(
                label: '$openKotsCount Open KOTs',
                color: tokens.primary,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Cloud-paired terminal banner with a quick `Re-Pair` trigger.
class LoginPairedCloudBanner extends StatelessWidget {
  const LoginPairedCloudBanner({
    super.key,
    required this.endpoint,
    required this.restaurantSlug,
    required this.onRePair,
  });

  final String endpoint;
  final String restaurantSlug;
  final VoidCallback onRePair;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      key: const Key('login_cloud_paired_banner'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm + 2,
      ),
      decoration: BoxDecoration(
        color: tokens.primaryTint,
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.primary.withValues(alpha: 0.40)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.cloud, size: 16, color: tokens.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  restaurantSlug.isNotEmpty
                      ? 'Paired · $restaurantSlug'
                      : 'Paired with Cloud Backend',
                  style: AppTextStyles.label.copyWith(color: tokens.primary),
                ),
                Text(
                  endpoint,
                  style: AppTextStyles.monoSmall.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            key: const Key('login_repair_terminal_btn'),
            onPressed: onRePair,
            child: Text(
              'Re-Pair',
              style: AppTextStyles.caption.copyWith(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Isolated live shift clock with crisp animated minute transitions.
class LoginShiftClock extends StatefulWidget {
  const LoginShiftClock({super.key});

  @override
  State<LoginShiftClock> createState() => _LoginShiftClockState();
}

class _LoginShiftClockState extends State<LoginShiftClock> {
  static final DateFormat _timeFmt = DateFormat('hh:mm a');
  static final DateFormat _dateFmt = DateFormat('EEE, MMM d, y');

  late DateTime _now;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _now = DateTime.now();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted) return;
      final current = DateTime.now();
      if (current.minute != _now.minute || current.hour != _now.hour) {
        setState(() => _now = current);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  String _shiftLabelForHour(int hour) {
    if (hour >= 5 && hour < 12) return 'Morning Shift';
    if (hour >= 12 && hour < 17) return 'Afternoon Service';
    if (hour >= 17 && hour < 23) return 'Dinner Service';
    return 'Late Night Shift';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final formattedTime = _timeFmt.format(_now);
    final reduced = PgMotion.reduced(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnimatedSwitcher(
          duration: reduced ? Duration.zero : PgMotion.medium,
          switchInCurve: PgMotion.emphasizedDecelerate,
          switchOutCurve: PgMotion.emphasizedAccelerate,
          transitionBuilder: (child, animation) {
            if (reduced) return child;
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.12),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            );
          },
          child: Text(
            formattedTime,
            key: ValueKey(formattedTime),
            style: TextStyle(
              fontSize: 40,
              height: 1.05,
              fontWeight: FontWeight.w700,
              letterSpacing: -1.1,
              color: tokens.textPrimary,
              fontFeatures: AppTextStyles.tabular,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Flexible(
              child: Text(
                '${_dateFmt.format(_now)} • ${_shiftLabelForHour(_now.hour)}',
                style: AppTextStyles.body.copyWith(
                  color: tokens.textSecondary,
                  fontSize: 13,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _TelemetryPill extends StatelessWidget {
  const _TelemetryPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Text(
        label,
        style: AppTextStyles.monoSmall.copyWith(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _TerminalModeBadge extends StatelessWidget {
  const _TerminalModeBadge({required this.cloudStatus});

  final CloudSyncStatus cloudStatus;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final (label, color, icon) = switch (cloudStatus.mode) {
      AppMode.cloudOnline => ('Cloud Live', tokens.primary, LucideIcons.cloud),
      AppMode.offlineCounter => (
        cloudStatus.isPaired ? 'Offline Outbox' : 'Local Mode',
        cloudStatus.isPaired ? tokens.lanWarningColor : tokens.textSecondary,
        LucideIcons.hardDrive,
      ),
      AppMode.unpaired => (
        'Unpaired',
        tokens.textSecondary,
        LucideIcons.link2Off,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 13,
            color: color,
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
