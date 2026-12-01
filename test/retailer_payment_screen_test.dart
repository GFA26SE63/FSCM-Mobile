import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/models/retailer.dart';
import 'package:fscm_mobile/data/remote/quotes_api.dart';
import 'package:fscm_mobile/data/repositories/data_version.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/data/repositories/retailer_order_repository.dart';
import 'package:fscm_mobile/features/retailer/orders/rt_order_detail_screen.dart';
import 'package:fscm_mobile/features/retailer/orders/widgets/retailer_prepaid_payment.dart';
import 'package:fscm_mobile/shared/widgets/order_widgets.dart';

void main() {
  testWidgets(
      'retailer order detail shows code promotion and ETA without warehouse or batch identifiers',
      (tester) async {
    const promotionId = '740f093b-003b-4b94-b667-981de8226262';
    final order = Order.fromJson({
      'id': 'order-2',
      'orderCode': 'DH-001057',
      'status': 'Picking',
      'paymentMethod': 'Credit',
      'lines': [
        {
          'sku': 'SKU001',
          'productName': 'Sữa tươi',
          'quantity': 20,
          'unitPrice': 252000,
          'discountAmount': 403200,
          'discountSourceCode': promotionId,
          'ordinaryPromotion': {'name': 'Ưu đãi số lượng'},
          'allocations': [
            {'batchCode': 'BATCH-1', 'quantity': 20}
          ],
          'allocationFragments': [
            {
              'batchCode': 'BATCH-1',
              'warehouseCode': 'WH-PRIVATE',
              'quantity': 20,
              'batchExpirationDate': '2026-11-16',
              'estimatedArrivalAt': '2026-11-15T12:00:00Z',
            },
          ],
        },
      ],
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        orderDetailProvider('order-2').overrideWith((ref) async => order),
        deliveryShipmentsProvider('order-2').overrideWith((ref) async => []),
      ],
      child: const MaterialApp(home: RtOrderDetailScreen(code: 'order-2')),
    ));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'DH-001057'), findsOneWidget);
    expect(find.textContaining('Dự kiến tới 15/11/2026 19:00'), findsOneWidget);
    expect(find.textContaining('BATCH-1'), findsNothing);
    expect(find.textContaining('WH-PRIVATE'), findsNothing);
    expect(find.textContaining('16/11/2026'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(OrderLinesCard),
        matching: find.text('Ưu đãi số lượng'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(AppliedPromoCard),
        matching: find.text('Ưu đãi số lượng'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining(promotionId), findsNothing);
  });

  testWidgets(
      'reopened prepaid order retains checkout and reports gateway failure',
      (tester) async {
    final transport = _UnavailableCheckout();
    final order = Order.fromJson({
      'id': 'order-1',
      'orderCode': 'DH-001057',
      'status': 'PaymentPending',
      'payment': {'method': 'Prepaid', 'status': 'Unpaid'},
      'subtotalAmount': 11440000,
      'discountAmount': 635040,
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        orderDetailProvider('order-1').overrideWith((ref) async => order),
        quotesApiProvider.overrideWithValue(QuotesApi(
          ApiClient(transport: transport, tokenReader: () => null),
        )),
      ],
      child: const MaterialApp(home: RtOrderDetailScreen(code: 'order-1')),
    ));
    await tester.pumpAndSettle();
    final checkout = find.text('Thanh toán qua PayOS');
    expect(checkout, findsOneWidget);
    await tester.tap(checkout);
    await tester.pumpAndSettle();
    expect(
        find.textContaining('Kênh PayOS hiện chưa sẵn sàng'), findsOneWidget);
    expect(checkout, findsOneWidget);
    expect(find.text('Đổi sang công nợ'), findsNothing);
    expect(transport.requests.map(_requestLine), [
      'POST /graphql',
      'POST /payments/orders/order-1/payos-checkout',
    ]);
  });

  testWidgets(
      'eligible retailer switches an unpaid order to credit and reloads',
      (tester) async {
    final transport = _UnavailableCheckout();
    final pending = {
      'id': 'order-1',
      'orderCode': 'DH-001057',
      'retailerId': 'retailer-1',
      'status': 'PaymentPending',
      'payment': {'method': 'Prepaid', 'status': 'Unpaid'},
    };
    await tester.pumpWidget(ProviderScope(
      overrides: [
        orderDetailProvider('order-1').overrideWith((ref) async {
          final version = ref.watch(dataVersionProvider);
          return Order.fromJson(version == 0
              ? pending
              : {
                  ...pending,
                  'status': 'ConvertedToPo',
                  'payment': {'method': 'Credit', 'status': 'Unpaid'},
                });
        }),
        retailerCreditProvider('retailer-1').overrideWith(
          (ref) async => Retailer.fromJson({
            'id': 'retailer-1',
            'status': 'Active',
            'creditTermDays': 14,
          }),
        ),
        quotesApiProvider.overrideWithValue(QuotesApi(
          ApiClient(transport: transport, tokenReader: () => null),
        )),
      ],
      child: const MaterialApp(home: RtOrderDetailScreen(code: 'order-1')),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Đổi sang công nợ'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sau 14 ngày'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Đổi sang công nợ'));
    await tester.pumpAndSettle();

    expect(find.byType(RetailerPrepaidPayment), findsNothing);
    expect(transport.requests.map(_requestLine), [
      'POST /graphql',
      'POST /payments/orders/order-1/switch-to-credit',
    ]);
    expect(transport.requests.last.body, {'expectedVersion': 2});
  });
}

String _requestLine(ApiRequest request) =>
    '${request.method} ${Uri.parse(request.path).path}';

class _UnavailableCheckout implements ApiTransport {
  final requests = <ApiRequest>[];

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    if (Uri.parse(request.path).path == '/graphql') {
      return const ApiResponse(statusCode: 200, data: {
        'data': {
          'orderPayment': {'version': 2},
        },
      });
    }
    if (request.path.endsWith('/switch-to-credit')) {
      return const ApiResponse(statusCode: 200, data: {'version': 3});
    }
    return const ApiResponse(statusCode: 502, data: {
      'code': 'payment_gateway_error',
      'title': 'Gateway configuration is missing.',
    });
  }
}
