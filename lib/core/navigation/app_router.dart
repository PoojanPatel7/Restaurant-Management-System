import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../features/accounts/accounts.dart';
import '../../features/billing/billing.dart';
import '../../features/customer_qr/customer_qr.dart';
import '../../features/kds/kds.dart';
import '../../features/lan_server/lan_server.dart';
import '../../features/logs/logs.dart';
import '../../features/menu/menu.dart';
import '../../features/reports/reports.dart';
import '../../features/tables/tables.dart';
import '../../features/waiter_orders/waiter_orders.dart';
import '../models/models.dart';
import '../providers/app_providers.dart';
import '../widgets/widgets.dart';

/// Canonical route constants for every screen in PlateGrid Local.
abstract final class AppRoutes {
  static const String login = '/login';
  static const String dashboard = '/dashboard';
  static const String tables = '/tables';
  static const String menu = '/menu';
  static const String qrStudio = '/qr-studio';
  static const String waiter = '/waiter';
  static const String waiterVerify = '/waiter/verify';
  static const String kds = '/kds';
  static const String directBill = '/direct-bill';
  static const String bills = '/bills';
  static const String accounts = '/accounts';
  static const String logs = '/logs';
  static const String lan = '/lan';
  static const String reports = '/reports';
}

/// Canonical single-source-of-truth RBAC check for every route in [AppRoutes].
bool canAccessRoute(UserAccount? user, String route) {
  if (route == AppRoutes.login) return true;
  if (user == null || !user.isActive) return false;
  final p = user.permissions;
  return switch (route) {
    AppRoutes.dashboard =>
      user.role == UserRole.admin ||
          user.role == UserRole.manager ||
          user.role == UserRole.cashier,
    AppRoutes.tables => user.role != UserRole.kitchen,
    AppRoutes.waiter =>
      user.role == UserRole.admin ||
          user.role == UserRole.manager ||
          user.role == UserRole.waiter ||
          p.canVerifyCustomerSession,
    AppRoutes.waiterVerify =>
      user.role == UserRole.admin ||
          user.role == UserRole.manager ||
          user.role == UserRole.waiter ||
          p.canVerifyCustomerSession,
    AppRoutes.kds =>
      user.role == UserRole.admin ||
          user.role == UserRole.manager ||
          user.role == UserRole.kitchen,
    AppRoutes.directBill =>
      user.role == UserRole.admin || p.canMakeDirectBill,
    AppRoutes.bills =>
      user.role == UserRole.admin ||
          user.role == UserRole.manager ||
          user.role == UserRole.cashier ||
          p.canMakeDirectBill ||
          p.canAccessReports,
    AppRoutes.menu => user.role == UserRole.admin || p.canEditMenu,
    AppRoutes.qrStudio => user.role == UserRole.admin || p.canManageTables,
    AppRoutes.reports => user.role == UserRole.admin || p.canAccessReports,
    AppRoutes.accounts => user.role == UserRole.admin || p.canManageAccounts,
    AppRoutes.logs =>
      user.role == UserRole.admin || user.role == UserRole.manager,
    AppRoutes.lan =>
      user.role == UserRole.admin || p.canManageLanAndBackups,
    _ => false,
  };
}

