import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:fscm_mobile/app/router.dart';
import 'package:fscm_mobile/app/shell/retailer_shell.dart';
import 'package:fscm_mobile/app/shell/sales_shell.dart';
import 'package:fscm_mobile/app/shell/warehouse_shell.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/core/auth/session.dart';
import 'package:fscm_mobile/core/auth/screen_permissions.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';

Future<GoRouter> _pump(
  WidgetTester tester,
  Widget Function(StatefulNavigationShell) shell,
  List<String> paths,
) async {
  final router = GoRouter(
    initialLocation: paths.first,
    routes: <RouteBase>[
      StatefulShellRoute.indexedStack(
        builder: (_, __, s) => shell(s),
        branches: <StatefulShellBranch>[
          for (final p in paths)
            StatefulShellBranch(routes: <RouteBase>[
              GoRoute(
                path: p,
                builder: (_, __) => Scaffold(body: Text('Page $p')),
              ),
            ]),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      currentUserProvider.overrideWithValue(AppUser.fromJson({
        'id': 'navigation-user',
        'role': paths.first.startsWith('/wk')
            ? 'WarehouseKeeper'
            : paths.first.startsWith('/retailer')
                ? 'Retailer'
                : 'Sales',
        'permissions':
            paths.map(screenPermissionFor).whereType<String>().toList(),
      }))
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return router;
}

int _selected(WidgetTester tester) =>
    tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;

Future<void> _tapThroughAll(
    WidgetTester tester, List<String> labels, List<String> paths) async {
  for (var i = labels.length - 1; i >= 0; i--) {
    await tester.tap(find.text(labels[i]));
    await tester.pumpAndSettle();
    expect(_selected(tester), i);
    expect(find.text('Page ${paths[i]}'), findsOneWidget);
  }
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('Sales navbar has no QR tab and tabs switch correctly',
      (tester) async {
    final paths = <String>[
      AppRoutes.salesHome,
      AppRoutes.salesOrders,
      AppRoutes.salesSync,
      AppRoutes.salesAccount,
    ];
    await _pump(tester, (s) => SalesShell(navigationShell: s), paths);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(find.text('Quét QR'), findsNothing);
    expect(find.byIcon(AppIcons.scan), findsNothing);
    await _tapThroughAll(
        tester, ['Trang chủ', 'Đơn hàng', 'Bản nháp', 'Tài khoản'], paths);
  });

  testWidgets('Warehouse navbar has no QR tab and tabs switch correctly',
      (tester) async {
    final paths = <String>[
      AppRoutes.wkHome,
      AppRoutes.wkPicking,
      AppRoutes.wkAccount,
    ];
    await _pump(tester, (s) => WarehouseShell(navigationShell: s), paths);
    expect(find.byType(NavigationDestination), findsNWidgets(3));
    expect(find.text('Quét theo phiếu'), findsNothing);
    expect(find.byIcon(AppIcons.scan), findsNothing);
    await _tapThroughAll(
        tester, ['Trang chủ', 'Nhập/Xuất', 'Tài khoản'], paths);
  });

  testWidgets(
      'Retailer navbar keeps QR and hides drafts with correct branch indexes',
      (tester) async {
    final paths = <String>[
      AppRoutes.rtOrders,
      AppRoutes.rtScan,
      AppRoutes.rtAccount,
    ];
    await _pump(tester, (s) => RetailerShell(navigationShell: s), paths);
    expect(find.byType(NavigationDestination), findsNWidgets(3));
    expect(find.text('Bản nháp'), findsNothing);
    expect(find.text('Quét QR'), findsOneWidget);
    expect(find.byIcon(AppIcons.scan), findsOneWidget);
    await _tapThroughAll(tester, ['Đơn hàng', 'Quét QR', 'Tài khoản'], paths);
  });

  testWidgets('Selected tab gets the heavier icon', (tester) async {
    final paths = <String>[
      AppRoutes.wkHome,
      AppRoutes.wkPicking,
      AppRoutes.wkAccount,
    ];
    await _pump(tester, (s) => WarehouseShell(navigationShell: s), paths);
    expect(find.byIcon(AppIcons.homeSelected), findsOneWidget);
    expect(find.byIcon(AppIcons.account), findsOneWidget);
    await tester.tap(find.text('Tài khoản'));
    await tester.pumpAndSettle();
    expect(find.byIcon(AppIcons.home), findsOneWidget);
    expect(find.byIcon(AppIcons.accountSelected), findsOneWidget);
  });

  testWidgets('Retailer scan tab draws no indicator when selected',
      (tester) async {
    final paths = <String>[
      AppRoutes.rtOrders,
      AppRoutes.rtScan,
      AppRoutes.rtAccount,
    ];
    await _pump(tester, (s) => RetailerShell(navigationShell: s), paths);
    Color? indicator() => tester
        .widget<NavigationBar>(find.byType(NavigationBar))
        .indicatorColor;
    expect(indicator(), isNull);
    await tester.tap(find.text('Quét QR'));
    await tester.pumpAndSettle();
    expect(indicator(), Colors.transparent);
    expect(find.byIcon(AppIcons.scanSelected), findsOneWidget);
  });

  test('Sales scan stays a standalone route outside the shell', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final routes = container.read(routerProvider).configuration.routes;
    expect(
      routes.whereType<GoRoute>().any((r) => r.path == AppRoutes.salesScan),
      isTrue,
    );
    for (final shell in routes.whereType<StatefulShellRoute>()) {
      for (final b in shell.branches) {
        expect(
          b.routes
              .whereType<GoRoute>()
              .any((r) => r.path == AppRoutes.salesScan),
          isFalse,
        );
      }
    }
  });
}
