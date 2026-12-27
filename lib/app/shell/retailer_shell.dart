import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/sync/sync_service.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:go_router/go_router.dart';
import 'package:fscm_mobile/shared/widgets/permission_navigation_bar.dart';

import 'package:fscm_mobile/shared/theme/app_colors.dart';

/// Bottom navigation: Đơn hàng, Quét QR, Tài khoản.
class RetailerShell extends ConsumerStatefulWidget {
  const RetailerShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<RetailerShell> createState() => _RetailerShellState();
}

class _RetailerShellState extends ConsumerState<RetailerShell> {
  @override
  void initState() {
    super.initState();
    Future.microtask(
        () => ref.read(syncServiceProvider.notifier).refreshSnapshot());
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(syncServiceProvider.select((s) => s.phase));
    final navigationShell = widget.navigationShell;
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.divider)),
        ),
        child: PermissionNavigationBar(
          paths: const [
            AppRoutes.rtOrders,
            AppRoutes.rtScan,
            AppRoutes.rtAccount,
          ],
          selectedIndex: navigationShell.currentIndex,
          // The scan tab is already a filled circle (branch 1).
          indicatorColor:
              navigationShell.currentIndex == 1 ? Colors.transparent : null,
          onDestinationSelected: (i) => navigationShell.goBranch(i,
              initialLocation: i == navigationShell.currentIndex),
          destinations: <Widget>[
            const NavigationDestination(
              icon: Icon(AppIcons.orders),
              selectedIcon: Icon(AppIcons.ordersSelected),
              label: 'Đơn hàng',
            ),
            const NavigationDestination(
              icon: _ScanIcon(AppIcons.scan),
              selectedIcon: _ScanIcon(AppIcons.scanSelected),
              label: 'Quét QR',
            ),
            const NavigationDestination(
              icon: Icon(AppIcons.account),
              selectedIcon: Icon(AppIcons.accountSelected),
              label: 'Tài khoản',
            ),
          ],
        ),
      ),
    );
  }
}

/// Prototype's emphasised centre scan button: a filled brand circle that
/// sits slightly above the other icons. Presentation only; still a normal
/// destination of the same bar (same route, index and label).
class _ScanIcon extends StatelessWidget {
  const _ScanIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 24,
        height: 24,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: <Widget>[
            Positioned(
              top: -6,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                ),
                child: SizedBox(
                  width: 34,
                  height: 34,
                  child: Icon(icon,
                      size: AppIconSize.medium, color: AppColors.onPrimary),
                ),
              ),
            ),
          ],
        ),
      );
}
