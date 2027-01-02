import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../features/accounts/accounts.dart';
import '../../features/billing/billing.dart';
import '../../features/cloud_sync/cloud_sync.dart';
import '../../features/customer_qr/customer_qr.dart';
import '../../features/kds/kds.dart';
import '../../features/landing/landing.dart';
import '../../features/logs/logs.dart';
import '../../features/menu/menu.dart';
import '../../features/profile/profile.dart';
import '../../features/reports/reports.dart';
import '../../features/settings/settings.dart';
import '../../features/stock/stock.dart';
import '../../features/tables/tables.dart';
import '../../features/waiter_orders/waiter_orders.dart';
import '../../features/web_menu_backups/web_menu_backups.dart';
import '../models/models.dart';
import '../providers/app_providers.dart';
import '../search/search.dart';
import '../theme/plategrid_theme.dart';
import '../utils/utils.dart';
import '../widgets/widgets.dart';

export '../widgets/pg_motion_widgets.dart'
    show showPgBottomSheet, showPgModalDialog;

/// Smooth shared-axis `GoRouter` page transition with synchronized incoming and
/// outgoing cross-fade, subtle depth-scale (`0.988 -> 1.0`), and gentle glide.
class PgSharedAxisPage<T> extends CustomTransitionPage<T> {
  PgSharedAxisPage({
    required super.child,
    required BuildContext context,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
    Axis axis = Axis.horizontal,
  }) : super(
         transitionDuration: PgMotion.duration(
           context,
           const Duration(milliseconds: 280),
         ),
         reverseTransitionDuration: PgMotion.duration(
           context,
           const Duration(milliseconds: 190),
         ),
         transitionsBuilder: (context, animation, secondaryAnimation, child) {
           if (PgMotion.reduced(context)) return child;
           final enterCurved = CurvedAnimation(
             parent: animation,
             curve: PgMotion.emphasizedDecelerate,
             reverseCurve: PgMotion.emphasizedAccelerate,
           );
           final exitCurved = CurvedAnimation(
             parent: secondaryAnimation,
             curve: PgMotion.emphasizedAccelerate,
             reverseCurve: PgMotion.emphasizedDecelerate,
           );
           final enterOffsetBegin = axis == Axis.horizontal
               ? const Offset(12, 0)
               : const Offset(0, 10);
           final exitOffsetEnd = axis == Axis.horizontal
               ? const Offset(-8, 0)
               : const Offset(0, -6);

           return AnimatedBuilder(
             animation: Listenable.merge([enterCurved, exitCurved]),
             child: child,
             builder: (context, innerChild) {
               final enterVal = enterCurved.value.clamp(0.0, 1.0);
               final exitVal = exitCurved.value.clamp(0.0, 1.0);
               final opacity = (enterVal * (1.0 - exitVal)).clamp(0.0, 1.0);
               final offset =
                   Offset.lerp(enterOffsetBegin, Offset.zero, enterVal)! +
                   Offset.lerp(Offset.zero, exitOffsetEnd, exitVal)!;
               final scale =
                   (0.988 + 0.012 * enterVal) * (1.0 - 0.008 * exitVal);
               return Opacity(
                 opacity: opacity,
                 child: Transform.translate(
                   offset: offset,
                   child: Transform.scale(
                     scale: scale,
                     alignment: Alignment.topCenter,
                     child: innerChild,
                   ),
                 ),
               );
             },
           );
         },
       );
}

/// Shared-axis imperative [PageRouteBuilder] for `Navigator.push` flows.
class PgSharedAxisPageRoute<T> extends PageRouteBuilder<T> {
  PgSharedAxisPageRoute({
    required WidgetBuilder builder,
    required BuildContext context,
    Axis axis = Axis.horizontal,
    super.settings,
  }) : super(
         transitionDuration: PgMotion.duration(context, PgMotion.medium),
         reverseTransitionDuration: PgMotion.duration(context, PgMotion.fast),
         pageBuilder: (ctx, animation, secondaryAnimation) => builder(ctx),
         transitionsBuilder: (ctx, animation, secondaryAnimation, child) {
           if (PgMotion.reduced(ctx)) return child;
           final curved = CurvedAnimation(
             parent: animation,
             curve: PgMotion.emphasizedDecelerate,
             reverseCurve: PgMotion.emphasizedAccelerate,
           );
           final offsetBegin = axis == Axis.horizontal
               ? const Offset(12, 0)
               : const Offset(0, 12);
           final offset = Tween<Offset>(
             begin: offsetBegin,
             end: Offset.zero,
           ).evaluate(curved);
           final scale = Tween<double>(begin: 0.985, end: 1.0).evaluate(curved);
           return FadeTransition(
             opacity: curved,
             child: Transform.translate(
               offset: offset,
               child: Transform.scale(scale: scale, child: child),
             ),
           );
         },
       );
}

/// Canonical route constants for every screen in Dawatos POS.
abstract final class AppRoutes {
  static const String landing = '/landing';
  static const String login = '/login';
  static const String dashboard = '/dashboard';
  static const String tables = '/tables';
  static const String menu = '/menu';
  static const String stock = '/stock';
  static const String stockHistory = '/stock/history';
  static const String stockRestock = '/stock/restock';
  static const String qrStudio = '/qr-studio';
  static const String waiter = '/waiter';
  static const String waiterVerify = '/waiter/verify';
  static const String kds = '/kds';
  static const String directBill = '/direct-bill';
  static const String bills = '/bills';
  static const String accounts = '/accounts';
  static const String logs = '/logs';
  static const String cloud = '/cloud';
  static const String lan = '/lan';
  static const String printers = '/printers';
  static const String webMenu = '/web-menu';
  static const String profile = '/profile';
  static const String userProfile = '/my-profile';
  static const String settings = '/settings';
  static const String privacy = '/privacy';
  static const String terms = '/terms';
  static const String reports = '/reports';
  static const String reportsSales = '/reports/sales';
  static const String reportsExpenses = '/reports/expenses';
  static const String reportsGst = '/reports/gst';
  static const String reportsTables = '/reports/tables';
  static const String reportsStock = '/reports/stock';
  static const String reportsMenu = '/reports/menu';
  static const String reportsPnl = '/reports/pnl';
}

