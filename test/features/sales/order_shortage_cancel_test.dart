import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/core/auth/session.dart';
import 'package:fscm_mobile/core/auth/user_role.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/data/repositories/data_version.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/features/sales/orders/widgets/sales_order_cancel_button.dart';

const user = AppUser(
    id: 'sales-a',
    fullName: 'Sales',
    phone: '',
    role: UserRole.sales,
    permissions: ['api:Orders.Cancel']);

Order order(
        {String status = 'OutOfStock',
        String owner = 'sales-a',
        String? sync}) =>
    Order.fromJson({
      'id': 'order-id',
      'orderCode': 'DH-001',
      'createdByUserId': owner,
      'retailerCode': 'R01',
      'retailerName': 'An Phúc',
      'source': 'Offline',
      'status': status,
      'version': 7,
      'createdAt': '2026-12-01T01:00:00Z',
      if (sync != null) 'syncStatus': sync,
      'rejectionReason': 'Thiếu 7 thùng cho SKU001',
      'lines': [],
    });

class Repository extends Fake implements OrderRepository {
  final calls = <(String, int)>[];
  final result = Completer<Order>();
  @override
  Future<Order> cancel(String id, int version) {
    calls.add((id, version));
    return result.future;
  }
}

Future<ProviderContainer> render(
    WidgetTester tester, Repository repo, Order value,
    {AppUser actor = user}) async {
  final container = ProviderContainer(overrides: [
    currentUserProvider.overrideWithValue(actor),
    orderRepositoryProvider.overrideWithValue(repo),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
          home: Scaffold(body: SalesOrderCancelButton(order: value)))));
  await tester.pumpAndSettle();
  return container;
}

void main() {
  for (final status in ['OutOfStock', 'Allocating']) {
    testWidgets('$status can be cancelled only after explicit confirmation',
        (tester) async {
      final repo = Repository();
      final container = await render(tester, repo, order(status: status));
      await tester.tap(find.widgetWithText(OutlinedButton, 'Hủy đơn'));
      await tester.pumpAndSettle();
      expect(repo.calls, isEmpty);
      if (status == 'OutOfStock') {
        expect(find.textContaining('Đơn không đủ hàng để phân bổ'),
            findsOneWidget);
      }
      await tester.tap(find.widgetWithText(OutlinedButton, 'Không'));
      await tester.pumpAndSettle();
      expect(repo.calls, isEmpty);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Hủy đơn'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Hủy đơn'));
      await tester.pumpAndSettle();
      expect(repo.calls, [('order-id', 7)]);
      final busy = tester.widget<OutlinedButton>(find.byType(OutlinedButton));
      expect(busy.onPressed, isNull);
      expect(container.read(dataVersionProvider), 0);
      repo.result.complete(order(status: 'Withdrawn'));
      await tester.pumpAndSettle();
      expect(container.read(dataVersionProvider), 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'cached sent shortage also offers cancellation without resending the draft',
      (tester) async {
    await render(tester, Repository(), order(sync: SyncStatus.synced.code));
    expect(find.text('Hủy đơn'), findsOneWidget);
  });

  for (final status in [
    'Quoted',
    'PaymentPending',
    'Delivering',
    'Withdrawn',
    'AllocationFailed',
    'AllocationConflict'
  ]) {
    testWidgets('$status does not get the shortage cancellation action',
        (tester) async {
      await render(tester, Repository(), order(status: status));
      expect(find.text('Hủy đơn'), findsNothing);
    });
  }

  testWidgets('other owner, missing grant and unsent local draft cannot cancel',
      (tester) async {
    await render(tester, Repository(), order(owner: 'sales-b'));
    expect(find.text('Hủy đơn'), findsNothing);
    await render(tester, Repository(), order(),
        actor: const AppUser(
            id: 'sales-a',
            fullName: 'Sales',
            phone: '',
            role: UserRole.sales,
            permissions: []));
    expect(find.text('Hủy đơn'), findsNothing);
    await render(tester, Repository(), order(sync: SyncStatus.failed.code));
    expect(find.text('Hủy đơn'), findsNothing);
  });
}