/// Builds role-filtered sidebar / rail / bottom-nav destinations.
List<PgNavItem> buildPlateGridNavItems(PlateGridState state) {
  return [
    PgNavItem(
      route: AppRoutes.dashboard,
      label: 'Dashboard',
      icon: LucideIcons.layoutDashboard,
      isPrimary: true,
      canAccess: (u) => canAccessRoute(u, AppRoutes.dashboard),
    ),
    PgNavItem(
      route: AppRoutes.tables,
      label: 'Tables',
      icon: LucideIcons.grid,
      isPrimary: true,
      canAccess: (u) => canAccessRoute(u, AppRoutes.tables),
    ),
    PgNavItem(
      route: AppRoutes.waiter,
      label: 'Waiter POS',
      icon: LucideIcons.clipboardList,
      isPrimary: true,
      badgeCount: state.pendingDraftSessionsCount,
      canAccess: (u) => canAccessRoute(u, AppRoutes.waiter),
    ),
    PgNavItem(
      route: AppRoutes.kds,
      label: 'Kitchen KDS',
      icon: LucideIcons.chefHat,
      isPrimary: true,
      badgeCount: state.activeKotCount,
      canAccess: (u) => canAccessRoute(u, AppRoutes.kds),
    ),
    PgNavItem(
      route: AppRoutes.directBill,
      label: 'Direct Bill',
      icon: LucideIcons.receipt,
      isPrimary: true,
      shortcutHint: 'F2',
      canAccess: (u) => canAccessRoute(u, AppRoutes.directBill),
    ),
    PgNavItem(
      route: AppRoutes.bills,
      label: 'Bills',
      icon: LucideIcons.fileText,
      canAccess: (u) => canAccessRoute(u, AppRoutes.bills),
    ),
    PgNavItem(
      route: AppRoutes.menu,
      label: 'Menu',
      icon: LucideIcons.utensils,
      canAccess: (u) => canAccessRoute(u, AppRoutes.menu),
    ),
    PgNavItem(
      route: AppRoutes.qrStudio,
      label: 'QR Studio',
      icon: LucideIcons.qrCode,
      canAccess: (u) => canAccessRoute(u, AppRoutes.qrStudio),
    ),
    PgNavItem(
      route: AppRoutes.reports,
      label: 'Reports & P&L',
      icon: LucideIcons.barChart3,
      canAccess: (u) => canAccessRoute(u, AppRoutes.reports),
    ),
    PgNavItem(
      route: AppRoutes.accounts,
      label: 'Staff & RBAC',
      icon: LucideIcons.users,
      canAccess: (u) => canAccessRoute(u, AppRoutes.accounts),
    ),
    PgNavItem(
      route: AppRoutes.logs,
      label: 'Audit Logs',
      icon: LucideIcons.scrollText,
      canAccess: (u) => canAccessRoute(u, AppRoutes.logs),
    ),
    PgNavItem(
      route: AppRoutes.lan,
      label: 'LAN & Backups',
      icon: LucideIcons.wifi,
      canAccess: (u) => canAccessRoute(u, AppRoutes.lan),
    ),
  ];
}

/// Default landing route after authentication based on role.
String defaultRouteForRole(UserRole role) {
  return switch (role) {
    UserRole.kitchen => AppRoutes.kds,
    UserRole.waiter => AppRoutes.waiter,
    UserRole.cashier => AppRoutes.directBill,
    UserRole.admin || UserRole.manager => AppRoutes.dashboard,
  };
}

/// Returns the user's preferred permitted home route, preventing redirect loops
/// if an Admin customized or revoked default permissions for that user.
String defaultRouteForUser(UserAccount user) {
  if (!user.isActive) return AppRoutes.login;
  final preferred = defaultRouteForRole(user.role);
  if (canAccessRoute(user, preferred)) return preferred;
  const fallbackOrder = <String>[
    AppRoutes.dashboard,
    AppRoutes.directBill,
    AppRoutes.waiter,
    AppRoutes.kds,
    AppRoutes.tables,
    AppRoutes.bills,
    AppRoutes.menu,
    AppRoutes.qrStudio,
    AppRoutes.reports,
    AppRoutes.logs,
    AppRoutes.accounts,
    AppRoutes.lan,
  ];
  for (final route in fallbackOrder) {
    if (canAccessRoute(user, route)) return route;
  }
  return AppRoutes.login;
}

