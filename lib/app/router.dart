import 'package:fscm_mobile/features/warehouse/documents/warehouse_documents_api.dart';
import 'package:fscm_mobile/features/warehouse/documents/warehouse_documents_screen.dart';
import 'package:fscm_mobile/features/warehouse/documents/factory_requests_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:fscm_mobile/core/utils/focus.dart';

import 'package:fscm_mobile/app/shell/retailer_shell.dart';
import 'package:fscm_mobile/app/shell/sales_shell.dart';
import 'package:fscm_mobile/app/shell/warehouse_shell.dart';
import 'package:fscm_mobile/core/auth/user_role.dart';
import 'package:fscm_mobile/core/auth/session.dart';
import 'package:fscm_mobile/core/auth/screen_permissions.dart';
import 'package:fscm_mobile/data/models/retailer_declaration.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/features/common/auth/login_screen.dart';
import 'package:fscm_mobile/features/common/auth/retailer_activation_screen.dart';
import 'package:fscm_mobile/features/common/auth/splash_screen.dart';
import 'package:fscm_mobile/features/common/notifications/notifications_screen.dart';
import 'package:fscm_mobile/features/common/profile/change_password_screen.dart';
import 'package:fscm_mobile/features/common/profile/profile_screen.dart';
import 'package:fscm_mobile/features/retailer/complaints/complaint_form_screen.dart';
import 'package:fscm_mobile/features/retailer/complaints/complaints_screen.dart';
import 'package:fscm_mobile/features/retailer/loyalty/gifts_screen.dart';
import 'package:fscm_mobile/features/retailer/loyalty/loyalty_screen.dart';
import 'package:fscm_mobile/features/retailer/orders/rt_order_detail_screen.dart';
import 'package:fscm_mobile/features/retailer/orders/rt_orders_screen.dart';
import 'package:fscm_mobile/features/retailer/payments/payments_screen.dart';
import 'package:fscm_mobile/features/retailer/receive/receive_screen.dart';
import 'package:fscm_mobile/features/retailer/refunds/refunds_screen.dart';
import 'package:fscm_mobile/features/retailer/scan/rt_scan_screen.dart';
import 'package:fscm_mobile/features/sales/debts/debts_screen.dart';
import 'package:fscm_mobile/features/sales/declare/declarations_screen.dart';
import 'package:fscm_mobile/features/sales/declare/declare_retailer_screen.dart';
import 'package:fscm_mobile/features/sales/home/sales_home_screen.dart';
import 'package:fscm_mobile/features/sales/kpi/kpi_screen.dart';
import 'package:fscm_mobile/features/sales/orders/order_create_screen.dart';
import 'package:fscm_mobile/features/sales/orders/order_detail_screen.dart';
import 'package:fscm_mobile/features/sales/orders/sales_orders_screen.dart';
import 'package:fscm_mobile/features/sales/products/product_list_screen.dart';
import 'package:fscm_mobile/features/sales/products/promotions_screen.dart';
import 'package:fscm_mobile/features/sales/retailers/retailer_list_screen.dart';
import 'package:fscm_mobile/features/sales/scan/sales_scan_screen.dart';
import 'package:fscm_mobile/features/sales/sync/sync_queue_screen.dart';
import 'package:fscm_mobile/features/warehouse/home/wk_home_screen.dart';
import 'package:fscm_mobile/features/warehouse/labels/label_detail_screen.dart';
import 'package:fscm_mobile/features/warehouse/picking/pick_line_screen.dart';
import 'package:fscm_mobile/features/warehouse/picking/picking_detail_screen.dart';
import 'package:fscm_mobile/features/warehouse/scan/wk_scan_screen.dart';
import 'package:fscm_mobile/features/warehouse/stocktakes/stocktakes_screen.dart';
import 'package:fscm_mobile/features/warehouse/stocktakes/stocktake_detail_screen.dart';
import 'package:fscm_mobile/features/warehouse/returns/replacement_picking_screen.dart';
import 'package:fscm_mobile/features/warehouse/returns/warehouse_returns_screen.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:fscm_mobile/features/sales/retailers/retailer_detail_screen.dart';

/// First screen of each role after login.
String homeRouteFor(UserRole role) {
  switch (role) {
    case UserRole.sales:
      return AppRoutes.salesHome;
    case UserRole.warehouseKeeper:
      return AppRoutes.wkHome;
    case UserRole.retailer:
      return AppRoutes.rtOrders;
    default:
      return AppRoutes.login;
  }
}

