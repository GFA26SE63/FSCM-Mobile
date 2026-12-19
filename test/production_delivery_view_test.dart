import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/core/auth/session.dart';
import 'package:fscm_mobile/data/models/delivery_plan.dart';
import 'package:fscm_mobile/core/auth/user_role.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/remote/delivery_plans_api.dart';
import 'package:fscm_mobile/shared/widgets/delivery_demand_view.dart';

class _Transport implements ApiTransport {
  final requests = <ApiRequest>[];
  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    return const ApiResponse(
        statusCode: 200, data: {'id': 'so', 'version': 17});
  }
}

void main() {
  Future<_Transport> show(WidgetTester tester, Map<String, dynamic> plan,
      {bool canCancel = true}) async {
    final transport = _Transport();
    final client =
        ApiClient(transport: transport, tokenReader: () => 'fixture');
    addTearDown(client.dispose);
    await tester.pumpWidget(ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(client),
          currentUserProvider.overrideWithValue(AppUser(
              id: 'r',
              fullName: 'R',
              phone: '',
              role: UserRole.retailer,
              permissions: [if (canCancel) 'api:Orders.Cancel'])),
          deliveryPlanProvider('so')
              .overrideWith((ref) => DeliveryPlanInfo.fromJson(plan)),
        ],
        child: MaterialApp(
            home: Scaffold(
                body: DeliveryDemandView(
                    order: Order.fromJson({
          'id': 'so',
          'orderCode': 'SO-1',
          'isDemandOrder': true
        }))))));
    await tester.pumpAndSettle();
    return transport;
  }

  testWidgets('queued SO explains cutoff without inventing allocation',
      (tester) async {
    await show(tester, {
      'status': 'Queued',
      'cutoffAt': '2026-12-12T06:00:00Z',
      'canWithdraw': true
    });
    expect(find.textContaining('12/12/2026 13:00'), findsOneWidget);
    expect(find.textContaining('Chưa phân bổ tồn kho'), findsOneWidget);
    expect(find.text('Hủy yêu cầu'), findsOneWidget);
    expect(find.text('Đồng ý lịch giao dự kiến'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'changed approved schedule is reconfirmed at current plan version',
      (tester) async {
    final transport = await show(tester, {
      'status': 'Approved',
      'version': 6,
      'requiresReconfirmation': true,
      'impactReason': 'Sản lượng giảm',
      'canWithdraw': false
    });
    expect(find.textContaining('Sản lượng giảm'), findsOneWidget);
    expect(find.text('Hủy yêu cầu'), findsNothing);
    await tester.ensureVisible(find.text('Xác nhận lại lịch giao'));
    await tester.tap(find.text('Xác nhận lại lịch giao'));
    await tester.pumpAndSettle();
    expect(transport.requests.single.path, '/orders/so/delivery-plan/confirm');
    expect(transport.requests.single.body, {'expectedVersion': 6});
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'withdrawal confirmation fetches fresh order version before cancelling',
      (tester) async {
    final transport =
        await show(tester, {'status': 'Queued', 'canWithdraw': true});
    await tester.tap(find.text('Hủy yêu cầu'));
    await tester.pumpAndSettle();
    expect(transport.requests, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Hủy yêu cầu'));
    await tester.pumpAndSettle();
    expect(transport.requests.map((r) => r.path),
        ['/orders/so', '/orders/so/cancel']);
    final body = transport.requests.last.body as Map<String, dynamic>;
    expect(body['expectedVersion'], 17);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'future production explains waiting for receipt and keeps full DO payment',
      (tester) async {
    await show(tester, {
      'status': 'Confirmed',
      'canWithdraw': false,
      'waves': [
        {
          'id': 'wave',
          'sequence': 1,
          'lines': [
            {'sku': 'SKU1', 'quantity': 10, 'sourceKind': 'Production'}
          ]
        }
      ]
    });
    expect(find.textContaining('thanh toán trọn khoản phải thu của từng DO'),
        findsOneWidget);
    await tester.scrollUntilVisible(
        find.textContaining('Chờ sản xuất nhập kho'), 100);
    expect(find.textContaining('Chờ sản xuất nhập kho'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