/// Canonical single-source-of-truth RBAC check for every route in [AppRoutes].
bool canAccessRoute(UserAccount? user, String route) {
  if (route == AppRoutes.login || route == AppRoutes.landing) return true;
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
    AppRoutes.stock ||
    AppRoutes.stockHistory ||
    AppRoutes.stockRestock =>
      user.role == UserRole.admin ||
          user.role == UserRole.manager ||
          user.role == UserRole.kitchen ||
          user.role == UserRole.cashier ||
          p.canEditMenu ||
          p.canAccessReports,
    AppRoutes.qrStudio => user.role == UserRole.admin || p.canManageTables,
    AppRoutes.reports ||
    AppRoutes.reportsSales ||
    AppRoutes.reportsExpenses ||
    AppRoutes.reportsGst ||
    AppRoutes.reportsTables ||
    AppRoutes.reportsStock ||
    AppRoutes.reportsMenu ||
    AppRoutes.reportsPnl =>
      user.role == UserRole.admin || p.canAccessReports,
    AppRoutes.accounts => user.role == UserRole.admin || p.canManageAccounts,
    AppRoutes.logs =>
      user.role == UserRole.admin || user.role == UserRole.manager,
    AppRoutes.cloud || AppRoutes.lan =>
      user.role == UserRole.admin ||
          user.role == UserRole.manager ||
          p.canManageWebMenuAndBackups,
    AppRoutes.printers =>
      user.role == UserRole.admin ||
          user.role == UserRole.manager ||
          user.role == UserRole.cashier ||
          p.canManageWebMenuAndBackups ||
          p.canMakeDirectBill,
    AppRoutes.webMenu =>
      user.role == UserRole.admin || p.canManageWebMenuAndBackups,
    AppRoutes.profile =>
      user.role == UserRole.admin || user.role == UserRole.manager,
    AppRoutes.userProfile => true,
    AppRoutes.settings => true,
    AppRoutes.privacy => true,
    AppRoutes.terms => true,
    _ => false,
  };
}

