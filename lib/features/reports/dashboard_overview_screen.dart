import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/navigation/app_router.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import 'reports_calculator.dart';

/// Role-aware PlateGrid Local command center landing screen (`/dashboard`).
class DashboardOverviewScreen extends ConsumerStatefulWidget {
  const DashboardOverviewScreen({super.key, this.onNavigate, this.clock});

  /// Optional navigation override for tests. Defaults to `context.go(route)`.
  final void Function(String route)? onNavigate;

  /// Optional clock override for deterministic tests.
  final DateTime Function()? clock;

  @override
  ConsumerState<DashboardOverviewScreen> createState() =>
      _DashboardOverviewScreenState();
}

class _DashboardOverviewScreenState
    extends ConsumerState<DashboardOverviewScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  bool _pulseActive = false;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
      lowerBound: 0.45,
      upperBound: 1.0,
    );
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  void _syncPulseAnimation(bool shouldPulse) {
    if (_pulseActive == shouldPulse) return;
    _pulseActive = shouldPulse;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_pulseActive) {
        if (!_pulseCtrl.isAnimating) {
          _pulseCtrl.repeat(reverse: true);
        }
      } else {
        if (_pulseCtrl.isAnimating) {
          _pulseCtrl.stop();
        }
        _pulseCtrl.value = 1.0;
      }
    });
  }

  void _go(String route) {
    final cb = widget.onNavigate;
    if (cb != null) {
      cb(route);
      return;
    }
    context.go(route);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appDataProvider);
    final user = state.currentUser;
    final config = state.config;
    final currency = config.currencySymbol;

    final today = ReportsCalculator.calculate(
      bills: state.bills,
      kots: state.kots,
      expenses: state.expenses,
      logs: state.logs,
      preset: ReportDatePreset.today,
      now: widget.clock?.call(),
    );

    final draftSessions = state.sessions
        .where((s) => s.status == SessionStatus.draftQr)
        .toList();
    final readyKots = state.kots
        .where((k) => k.status == KotStatus.ready)
        .toList();
    final openKots = state.kots.where((k) => k.isActiveOnKds).toList();
    final activeTables = state.tables
        .where(
          (t) =>
              t.status == TableStatus.activeSession ||
              t.status == TableStatus.draftCart ||
              t.status == TableStatus.billPrinted,
        )
        .length;

    _syncPulseAnimation(
      draftSessions.isNotEmpty && PgMotion.shouldAnimateAmbient(context),
    );

    final recentLogs = state.logs.take(8).toList();
    final canViewLogs = canAccessRoute(user, AppRoutes.logs);

    final quickActions = <_QuickAction>[
      if (canAccessRoute(user, AppRoutes.directBill))
        _QuickAction(
          label: 'Direct Bill',
          hint: 'F2',
          icon: LucideIcons.receipt,
          color: AppColors.burntSaffron,
          route: AppRoutes.directBill,
        ),
      if (canAccessRoute(user, AppRoutes.tables))
        _QuickAction(
          label: 'Live Floor Plan',
          hint: '${state.tables.length} tables',
          icon: LucideIcons.grid,
          color: AppColors.deepTeal,
          route: AppRoutes.tables,
        ),
      if (canAccessRoute(user, AppRoutes.waiterVerify))
        _QuickAction(
          label: 'Verify Cart QR',
          hint: '${draftSessions.length} waiting',
          icon: LucideIcons.scanLine,
          color: AppColors.warmAmber,
          route: AppRoutes.waiterVerify,
        ),
      if (canAccessRoute(user, AppRoutes.kds))
        _QuickAction(
          label: 'Kitchen KDS',
          hint: '${openKots.length} open',
          icon: LucideIcons.chefHat,
          color: AppColors.obsidianSlate,
          route: AppRoutes.kds,
        ),
      if (canAccessRoute(user, AppRoutes.qrStudio))
        _QuickAction(
          label: 'QR Studio',
          hint: 'Print tents',
          icon: LucideIcons.qrCode,
          color: AppColors.deepTeal,
          route: AppRoutes.qrStudio,
        ),
      if (canAccessRoute(user, AppRoutes.lan))
        _QuickAction(
          label: 'LAN & Backup',
          hint: state.lanStatus.isOnline ? 'Live' : 'Setup',
          icon: LucideIcons.wifi,
          color: AppColors.burntSaffron,
          route: AppRoutes.lan,
        ),
      if (canAccessRoute(user, AppRoutes.reports))
        _QuickAction(
          label: 'Reports & P&L',
          hint: PgFormatters.inrCompact(today.netSales, symbol: currency),
          icon: LucideIcons.barChart3,
          color: AppColors.obsidianSlate,
          route: AppRoutes.reports,
        ),
    ];

    return ColoredBox(
      color: AppColors.warmIvory,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 600;
          final pad = isCompact ? AppSpacing.md : AppSpacing.xl;

          return SingleChildScrollView(
            padding: EdgeInsets.all(pad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeroBanner(config, user, state.lanStatus, quickActions),
                const SizedBox(height: AppSpacing.lg),
                _buildLiveKpis(
                  user: user,
                  currency: currency,
                  todayNetSales: today.netSales,
                  todayBills: today.activeBillCount,
                  activeTables: activeTables,
                  totalTables: state.tables.length,
                  draftCount: draftSessions.length,
                  openKotCount: openKots.length,
                  readyKotCount: readyKots.length,
                  maxWidth: constraints.maxWidth,
                  pad: pad,
                ),
                if (draftSessions.isNotEmpty || readyKots.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.lg),
                  _buildLiveAlertStrip(draftSessions, readyKots, user),
                ],
                if (canViewLogs) ...[
                  const SizedBox(height: AppSpacing.lg),
                  _buildRecentAuditFeed(recentLogs, user),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeroBanner(
    RestaurantConfig config,
    UserAccount? user,
    LanStatus lanStatus,
    List<_QuickAction> actions,
  ) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        color: AppColors.obsidianSlate,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(color: AppColors.borderDark),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.md,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: AppColors.burntSaffron,
                            borderRadius: AppRadius.controlBorder,
                          ),
                          alignment: Alignment.center,
                          child: const Icon(
                            LucideIcons.grid,
                            size: 16,
                            color: AppColors.pureSurface,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          'PLATEGRID LOCAL',
                          style: AppTextStyles.label.copyWith(
                            color: AppColors.burntSaffron,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      config.name,
                      style: AppTextStyles.display.copyWith(
                        color: AppColors.textDarkPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Signed in as ${user?.displayName ?? 'Guest'}',
                          style: AppTextStyles.body.copyWith(
                            color: AppColors.textDarkSecondary,
                          ),
                        ),
                        if (user != null)
                          PgBadge(
                            label: user.role.label,
                            tone: PgBadgeTone.brand,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: Builder(
                  builder: (_) {
                    final isAdminOrManager =
                        user != null &&
                        (user.role == UserRole.admin ||
                            user.role == UserRole.manager ||
                            user.permissions.canManageLanAndBackups);
                    final effectiveStatus = lanStatus.copyWith(
                      hostAlias: config.hostAlias,
                      maskHostIp: config.maskHostIpInUi,
                    );
                    final label = effectiveStatus.mode == AppMode.offline
                        ? 'Local JSON only'
                        : effectiveStatus.displayEndpoint(
                            isAdminOrManager: isAdminOrManager,
                          );
                    return LanStatusPill(
                      status: effectiveStatus,
                      maskHostIp: !isAdminOrManager && config.maskHostIpInUi,
                      endpointOverride: label,
                      onTap: canAccessRoute(user, AppRoutes.lan)
                          ? () => _go(AppRoutes.lan)
                          : null,
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final action in actions)
                InkWell(
                  onTap: () => _go(action.route),
                  borderRadius: AppRadius.controlBorder,
                  child: Container(
                    constraints: const BoxConstraints(
                      minHeight: AppSpacing.minTouchTarget,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.elevatedObsidian,
                      borderRadius: AppRadius.controlBorder,
                      border: Border.all(color: AppColors.borderDark),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(action.icon, size: 17, color: AppColors.textDarkPrimary),
                        const SizedBox(width: AppSpacing.sm),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              action.label,
                              style: AppTextStyles.bodyMedium.copyWith(
                                color: AppColors.textDarkPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              action.hint,
                              style: AppTextStyles.monoSmall.copyWith(
                                color: AppColors.textDarkSecondary,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLiveKpis({
    required UserAccount? user,
    required String currency,
    required double todayNetSales,
    required int todayBills,
    required int activeTables,
    required int totalTables,
    required int draftCount,
    required int openKotCount,
    required int readyKotCount,
    required double maxWidth,
    required double pad,
  }) {
    final cols = maxWidth >= 1120 ? 4 : (maxWidth >= 600 ? 2 : 1);
    final gap = AppSpacing.md;
    final tileWidth = cols == 1
        ? double.infinity
        : (maxWidth - pad * 2 - gap * (cols - 1)) / cols;
    final canVerify = canAccessRoute(user, AppRoutes.waiterVerify);
    final canReports = canAccessRoute(user, AppRoutes.reports);
    final canTables = canAccessRoute(user, AppRoutes.tables);
    final canKds = canAccessRoute(user, AppRoutes.kds);

    final draftTile = AnimatedBuilder(
      animation: _pulseCtrl,
      builder: (_, child) => Container(
        decoration: draftCount > 0
            ? BoxDecoration(
                borderRadius: AppRadius.cardBorder,
                border: Border.all(
                  color: AppColors.warmAmber.withValues(
                    alpha: _pulseCtrl.value,
                  ),
                  width: 1.5,
                ),
              )
            : null,
        child: child,
      ),
      child: PgStatTile(
        label: 'Draft Carts Waiting',
        value: '$draftCount',
        numericValue: draftCount.toDouble(),
        valueFormatter: (v) => v.round().toString(),
        subtitle: draftCount > 0
            ? (canVerify ? 'Tap to verify QR cart' : 'Awaiting waiter verify')
            : 'No pending QR drafts',
        icon: LucideIcons.qrCode,
        accentColor: AppColors.warmAmber,
        onTap: canVerify ? () => _go(AppRoutes.waiterVerify) : null,
      ),
    );

    final tiles = <Widget>[
      PgStatTile(
        label: "Today's Net Sales",
        value: PgFormatters.inr(todayNetSales, symbol: currency),
        numericValue: todayNetSales,
        valueFormatter: (v) => PgFormatters.inr(v, symbol: currency),
        subtitle: '$todayBills settled bills today',
        icon: LucideIcons.indianRupee,
        accentColor: AppColors.deepTeal,
        onTap: canReports ? () => _go(AppRoutes.reports) : null,
      ),
      PgStatTile(
        label: 'Active Tables',
        value: '$activeTables / $totalTables',
        subtitle: '${totalTables - activeTables} free right now',
        icon: LucideIcons.grid,
        accentColor: AppColors.burntSaffron,
        onTap: canTables ? () => _go(AppRoutes.tables) : null,
      ),
      draftTile,
      PgStatTile(
        label: 'Open KOTs',
        value: '$openKotCount',
        numericValue: openKotCount.toDouble(),
        valueFormatter: (v) => v.round().toString(),
        subtitle: readyKotCount > 0
            ? '$readyKotCount ready to serve'
            : 'Kitchen queue synced',
        icon: LucideIcons.chefHat,
        accentColor: readyKotCount > 0
            ? AppColors.deepTeal
            : AppColors.obsidianSlate,
        onTap: canKds ? () => _go(AppRoutes.kds) : null,
      ),
    ];

    if (cols == 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < tiles.length; i++) ...[
            tiles[i],
            if (i < tiles.length - 1) SizedBox(height: gap),
          ],
        ],
      );
    }

    return Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [
        for (final tile in tiles)
          SizedBox(width: tileWidth.clamp(220, 600), child: tile),
      ],
    );
  }

  Widget _buildLiveAlertStrip(
    List<TableSession> draftSessions,
    List<KotOrder> readyKots,
    UserAccount? user,
  ) {
    final canVerify = canAccessRoute(user, AppRoutes.waiterVerify);
    final canWaiter = canAccessRoute(user, AppRoutes.waiter);
    return Wrap(
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.md,
      children: [
        if (draftSessions.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 260, maxWidth: 640),
            child: PgCard(
              backgroundColor: AppColors.warmAmberSoft,
              borderColor: AppColors.warmAmber,
              onTap: canVerify ? () => _go(AppRoutes.waiterVerify) : null,
              child: Row(
                children: [
                  const Icon(
                    LucideIcons.scanLine,
                    size: 20,
                    color: AppColors.burntSaffronPressed,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${draftSessions.length} Customer Draft Cart${draftSessions.length == 1 ? '' : 's'} Waiting',
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: AppColors.obsidianSlate,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Tables: ${draftSessions.map((s) => s.tableCode).join(', ')}',
                          style: AppTextStyles.monoSmall.copyWith(
                            color: AppColors.burntSaffronPressed,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    LucideIcons.chevronRight,
                    size: 18,
                    color: AppColors.obsidianSlate,
                  ),
                ],
              ),
            ),
          ),
        if (readyKots.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 260, maxWidth: 640),
            child: PgCard(
              backgroundColor: AppColors.deepTealSoft,
              borderColor: AppColors.deepTeal,
              onTap: canWaiter ? () => _go(AppRoutes.waiter) : null,
              child: Row(
                children: [
                  const Icon(
                    LucideIcons.bellRing,
                    size: 20,
                    color: AppColors.deepTeal,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${readyKots.length} KOT${readyKots.length == 1 ? '' : 's'} Ready to Serve',
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: AppColors.deepTeal,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          readyKots.map((k) => k.kotNumber).take(4).join(' · '),
                          style: AppTextStyles.monoSmall.copyWith(
                            color: AppColors.obsidianSlate,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    LucideIcons.chevronRight,
                    size: 18,
                    color: AppColors.deepTeal,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildRecentAuditFeed(List<AuditLog> logs, UserAccount? user) {
    final canViewLogs = canAccessRoute(user, AppRoutes.logs);

    return PgCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            runSpacing: AppSpacing.sm,
            spacing: AppSpacing.md,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    LucideIcons.scrollText,
                    size: 18,
                    color: AppColors.obsidianSlate,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      'Recent Audit Activity',
                      style: AppTextStyles.h3.copyWith(
                        color: AppColors.textLightPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              if (canViewLogs)
                PgButton(
                  label: 'View All Logs',
                  variant: PgButtonVariant.ghost,
                  compact: true,
                  trailingIcon: LucideIcons.arrowRight,
                  onPressed: () => _go(AppRoutes.logs),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (logs.isEmpty)
            const PgEmptyState(
              icon: LucideIcons.activity,
              title: 'No activity recorded yet',
              message:
                  'Sign-ins, orders, KOT bumps, bills, and backups appear live here.',
            )
          else
            for (var i = 0; i < logs.length; i++) ...[
              _AuditMiniRow(log: logs[i]),
              if (i < logs.length - 1) const Divider(),
            ],
        ],
      ),
    );
  }
}

class _QuickAction {
  const _QuickAction({
    required this.label,
    required this.hint,
    required this.icon,
    required this.color,
    required this.route,
  });

  final String label;
  final String hint;
  final IconData icon;
  final Color color;
  final String route;
}

class _AuditMiniRow extends StatelessWidget {
  const _AuditMiniRow({required this.log});

  final AuditLog log;

  @override
  Widget build(BuildContext context) {
    final (Color pillBg, Color pillFg) = switch (log.severity) {
      AuditSeverity.critical => (AppColors.crimsonSoft, AppColors.crimson),
      AuditSeverity.warning => (
        AppColors.warmAmberSoft,
        AppColors.burntSaffronPressed,
      ),
      AuditSeverity.info => (AppColors.deepTealSoft, AppColors.deepTeal),
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: switch (log.severity) {
                  AuditSeverity.critical => AppColors.crimson,
                  AuditSeverity.warning => AppColors.warmAmber,
                  AuditSeverity.info => AppColors.deepTeal,
                },
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: pillBg,
                        borderRadius: AppRadius.pillBorder,
                      ),
                      child: Text(
                        log.action,
                        style: AppTextStyles.monoSmall.copyWith(
                          color: pillFg,
                          fontWeight: FontWeight.w600,
                          fontSize: 11,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      log.userName,
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textLightMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  log.message,
                  style: AppTextStyles.body.copyWith(
                    color: AppColors.textLightPrimary,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            PgFormatters.time(log.timestamp),
            style: AppTextStyles.monoSmall.copyWith(
              color: AppColors.textLightMuted,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}