bool _sameUserAuthSignature(UserAccount? a, UserAccount? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null) return false;
  final pa = a.permissions;
  final pb = b.permissions;
  return a.id == b.id &&
      a.role == b.role &&
      a.isActive == b.isActive &&
      pa.canMakeDirectBill == pb.canMakeDirectBill &&
      pa.canApplyDiscount == pb.canApplyDiscount &&
      pa.maxDiscountPercent == pb.maxDiscountPercent &&
      pa.canVoidItem == pb.canVoidItem &&
      pa.canEditMenu == pb.canEditMenu &&
      pa.canManageTables == pb.canManageTables &&
      pa.canVerifyCustomerSession == pb.canVerifyCustomerSession &&
      pa.canCloseSession == pb.canCloseSession &&
      pa.canAccessReports == pb.canAccessReports &&
      pa.canManageLanAndBackups == pb.canManageLanAndBackups &&
      pa.canManageAccounts == pb.canManageAccounts;
}

/// Notifies [GoRouter] to re-evaluate auth & RBAC redirects when user state changes.
class _AuthRefreshNotifier extends ChangeNotifier {
  void trigger() => notifyListeners();
}

/// Central `go_router` configuration wired to all 14 live PlateGrid screens.
final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _AuthRefreshNotifier();
  ref.listen<UserAccount?>(currentUserProvider, (prev, next) {
    if (!_sameUserAuthSignature(prev, next)) {
      refreshNotifier.trigger();
    }
  });
  ref.onDispose(refreshNotifier.dispose);

  return GoRouter(
    initialLocation: AppRoutes.login,
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final appState = ref.read(appDataProvider);
      final user = appState.currentUser;
      final isLoggingIn = state.matchedLocation == AppRoutes.login;
      if (user == null || !user.isActive) {
        return isLoggingIn ? null : AppRoutes.login;
      }
      if (isLoggingIn) {
        return defaultRouteForUser(user);
      }
      if (!canAccessRoute(user, state.matchedLocation)) {
        final target = defaultRouteForUser(user);
        return target == state.matchedLocation ? null : target;
      }
      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => LoginScreen(
          onLoginSuccess: (user) => context.go(defaultRouteForUser(user)),
        ),
      ),
      ShellRoute(
        builder: (context, state, child) {
          return _ShellHost(
            currentRoute: state.matchedLocation,
            child: child,
          );
        },
        routes: [
          GoRoute(
            path: AppRoutes.dashboard,
            builder: (context, state) => const DashboardOverviewScreen(),
          ),
          GoRoute(
            path: AppRoutes.tables,
            builder: (context, state) => FloorPlanScreen(
              onOpenWaiterOrder: (_) => context.go(AppRoutes.waiter),
              onOpenWaiterVerify: (table, session) {
                final query = <String, String>{
                  'tableId': table.id,
                  if (session != null && session.sessionId.isNotEmpty)
                    'sessionId': session.sessionId,
                };
                context.go(
                  Uri(
                    path: AppRoutes.waiterVerify,
                    queryParameters: query,
                  ).toString(),
                );
              },
              onOpenSettlement: (table, _) {
                showTableSettlementSheet(context, tableId: table.id);
              },
              onOpenQrStudio: (table) {
                context.go(
                  Uri(
                    path: AppRoutes.qrStudio,
                    queryParameters: {'tableId': table.id},
                  ).toString(),
                );
              },
            ),
          ),
          GoRoute(
            path: AppRoutes.menu,
            builder: (context, state) => const MenuManagerScreen(),
          ),
          GoRoute(
            path: AppRoutes.qrStudio,
            builder: (context, state) => QrStudioScreen(
              initialTableId: state.uri.queryParameters['tableId'],
            ),
          ),
          GoRoute(
            path: AppRoutes.waiter,
            builder: (context, state) => WaiterOrdersScreen(
              onOpenVerifyQr: (sessionId) {
                final query = <String, String>{
                  if (sessionId != null && sessionId.isNotEmpty)
                    'sessionId': sessionId,
                };
                context.go(
                  Uri(
                    path: AppRoutes.waiterVerify,
                    queryParameters: query.isEmpty ? null : query,
                  ).toString(),
                );
              },
              onOpenSettlement: (tableId) {
                showTableSettlementSheet(context, tableId: tableId);
              },
              onOpenFloorPlan: () => context.go(AppRoutes.tables),
            ),
          ),
          GoRoute(
            path: AppRoutes.waiterVerify,
            builder: (context, state) {
              final extra = state.extra;
              final extraMap = extra is Map
                  ? Map<String, dynamic>.from(extra)
                  : const <String, dynamic>{};
              final sessionId = state.uri.queryParameters['sessionId'] ??
                  extraMap['sessionId']?.toString();
              final tableId = state.uri.queryParameters['tableId'] ??
                  extraMap['tableId']?.toString();
              final qrPayload = state.uri.queryParameters['qr'] ??
                  extraMap['qr']?.toString() ??
                  (extra is String ? extra : null);
              return WaiterVerificationScreen(
                initialSessionId: sessionId,
                initialTableId: tableId,
                initialQrPayload: qrPayload,
                onOpenActiveOrders: () => context.go(AppRoutes.waiter),
              );
            },
          ),
          GoRoute(
            path: AppRoutes.kds,
            builder: (context, state) => const KdsScreen(),
          ),
          GoRoute(
            path: AppRoutes.directBill,
            builder: (context, state) => const DirectBillScreen(),
          ),
          GoRoute(
            path: AppRoutes.bills,
            builder: (context, state) => const BillsHistoryScreen(),
          ),
          GoRoute(
            path: AppRoutes.accounts,
            builder: (context, state) => const AccountsManagementScreen(),
          ),
          GoRoute(
            path: AppRoutes.logs,
            builder: (context, state) => const AuditLogsScreen(),
          ),
          GoRoute(
            path: AppRoutes.lan,
            builder: (context, state) => const LanManagementScreen(),
          ),
          GoRoute(
            path: AppRoutes.reports,
            builder: (context, state) => const ReportsScreen(),
          ),
        ],
      ),
    ],
  );
});

