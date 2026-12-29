import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/branding/branding.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';

/// Left-hand command & live terminal telemetry panel for desktop/wide-tablet
/// split-screen login, plus a compact identity strip for narrower viewports.
class LoginTerminalPanel extends StatelessWidget {
  const LoginTerminalPanel({
    super.key,
    required this.restaurantName,
    this.restaurantLogoBase64,
    required this.stationName,
    required this.liveMenuStatus,
    required this.activeTablesCount,
    required this.totalTablesCount,
    required this.openKotsCount,
    required this.onStatusTap,
  });

  final String restaurantName;
  final String? restaurantLogoBase64;
  final String stationName;
  final LiveWebMenuStatus liveMenuStatus;
  final int activeTablesCount;
  final int totalTablesCount;
  final int openKotsCount;
  final VoidCallback onStatusTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final hasPending = liveMenuStatus.pendingChangesCount > 0;
    final statusColor = !liveMenuStatus.isConfigured
        ? tokens.textMuted
        : (hasPending ? tokens.secondary : tokens.success);

    final String statusHeadline;
    final String statusSublabel;
    if (!liveMenuStatus.isConfigured) {
      statusHeadline = 'Local POS Ready • Web Menu Pending Setup';
      statusSublabel = 'Sign in as Admin to configure your live hosted QR menu';
    } else if (hasPending) {
      statusHeadline =
          'Live Web Menu • ${liveMenuStatus.pendingChangesCount} Unsynced Change${liveMenuStatus.pendingChangesCount == 1 ? '' : 's'}';
      statusSublabel =
          '${liveMenuStatus.displayHost} • Push updates from Menu Manager';
    } else {
      statusHeadline = liveMenuStatus.liveVersion > 0
          ? 'Live Web Menu Synced • v${liveMenuStatus.liveVersion}'
          : 'Live Web Menu Ready';
      statusSublabel =
          '${liveMenuStatus.displayHost} • Guests scan table QR from any phone';
    }

    return Container(
      padding: const EdgeInsets.all(AppSpacing.xxl),
      decoration: BoxDecoration(
        color: tokens.surfaceCard.withValues(alpha: tokens.isDark ? 0.74 : 0.82),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: tokens.isDark
              ? tokens.border
              : tokens.border.withValues(alpha: 0.7),
        ),
        boxShadow: tokens.cardShadow(
          elevated: true,
          reducedMotion: PgMotion.reduced(context),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // 1. Brand identity: animated Dawatos emblem + word-mark + tagline
          DawatosTimeline(
            builder: (context, time) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      DawatosEmblem(
                        width: 108,
                        inverted: tokens.isDark,
                        time: time,
                      ),
                      const SizedBox(width: 16),
                      DawatosWordmark(
                        height: 46,
                        inverted: tokens.isDark,
                        time: time,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.sm + 2),
                DawatosTagline(
                  fontSize: 12.0,
                  time: time,
                  inverted: tokens.isDark,
                  maxWidth: 420,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm + 2,
            ),
            decoration: BoxDecoration(
              color: tokens.primaryTint.withValues(
                alpha: tokens.isDark ? 0.55 : 0.70,
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: tokens.primary.withValues(
                  alpha: tokens.isDark ? 0.28 : 0.16,
                ),
              ),
            ),
            child: Row(
              children: [
                _LoginLogoBadge(
                  logoBase64: restaurantLogoBase64,
                  size: 36,
                  radius: 10,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        restaurantName,
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        stationName.trim().isEmpty
                            ? 'Main Counter • Local POS Terminal'
                            : '$stationName • Local POS Terminal',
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
          ),
          const SizedBox(height: AppSpacing.xl),
          Divider(color: tokens.hairlineBorder, height: 1),
          const SizedBox(height: AppSpacing.xl),

          // 2. Live isolated tabular shift clock
          const LoginShiftClock(),
          const SizedBox(height: AppSpacing.xl),

          // 3. Terminal & Live Hosted Web Menu status card
          Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: tokens.isDark
                  ? tokens.surfaceElevated.withValues(alpha: 0.55)
                  : tokens.canvas,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      LucideIcons.globe,
                      size: 14,
                      color: statusColor,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'Terminal & Live Web Menu',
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
                      key: const Key('login_status_inspect_btn'),
                      onTap: onStatusTap,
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
                      label: 'Local JSON Ready',
                      color: tokens.info,
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: AppSpacing.lg),

          // 4. Bottom mode badges
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              const _TerminalModeBadge(),
              OutlinedButton.icon(
                onPressed: onStatusTap,
                icon: const Icon(LucideIcons.globe, size: 14),
                label: const Text('Menu Hosting Info'),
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
    this.restaurantLogoBase64,
    required this.liveMenuStatus,
    required this.activeTablesCount,
    required this.totalTablesCount,
    required this.openKotsCount,
    required this.onStatusTap,
  });

  final String restaurantName;
  final String? restaurantLogoBase64;
  final LiveWebMenuStatus liveMenuStatus;
  final int activeTablesCount;
  final int totalTablesCount;
  final int openKotsCount;
  final VoidCallback onStatusTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    final bool dark = tokens.isDark;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.md + 2,
      ),
      decoration: BoxDecoration(
        color: tokens.surfaceCard.withValues(alpha: dark ? 0.78 : 0.86),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: tokens.hairlineBorder),
        boxShadow: tokens.cardShadow(
          elevated: false,
          reducedMotion: PgMotion.reduced(context),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: DawatosLockup(height: 44, inverted: dark, stacked: false),
          ),
          const SizedBox(height: AppSpacing.sm),
          DawatosTagline(
            fontSize: 11,
            inverted: dark,
            maxWidth: 320,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            restaurantName,
            textAlign: TextAlign.center,
            style: AppTextStyles.bodyMedium.copyWith(
              color: tokens.textPrimary,
              fontWeight: FontWeight.w700,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: AppSpacing.sm + 2),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              LiveMenuStatusPill(
                status: liveMenuStatus,
                compact: false,
                onTap: onStatusTap,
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
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _timeFmt.format(_now),
                  style: TextStyle(
                    fontSize: 40,
                    height: 1.05,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -1.0,
                    color: tokens.textPrimary,
                    fontFeatures: AppTextStyles.tabular,
                    shadows: tokens.isDark
                        ? [
                            Shadow(
                              color: tokens.primary.withValues(alpha: 0.26),
                              blurRadius: 18,
                            ),
                          ]
                        : null,
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: tokens.secondaryTint,
                borderRadius: AppRadius.pillBorder,
                border: Border.all(
                  color: tokens.secondary.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                _shiftLabelForHour(_now.hour),
                style: AppTextStyles.caption.copyWith(
                  color: tokens.secondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _dateFmt.format(_now),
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
  const _TerminalModeBadge();

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final color = tokens.primary;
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
            LucideIcons.monitor,
            size: 13,
            color: color,
          ),
          const SizedBox(width: 6),
          Text(
            'Counter POS + Live Web QR',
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

class _LoginLogoBadge extends StatelessWidget {
  const _LoginLogoBadge({
    required this.logoBase64,
    required this.size,
    required this.radius,
  });

  final String? logoBase64;
  final double size;
  final double radius;

  Uint8List? _tryDecode() {
    final raw = logoBase64?.trim();
    if (raw == null || raw.isEmpty) return null;
    try {
      final bytes = base64Decode(raw);
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final bytes = _tryDecode();
    if (bytes != null) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: tokens.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Image.memory(bytes, fit: BoxFit.cover),
      );
    }
    return DawatosAppIcon(size: size, shadow: false);
  }
}
