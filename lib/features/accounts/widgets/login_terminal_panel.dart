import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';

/// Left-hand command & live terminal telemetry panel for desktop/wide-tablet
/// split-screen login, plus a compact identity/pairing header for phones.
class LoginTerminalPanel extends StatelessWidget {
  const LoginTerminalPanel({
    super.key,
    required this.restaurantName,
    required this.stationName,
    required this.lanStatus,
    required this.maskHostIp,
    required this.activeTablesCount,
    required this.totalTablesCount,
    required this.openKotsCount,
    required this.onLanPillTap,
    required this.onConnectHostTap,
    required this.onSwitchHostTap,
  });

  final String restaurantName;
  final String stationName;
  final LanStatus lanStatus;
  final bool maskHostIp;
  final int activeTablesCount;
  final int totalTablesCount;
  final int openKotsCount;
  final VoidCallback onLanPillTap;
  final VoidCallback onConnectHostTap;
  final VoidCallback onSwitchHostTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final isHostOnline = lanStatus.mode == AppMode.host && lanStatus.isOnline;
    final isClientConnected =
        lanStatus.mode == AppMode.client && lanStatus.isOnline;
    final endpointText = lanStatus.mode == AppMode.offline
        ? 'Local JSON Only'
        : lanStatus.displayEndpoint(isAdminOrManager: !maskHostIp);

    final statusColor = lanStatus.isOnline
        ? tokens.lanOnlineColor
        : tokens.lanOfflineColor;

    final String statusHeadline;
    final String statusSublabel;
    if (isHostOnline) {
      statusHeadline = 'LAN Host Active • $endpointText';
      statusSublabel =
          'Host Server Operating • ${lanStatus.connectedClientCount} Paired Devices';
    } else if (isClientConnected) {
      statusHeadline = 'LAN Client Connected • $endpointText';
      statusSublabel = 'Connected to Counter Host • Synchronized';
    } else {
      statusHeadline = 'Host Offline • Local Standalone Mode';
      statusSublabel = 'Offline SQLite/JSON Store Ready';
    }

    return Container(
      padding: const EdgeInsets.all(AppSpacing.xxl),
      decoration: BoxDecoration(
        color: tokens.surfaceLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.border),
        boxShadow: tokens.subtleGlow(
          tokens.borderStrong,
          intensity: tokens.isDark ? 0.45 : 0.7,
          reducedMotion: PgMotion.reduced(context),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // 1. Brand identity row
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: tokens.primary,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: tokens.subtleGlow(
                    tokens.primary,
                    intensity: 0.32,
                    reducedMotion: PgMotion.reduced(context),
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(
                  LucideIcons.utensilsCrossed,
                  size: 24,
                  color: tokens.onPrimary,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PlateGrid Local',
                      style: AppTextStyles.label.copyWith(
                        color: tokens.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.1,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      restaurantName,
                      style: AppTextStyles.h2.copyWith(
                        color: tokens.textPrimary,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      stationName.trim().isEmpty
                          ? 'Main Counter • Local Terminal'
                          : '$stationName • Local Terminal',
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
          const SizedBox(height: AppSpacing.xl),
          Divider(color: tokens.hairlineBorder, height: 1),
          const SizedBox(height: AppSpacing.xl),

          // 2. Live isolated tabular shift clock
          const LoginShiftClock(),
          const SizedBox(height: AppSpacing.xl),

          // 3. Terminal & LAN telemetry card
          Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: tokens.isDark ? tokens.surfaceDefault : tokens.surfaceHigh,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: tokens.hairlineBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      lanStatus.isOnline
                          ? LucideIcons.wifi
                          : LucideIcons.wifiOff,
                      size: 14,
                      color: statusColor,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'Terminal & LAN Status',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    InkWell(
                      onTap: onLanPillTap,
                      borderRadius: AppRadius.pillBorder,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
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
                      padding: const EdgeInsets.only(top: 4),
                      child: Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: statusColor,
                          shape: BoxShape.circle,
                          boxShadow: tokens.subtleGlow(
                            statusColor,
                            intensity: 0.55,
                            reducedMotion: PgMotion.reduced(context),
                          ),
                        ),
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
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    _TelemetryPill(
                      label: '$activeTablesCount/$totalTablesCount Tables Live',
                      color: tokens.secondary,
                    ),
                    _TelemetryPill(
                      label: '$openKotsCount Open KOTs',
                      color: tokens.primary,
                    ),
                    _TelemetryPill(
                      label: isClientConnected
                          ? 'Host Sync Active'
                          : 'Offline DB Synced',
                      color: tokens.info,
                    ),
                  ],
                ),
              ],
            ),
          ),

          if (isClientConnected) ...[
            const SizedBox(height: AppSpacing.md),
            LoginConnectedHostBanner(
              endpoint: endpointText,
              onSwitchHost: onSwitchHostTap,
            ),
          ],

          const SizedBox(height: AppSpacing.lg),

          // 4. Bottom mode pill & LAN client pairing footer
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              _TerminalModeBadge(lanStatus: lanStatus),
              if (!isHostOnline && !isClientConnected)
                OutlinedButton.icon(
                  key: const Key('login_connect_host_btn'),
                  onPressed: onConnectHostTap,
                  icon: const Icon(LucideIcons.link2, size: 15),
                  label: const Text('Connect as LAN Client'),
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
              else
                OutlinedButton.icon(
                  onPressed: onLanPillTap,
                  icon: const Icon(LucideIcons.slidersHorizontal, size: 14),
                  label: const Text('LAN Settings'),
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
            ],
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
    required this.lanStatus,
    required this.maskHostIp,
    required this.activeTablesCount,
    required this.totalTablesCount,
    required this.openKotsCount,
    required this.onLanPillTap,
    required this.onToggleTheme,
  });

