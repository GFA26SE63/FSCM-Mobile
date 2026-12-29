import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/core/auth/session.dart';
import 'package:fscm_mobile/core/network/network_monitor.dart';
import 'package:fscm_mobile/data/models/offline_order.dart';
import 'package:fscm_mobile/data/models/sync_snapshot.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/data/repositories/catalog_repository.dart';
import 'package:fscm_mobile/data/repositories/order_configuration_repository.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/features/sales/orders/draft_edit_screen.dart';
import 'package:fscm_mobile/features/sales/orders/order_create_screen.dart';
import 'package:fscm_mobile/features/sales/sync/sync_queue_screen.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/sync/sync_service.dart';

import '../../fixtures/app_font.dart';
import '../../fixtures/mobile_snapshot_fixture.dart';
import '../../fixtures/offline_submission_fixture.dart';

class _Sync extends StateNotifier<SyncState> implements SyncService {
  _Sync() : super(const SyncState());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Network extends StateNotifier<NetworkState> implements NetworkMonitor {
  _Network(bool online) : super(NetworkState(deviceOnline: online));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _sales = AppUser.fromJson(<String, dynamic>{
  'id': 'u1',
  'fullName': 'An',
  'role': 'Sales',
  'permissions': <String>['mobile-sales-order-create', 'mobile-sales-sync'],
});

Future<void> _pump(WidgetTester tester, Widget home, double scale,
    [List<Override> overrides = const [], double width = 320]) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, 780);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: buildAppTheme(),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: home,
    ),
  ));
  await tester.pumpAndSettle();
}

List<Override> _data({required bool online}) => [
      currentUserProvider.overrideWithValue(_sales),
      networkMonitorProvider.overrideWith((ref) => _Network(online)),
      catalogProvider.overrideWith((ref) async => CatalogData.fromSnapshot(
          SyncSnapshot.fromJson(mobileSnapshotFixture()))),
      orderStepProvider.overrideWith((ref) async => 1),
      draftStockProvider.overrideWith((ref, entry) async => <String, num>{}),
    ];

void main() {
  setUpAll(loadAppFont);

  for (final online in [true, false]) {
    testWidgets('order create says its data limits once (online: $online)',
        (tester) async {
      await _pump(tester, const OrderCreateScreen(retailerCode: '10000001'), 1,
          _data(online: online), 360);
      expect(find.byType(InfoBanner), findsOneWidget);
      final text = tester.widget<InfoBanner>(find.byType(InfoBanner)).text;
      // When the data was read, that prices are provisional, who checks stock.
      expect(text, contains('tạm tính'));
      expect(text, contains('07/11/2026'));
      expect(text, contains(RegExp('[Mm]áy chủ kiểm tra')));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('two products can be ordered without scrolling', (tester) async {
    await _pump(tester, const OrderCreateScreen(retailerCode: '10000001'), 1,
        _data(online: true), 360);
    final adds = find.byIcon(AppIcons.add).hitTestable();
    expect(adds, findsAtLeastNWidgets(2));

    // The plus button must not move when the bin appears: a second quick tap
    // would otherwise land on "remove".
    final before = tester.getCenter(adds.first);
    await tester.tapAt(before);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Bỏ khỏi giỏ'), findsOneWidget);
    expect(tester.getCenter(find.byIcon(AppIcons.add).first), before);
    await tester.tapAt(before);
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('order create keeps its title at text 2.0', (tester) async {
    await _pump(tester, const OrderCreateScreen(retailerCode: '10000001'), 2,
        _data(online: true));
    final title = find.descendant(
        of: find.byType(AppBar), matching: find.text('Tạo đơn hàng'));
    expect(tester.getSize(title).width, greaterThan(100));
    expect(
        find.descendant(
            of: find.byType(AppBar), matching: find.text('Đang trực tuyến')),
        findsNothing);
    expect(find.text('Đang trực tuyến'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('draft tabs show whole labels at text 2.0', (tester) async {
    await _pump(tester, const SyncQueueScreen(), 2, [
      syncServiceProvider.overrideWith((ref) => _Sync()),
      offlineQueueProvider.overrideWith((ref) async => const <OfflineOrder>[]),
    ]);
    expect(tester.widget<TabBar>(find.byType(TabBar)).isScrollable, isTrue);
  });

  testWidgets('leaving an edited draft asks; staying keeps the lines',
      (tester) async {
    await _pump(
        tester,
        Builder(
          builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                      builder: (_) =>
                          DraftEditScreen(entry: submissionDraft()))),
              child: const Text('open')),
        ),
        1,
        _data(online: true),
        360);

    // Untouched: Back leaves at once.
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(DraftEditScreen), findsNothing);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Bỏ khỏi bản nháp').first);
    await tester.tap(find.byTooltip('Bỏ khỏi bản nháp').first);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Ở lại'), findsOneWidget);
    await tester.tap(find.text('Ở lại'));
    await tester.pumpAndSettle();
    expect(find.byType(DraftEditScreen), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a destructive confirmation is red', (tester) async {
    await _pump(
        tester,
        Builder(
          builder: (context) => TextButton(
              onPressed: () => confirmDialog(context,
                  title: 'Hủy đơn?',
                  message: 'm',
                  confirmLabel: 'Hủy đơn',
                  danger: true),
              child: const Text('open')),
        ),
        1);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final button = tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, 'Hủy đơn'));
    expect(button.style!.backgroundColor!.resolve({}), AppColors.danger);
  });
}
