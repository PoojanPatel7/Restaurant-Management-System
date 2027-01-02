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
import 'widgets/dashboard_analytics_mix_card.dart';
import 'widgets/dashboard_audit_feed.dart';
import 'widgets/dashboard_busy_hours_chart.dart';
import 'widgets/dashboard_floor_minimap.dart';
import 'widgets/dashboard_hero_banner.dart';
import 'widgets/dashboard_hourly_sales_chart.dart';
import 'widgets/dashboard_kpi_row.dart';
import 'widgets/dashboard_live_kitchen_card.dart';
import 'widgets/dashboard_recent_bills_card.dart';
import 'widgets/dashboard_stock_section_card.dart';
import 'widgets/dashboard_top_dishes_card.dart';
import 'widgets/dashboard_weekly_trend_card.dart';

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
      expenses: state.expenses,
      menuItems: state.menuItems,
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
    final recentLogs = state.logs.take(5).toList();

    final canDirectBill = canAccessRoute(user, AppRoutes.directBill);
    final canBills = canAccessRoute(user, AppRoutes.bills);
    final canTables = canAccessRoute(user, AppRoutes.tables);
    final canVerify = canAccessRoute(user, AppRoutes.waiterVerify);
    final canKds = canAccessRoute(user, AppRoutes.kds);
    final canMenu = canAccessRoute(user, AppRoutes.menu);
    final canStock = canAccessRoute(user, AppRoutes.stock);
    final canQrStudio = canAccessRoute(user, AppRoutes.qrStudio);
    final canWebMenu = canAccessRoute(user, AppRoutes.webMenu);
    final canReports = canAccessRoute(user, AppRoutes.reports);
    final canViewLogs = canAccessRoute(user, AppRoutes.logs);
    final liveMenuStatus = const LiveWebMenuStatus();

    final allQuickActions = <DashboardQuickAction>[
      if (canDirectBill)
        DashboardQuickAction(
          label: 'Direct Bill',
          subtitle: 'Quick counter · F2',
          icon: LucideIcons.receipt,
          color: tokens.primary,
          route: AppRoutes.directBill,
        ),
      if (canTables)
        DashboardQuickAction(
          label: 'Floor Plan',
          subtitle: '${snapshot.activeTables} of ${snapshot.totalTables} active',
          icon: LucideIcons.grid,
          color: tokens.success,
          route: AppRoutes.tables,
        ),
      if (canKds)
        DashboardQuickAction(
          label: 'Kitchen KDS',
          subtitle: '${snapshot.openKotsCount} open tickets',
          icon: LucideIcons.chefHat,
          color: tokens.secondary,
          route: AppRoutes.kds,
        ),
      if (canVerify)
        DashboardQuickAction(
          label: 'Scan Order QR',
          subtitle: snapshot.pendingQrDraftsCount > 0
              ? '${snapshot.pendingQrDraftsCount} waiting'
              : 'Confirm guest cart',
          icon: LucideIcons.scanLine,
          color: snapshot.pendingQrDraftsCount > 0
              ? tokens.primary
              : tokens.info,
          route: AppRoutes.waiterVerify,
          needsAttention: snapshot.pendingQrDraftsCount > 0,
        ),
      if (canStock)
        DashboardQuickAction(
          label: 'Stock & Inventory',
          subtitle: state.stockAttentionCount > 0
              ? '${state.stockAttentionCount} low / out'
              : '${state.stockItems.where((s) => s.isActive).length} SKUs tracked',
          icon: LucideIcons.package,
          color: state.stockAttentionCount > 0
              ? const Color(0xFFD97706)
              : const Color(0xFF007AFF),
          route: AppRoutes.stock,
          needsAttention: state.stockAttentionCount > 0,
        ),
      if (canReports)
        DashboardQuickAction(
          label: 'Reports',
          subtitle: PgFormatters.inrCompact(
            snapshot.todayNetSales,
            symbol: currency,
          ),
          icon: LucideIcons.barChart3,
          color: tokens.info,
          route: AppRoutes.reports,
        ),
      if (canQrStudio)
        DashboardQuickAction(
          label: 'QR Studio',
          subtitle: 'Live web table QRs',
          icon: LucideIcons.qrCode,
          color: tokens.primary,
          route: AppRoutes.qrStudio,
        ),
      if (canWebMenu)
        DashboardQuickAction(
          label: 'Local Backups',
          subtitle: 'JSON export & restore',
          icon: LucideIcons.databaseBackup,
          color: tokens.success,
          route: AppRoutes.webMenu,
        ),
    ];
    final quickActions = allQuickActions.take(4).toList(growable: false);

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
                bills: state.bills,
                currencySymbol: currency,
                matchDesktopHeight: isWideSplit,
                onOpenDirectBill:
                    canDirectBill ? () => _go(AppRoutes.directBill) : null,
              );

              final floorMiniMap = DashboardFloorMiniMap(
                entries: snapshot.tableEntries,
                currencySymbol: currency,
                matchDesktopHeight: isWideSplit,
                onOpenFloorPlan: canTables ? () => _go(AppRoutes.tables) : null,
                onSelectTable:
                    canTables ? (_) => _go(AppRoutes.tables) : null,
              );

              final busyHoursChart = DashboardBusyHoursChart(
                snapshot: snapshot,
                bills: state.bills,
                currencySymbol: currency,
                matchDesktopHeight: isWideSplit,
              );

              final weeklyTrendCard = DashboardWeeklyTrendCard(
                snapshot: snapshot,
                bills: state.bills,
                currencySymbol: currency,
                matchDesktopHeight: isWideSplit,
                onOpenReports:
                    canReports ? () => _go(AppRoutes.reports) : null,
              );

              final analyticsMixCard = DashboardAnalyticsMixCard(
                snapshot: snapshot,
                bills: state.bills,
                currencySymbol: currency,
                onOpenReports:
                    canReports ? () => _go(AppRoutes.reports) : null,
              );

              final topDishesCard = DashboardTopDishesCard(
                snapshot: snapshot,
                bills: state.bills,
                currencySymbol: currency,
                onOpenReports:
                    canReports ? () => _go(AppRoutes.reports) : null,
                onOpenMenu: canMenu ? () => _go(AppRoutes.menu) : null,
              );

              final liveKitchenCard = DashboardLiveKitchenCard(
                kots: state.kots,
                menuItems: state.menuItems,
                now: snapshot.asOf,
                onOpenKds: canKds ? () => _go(AppRoutes.kds) : null,
                onOpenMenu: canMenu ? () => _go(AppRoutes.menu) : null,
              );

              final recentBillsCard = DashboardRecentBillsCard(
                bills: state.bills,
                currencySymbol: currency,
                onOpenBills: canBills ? () => _go(AppRoutes.bills) : null,
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DashboardHeroBanner(
                    config: config,
                    user: user,
                    cloudStatus: state.cloudStatus,
                    liveMenuStatus: liveMenuStatus,
                    snapshot: snapshot,
                    actions: quickActions,
                    onNavigate: _go,
                    onCloudTap: canAccessRoute(user, AppRoutes.cloud)
                        ? () => _go(AppRoutes.cloud)
                        : null,
                    onWebMenuTap:
                        canWebMenu ? () => _go(AppRoutes.webMenu) : null,
                    isCompact: isCompact,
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
                  const SizedBox(height: AppSpacing.xl),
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
                  if (canStock) ...[
                    const SizedBox(height: AppSpacing.xl),
                    DashboardStockSectionCard(
                      stockItems: state.stockItems,
                      stockMovements: state.stockMovements,
                      currencySymbol: currency,
                      innerWidth: innerWidth,
                      onNavigate: _go,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.xl),
                  if (isWideSplit)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 62, child: hourlyChart),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(flex: 38, child: floorMiniMap),
                      ],
                    )
                  else ...[
                    hourlyChart,
                    const SizedBox(height: AppSpacing.lg),
                    floorMiniMap,
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  if (isWideSplit)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 58, child: busyHoursChart),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(flex: 42, child: weeklyTrendCard),
                      ],
                    )
                  else ...[
                    busyHoursChart,
                    const SizedBox(height: AppSpacing.lg),
                    weeklyTrendCard,
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  if (isWideSplit)
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 50, child: analyticsMixCard),
                          const SizedBox(width: AppSpacing.lg),
                          Expanded(flex: 50, child: topDishesCard),
                        ],
                      ),
                    )
                  else ...[
                    analyticsMixCard,
                    const SizedBox(height: AppSpacing.lg),
                    topDishesCard,
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  if (isWideSplit)
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 50, child: liveKitchenCard),
                          const SizedBox(width: AppSpacing.lg),
                          Expanded(flex: 50, child: recentBillsCard),
                        ],
                      ),
                    )
                  else ...[
                    liveKitchenCard,
                    const SizedBox(height: AppSpacing.lg),
                    recentBillsCard,
                  ],
                  if (canViewLogs) ...[
                    const SizedBox(height: AppSpacing.xl),
                    DashboardAuditFeed(
                      logs: recentLogs,
                      canViewAllLogs: canViewLogs,
                      onViewAllLogs: () => _go(AppRoutes.logs),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.sm),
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

    final draftCard = draftSessions.isEmpty
        ? null
        : PgCard(
            backgroundColor: tokens.surfaceCard,
            borderColor: tokens.secondary.withValues(alpha: 0.45),
            onTap: canVerify ? () => _go(AppRoutes.waiterVerify) : null,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.md,
            ),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: tokens.secondaryTint,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    LucideIcons.scanLine,
                    size: 17,
                    color: tokens.secondary,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${draftSessions.length} Customer Draft Cart${draftSessions.length == 1 ? '' : 's'} Waiting',
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        'Tables: ${draftSessions.map((s) => s.tableCode).join(', ')}',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.secondary,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Icon(
                  LucideIcons.chevronRight,
                  size: 16,
                  color: tokens.textMuted,
                ),
              ],
            ),
          );

    final readyCard = readyKots.isEmpty
        ? null
        : PgCard(
            backgroundColor: tokens.surfaceCard,
            borderColor: tokens.success.withValues(alpha: 0.45),
            onTap: canWaiter ? () => _go(AppRoutes.waiter) : null,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.md,
            ),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: tokens.successTint,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    LucideIcons.bellRing,
                    size: 17,
                    color: tokens.success,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${readyKots.length} KOT${readyKots.length == 1 ? '' : 's'} Ready to Serve',
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 1),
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
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.success,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Icon(
                  LucideIcons.chevronRight,
                  size: 16,
                  color: tokens.textMuted,
                ),
              ],
            ),
          );

    if (draftCard != null && readyCard != null && innerWidth >= 720) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: draftCard),
            const SizedBox(width: AppSpacing.md),
            Expanded(child: readyCard),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?draftCard,
        if (draftCard != null && readyCard != null)
          const SizedBox(height: AppSpacing.md),
        ?readyCard,
      ],
    );
  }
}
