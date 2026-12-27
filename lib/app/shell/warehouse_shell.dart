import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/permission_navigation_bar.dart';

/// Warehouse Keeper navigation uses the same style as Retailer and Sales.
class WarehouseShell extends StatelessWidget {
  const WarehouseShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    final branch = navigationShell.currentIndex;
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: PermissionNavigationBar(
        paths: const ['/wk/home', '/wk/picking', '/wk/account'],
        selectedIndex: branch,
        onDestinationSelected: (index) =>
            navigationShell.goBranch(index, initialLocation: index == branch),
        destinations: const <Widget>[
          NavigationDestination(
            icon: Icon(AppIcons.home),
            selectedIcon: Icon(AppIcons.homeSelected),
            label: 'Trang chủ',
          ),
          NavigationDestination(
            icon: Icon(AppIcons.stocktake),
            selectedIcon: Icon(AppIcons.stocktakeSelected),
            label: 'Nhập/Xuất',
          ),
          NavigationDestination(
            icon: Icon(AppIcons.account),
            selectedIcon: Icon(AppIcons.accountSelected),
            label: 'Tài khoản',
          ),
        ],
      ),
    );
  }
}
