import 'dart:math' as math;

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
import 'widgets/dashboard_audit_feed.dart';
import 'widgets/dashboard_floor_minimap.dart';
import 'widgets/dashboard_hero_banner.dart';
import 'widgets/dashboard_hourly_sales_chart.dart';
import 'widgets/dashboard_kpi_row.dart';

/// Role-aware PlateGrid Local Command Center landing screen (`/dashboard`).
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
    extends ConsumerState<DashboardOverviewScreen> {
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
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final user = state.currentUser;
    final config = state.config;
    final currency = config.currencySymbol;

    final snapshot = ReportsCalculator.calculateDashboardSnapshot(
      bills: state.bills,
      tables: state.tables,
      sessions: state.sessions,
      kots: state.kots,
      logs: state.logs,
      now: widget.clock?.call(),
    );

    final draftSessions = state.sessions
        .where((s) => s.status == SessionStatus.draftQr)
        .toList();
    final readyKots = state.kots
        .where(
          (k) =>
              !state.isKotLockedAfterSettlement(k) && k.hasItemsReadyForPickup,
        )
        .toList();
    final recentLogs = state.logs.take(6).toList();

    final canDirectBill = canAccessRoute(user, AppRoutes.directBill);
    final canTables = canAccessRoute(user, AppRoutes.tables);
    final canVerify = canAccessRoute(user, AppRoutes.waiterVerify);
    final canKds = canAccessRoute(user, AppRoutes.kds);
    final canQrStudio = canAccessRoute(user, AppRoutes.qrStudio);
    final canLan = canAccessRoute(user, AppRoutes.lan);
    final canReports = canAccessRoute(user, AppRoutes.reports);
    final canViewLogs = canAccessRoute(user, AppRoutes.logs);

    final quickActions = <DashboardQuickAction>[
      if (canDirectBill)
        DashboardQuickAction(
          label: 'Direct Bill',
          subtitle: 'F2',
          icon: LucideIcons.receipt,
          color: tokens.electricApricot,
          route: AppRoutes.directBill,
        ),
      if (canTables)
        DashboardQuickAction(
          label: 'Live Floor Plan',
          subtitle: '${snapshot.activeTables}/${snapshot.totalTables} active',
          icon: LucideIcons.grid,
          color: tokens.neonCyan,
          route: AppRoutes.tables,
        ),
      if (canVerify)
        DashboardQuickAction(
          label: 'Verify Cart QR',
          subtitle: snapshot.pendingQrDraftsCount > 0
              ? '${snapshot.pendingQrDraftsCount} pending'
              : 'Queue clear',
          icon: LucideIcons.scanLine,
          color: snapshot.pendingQrDraftsCount > 0
              ? tokens.electricApricot
              : tokens.amberWarn,
          route: AppRoutes.waiterVerify,
          needsAttention: snapshot.pendingQrDraftsCount > 0,
        ),
      if (canKds)
        DashboardQuickAction(
          label: 'Kitchen KDS',
          subtitle: '${snapshot.openKotsCount} active',
          icon: LucideIcons.chefHat,
          color: tokens.electricApricot,
          route: AppRoutes.kds,
        ),
      if (canQrStudio)
        DashboardQuickAction(
          label: 'QR Studio',
          subtitle: 'Print tents',
          icon: LucideIcons.qrCode,
          color: tokens.neonCyan,
          route: AppRoutes.qrStudio,
        ),
      if (canLan)
        DashboardQuickAction(
          label: 'LAN & Backup',
          subtitle: state.lanStatus.isOnline ? 'Active' : 'Setup',
          icon: LucideIcons.wifi,
          color: tokens.lanSyncColor,
          route: AppRoutes.lan,
        ),
      if (canReports)
        DashboardQuickAction(
          label: 'Reports & P&L',
          subtitle: PgFormatters.inrCompact(
            snapshot.todayNetSales,
            symbol: currency,
          ),
          icon: LucideIcons.barChart3,
          color: tokens.cyberViolet,
          route: AppRoutes.reports,
        ),
    ];

    return ColoredBox(
      color: tokens.canvas,
      child: SingleChildScrollView(
        child: PgContentContainer(
          maxWidth: 1440,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final innerWidth = constraints.maxWidth;
              final isCompact = innerWidth < PgBreakpoints.tabletMin;
              final isWideSplit = innerWidth >= 1024;

              final hourlyChart = DashboardHourlySalesChart(
                snapshot: snapshot,
                currencySymbol: currency,
                onOpenDirectBill:
                    canDirectBill ? () => _go(AppRoutes.directBill) : null,
              );

              final floorMiniMap = DashboardFloorMiniMap(
                entries: snapshot.tableEntries,
                onOpenFloorPlan: canTables ? () => _go(AppRoutes.tables) : null,
                onSelectTable:
                    canTables ? (_) => _go(AppRoutes.tables) : null,
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DashboardHeroBanner(
                    config: config,
                    user: user,
                    lanStatus: state.lanStatus,
                    snapshot: snapshot,
                    actions: quickActions,
                    onNavigate: _go,
                    onLanTap: canLan ? () => _go(AppRoutes.lan) : null,
                    isCompact: isCompact,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  DashboardKpiRow(
                    snapshot: snapshot,
                    currencySymbol: currency,
                    innerWidth: innerWidth,
                    onTapSales:
                        canReports ? () => _go(AppRoutes.reports) : null,
                    onTapTables:
                        canTables ? () => _go(AppRoutes.tables) : null,
                    onTapDrafts:
                        canVerify ? () => _go(AppRoutes.waiterVerify) : null,
                    onTapKds: canKds ? () => _go(AppRoutes.kds) : null,
                  ),
                  if (draftSessions.isNotEmpty || readyKots.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.lg),
                    _buildLiveAlertStrip(
                      tokens,
                      draftSessions,
                      readyKots,
                      user,
                      innerWidth: innerWidth,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  if (isWideSplit)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 65, child: hourlyChart),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(flex: 35, child: floorMiniMap),
                      ],
                    )
                  else ...[
                    hourlyChart,
                    const SizedBox(height: AppSpacing.lg),
                    floorMiniMap,
                  ],
                  if (canViewLogs) ...[
                    const SizedBox(height: AppSpacing.lg),
                    DashboardAuditFeed(
                      logs: recentLogs,
                      canViewAllLogs: canViewLogs,
                      onViewAllLogs: () => _go(AppRoutes.logs),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildLiveAlertStrip(
    PgDesignTokens tokens,
    List<TableSession> draftSessions,
    List<KotOrder> readyKots,
    UserAccount? user, {
    required double innerWidth,
  }) {
    final canVerify = canAccessRoute(user, AppRoutes.waiterVerify);
    final canWaiter = canAccessRoute(user, AppRoutes.waiter);
    final minCardWidth = math.min(260.0, innerWidth);
    final maxCardWidth = innerWidth >= PgBreakpoints.tabletMin
        ? 640.0
        : innerWidth;

    return Wrap(
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.md,
      children: [
        if (draftSessions.isNotEmpty)
          ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: minCardWidth,
              maxWidth: maxCardWidth,
            ),
            child: PgCard(
              backgroundColor: tokens.surfaceDefault,
              borderColor: tokens.amberWarn.withValues(alpha: 0.72),
              onTap: canVerify ? () => _go(AppRoutes.waiterVerify) : null,
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: tokens.amberWarn.withValues(alpha: 0.16),
                      borderRadius: AppRadius.controlBorder,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      LucideIcons.scanLine,
                      size: 18,
                      color: tokens.amberWarn,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${draftSessions.length} Customer Draft Cart${draftSessions.length == 1 ? '' : 's'} Waiting',
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: tokens.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Tables: ${draftSessions.map((s) => s.tableCode).join(', ')}',
                          style: AppTextStyles.monoSmall.copyWith(
                            color: tokens.amberWarn,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 18,
                    color: tokens.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        if (readyKots.isNotEmpty)
          ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: minCardWidth,
              maxWidth: maxCardWidth,
            ),
            child: PgCard(
              backgroundColor: tokens.surfaceDefault,
              borderColor: tokens.neonCyan.withValues(alpha: 0.72),
              onTap: canWaiter ? () => _go(AppRoutes.waiter) : null,
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: tokens.neonCyan.withValues(alpha: 0.16),
                      borderRadius: AppRadius.controlBorder,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      LucideIcons.bellRing,
                      size: 18,
                      color: tokens.neonCyan,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${readyKots.length} KOT${readyKots.length == 1 ? '' : 's'} Ready to Serve',
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: tokens.neonCyan,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          readyKots
                              .map(
                                (k) => k.tableCode != null &&
                                        k.tableCode!.trim().isNotEmpty
                                    ? 'Table ${k.tableCode!.trim()} (${k.kotNumber})'
                                    : k.kotNumber,
                              )
                              .take(4)
                              .join(' · '),
                          style: AppTextStyles.monoSmall.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 18,
                    color: tokens.neonCyan,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