/// Pure redirect rule, kept separate so it is easy to test.
///
/// * auth state unknown -> splash (restores the stored session)
/// * signed out -> login
/// * signed in -> role home when on splash/login or in another role's area
String? redirectFor({
  required AuthStatus status,
  required UserRole? role,
  required String location,
  AppUser? user,
}) {
  switch (status) {
    case AuthStatus.unknown:
      return location == AppRoutes.splash ? null : AppRoutes.splash;
    case AuthStatus.unauthenticated:
      return location == AppRoutes.login ||
              location == AppRoutes.retailerActivation
          ? null
          : AppRoutes.login;
    case AuthStatus.authenticated:
      if (user == null) {
        return location == AppRoutes.salesAccount
            ? null
            : AppRoutes.salesAccount;
      }
      final preferred = homeRouteFor(user.role);
      final home =
          preferred != AppRoutes.login && canAccessMobilePath(user, preferred)
              ? preferred
              : firstGrantedMobilePath(user);
      if (location == '/' ||
          location == AppRoutes.splash ||
          location == AppRoutes.login) {
        return home;
      }
      return canAccessMobilePath(user, location) ? null : home;
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen<AuthState>(authControllerProvider, (previous, next) {
    if (previous?.status != next.status || previous?.user != next.user) {
      refresh.value++;
    }
  });
  ref.onDispose(refresh.dispose);

  final router = GoRouter(
    initialLocation: AppRoutes.splash,
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      return redirectFor(
        status: auth.status,
        role: auth.user?.role,
        user: auth.user,
        location: state.uri.path,
      );
    },
    routes: <RouteBase>[
      GoRoute(path: AppRoutes.splash, builder: (c, s) => const SplashScreen()),
      GoRoute(path: AppRoutes.login, builder: (c, s) => const LoginScreen()),
      GoRoute(
          path: AppRoutes.retailerActivation,
          builder: (c, s) =>
              RetailerActivationScreen(identifier: s.extra as String?)),
      GoRoute(
          path: AppRoutes.notifications,
          builder: (c, s) => const NotificationsScreen()),
      GoRoute(
          path: AppRoutes.changePassword,
          builder: (c, s) => const ChangePasswordScreen()),
      ..._salesRoutes(),
      ..._warehouseRoutes(),
      ..._retailerRoutes(),
    ],
  );
  // A search field that still has focus keeps its cursor and keyboard after a
  // push, pop or tab switch; every location change releases it.
  router.routerDelegate.addListener(releaseFocus);
  ref.onDispose(() {
    router.routerDelegate.removeListener(releaseFocus);
    router.dispose();
  });
  return router;
});

// ------------------------------------------------------------------ sales

List<RouteBase> _salesRoutes() => <RouteBase>[
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => SalesShell(navigationShell: shell),
        branches: <StatefulShellBranch>[
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
                path: AppRoutes.salesHome,
                builder: (c, s) => const SalesHomeScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
                path: AppRoutes.salesOrders,
                builder: (c, s) => const SalesOrdersScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
                path: AppRoutes.salesSync,
                builder: (c, s) => const SyncQueueScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.salesAccount,
              builder: (c, s) => const ProfileScreen(excludedRoutes: [
                AppRoutes.salesHome,
                AppRoutes.salesOrders,
                AppRoutes.salesSync,
              ], actions: <ProfileAction>[
                ProfileAction(
                    label: 'Cửa hàng phụ trách',
                    icon: AppIcons.store,
                    route: AppRoutes.salesRetailers),
                ProfileAction(
                    label: 'Sản phẩm & tồn kho',
                    icon: AppIcons.product,
                    route: AppRoutes.salesProducts),
                ProfileAction(
                    label: 'Khuyến mãi',
                    icon: AppIcons.promotion,
                    route: AppRoutes.salesPromotions),
                ProfileAction(
                    label: 'Công nợ khách hàng',
                    icon: AppIcons.debt,
                    route: AppRoutes.salesDebts),
                ProfileAction(
                    label: 'KPI & xếp hạng',
                    icon: AppIcons.kpi,
                    route: AppRoutes.salesKpi),
                ProfileAction(
                    label: 'Khai báo cửa hàng mới',
                    icon: AppIcons.addRetailer,
                    route: AppRoutes.salesDeclare),
                ProfileAction(
                    label: 'Yêu cầu đã khai báo',
                    icon: AppIcons.declaration,
                    route: AppRoutes.salesDeclarations),
              ]),
            ),
          ]),
        ],
      ),
      GoRoute(
          path: AppRoutes.salesScan,
          builder: (c, s) => const SalesScanScreen()),
      GoRoute(
          path: AppRoutes.salesRetailers,
          builder: (c, s) => const RetailerListScreen()),
      GoRoute(
        path: AppRoutes.salesRetailerDetailPattern,
        builder: (c, s) => RetailerDetailScreen(
          code: s.pathParameters['code'] ?? '',
        ),
      ),
      GoRoute(
          path: AppRoutes.salesProducts,
          builder: (c, s) => const ProductListScreen()),
      GoRoute(
          path: AppRoutes.salesPromotions,
          builder: (c, s) => const PromotionsScreen()),
      GoRoute(
          path: AppRoutes.salesDebts, builder: (c, s) => const DebtsScreen()),
      GoRoute(path: AppRoutes.salesKpi, builder: (c, s) => const KpiScreen()),
      GoRoute(
          path: AppRoutes.salesDeclare,
          // `extra` carries the Draft / Rejected declaration being edited.
          builder: (c, s) => DeclareRetailerScreen(
              initial: s.extra is RetailerDeclaration
                  ? s.extra! as RetailerDeclaration
                  : null)),
      GoRoute(
          path: AppRoutes.salesDeclarations,
          builder: (c, s) => const DeclarationsScreen()),
      GoRoute(
        path: AppRoutes.salesNewOrderPattern,
        builder: (c, s) => OrderCreateScreen(
            retailerCode: s.pathParameters['retailerCode'] ?? ''),
      ),
      GoRoute(
        path: AppRoutes.salesOrderDetailPattern,
        builder: (c, s) =>
            SalesOrderDetailScreen(code: s.pathParameters['code'] ?? ''),
      ),
    ];

