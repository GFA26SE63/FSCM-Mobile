import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/data/repositories/notification_repository.dart';
import 'package:fscm_mobile/data/models/delivery_shipment.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/features/retailer/scan/rt_scan_screen.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:go_router/go_router.dart';

/// The retailer cannot read warehouse labels, so the "Quét QR" tab matches a
/// scanned carton to the retailer's own parts in delivery.
const _cid = 'CID-F01-20260827-A-0001-0001';

class _Repo extends Fake implements OrderRepository {
  _Repo(this.shipments, this.orderStatus);
  final Map<String, List<DeliveryShipment>> shipments;
  final String orderStatus;

  @override
  Future<OrderListResult> listOrders({bool includeQueue = false}) async =>
      OrderListResult(orders: [
        for (final id in shipments.keys)
          Order.fromJson(
              {'id': id, 'orderCode': 'DH-$id', 'status': orderStatus})
      ]);

  @override
  Future<List<DeliveryShipment>> deliveryShipments(String orderId) async =>
      shipments[orderId]!;
}

DeliveryShipment _part(String id,
        {String status = 'Delivering', String? replacementCaseId}) =>
    DeliveryShipment.fromJson({
      'id': id,
      'shipmentCode': 'GH-$id',
      'warehouseCode': 'WH',
      'warehouseName': 'Kho $id',
      'status': status,
      'replacementCaseId': replacementCaseId,
      'lines': const [],
    });

Future<List<String>> _scan(
    WidgetTester tester, Map<String, List<DeliveryShipment>> shipments,
    {String orderStatus = 'Delivering'}) async {
  final pushed = <String>[];
  final router = GoRouter(initialLocation: AppRoutes.rtScan, routes: [
    GoRoute(path: AppRoutes.rtScan, builder: (c, s) => const RtScanScreen()),
    GoRoute(
        path: AppRoutes.rtReceivePattern,
        builder: (c, s) {
          pushed.add(s.uri.toString());
          return const Scaffold(body: Text('receive'));
        }),
  ]);
  await tester.binding.setSurfaceSize(const Size(500, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(ProviderScope(overrides: [
    // No real SQLite behind the bell: its lock timer outlives FakeAsync.
    unreadNotificationsProvider.overrideWithValue(0),
    orderRepositoryProvider.overrideWithValue(_Repo(shipments, orderStatus))
  ], child: MaterialApp.router(routerConfig: router)));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).last, _cid);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
  return pushed;
}

void main() {
  for (final status in ['Delivered', 'Completed']) {
    testWidgets('QR opens replacement shipment for a $status order',
        (tester) async {
      final pushed = await _scan(
          tester,
          {
            'o1': [
              _part('original', status: 'Received'),
              _part('replacement', replacementCaseId: 'claim-1'),
            ]
          },
          orderStatus: status);
      expect(pushed, hasLength(1));
      expect(pushed.single, contains('replacement'));
      expect(pushed.single, contains(_cid));
    });

    testWidgets('QR does not open a received replacement for a $status order',
        (tester) async {
      final pushed = await _scan(
          tester,
          {
            'o1': [
              _part('replacement',
                  status: 'Received', replacementCaseId: 'claim-1')
            ]
          },
          orderStatus: status);
      expect(pushed, isEmpty);
      expect(find.textContaining('không có đơn nào đang được giao'),
          findsOneWidget);
    });
  }

  testWidgets('single part in delivery opens its receipt with the carton',
      (tester) async {
    final pushed = await _scan(tester, {
      'o1': [_part('s1')]
    });
    expect(pushed, hasLength(1));
    expect(pushed.single, contains('DH-o1'));
    expect(pushed.single, contains('s1'));
    expect(pushed.single, contains(_cid));
  });

  testWidgets('several parts let the retailer pick the order', (tester) async {
    final pushed = await _scan(tester, {
      'o1': [_part('s1')],
      'o2': [_part('s2')],
    });
    expect(pushed, isEmpty);
    expect(find.text('Chọn đơn nhận thùng $_cid'), findsOneWidget);
    await tester.tap(find.text('DH-o2'));
    await tester.pumpAndSettle();
    expect(pushed.single, contains('DH-o2'));
  });

  testWidgets('no part in delivery explains why', (tester) async {
    final pushed = await _scan(tester, {});
    expect(pushed, isEmpty);
    expect(
        find.textContaining('không có đơn nào đang được giao'), findsOneWidget);
  });
}
