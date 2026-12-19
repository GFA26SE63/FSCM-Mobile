import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/data/models/delivery_plan.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/models/receivable.dart';
import 'package:fscm_mobile/data/remote/receivables_api.dart';
import 'package:fscm_mobile/data/remote/orders_api.dart';
import 'package:fscm_mobile/data/repositories/retailer_order_repository.dart';
import 'package:fscm_mobile/features/retailer/orders/widgets/quote_payment_sheet.dart';
import 'package:fscm_mobile/shared/widgets/delivery_billing_view.dart';
import 'package:fscm_mobile/shared/widgets/delivery_demand_view.dart';

import 'fixtures/retailer_order_fixture.dart';

const _line = {
  'waveId': 'w1',
  'productId': 'product',
  'sku': 'SKU01',
  'sourceKind': 'Production',
  'quantity': 4,
  'productionDate': '2026-12-19',
  'expirationDate': '2027-03-19',
  'deliveryDate': '2026-12-22',
  'remainingPercent': 96.67,
  'baseUnitPrice': 100000,
  'ceilingUnitPrice': 95000,
  'projectedAmount': 380000,
  'mlorEligible': true,
};

final _billing = {
  'salesOrderCode': 'SO-1',
  'purchaseOrderCode': 'PO-1',
  'fulfillmentStatus': 'PartiallyDelivered',
  'paymentStatus': 'PartiallyPaid',
  'quoteStatus': 'Accepted',
  'quotedAmount': 560000,
  'invoicedAmount': 455000,
  'paidAmount': 275000,
  'outstandingAmount': 180000,
  'creditAmount': 105000,
  'lines': [
    _line,
    {
      ..._line,
      'waveId': 'w2',
      'quantity': 2,
      'sourceKind': 'Inventory',
      'remainingPercent': null,
      'ceilingUnitPrice': 90000,
      'projectedAmount': 180000
    },
  ],
  'invoices': [
    {
      'invoiceCode': 'INV-1',
      'documentCode': 'DO-1',
      'executionOrderId': 'do1',
      'status': 'Issued',
      'paymentMethod': 'Prepaid',
      'paymentStatus': 'RefundPending',
      'issuedAt': '2026-12-22T18:00:00Z',
      'amount': 275000,
      'paidAmount': 275000,
      'outstandingAmount': 0,
      'creditAmount': 105000,
      'lines': [
        {
          'sku': 'SKU01',
          'batchCode': 'A',
          'quantity': 2,
          'remainingPercent': 97.25,
          'ceilingUnitPrice': 95000,
          'actualUnitPrice': 100000,
          'unitPrice': 95000,
          'amount': 190000
        },
        {
          'sku': 'SKU01',
          'batchCode': 'B',
          'quantity': 1,
          'remainingPercent': 75,
          'ceilingUnitPrice': 95000,
          'actualUnitPrice': 85000,
          'unitPrice': 85000,
          'amount': 85000
        }
      ],
    },
    {
      'invoiceCode': 'INV-2',
      'documentCode': 'DO-2',
      'executionOrderId': 'do2',
      'status': 'Issued',
      'paymentMethod': 'Credit',
      'paymentStatus': 'Unpaid',
      'dueDate': '2027-01-05',
      'amount': 180000,
      'paidAmount': 0,
      'outstandingAmount': 180000,
      'creditAmount': 0,
    },
  ],
};

class _Transport implements ApiTransport {
  _Transport(this.data);
  final Object? data;
  final requests = <ApiRequest>[];

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    return ApiResponse(statusCode: data == null ? 204 : 200, data: data);
  }
}