// -------------------------------------------------------------- warehouse

List<RouteBase> _warehouseRoutes() => <RouteBase>[
      GoRoute(
        path: WarehouseReturnsScreen.path,
        builder: (c, s) => const WarehouseReturnsScreen(),
        routes: [
          GoRoute(
            path: ':id',
            builder: (c, s) =>
                WarehouseReturnDetailScreen(id: s.pathParameters['id']!),
          ),
        ],
      ),
      GoRoute(
        path: ReplacementPickingScreen.path,
        builder: (c, s) => const ReplacementPickingScreen(),
        routes: [
          GoRoute(
            path: ':id',
            builder: (c, s) =>
                ReplacementPickingDetailScreen(id: s.pathParameters['id']!),
          ),
        ],
      ),
      GoRoute(
          path: AppRoutes.wkStocktakes,
          builder: (c, s) => const StocktakesScreen()),
      GoRoute(
          path: AppRoutes.wkStocktakePattern,
          builder: (c, s) =>
              StocktakeDetailScreen(stocktakeId: s.pathParameters['id']!)),
      GoRoute(
          path: '/wk/order-picking',
          builder: (c, s) => const WarehouseDocumentsScreen(
              operation: WarehouseOperation.orderIssue)),
      GoRoute(
          path: '/wk/operations',
          builder: (c, s) => const WarehouseOperationsScreen()),
      GoRoute(
          path: FactoryRequestsScreen.path,
          builder: (c, s) => const FactoryRequestsScreen(),
          routes: [
            GoRoute(
                path: ':key',
                builder: (c, s) =>
                    FactoryRequestsScreen(requestKey: s.pathParameters['key'])),
          ]),
      GoRoute(
          path: '/wk/documents/:operation',
          builder: (c, s) => WarehouseDocumentsScreen(
              operation: WarehouseOperation.values.firstWhere(
                  (o) => o.name == s.pathParameters['operation'],
                  orElse: () => WarehouseOperation.factoryReceipt))),
      GoRoute(
          path: '/wk/document/:id',
          builder: (c, s) => WarehouseDocumentScreen(
              id: s.pathParameters['id']!,
              mode: s.uri.queryParameters['mode'],
              autoScan: s.uri.queryParameters['scan'] == '1')),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) =>
            WarehouseShell(navigationShell: shell),
        branches: <StatefulShellBranch>[
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
                path: AppRoutes.wkHome,
                builder: (c, s) => const WkHomeScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
                path: AppRoutes.wkPicking,
                builder: (c, s) => const WarehouseOperationsScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.wkAccount,
              builder: (c, s) => const ProfileScreen(excludedRoutes: [
                AppRoutes.wkHome,
                AppRoutes.wkPicking,
                '/wk/operations',
              ], actions: <ProfileAction>[
                ProfileAction(
                    label: 'Kiểm kê & đối soát kho',
                    icon: AppIcons.stocktake,
                    route: AppRoutes.wkStocktakes),
                ProfileAction(
                    label: 'Phiếu đã xuất kho',
                    icon: AppIcons.outbound,
                    route: AppRoutes.wkShipped),
                ProfileAction(
                    label: 'Tra cứu tem',
                    icon: AppIcons.qrCode,
                    route: AppRoutes.wkLabelLookup),
              ]),
            ),
          ]),
        ],
      ),
      GoRoute(
        path: AppRoutes.wkShipped,
        builder: (c, s) => const WarehouseDocumentsScreen(
            operation: WarehouseOperation.orderIssue, initialHistory: true),
      ),
      GoRoute(
        path: AppRoutes.wkLabelLookup,
        builder: (c, s) => const WkScanScreen(labelsOnly: true),
      ),
      GoRoute(
        path: AppRoutes.wkPickingDetailPattern,
        builder: (c, s) =>
            PickingDetailScreen(code: s.pathParameters['code'] ?? ''),
      ),
      GoRoute(
        path: AppRoutes.wkPickLinePattern,
        builder: (c, s) => PickLineScreen(
          code: s.pathParameters['code'] ?? '',
          lineIndex: int.tryParse(s.pathParameters['index'] ?? '') ?? 0,
        ),
      ),
      GoRoute(
        path: AppRoutes.wkLabelPattern,
        builder: (c, s) =>
            LabelDetailScreen(code: s.pathParameters['code'] ?? ''),
      ),
    ];

