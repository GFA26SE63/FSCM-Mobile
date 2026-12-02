import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:fscm_mobile/data/models/offline_order.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/sync/sync_service.dart';
import 'package:fscm_mobile/shared/widgets/permission_navigation_bar.dart';

/// Bottom navigation of the Sales role: Trang chủ, Đơn hàng,
/// Đồng bộ (badge = orders still on the device), Tài khoản.
class SalesShell extends ConsumerStatefulWidget {
  const SalesShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<SalesShell> createState() => _SalesShellState();
}

class _SalesShellState extends ConsumerState<SalesShell> {
  @override
  void initState() {
    super.initState();

    // Login downloads catalog only. Draft submission is always explicit.
    Future<void>.microtask(
      () => ref.read(syncServiceProvider.notifier).refreshSnapshot(),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Keep the sync service alive while the Sales shell is on screen.
    ref.watch(syncServiceProvider.select((s) => s.phase));
    final queue =
        ref.watch(offlineQueueProvider).valueOrNull ?? const <OfflineOrder>[];
    final waiting = queue.where((e) => e.status.isUnsent).length;
    final shell = widget.navigationShell;
    return Scaffold(
      body: shell,
      bottomNavigationBar: PermissionNavigationBar(
        paths: const [
          '/sales/home',
          '/sales/orders',
          '/sales/sync',
          '/sales/account'
        ],
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (i) =>
            shell.goBranch(i, initialLocation: i == shell.currentIndex),
        destinations: <Widget>[
          const NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Trang chủ',
          ),
          const NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Đơn hàng',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: waiting > 0,
              label: Text('$waiting'),
              child: const Icon(Icons.sync_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: waiting > 0,
              label: Text('$waiting'),
              child: const Icon(Icons.sync),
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
    );
  }
}