  final String restaurantName;
  final LanStatus lanStatus;
  final bool maskHostIp;
  final int activeTablesCount;
  final int totalTablesCount;
  final int openKotsCount;
  final VoidCallback onLanPillTap;
  final VoidCallback onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final endpoint = lanStatus.mode == AppMode.offline
        ? 'Local JSON'
        : lanStatus.displayEndpoint(isAdminOrManager: !maskHostIp);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: tokens.surfaceLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: tokens.primary,
                  borderRadius: AppRadius.controlBorder,
                ),
                alignment: Alignment.center,
                child: Icon(
                  LucideIcons.utensilsCrossed,
                  size: 19,
                  color: tokens.onPrimary,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PlateGrid Local',
                      style: AppTextStyles.label.copyWith(
                        color: tokens.primary,
                        fontSize: 10.5,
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
                    onSwitchTheme: onToggleTheme,
                  ),
                  debounceCooldown: Duration.zero,
                  showSuccessFeedback: false,
                  tooltip: tokens.isDark
                      ? 'Switch to Light Mode'
                      : 'Switch to Dark Mode',
                  icon: Icon(
                    tokens.isDark ? LucideIcons.sun : LucideIcons.moon,
                    size: 18,
                    color: tokens.isDark ? tokens.secondary : tokens.primary,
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
              LanStatusPill(
                status: lanStatus,
                compact: false,
                maskHostIp: maskHostIp,
                endpointOverride: endpoint,
                onTap: onLanPillTap,
              ),
              _TelemetryPill(
                label: '$activeTablesCount/$totalTablesCount Live',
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

/// Preserved client-connected status banner with `Switch Host` trigger.
class LoginConnectedHostBanner extends StatelessWidget {
  const LoginConnectedHostBanner({
    super.key,
    required this.endpoint,
    required this.onSwitchHost,
  });

  final String endpoint;
  final VoidCallback onSwitchHost;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      key: const Key('login_host_connected_banner'),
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
          Icon(LucideIcons.server, size: 16, color: tokens.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Connected to Counter Host',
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
            key: const Key('login_switch_host_btn'),
            onPressed: onSwitchHost,
            child: Text(
              'Switch Host',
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

/// Isolated live shift clock so periodic ticks never rebuild the PIN keypad.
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _timeFmt.format(_now),
          style: TextStyle(
            fontSize: 42,
            height: 1.05,
            fontWeight: FontWeight.w700,
            letterSpacing: -1.0,
            color: tokens.textPrimary,
            fontFeatures: AppTextStyles.tabular,
            shadows: tokens.isDark
                ? [
                    Shadow(
                      color: tokens.primary.withValues(alpha: 0.22),
                      blurRadius: 18,
                    ),
                  ]
                : null,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${_dateFmt.format(_now)} • ${_shiftLabelForHour(_now.hour)}',
          style: AppTextStyles.body.copyWith(
            color: tokens.textSecondary,
            fontSize: 13,
          ),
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
        border: Border.all(color: color.withValues(alpha: 0.35)),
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
  const _TerminalModeBadge({required this.lanStatus});

  final LanStatus lanStatus;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final (label, color) = switch (lanStatus.mode) {
      AppMode.host => ('Host Mode', tokens.primary),
      AppMode.client => ('Client Mode', tokens.info),
      AppMode.offline => ('Local Mode', tokens.textSecondary),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            lanStatus.mode == AppMode.client
                ? LucideIcons.smartphone
                : LucideIcons.monitor,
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