class _ShellHost extends ConsumerWidget {
  const _ShellHost({required this.currentRoute, required this.child});

  final String currentRoute;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appDataProvider);
    final user = state.currentUser;
    final navItems = buildPlateGridNavItems(state);
    final router = GoRouter.of(context);
    final canManageLan = canAccessRoute(user, AppRoutes.lan);
    final isAdminOrManager =
        user != null &&
        (user.role == UserRole.admin ||
            user.role == UserRole.manager ||
            user.permissions.canManageLanAndBackups);
    final canDirectBill = canAccessRoute(user, AppRoutes.directBill);
    final effectiveLanStatus = state.lanStatus.copyWith(
      hostAlias: state.config.hostAlias,
      maskHostIp: state.config.maskHostIpInUi,
    );
    final endpointLabel = effectiveLanStatus.mode == AppMode.offline
        ? 'Local JSON only'
        : effectiveLanStatus.displayEndpoint(
            isAdminOrManager: isAdminOrManager,
          );

    return AdaptiveShell(
      currentRoute: currentRoute,
      navItems: navItems,
      currentUser: user,
      lanStatus: effectiveLanStatus,
      restaurantName: state.config.name,
      maskHostIp: !isAdminOrManager && state.config.maskHostIpInUi,
      lanEndpointOverride: endpointLabel,
      onNavigate: (route) {
        if (canAccessRoute(user, route)) {
          router.go(route);
        }
      },
      onLanPillTap: canManageLan ? () => router.go(AppRoutes.lan) : null,
      onLockTerminal: () async {
        await ref.read(appDataProvider.notifier).lockSession();
        if (context.mounted) {
          router.go(AppRoutes.login);
        }
      },
      onLogout: () async {
        await ref.read(appDataProvider.notifier).logout();
        if (context.mounted) {
          router.go(AppRoutes.login);
        }
      },
      onDirectBillShortcut: canDirectBill
          ? () => router.go(AppRoutes.directBill)
          : null,
      onSearchShortcut: () => PlateGridShortcutBus.triggerSearch(),
      onPrintShortcut: () => PlateGridShortcutBus.triggerPrint(),
      child: child,
    );
  }
}