ApiClient _client(_Transport transport) {
  final client = ApiClient(transport: transport, tokenReader: () => 'fixture');
  addTearDown(client.dispose);
  return client;
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  Future<_Transport> show(WidgetTester tester, Widget widget,
      {Object? response}) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final transport = _Transport(response);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(_client(transport)),
        retailerCreditProvider('retailer-1')
            .overrideWith((ref) async => creditRetailerFixture(30)),
      ],
      child: MaterialApp(home: Scaffold(body: widget)),
    ));
    await tester.pumpAndSettle();
    return transport;
  }

  final demand =
      Order.fromJson({'id': 'so', 'orderCode': 'SO-1', 'isDemandOrder': true});
  final plan = {
    'status': 'Approved',
    'version': 8,
    'termsAcknowledgement': 'terms-8',
    'canWithdraw': false,
    'waves': [
      {'id': 'w1', 'sequence': 1, 'warehouseCode': 'WH-1'},
      {'id': 'w2', 'sequence': 2, 'warehouseCode': 'WH-2'},
    ],
    'billing': {
      ..._billing,
      'purchaseOrderCode': null,
      'fulfillmentStatus': 'Planning',
      'quoteStatus': 'Issued',
      'invoices': []
    },
  };

  testWidgets(
      'one versioned acknowledgement accepts a priced schedule, lines stay separated by wave',
      (tester) async {
    final transport =
        await show(tester, DeliveryDemandView(order: demand), response: plan);
    expect(find.text('Chưa phát hành'), findsOneWidget);
    await _tap(tester, find.text('Xem giá từng SKU theo đợt'));
    expect(find.text('Đợt 1 · WH-1'), findsOneWidget);
    expect(find.text('Đợt 2 · WH-2'), findsOneWidget);
    expect(find.text('95.000 VND'), findsOneWidget);
    expect(find.text('90.000 VND'), findsOneWidget);
    expect(find.text('96,67%'), findsOneWidget);
    expect(find.text('Chưa xác định'), findsOneWidget);
    await _tap(tester, find.text('Đóng'));
    final accept =
        find.widgetWithText(FilledButton, 'Xác nhận báo giá và lịch giao');
    expect(tester.widget<FilledButton>(accept).onPressed, isNull);
    await _tap(tester, find.byType(Checkbox));
    await _tap(tester, accept);
    final confirms =
        transport.requests.where((r) => r.path.endsWith('/confirm'));
    expect(confirms.single.body,
        {'expectedVersion': 8, 'termsAcknowledgement': 'terms-8'});
    expect(transport.requests.any((r) => r.path.endsWith('/billing')), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'sales consults both invoices on the root without confirmation actions',
      (tester) async {
    await show(tester, DeliveryDemandView(order: demand, retailer: false),
        response: {...plan, 'billing': _billing});
    expect(find.text('PO-1'), findsOneWidget);
    expect(find.text('Đã giao một phần'), findsOneWidget);
    expect(find.text('455.000 VND'), findsOneWidget);
    expect(find.textContaining('INV-1'), findsOneWidget);
    expect(find.textContaining('INV-2'), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
    expect(find.text('Xác nhận báo giá và lịch giao'), findsNothing);
  });

  testWidgets(
      'PayOS DO shows own credit and actual pricing per batch, even for the same SKU',
      (tester) async {
    final transport = await show(
        tester,
        ListView(children: const [
          DeliveryOrderBilling(orderId: 'do1', waveId: 'w1')
        ]),
        response: _billing);
    expect(transport.requests.single.path, '/orders/do1/delivery-plan/billing');
    expect(find.textContaining('INV-2'), findsNothing);
    expect(find.text('105.000 VND'), findsOneWidget);
    expect(find.text('0 VND'), findsOneWidget);
    expect(find.text('Trả trước qua PayOS'), findsOneWidget);
    expect(find.text('Chờ hoàn tiền'), findsOneWidget);
    await _tap(tester, find.text('Xem giá trần của đợt giao'));
    expect(find.text('95.000 VND'), findsOneWidget);
    expect(find.text('90.000 VND'), findsNothing);
    expect(find.text('560.000 VND'), findsNothing);
    await _tap(tester, find.text('Đóng'));
    await _tap(tester, find.textContaining('INV-1'));
    expect(find.text('SKU01 · Lô A'), findsOneWidget);
    expect(find.text('SKU01 · Lô B'), findsOneWidget);
    expect(find.text('97,25%'), findsOneWidget);
    expect(find.text('23/12/2026 01:00'), findsOneWidget);
    expect(find.text('95.000 VND'), findsNWidgets(3));
    expect(find.text('190.000 VND'), findsOneWidget);
    expect(find.text('85.000 VND'), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('credit DO uses invoice due date, never another DO excess',
      (tester) async {
    await show(tester, const DeliveryOrderBilling(orderId: 'do2'),
        response: _billing);
    expect(find.text('Công nợ'), findsOneWidget);
    expect(find.text('05/01/2027'), findsOneWidget);
    expect(find.text('180.000 VND'), findsOneWidget);
    expect(find.textContaining('INV-1'), findsNothing);
    expect(find.text('Tiền dư chờ đối soát'), findsNothing);
  });

  testWidgets('legacy DO with 204 does not invent an invoice', (tester) async {
    await show(tester, const DeliveryOrderBilling(orderId: 'legacy'),
        response: null);
    expect(find.text('Hóa đơn nội bộ'), findsNothing);
    expect(find.text('Tải lại thông tin hóa đơn'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a DO confirms its payment method against the existing PO',
      (tester) async {
    final order = Order.fromJson({
      'id': 'order-1',
      'orderCode': 'DO-1',
      'parentSalesOrderId': 'so',
      'retailerId': 'retailer-1'
    });
    await show(
        tester,
        QuotePaymentSheet(
            order: order,
            quote: retailerQuoteFixture(),
            onConfirm: (_) async {}));
    expect(find.textContaining('thuộc PO đã xác nhận'), findsOneWidget);
    expect(find.textContaining('phát hành đơn mua'), findsNothing);
    expect(find.text('Xác nhận DO trả trước'), findsOneWidget);
    await _tap(tester, find.text('Công nợ'));
    expect(find.text('Xác nhận DO theo công nợ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('retailer receivables preserve prepayment and server refund balances',
      () async {
    final transport = _Transport({
      'data': {
        'retailerReceivables': {
          'items': [
            {
              'id': 'p',
              'orderId': 'do1',
              'orderCode': 'DO-1',
              'paymentMethod': 'Prepaid',
              'status': 'Paid',
              'adjustedAmount': 275000,
              'confirmedCollectedAmount': 380000,
              'refundDueAmount': 85000,
              'completedRefundAmount': 20000,
              'outstandingAmount': 0
            }
          ]
        }
      }
    });
    final rows = await ReceivablesApi(_client(transport)).list(retailer: true);
    final entry = Receivable.fromJson(rows.single.toJson());
    expect(entry.method, 'Prepaid');
    expect(entry.confirmedAmount, 380000);
    expect(entry.refundDueAmount, 85000);
    expect(entry.completedRefundAmount, 20000);
    expect(entry.outstandingAmount, 0);
    expect(transport.requests.single.body.toString(),
        contains('refundDueAmount completedRefundAmount'));
  });

  test('list loads fulfillment and payment status without per-order calls',
      () async {
    final transport = _Transport({
      'data': {
        'entities': {
          'orderReads': {
            'items': [
              {
                'id': 'so',
                'isDemandOrder': true,
                'status': 'Delivered',
                'fulfillmentStatus': 'PartiallyDelivered',
                'paymentStatus': 'PartiallyPaid'
              },
              {
                'id': 'closed',
                'isDemandOrder': true,
                'status': 'Delivering',
                'fulfillmentStatus': 'ShortClosed',
                'paymentStatus': 'RefundPending'
              },
            ]
          }
        }
      }
    });
    final page = await OrdersApi(_client(transport)).listPage();
    expect(transport.requests.single.body.toString(),
        contains('fulfillmentStatus paymentStatus'));
    expect(page.items.first.isActive, isTrue);
    expect(page.items.last.isActive, isFalse);
    expect(Order.fromJson(page.items.first.toJson()).billingPaymentLabel,
        'Đã trả một phần');
    expect(page.items.last.fulfillmentLabel, 'Đã đóng phần thiếu');
    expect(
        DeliveryPlanInfo.fromJson({
          'status': 'Approved',
          'billing': {'quoteStatus': 'Issued', 'lines': []}
        }).canConfirm,
        isTrue);
  });
}