// --------------------------------------------------------------- retailer

List<RouteBase> _retailerRoutes() => <RouteBase>[
      GoRoute(
        path: '/retailer/order/new',
        builder: (c, s) => const OrderCreateScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) =>
            RetailerShell(navigationShell: shell),
        branches: <StatefulShellBranch>[
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
                path: AppRoutes.rtOrders,
                builder: (c, s) => const RtOrdersScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
                path: AppRoutes.rtScan,
                builder: (c, s) => const RtScanScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.rtAccount,
              builder: (c, s) => const ProfileScreen(excludedRoutes: [
                AppRoutes.rtOrders,
                AppRoutes.rtScan,
              ], actions: <ProfileAction>[
                ProfileAction(
                    label: 'Thanh toán & công nợ',
                    icon: AppIcons.payment,
                    route: AppRoutes.rtPayments),
                ProfileAction(
                    label: 'Hoàn tiền',
                    icon: AppIcons.refund,
                    route: AppRoutes.rtRefunds),
                ProfileAction(
                    label: 'Thẻ tích điểm',
                    icon: AppIcons.loyalty,
                    route: AppRoutes.rtLoyalty),
                ProfileAction(
                    label: 'Đổi quà',
                    icon: AppIcons.gift,
                    route: AppRoutes.rtGifts),
                ProfileAction(
                    label: 'Yêu cầu',
                    icon: AppIcons.complaint,
                    route: AppRoutes.rtComplaints),
              ]),
            ),
          ]),
        ],
      ),
      GoRoute(
          path: AppRoutes.rtPayments,
          builder: (c, s) => const PaymentsScreen()),
      GoRoute(
          path: AppRoutes.rtRefunds, builder: (c, s) => const RefundsScreen()),
      GoRoute(
          path: AppRoutes.rtRefundDetailPattern,
          builder: (c, s) =>
              RefundDetailScreen(id: s.pathParameters['id'] ?? '')),
      GoRoute(
          path: AppRoutes.rtLoyalty, builder: (c, s) => const LoyaltyScreen()),
      GoRoute(
          path: AppRoutes.rtGifts,
          builder: (c, s) =>
              GiftsScreen(redemptionId: s.uri.queryParameters['redemptionId'])),
      GoRoute(
          path: AppRoutes.rtComplaints,
          builder: (c, s) => const ComplaintsScreen()),
      GoRoute(
        path: AppRoutes.rtComplaintNew,
        builder: (c, s) => ComplaintFormScreen(
          orderCode: s.uri.queryParameters['order'],
          initialShipmentId: s.uri.queryParameters['shipmentId'],
        ),
      ),
      GoRoute(
        path: AppRoutes.rtOrderDetailPattern,
        builder: (c, s) =>
            RtOrderDetailScreen(code: s.pathParameters['code'] ?? ''),
      ),
      GoRoute(
        path: AppRoutes.rtReceivePattern,
        builder: (c, s) => RtReceiveScreen(
            code: s.pathParameters['code'] ?? '',
            initialShipmentId: s.uri.queryParameters['shipmentId'],
            initialCartonCode: s.uri.queryParameters['carton']),
      ),
    ];
