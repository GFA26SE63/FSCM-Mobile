import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/sync/sync_service.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:go_router/go_router.dart';
import 'package:fscm_mobile/shared/widgets/permission_navigation_bar.dart';

import 'package:fscm_mobile/shared/theme/app_colors.dart';

/// Bottom navigation: Đơn hàng, Quét QR, Bản nháp, Tài khoản.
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
    final queue = ref.watch(offlineQueueProvider).valueOrNull;
    final waiting = queue?.where((entry) => entry.status.isUnsent).length ?? 0;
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
            AppRoutes.rtDrafts,
            AppRoutes.rtAccount,
          ],
          selectedIndex: navigationShell.currentIndex,
          onDestinationSelected: (i) => navigationShell.goBranch(i,
              initialLocation: i == navigationShell.currentIndex),
          destinations: <Widget>[
            const NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long),
              label: 'Đơn hàng',
            ),
            const NavigationDestination(
              icon: _ScanIcon(),
              label: 'Quét QR',
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: waiting > 0,
                label: Text('$waiting'),
                child: const Icon(Icons.edit_note_outlined),
              ),
              selectedIcon: Badge(
                isLabelVisible: waiting > 0,
                label: Text('$waiting'),
                child: const Icon(Icons.edit_note),
              ),
              label: 'Bản nháp',
            ),
            const NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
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
  const _ScanIcon();

  @override
  Widget build(BuildContext context) => const SizedBox(
        width: 24,
        height: 24,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: <Widget>[
            Positioned(
              top: -6,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                ),
                child: SizedBox(
                  width: 34,
                  height: 34,
                  child: Icon(Icons.qr_code_scanner,
                      size: 20, color: AppColors.onPrimary),
                ),
              ),
            ),
          ],
        ),
      );
}