/// Builds role-filtered sidebar / rail / bottom-nav destinations.
///
/// Primary dock order for mobile (`Dashboard · Tables · Scan QR · Bills · More`)
/// puts the 4 highest-frequency operational views in the floating bottom capsule.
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
      route: AppRoutes.waiterVerify,
      label: 'Scan & Order',
      icon: LucideIcons.scanLine,
      isPrimary: true,
      badgeCount:
          state.pendingDraftSessionsCount + state.activeWaiterCalls.length,
      canAccess: (u) => canAccessRoute(u, AppRoutes.waiterVerify),
    ),
    PgNavItem(
      route: AppRoutes.bills,
      label: 'Bills',
      icon: LucideIcons.fileText,
      isPrimary: true,
      canAccess: (u) => canAccessRoute(u, AppRoutes.bills),
    ),
    PgNavItem(
      route: AppRoutes.waiter,
      label: 'Waiter POS',
      icon: LucideIcons.clipboardList,
      isPrimary: true,
      badgeCount: state.readyToServeKotCount,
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
      route: AppRoutes.menu,
      label: 'Menu',
      icon: LucideIcons.utensils,
      canAccess: (u) => canAccessRoute(u, AppRoutes.menu),
    ),
    PgNavItem(
      route: AppRoutes.stock,
      label: 'Stock',
      icon: LucideIcons.package,
      badgeCount: state.stockAttentionCount,
      canAccess: (u) => canAccessRoute(u, AppRoutes.stock),
    ),
    PgNavItem(
      route: AppRoutes.qrStudio,
      label: 'QR Studio',
      icon: LucideIcons.qrCode,
      canAccess: (u) => canAccessRoute(u, AppRoutes.qrStudio),
    ),
    PgNavItem(
      route: AppRoutes.reports,
      label: 'Reports',
      icon: LucideIcons.barChart3,
      canAccess: (u) => canAccessRoute(u, AppRoutes.reports),
    ),
    PgNavItem(
      route: AppRoutes.settings,
      label: 'Settings',
      icon: LucideIcons.settings,
      badgeCount: state.currentUser?.pendingLegalCount ?? 0,
      canAccess: (u) => canAccessRoute(u, AppRoutes.settings),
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
      route: AppRoutes.cloud,
      label: 'Cloud & Sync',
      icon: LucideIcons.cloud,
      badgeCount: state.cloudStatus.conflictCount,
      canAccess: (u) => canAccessRoute(u, AppRoutes.cloud),
    ),
    PgNavItem(
      route: AppRoutes.printers,
      label: 'Printers',
      icon: LucideIcons.printer,
      canAccess: (u) => canAccessRoute(u, AppRoutes.printers),
    ),
    PgNavItem(
      route: AppRoutes.profile,
      label: 'Resto Profile',
      icon: LucideIcons.store,
      canAccess: (u) => canAccessRoute(u, AppRoutes.profile),
    ),
    PgNavItem(
      route: AppRoutes.webMenu,
      label: 'Backups',
      icon: LucideIcons.databaseBackup,
      canAccess: (u) => canAccessRoute(u, AppRoutes.webMenu),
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

/// Returns the user's preferred permitted home route.
String defaultRouteForUser(UserAccount user) {
  if (!user.isActive) return AppRoutes.login;
  final preferred = defaultRouteForRole(user.role);
  if (canAccessRoute(user, preferred)) return preferred;
  const fallbackOrder = <String>[
    AppRoutes.dashboard,
    AppRoutes.directBill,
    AppRoutes.waiter,
    AppRoutes.waiterVerify,
    AppRoutes.kds,
    AppRoutes.tables,
    AppRoutes.bills,
    AppRoutes.menu,
    AppRoutes.stock,
    AppRoutes.qrStudio,
    AppRoutes.reports,
    AppRoutes.logs,
    AppRoutes.accounts,
    AppRoutes.cloud,
    AppRoutes.webMenu,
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
      pa.canManageWebMenuAndBackups == pb.canManageWebMenuAndBackups &&
      pa.canManageAccounts == pb.canManageAccounts;
}

class _AuthRefreshNotifier extends ChangeNotifier {
  void trigger() => notifyListeners();
}

/// Initial unauthenticated route for [appRouterProvider].
///
/// Overridden to [AppRoutes.landing] by [DawatosBootstrapApp] so users opening
/// the app experience the 5-second white-theme intro -> Apple-style Dawatos
/// Landing Page -> "Login to your Resto" -> Sign-In flow.
final initialUnauthenticatedRouteProvider = Provider<String>(
  (ref) => AppRoutes.login,
);

/// Central `go_router` configuration wired to all PlateGrid screens.
final appRouterProvider = Provider<GoRouter>((ref) {
  final initialRoute = ref.watch(initialUnauthenticatedRouteProvider);
  final refreshNotifier = _AuthRefreshNotifier();
  ref.listen<UserAccount?>(currentUserProvider, (prev, next) {
    if (!_sameUserAuthSignature(prev, next)) {
      refreshNotifier.trigger();
    }
  });
  ref.onDispose(refreshNotifier.dispose);

  return GoRouter(
    initialLocation: initialRoute,
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final appState = ref.read(appDataProvider);
      final user = appState.currentUser;
      final isPublicRoute =
          state.matchedLocation == AppRoutes.login ||
          state.matchedLocation == AppRoutes.landing;
      if (user == null || !user.isActive) {
        return isPublicRoute ? null : AppRoutes.login;
      }
      if (isPublicRoute) {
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
        path: AppRoutes.landing,
        pageBuilder: (context, state) => PgSharedAxisPage(
          key: state.pageKey,
          context: context,
          axis: Axis.vertical,
          child: DawatosLandingPage(
            onLoginToResto: () => context.go(AppRoutes.login),
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.login,
        pageBuilder: (context, state) => PgSharedAxisPage(
          key: state.pageKey,
          context: context,
          axis: Axis.vertical,
          child: LoginScreen(
            onLoginSuccess: (user) => context.go(defaultRouteForUser(user)),
            onOpenLanding: () => context.go(AppRoutes.landing),
          ),
        ),
      ),
      ShellRoute(
        pageBuilder: (context, state, child) {
          return PgSharedAxisPage(
            key: state.pageKey,
            context: context,
            axis: Axis.horizontal,
            child: _ShellHost(
              currentRoute: state.matchedLocation,
              child: child,
            ),
          );
        },
        routes: [
          GoRoute(
            path: AppRoutes.dashboard,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const DashboardOverviewScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.tables,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: FloorPlanScreen(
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
          ),
          GoRoute(
            path: AppRoutes.menu,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const MenuManagerScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.stock,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const StockHubScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.stockHistory,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const StockMovementsScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.stockRestock,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const StockRestockPlannerScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.qrStudio,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: QrStudioScreen(
                initialTableId: state.uri.queryParameters['tableId'],
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.waiter,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: WaiterOrdersScreen(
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
          ),
          GoRoute(
            path: AppRoutes.waiterVerify,
            pageBuilder: (context, state) {
              final extra = state.extra;
              final extraMap = extra is Map
                  ? Map<String, dynamic>.from(extra)
                  : const <String, dynamic>{};
              final sessionId =
                  state.uri.queryParameters['sessionId'] ??
                  extraMap['sessionId']?.toString();
              final tableId =
                  state.uri.queryParameters['tableId'] ??
                  extraMap['tableId']?.toString();
              final qrPayload =
                  state.uri.queryParameters['qr'] ??
                  extraMap['qr']?.toString() ??
                  (extra is String ? extra : null);
              return PgSharedAxisPage(
                key: state.pageKey,
                context: context,
                axis: Axis.vertical,
                child: WaiterVerificationScreen(
                  initialSessionId: sessionId,
                  initialTableId: tableId,
                  initialQrPayload: qrPayload,
                  onOpenActiveOrders: () => context.go(AppRoutes.waiter),
                  onOpenKds: () => context.go(AppRoutes.kds),
                ),
              );
            },
          ),
          GoRoute(
            path: AppRoutes.kds,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const KdsScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.directBill,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const DirectBillScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.bills,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const BillsHistoryScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.accounts,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const AccountsManagementScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.logs,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const AuditLogsScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.cloud,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const CloudHubScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.lan,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const CloudHubScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.printers,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const PrintersSetupScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.webMenu,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const WebMenuBackupsScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.profile,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const RestaurantProfileScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.userProfile,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const UserProfileScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.settings,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: SettingsHubScreen(
                initialTab: state.uri.queryParameters['tab'],
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.privacy,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const PrivacyPolicyScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.terms,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const TermsConditionsScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.reports,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const ReportsHubScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.reportsSales,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const SalesReportScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.reportsExpenses,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const ExpenseReportScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.reportsGst,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const GstReportScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.reportsTables,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const TableReportScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.reportsStock,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const StockReportScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.reportsMenu,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const MenuReportScreen(),
            ),
          ),
          GoRoute(
            path: AppRoutes.reportsPnl,
            pageBuilder: (context, state) => PgSharedAxisPage(
              key: state.pageKey,
              context: context,
              axis: Axis.vertical,
              child: const PnlReportScreen(),
            ),
          ),
        ],
      ),
    ],
  );
});

class _ShellHost extends ConsumerStatefulWidget {
  const _ShellHost({required this.currentRoute, required this.child});

  final String currentRoute;
  final Widget child;

  @override
  ConsumerState<_ShellHost> createState() => _ShellHostState();
}

class _ShellHostState extends ConsumerState<_ShellHost> {
  Set<String> _knownReadySignatures = <String>{};
  final Set<String> _dismissedNotificationIds = <String>{};
  String? _lastQrScanAlertId;
  String? _lastWaiterCallAlertId;

  @override
  void initState() {
    super.initState();
    final initialState = ref.read(appDataProvider);
    _knownReadySignatures = initialState
        .readyPickupAlerts
        .map((a) => a.signature)
        .toSet();
    _lastQrScanAlertId = initialState.latestQrScanAlert?.id;
    _lastWaiterCallAlertId = initialState.latestWaiterCallAlert?.id;
  }

  void _onAppStateChanged(PlateGridState? prev, PlateGridState next) {
    final user = next.currentUser;
    final waiterCall = next.latestWaiterCallAlert;
    if (waiterCall != null && waiterCall.id != _lastWaiterCallAlertId) {
      _lastWaiterCallAlertId = waiterCall.id;
      if (mounted &&
          user != null &&
          (canAccessRoute(user, AppRoutes.waiterVerify) ||
              canAccessRoute(user, AppRoutes.waiter) ||
              canAccessRoute(user, AppRoutes.tables))) {
        unawaited(ref.read(kdsAudioChimeProvider).playReadyAlert());
        final tableLabel = waiterCall.tableName.trim().isNotEmpty
            ? '${waiterCall.tableCode} (${waiterCall.tableName})'
            : 'Table ${waiterCall.tableCode}';
        if (waiterCall.isPreBookedHelp) {
          PgToast.warning(
            context,
            '$tableLabel (Pre-Booked) · Guest Needs Seating',
            subtitle: 'Guest requested waiter assistance at a pre-booked table.',
            dedupeKey: 'global_waiter_call_${waiterCall.tableId}',
            duration: const Duration(seconds: 12),
            actionLabel: 'Floor Plan',
            onAction: () {
              if (mounted) GoRouter.of(context).go(AppRoutes.tables);
            },
          );
        } else {
          final refLabel = waiterCall.orderRef.isNotEmpty
              ? ' (${waiterCall.orderRef})'
              : '';
          final subBits = <String>[
            if (waiterCall.itemCount > 0)
              '${waiterCall.itemCount} item${waiterCall.itemCount == 1 ? '' : 's'}',
            if (waiterCall.estimatedTotal > 0)
              PgFormatters.inr(waiterCall.estimatedTotal, trimZeroDecimals: true),
            'Go to table & scan Order QR',
          ];
          PgToast.warning(
            context,
            '$tableLabel · Waiter Called$refLabel',
            subtitle: subBits.join(' · '),
            dedupeKey: 'global_waiter_call_${waiterCall.tableId}',
            duration: const Duration(seconds: 12),
            actionLabel: 'Scan QR',
            onAction: () {
              if (!mounted) return;
              GoRouter.of(context).go(
                Uri(
                  path: AppRoutes.waiterVerify,
                  queryParameters: {'tableId': waiterCall.tableId},
                ).toString(),
              );
            },
          );
        }
      }
    }

    final scanAlert = next.latestQrScanAlert;
    if (scanAlert != null && scanAlert.id != _lastQrScanAlertId) {
      _lastQrScanAlertId = scanAlert.id;
      if (mounted &&
          user != null &&
          (canAccessRoute(user, AppRoutes.waiter) ||
              canAccessRoute(user, AppRoutes.tables))) {
        final tableLabel = scanAlert.tableName.trim().isNotEmpty
            ? '${scanAlert.tableCode} (${scanAlert.tableName})'
            : 'Table ${scanAlert.tableCode}';
        PgToast.info(
          context,
          '$tableLabel · Guest scanned QR',
          subtitle: scanAlert.tableState == 'preBooked'
              ? 'Pre-booked table scanned — open table to seat guests.'
              : 'Table is vacant — open table to generate Guest PIN.',
          dedupeKey: 'global_qr_scan_${scanAlert.tableId}',
          duration: const Duration(seconds: 10),
          actionLabel: 'Open Table',
          onAction: () {
            unawaited(() async {
              try {
                final session = await ref
                    .read(appDataProvider.notifier)
                    .openTableSession(scanAlert.tableId);
                if (!mounted) return;
                PgToast.success(
                  context,
                  'Opened Table ${session.tableCode}',
                  subtitle:
                      'Guest PIN: ${(session.tablePin ?? '').isNotEmpty ? session.tablePin : '----'}',
                  dedupeKey: 'global_qr_opened_${session.tableId}',
                );
              } on SyncMutationException catch (e) {
                if (mounted) PgToast.error(context, e.message);
              } catch (e) {
                if (mounted) PgToast.error(context, e.toString());
              }
            }());
          },
        );
      }
    }

    final nextAlerts = next.readyPickupAlerts;
    final nextSigs = nextAlerts.map((a) => a.signature).toSet();
    final newlyReady = nextAlerts
        .where((a) => !_knownReadySignatures.contains(a.signature))
        .toList();
    _knownReadySignatures = nextSigs;

    if (newlyReady.isEmpty || !mounted) return;
    if (user == null) return;
    final receivesWaiterAlerts =
        canAccessRoute(user, AppRoutes.waiter) ||
        canAccessRoute(user, AppRoutes.tables);
    if (!receivesWaiterAlerts || widget.currentRoute == AppRoutes.kds) return;

    if (widget.currentRoute != AppRoutes.waiter) {
      unawaited(ref.read(kdsAudioChimeProvider).playReadyAlert());
    }

    final first = newlyReady.first;
    final extraCount = newlyReady.length - 1;
    final subtitle = extraCount > 0
        ? '${first.readyItemsSummary} (+$extraCount more table${extraCount == 1 ? '' : 's'} ready)'
        : '${first.readyItemsSummary} (${first.kot.kotNumber})${first.cookingItems.isNotEmpty ? ' • ${first.cookingItems.length} still cooking' : ''}';
    PgToast.success(
      context,
      '${first.tableLabel} · Items Ready to Serve!',
      subtitle: subtitle,
      dedupeKey: 'global_ready_${first.signature}',
      actionLabel: 'Serve Ready',
      onAction: () {
        unawaited(() async {
          try {
            await ref
                .read(appDataProvider.notifier)
                .serveReadyItemsForKot(first.kot.id);
          } on SyncMutationException catch (e) {
            if (mounted) PgToast.error(context, e.message);
          }
        }());
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<PlateGridState>(appDataProvider, _onAppStateChanged);

    final state = ref.watch(appDataProvider);
    final user = state.currentUser;
    final navItems = buildPlateGridNavItems(state);
    final router = GoRouter.of(context);
    final canManageCloud = canAccessRoute(user, AppRoutes.cloud);
    final canManageWebMenu = canAccessRoute(user, AppRoutes.webMenu);
    final canEditMenu = canAccessRoute(user, AppRoutes.menu);
    final canDirectBill = canAccessRoute(user, AppRoutes.directBill);
    final canTables = canAccessRoute(user, AppRoutes.tables);
    final canKds = canAccessRoute(user, AppRoutes.kds);
    final readyAlerts = state.readyPickupAlerts;
    final receivesWaiterAlerts =
        user != null &&
        (canAccessRoute(user, AppRoutes.waiter) ||
            canAccessRoute(user, AppRoutes.tables));
    final cloudStatus = state.cloudStatus;
    final endpointLabel = cloudStatus.displayEndpoint;
    final config = state.config;
    const webMenuStatus = LiveWebMenuStatus();

    var liveActiveTables = 0;
    var liveSeatedGuests = 0;
    final now = DateTime.now();
    for (final table in state.tables) {
      final snap = TableLiveSnapshot.compute(
        table: table,
        sessions: state.sessions,
        kots: state.kots,
        now: now,
      );
      if (snap.effectiveStatus != TableStatus.free) {
        liveActiveTables++;
        liveSeatedGuests += snap.activeGuestCount;
      }
    }

    String? shellTitle;
    String? shellSubtitle;
    if (widget.currentRoute == AppRoutes.userProfile) {
      shellTitle = 'My Account';
      shellSubtitle = user != null
          ? '${user.displayName} · ${user.role.label}'
          : 'Account Preferences';
    } else if (widget.currentRoute == AppRoutes.privacy) {
      shellTitle = 'Privacy Policy';
      shellSubtitle = 'Dawatos v${LegalPolicyVersions.privacyVersion}';
    } else if (widget.currentRoute == AppRoutes.terms) {
      shellTitle = 'Terms & Conditions';
      shellSubtitle = 'Dawatos v${LegalPolicyVersions.termsVersion}';
    } else if (widget.currentRoute == AppRoutes.stock) {
      shellTitle = 'Stock & Inventory';
      shellSubtitle = state.stockAttentionCount > 0
          ? '${state.stockItems.where((s) => s.isActive).length} SKUs · ${state.stockAttentionCount} Need Attention'
          : '${state.stockItems.where((s) => s.isActive).length} Active SKUs · All Healthy';
    } else if (widget.currentRoute == AppRoutes.stockHistory) {
      shellTitle = 'Stock Movement Ledger';
      shellSubtitle = '${state.stockMovements.length} Inventory Transactions';
    } else if (widget.currentRoute == AppRoutes.stockRestock) {
      shellTitle = 'Smart Restock Planner';
      shellSubtitle = 'Top Up Low & Out-of-Stock Items to Par';
    } else if (widget.currentRoute == AppRoutes.printers) {
      shellTitle = 'Printers & Receipt Setup';
      shellSubtitle = config.printerPaperSize.label;
    } else if (widget.currentRoute == AppRoutes.reports) {
      shellTitle = 'Reports';
      shellSubtitle = '7 Dedicated Analytics Suites';
    } else if (widget.currentRoute == AppRoutes.reportsSales) {
      shellTitle = 'Sales Report';
      shellSubtitle = 'Revenue, Peak Windows & Payment Mix';
    } else if (widget.currentRoute == AppRoutes.reportsExpenses) {
      shellTitle = 'Expense Report';
      shellSubtitle = 'Operating Costs & Burn Rate';
    } else if (widget.currentRoute == AppRoutes.reportsGst) {
      shellTitle = 'GST Report';
      shellSubtitle = 'GSTR-1 Tax Slabs & Invoice Register';
    } else if (widget.currentRoute == AppRoutes.reportsTables) {
      shellTitle = 'All Tables Report';
      shellSubtitle = 'Floor & Zone Occupancy Intelligence';
    } else if (widget.currentRoute == AppRoutes.reportsStock) {
      shellTitle = 'Stock Report';
      shellSubtitle = 'Consumption Velocity & 7-Day Prep Forecast';
    } else if (widget.currentRoute == AppRoutes.reportsMenu) {
      shellTitle = 'Menu Report';
      shellSubtitle = 'BCG Matrix, Stars & Dish Engineering';
    } else if (widget.currentRoute == AppRoutes.reportsPnl) {
      shellTitle = 'Profit & Loss';
      shellSubtitle = 'Income Statement & Margin Health';
    } else if (widget.currentRoute == AppRoutes.tables ||
        widget.currentRoute.startsWith('${AppRoutes.tables}/')) {
      shellTitle = 'Live Floor Plan';
      shellSubtitle =
          '$liveActiveTables of ${state.tables.length} Tables Active • $liveSeatedGuests Guests';
    }

    final searchCache = ref.read(globalSearchIndexCacheProvider);
    final visibleNavTargets = <PgSearchNavTarget>[
      for (final item in navItems)
        if (item.isVisibleTo(user))
          PgSearchNavTarget(
            route: item.route,
            label: item.label,
            icon: item.icon,
            shortcutHint: item.shortcutHint,
            badgeCount: item.badgeCount,
            isPrimary: item.isPrimary,
          ),
      if (user != null) ...[
        const PgSearchNavTarget(
          route: AppRoutes.userProfile,
          label: 'My Account & Session',
          icon: LucideIcons.userCog,
          subtitle: 'Account, PIN, password & session controls',
          keywords: ['profile', 'account', 'pin', 'password', 'logout', 'lock'],
        ),
        const PgSearchNavTarget(
          route: AppRoutes.privacy,
          label: 'Privacy Policy',
          icon: LucideIcons.shield,
          subtitle: 'Data protection, encryption & user consent',
          keywords: ['privacy', 'policy', 'data', 'encryption', 'legal', 'consent'],
        ),
        const PgSearchNavTarget(
          route: AppRoutes.terms,
          label: 'Terms & Conditions',
          icon: LucideIcons.fileCheck2,
          subtitle: 'License, GST compliance & staff terms',
          keywords: ['terms', 'conditions', 'agreement', 'legal', 'license'],
        ),
      ],
      if (canAccessRoute(user, AppRoutes.stock)) ...[
        const PgSearchNavTarget(
          route: AppRoutes.stockHistory,
          label: 'Stock Movement Ledger',
          icon: LucideIcons.history,
          subtitle: 'Full Stock In (+), Stock Out (−) & Wastage audit trail',
          keywords: ['stock', 'history', 'ledger', 'movements', 'inventory', 'waste'],
        ),
        const PgSearchNavTarget(
          route: AppRoutes.stockRestock,
          label: 'Smart Restock Planner',
          icon: LucideIcons.truck,
          subtitle: '1-click bulk restock for low and out-of-stock SKUs',
          keywords: ['restock', 'reorder', 'purchase', 'supplier', 'par', 'stock'],
        ),
      ],
      if (canAccessRoute(user, AppRoutes.reports)) ...[
        const PgSearchNavTarget(
          route: AppRoutes.reportsSales,
          label: 'Sales Report',
          icon: LucideIcons.trendingUp,
          subtitle: 'Revenue trends, AOV, payment modes & peak hours',
          keywords: ['sales', 'sell', 'revenue', 'turnover', 'reports'],
        ),
        const PgSearchNavTarget(
          route: AppRoutes.reportsExpenses,
          label: 'Expense Report',
          icon: LucideIcons.wallet,
          subtitle: 'Category spend, burn rate & vendor outflows',
          keywords: ['expense', 'expance', 'cost', 'spend', 'bills', 'reports'],
        ),
        const PgSearchNavTarget(
          route: AppRoutes.reportsGst,
          label: 'GST Report',
          icon: LucideIcons.landmark,
          subtitle: 'GSTR-1 tax slabs, CGST/SGST & invoice register',
          keywords: ['gst', 'tax', 'cgst', 'sgst', 'gstr', 'ca', 'reports'],
        ),
        const PgSearchNavTarget(
          route: AppRoutes.reportsTables,
          label: 'All Tables Report',
          icon: LucideIcons.grid,
          subtitle: 'Table & zone revenue, dining turns & seat yield',
          keywords: ['table', 'floor', 'zone', 'seating', 'occupancy', 'reports'],
        ),
        const PgSearchNavTarget(
          route: AppRoutes.reportsStock,
          label: 'Stock Report',
          icon: LucideIcons.package,
          subtitle: 'SKU availability, consumption velocity & 7-day prep',
          keywords: ['stock', 'inventory', 'prep', 'cogs', 'out of stock', 'reports'],
        ),
        const PgSearchNavTarget(
          route: AppRoutes.reportsMenu,
          label: 'Menu Report',
          icon: LucideIcons.utensils,
          subtitle: 'BCG Matrix: Stars, Plowhorses, Puzzles & Dogs',
          keywords: ['menu', 'dishes', 'stars', 'bestseller', 'engineering', 'reports'],
        ),
        const PgSearchNavTarget(
          route: AppRoutes.reportsPnl,
          label: 'Profit & Loss Report',
          icon: LucideIcons.pieChart,
          subtitle: 'Income statement, Gross/Net margin & break-even',
          keywords: ['profit', 'loss', 'pnl', 'p&l', 'margin', 'ebitda', 'reports'],
        ),
      ],
    ];
    final globalSearchIndex = searchCache.getOrBuild(
      userId: user?.id,
      currencySymbol: config.currencySymbol,
      navTargets: visibleNavTargets,
      canAccessRoute: (route) => canAccessRoute(user, route),
      menuCategories: state.menuCategories,
      menuItems: state.menuItems,
      stockItems: state.stockItems,
      tables: state.tables,
      sessions: state.sessions,
      kots: state.kots,
      bills: state.bills,
      accounts: state.accounts,
      expenses: state.expenses,
      logs: state.logs,
    );
    final recentSearches = ref.watch(recentGlobalSearchesProvider);

    final isKdsRoute =
        widget.currentRoute == AppRoutes.kds ||
        widget.currentRoute.startsWith('${AppRoutes.kds}/');
    final isKdsFullscreen = isKdsRoute && ref.watch(kdsFullscreenProvider);
    final isQrScanRoute =
        widget.currentRoute == AppRoutes.waiterVerify ||
        widget.currentRoute.startsWith('${AppRoutes.waiterVerify}/');
    final isQrFullscreen =
        isQrScanRoute && ref.watch(qrScannerFullscreenProvider);
    final conflicts = state.reconciliationConflicts;

    final bodyChild = conflicts.isEmpty
        ? widget.child
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Material(
                color: context.pgTokens.lanWarningColor.withValues(alpha: 0.16),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.sm,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons.alertTriangle,
                        size: 16,
                        color: context.pgTokens.lanWarningColor,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          'Offline Reconciliation Required: ${conflicts.length} queued transaction(s) hit a cloud conflict (${conflicts.first.reason}).',
                          style: AppTextStyles.caption.copyWith(
                            color: context.pgTokens.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (canManageCloud &&
                          widget.currentRoute != AppRoutes.cloud)
                        TextButton(
                          onPressed: () => router.go(AppRoutes.cloud),
                          child: const Text('Review'),
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(child: widget.child),
            ],
          );

    final notifications = <PgNotificationItem>[];
    if (receivesWaiterAlerts) {
      for (final alert in readyAlerts) {
        final id = 'ready_${alert.signature}';
        if (_dismissedNotificationIds.contains(id)) continue;
        notifications.add(
          PgNotificationItem(
            id: id,
            kind: PgNotificationKind.readyPickup,
            title: '${alert.tableLabel} · Ready to Serve',
            subtitle:
                '${alert.readyItemsSummary} (${alert.kot.kotNumber})',
            timestamp: alert.readySince,
            isUrgent: true,
            actionLabel: 'Mark Served',
            onTap: () => router.go(AppRoutes.waiter),
            onAction: () async {
              try {
                await ref
                    .read(appDataProvider.notifier)
                    .serveReadyItemsForKot(alert.kot.id);
              } on SyncMutationException catch (e) {
                if (context.mounted) PgToast.error(context, e.message);
              }
            },
          ),
        );
      }
    }
    if (canAccessRoute(user, AppRoutes.waiterVerify)) {
      for (final pending in state.pendingQrOrders.where((o) => o.isPending)) {
        final id = 'qr_${pending.id}';
        if (_dismissedNotificationIds.contains(id)) continue;
        notifications.add(
          PgNotificationItem(
            id: id,
            kind: PgNotificationKind.guestQr,
            title: 'Table ${pending.tableCode} · Guest QR Order',
            subtitle:
                '${pending.items.length} item(s) waiting for waiter confirmation.',
            timestamp: pending.createdAt,
            isUrgent: true,
            onTap: () => router.go(AppRoutes.waiterVerify),
          ),
        );
      }
      for (final call in state.activeWaiterCalls) {
        final id = 'call_${call.id}';
        if (_dismissedNotificationIds.contains(id)) continue;
        notifications.add(
          PgNotificationItem(
            id: id,
            kind: PgNotificationKind.guestQr,
            title: 'Table ${call.tableCode} · Waiter Called',
            subtitle: call.isPreBookedHelp
                ? 'Guest requested seating assistance at pre-booked table.'
                : 'Guest requested table assistance / Order QR scan.',
            timestamp: call.calledAt,
            isUrgent: true,
            onTap: () => router.go(AppRoutes.waiterVerify),
          ),
        );
      }
    }
    if (canAccessRoute(user, AppRoutes.stock)) {
      final alertItems = state.stockItems
          .where((s) => s.isActive && s.needsAttention)
          .toList()
        ..sort((a, b) => a.healthStatus.index.compareTo(b.healthStatus.index));
      for (final item in alertItems.take(4)) {
        final id = 'stock_${item.id}_${item.healthStatus.name}';
        if (_dismissedNotificationIds.contains(id)) continue;
        notifications.add(
          PgNotificationItem(
            id: id,
            kind: PgNotificationKind.stockAlert,
            title: item.isOutOfStock
                ? '${item.name} · Out of Stock'
                : '${item.name} · Low Stock (${item.formattedQty})',
            subtitle:
                '${item.category} · Min ${item.formattedMin} · Par ${item.formattedPar}',
            timestamp: item.updatedAt,
            isUrgent: item.isOutOfStock,
            actionLabel: 'Restock',
            onTap: () => router.go(AppRoutes.stock),
            onAction: () => router.go(AppRoutes.stockRestock),
          ),
        );
      }
    }
    if (canManageCloud) {
      for (final conflict in conflicts) {
        final id = 'conflict_${conflict.idempotencyKey}';
        if (_dismissedNotificationIds.contains(id)) continue;
        notifications.add(
          PgNotificationItem(
            id: id,
            kind: PgNotificationKind.syncAlert,
            title: 'Cloud Sync Reconciliation Needed',
            subtitle: conflict.reason,
            timestamp: DateTime.now(),
            isUrgent: true,
            onTap: () => router.go(AppRoutes.cloud),
          ),
        );
      }
    }
    if (user != null && !user.hasAcceptedPrivacy) {
      const id = 'legal_privacy';
      if (!_dismissedNotificationIds.contains(id)) {
        notifications.add(
          PgNotificationItem(
            id: id,
            kind: PgNotificationKind.legalReminder,
            title: 'Review Privacy Policy',
            subtitle:
                'Mark v${LegalPolicyVersions.privacyVersion} accepted for ${user.displayName}.',
            timestamp: user.updatedAt,
            onTap: () => router.go(AppRoutes.privacy),
          ),
        );
      }
    }
    if (user != null && !user.hasAcceptedTerms) {
      const id = 'legal_terms';
      if (!_dismissedNotificationIds.contains(id)) {
        notifications.add(
          PgNotificationItem(
            id: id,
            kind: PgNotificationKind.legalReminder,
            title: 'Review Terms & Conditions',
            subtitle:
                'Mark v${LegalPolicyVersions.termsVersion} accepted for ${user.displayName}.',
            timestamp: user.updatedAt,
            onTap: () => router.go(AppRoutes.terms),
          ),
        );
      }
    }
    if (canAccessRoute(user, AppRoutes.logs)) {
      final todayCutoff = DateTime.now().subtract(const Duration(hours: 24));
      final recentAlerts = state.logs
          .where(
            (l) =>
                (l.severity == AuditSeverity.critical ||
                    l.severity == AuditSeverity.warning) &&
                l.timestamp.toLocal().isAfter(todayCutoff),
          )
          .take(3);
      for (final log in recentAlerts) {
        final id = 'audit_${log.id}';
        if (_dismissedNotificationIds.contains(id)) continue;
        notifications.add(
          PgNotificationItem(
            id: id,
            kind: PgNotificationKind.auditSecurity,
            title: log.action.replaceAll('_', ' '),
            subtitle: log.message,
            timestamp: log.timestamp,
            onTap: () => router.go(AppRoutes.logs),
          ),
        );
      }
    }

    return AdaptiveShell(
      currentRoute: widget.currentRoute,
      title: shellTitle,
      subtitle: shellSubtitle,
      fullscreenFocusMode: isKdsFullscreen || isQrFullscreen,
      navItems: navItems,
      currentUser: user,
      cloudStatus: cloudStatus,
      cloudEndpointOverride: endpointLabel,
      webMenuStatus: webMenuStatus,
      restaurantName: config.name,
      restaurantLogoBase64: config.logoBase64,
      notificationItems: notifications,
      onClearNotifications: notifications.isEmpty
          ? null
          : () => setState(() {
              _dismissedNotificationIds.addAll(notifications.map((n) => n.id));
            }),
      onNavigate: (route) {
        if (canAccessRoute(user, route)) {
          router.go(route);
        }
      },
      onCloudPillTap: canManageCloud ? () => router.go(AppRoutes.cloud) : null,
      onStatusPillTap: canManageWebMenu
          ? () => router.go(AppRoutes.webMenu)
          : (canEditMenu ? () => router.go(AppRoutes.menu) : null),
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
      activeTablesCount: liveActiveTables,
      totalTablesCount: state.tables.length,
      activeKotsCount: state.activeKotCount,
      onQuickTablesTap: canTables ? () => router.go(AppRoutes.tables) : null,
      onQuickKdsTap: canKds ? () => router.go(AppRoutes.kds) : null,
      onProfileTap: user != null ? () => router.go(AppRoutes.userProfile) : null,
      onRestaurantProfileTap: canAccessRoute(user, AppRoutes.profile)
          ? () => router.go(AppRoutes.profile)
          : null,
      searchIndex: globalSearchIndex,
      recentSearches: recentSearches,
      onRecordRecentSearch: (q) =>
          ref.read(recentGlobalSearchesProvider.notifier).record(q),
      onClearRecentSearches: () =>
          ref.read(recentGlobalSearchesProvider.notifier).clear(),
      onSearchSelect: (hit) {
        final target = hit.document.targetUri;
        if (canAccessRoute(user, hit.document.route)) {
          router.go(target);
        }
      },
      onSearchShortcut: () => PlateGridShortcutBus.triggerSearch(),
      onPrintShortcut: () => PlateGridShortcutBus.triggerPrint(),
      themeMode: ref.watch(themeModeProvider),
      onSelectThemeMode: (mode) {
        ref.read(themeModeProvider.notifier).setThemeMode(mode);
      },
      onToggleTheme: () {
        ref
            .read(themeModeProvider.notifier)
            .toggle(platformBrightness: MediaQuery.platformBrightnessOf(context));
      },
      child: bodyChild,
    );
  }
}
