import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/core/config/env.dart';
import 'package:fscm_mobile/data/remote/receivables_api.dart';
import 'package:fscm_mobile/data/models/debt_checkout.dart';
import 'package:fscm_mobile/data/models/complaint.dart';
import 'package:fscm_mobile/data/models/receivable.dart';
import 'package:fscm_mobile/data/repositories/finance_repository.dart';
import 'package:fscm_mobile/data/repositories/loyalty_repository.dart';
import 'package:fscm_mobile/features/retailer/payments/payments_screen.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/app_select.dart';
import 'package:fscm_mobile/shared/widgets/chip_filter_bar.dart';
import 'package:fscm_mobile/shared/widgets/empty_state.dart';

void main() {
  test('receivables use typed GraphQL read model', () async {
    final transport = _FinanceTransport();
    final client = ApiClient(transport: transport, tokenReader: () => 'token');
    addTearDown(client.dispose);

    final rows = await ReceivablesApi(client).list(retailer: true);

    expect(rows.single.paymentId, 'payment-1');
    expect(rows.single.collectibleAmount, 750000);
    final request = transport.requests.single;
    expect(request.path, 'http://10.0.2.2:5080/graphql');
    expect((request.body as Map)['query'], contains('retailerReceivables'));
  });

  test('GraphQL configuration is separate from the REST version prefix', () {
    expect(
      Env.graphQlEndpointFor(
        'https://localhost:7027/api/v1',
        configuredEndpoint: 'https://localhost:7027/graphql',
      ),
      'https://localhost:7027/graphql',
    );
    expect(
      Env.graphQlEndpointFor('https://example.test/fscm/api/v1/'),
      'https://example.test/fscm/graphql',
    );
  });

  test('cancelled PayOS checkout is terminal', () {
    const checkout = DebtCheckout(
      id: 'checkout-1',
      status: 'Cancelled',
      amount: 292500,
      checkoutUrl: 'https://pay.payos.vn/checkout-1',
      allocations: <DebtCheckoutAllocation>[],
    );

    expect(checkout.isTerminal, isTrue);
  });

  test(
      'selected debt checkout sends only identities and preserves idempotency key',
      () async {
    final transport = _FinanceTransport();
    final client = ApiClient(transport: transport, tokenReader: () => 'token');
    addTearDown(client.dispose);

    final checkout = await ReceivablesApi(client).createDebtCheckout(
      payAll: false,
      paymentIds: const <String>['payment-1', 'payment-2'],
      operationKey: 'operation-1',
    );

    expect(checkout.amount, 1250000);
    final request = transport.requests.single;
    expect(request.path, '/retailer/receivables/payos-checkouts');
    expect(request.headers['Idempotency-Key'], 'operation-1');
    expect(request.body, <String, dynamic>{
      'mode': 'Selected',
      'paymentIds': <String>['payment-1', 'payment-2'],
    });
    expect((request.body as Map).containsKey('amount'), isFalse);
  });

  test('open debt checkouts are listed and cancelled by id', () async {
    final transport = _FinanceTransport();
    final client = ApiClient(transport: transport, tokenReader: () => 'token');
    addTearDown(client.dispose);
    final api = ReceivablesApi(client);

    final pending = await api.pendingDebtCheckouts();
    await api.cancelDebtCheckout(pending.single.id);

    expect(pending.single.allocations.single.paymentId, 'payment-1');
    expect(transport.requests.last.method, 'POST');
    expect(transport.requests.last.path,
        '/retailer/receivables/payos-checkouts/checkout-old/cancel');
  });

  testWidgets('debt screen exposes selected and full PayOS actions',
      (tester) async {
    final receivable = Receivable.fromJson(<String, dynamic>{
      'id': 'payment-1',
      'orderId': 'order-1',
      'orderCode': 'DH-000001',
      'status': 'Unpaid',
      'adjustedAmount': 1000000,
      'outstandingAmount': 1000000,
      'collectibleAmount': 1000000,
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        complaintsProvider.overrideWith((ref) async => const <Complaint>[]),
        retailerReceivablesProvider.overrideWith((ref, status) async =>
            (<Receivable>[receivable])
                .where((r) => r.isPaid == (status == 'Paid'))
                .toList()),
      ],
      child: const MaterialApp(home: PaymentsScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Trả các khoản đã chọn'), findsOneWidget);
    expect(find.text('Trả toàn bộ công nợ'), findsOneWidget);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    final partial = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Trả các khoản đã chọn'));
    expect(partial.onPressed, isNotNull);
  });

  testWidgets('payment status filters scroll horizontally on narrow screens',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 320,
            child: ChipFilterBar<int>(
              padding: EdgeInsets.zero,
              selected: 0,
              onSelected: (_) {},
              options: const <ChipOption<int>>[
                ChipOption(0, 'Tất cả'),
                ChipOption(1, 'Cần trả'),
                ChipOption(2, 'Quá hạn'),
                ChipOption(3, 'Đã trả'),
                ChipOption(4, 'Trả trước'),
              ],
            ),
          ),
        ),
      ),
    ));

    final scrollable = find.byType(SingleChildScrollView);
    await tester.drag(scrollable, const Offset(-180, 0));
    await tester.pumpAndSettle();
    final state = tester.state<ScrollableState>(
        find.descendant(of: scrollable, matching: find.byType(Scrollable)));
    expect(state.position.pixels, greaterThan(0));
    expect(find.byType(Scrollbar), findsNothing);
  });

  testWidgets('compact empty states do not overflow', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SizedBox(
          height: 140,
          child: EmptyState(
            title: 'Không có khoản công nợ phù hợp.',
            icon: AppIcons.verified,
          ),
        ),
      ),
    ));

    expect(tester.takeException(), isNull);
  });

  testWidgets('cancelled checkout returns to refreshed receivables screen',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        complaintsProvider.overrideWith((ref) async => const <Complaint>[]),
        retailerReceivablesProvider.overrideWith((ref, status) async =>
            (const <Receivable>[])
                .where((r) => r.isPaid == (status == 'Paid'))
                .toList()),
      ],
      child: const MaterialApp(home: PaymentsScreen()),
    ));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(PaymentsScreen));
    unawaited(Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => const DebtCheckoutResultScreen(
        initial: DebtCheckout(
          id: 'checkout-1',
          status: 'Cancelled',
          amount: 100000,
          checkoutUrl: 'https://pay.payos.vn/checkout-1',
          allocations: <DebtCheckoutAllocation>[],
        ),
      ),
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Xem lại công nợ'));
    await tester.pumpAndSettle();
    expect(find.byType(DebtCheckoutResultScreen), findsNothing);
    expect(find.byType(PaymentsScreen), findsOneWidget);
  });

  testWidgets('a debt with an unresolved complaint cannot be paid',
      (tester) async {
    Receivable debt(String id, String code) =>
        Receivable.fromJson(<String, dynamic>{
          'id': 'payment-$id',
          'orderId': 'order-$id',
          'orderCode': code,
          'status': 'Unpaid',
          'adjustedAmount': 100000,
          'outstandingAmount': 100000,
          'collectibleAmount': 100000,
          'dueDate': '2030-01-01T00:00:00Z',
        });
    Complaint complaint(String id, String status) =>
        Complaint.fromJson(<String, dynamic>{
          'id': 'claim-$id',
          'salesOrderId': 'order-$id',
          'status': status,
          'reviewStatus': status,
        });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        complaintsProvider.overrideWith((ref) async => <Complaint>[
              complaint('1', 'UnderReview'),
              complaint('2', 'Rejected'),
            ]),
        retailerReceivablesProvider.overrideWith((ref, status) async =>
            (<Receivable>[debt('1', 'DH-HELD'), debt('2', 'DH-FREE')])
                .where((r) => r.isPaid == (status == 'Paid'))
                .toList()),
      ],
      child: const MaterialApp(home: PaymentsScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('1 khoản đang có khiếu nại'), findsOneWidget);
    expect(
        find.text('Đang có khiếu nại chưa giải quyết · tạm khóa thanh toán',
            skipOffstage: false),
        findsOneWidget);
    // Only the debt whose complaint was rejected can be selected.
    expect(find.byType(Checkbox, skipOffstage: false), findsOneWidget);
  });

  testWidgets('payment debts can be searched, filtered and sorted locally',
      (tester) async {
    final rows = <Receivable>[
      Receivable.fromJson(<String, dynamic>{
        'id': 'payment-1',
        'orderId': 'order-1',
        'orderCode': 'DH-LOW',
        'status': 'Unpaid',
        'adjustedAmount': 100000,
        'outstandingAmount': 100000,
        'collectibleAmount': 100000,
        'dueDate': '2030-01-01T00:00:00Z',
      }),
      Receivable.fromJson(<String, dynamic>{
        'id': 'payment-2',
        'orderId': 'order-2',
        'orderCode': 'DH-HIGH',
        'status': 'Unpaid',
        'adjustedAmount': 500000,
        'outstandingAmount': 500000,
        'collectibleAmount': 500000,
        'dueDate': '2030-02-01T00:00:00Z',
      }),
      Receivable.fromJson(<String, dynamic>{
        'id': 'payment-3',
        'orderId': 'order-3',
        'orderCode': 'DH-PAID',
        'status': 'Paid',
        'adjustedAmount': 200000,
        'confirmedAmount': 200000,
      }),
    ];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        complaintsProvider.overrideWith((ref) async => const <Complaint>[]),
        retailerReceivablesProvider.overrideWith((ref, status) async =>
            (rows).where((r) => r.isPaid == (status == 'Paid')).toList())
      ],
      child: const MaterialApp(home: PaymentsScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.pump();

    final high = find.text('DH-HIGH', skipOffstage: false);
    final low = find.text('DH-LOW', skipOffstage: false);
    expect(high, findsOneWidget);
    expect(tester.getTopLeft(low).dy, lessThan(tester.getTopLeft(high).dy));

    // Paid debts are their own server list, on the second tab.
    expect(find.text('DH-PAID', skipOffstage: false), findsNothing);
    await tester.tap(find.text('Đã thanh toán'));
    await tester.pumpAndSettle();
    expect(find.text('DH-PAID'), findsOneWidget);
    expect(find.text('DH-HIGH', skipOffstage: false), findsNothing);

    await tester.tap(find.text('Cần thanh toán'));
    await tester.pumpAndSettle();
    await tester.tap(find.byWidgetPredicate((widget) => widget is AppSelect));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Số tiền cao đến thấp').last);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(high).dy, lessThan(tester.getTopLeft(low).dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'payment confirmation keeps the back action full-width below PayOS',
      (tester) async {
    final receivable = Receivable.fromJson(<String, dynamic>{
      'id': 'payment-1',
      'orderId': 'order-1',
      'orderCode': 'DH-000001',
      'status': 'Unpaid',
      'adjustedAmount': 1000000,
      'outstandingAmount': 1000000,
      'collectibleAmount': 1000000,
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        complaintsProvider.overrideWith((ref) async => const <Complaint>[]),
        retailerReceivablesProvider.overrideWith((ref, status) async =>
            (<Receivable>[receivable])
                .where((r) => r.isPaid == (status == 'Paid'))
                .toList()),
      ],
      child: const MaterialApp(home: PaymentsScreen()),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Trả toàn bộ công nợ'));
    await tester.pumpAndSettle();

    final pay = find.widgetWithText(FilledButton, 'Thanh toán với PayOS');
    final back = find.widgetWithText(OutlinedButton, 'Quay lại');
    expect(tester.getSize(pay).width, tester.getSize(back).width);
    expect(tester.getTopLeft(back).dy, greaterThan(tester.getTopLeft(pay).dy));
  });
}

class _FinanceTransport implements ApiTransport {
  final List<ApiRequest> requests = <ApiRequest>[];

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    if (request.path == '/retailer/receivables/payos-checkouts/pending') {
      return const ApiResponse(statusCode: 200, data: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'checkout-old',
          'status': 'Pending',
          'amount': 800000,
          'checkoutUrl': 'https://pay.payos.vn/checkout-old',
          'allocations': <Map<String, dynamic>>[
            <String, dynamic>{
              'paymentId': 'payment-1',
              'orderId': 'order-1',
              'orderCode': 'DH-000001',
              'amount': 800000,
            },
          ],
        },
      ]);
    }
    if (request.path == 'http://10.0.2.2:5080/graphql') {
      return const ApiResponse(statusCode: 200, data: <String, dynamic>{
        'data': <String, dynamic>{
          'retailerReceivables': <String, dynamic>{
            'items': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'payment-1',
                'orderId': 'order-1',
                'orderCode': 'DH-000001',
                'status': 'PartiallyPaid',
                'adjustedAmount': 1000000,
                'outstandingAmount': 800000,
                'collectibleAmount': 750000,
              },
            ],
          },
        },
      });
    }
    return const ApiResponse(statusCode: 200, data: <String, dynamic>{
      'id': 'checkout-1',
      'status': 'Pending',
      'amount': 1250000,
      'checkoutUrl': 'https://pay.payos.vn/checkout-1',
      'allocations': <Map<String, dynamic>>[],
    });
  }
}
