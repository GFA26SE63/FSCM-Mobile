import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/shared/widgets/app_select.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/data/models/complaint.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/repositories/loyalty_repository.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/features/retailer/complaints/complaint_form_screen.dart';

import 'fixtures/complaint_reasons.dart';

class _Transport implements ApiTransport {
  int reads = 0;
  final posts = <Map<String, dynamic>>[];
  bool fail = false;
  List<Map<String, dynamic>> reasons = [
    shortageReason,
    {
      'code': 'OPEN_BOX',
      'name': 'Rách niêm phong',
      'requestType': 'Complaint',
      'issueType': 'Damaged',
      'isActive': true,
      'options': [
        {'code': 'DebtOffset', 'name': 'Trừ tiền thùng hỏng'},
        {'code': 'Replacement', 'name': 'Đổi thùng nguyên vẹn'},
      ],
    },
    returnReason,
    {...shortageReason, 'code': 'OLD', 'name': 'Đã tắt', 'isActive': false},
  ];

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    if (request.path == '/complaints/reasons' && request.method == 'GET') {
      reads++;
      if (fail) return const ApiResponse(statusCode: 500);
      return ApiResponse(statusCode: 200, data: {
        'version': reads,
        'reasons': reasons,
      });
    }
    if (request.path == '/complaints' && request.method == 'POST') {
      posts.add(request.body! as Map<String, dynamic>);
      return const ApiResponse(statusCode: 409, data: {
        'code': 'complaint_reasons_changed',
        'detail': 'Danh sách lý do đã thay đổi.',
      });
    }
    throw StateError('Unexpected request ${request.path}');
  }
}

Future<void> _pump(WidgetTester tester, _Transport transport,
    {String payment = 'Credit', int received = 4}) async {
  await tester.binding.setSurfaceSize(const Size(430, 1550));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final client = ApiClient(transport: transport, tokenReader: () => 'fixture');
  addTearDown(client.dispose);
  await tester.pumpWidget(ProviderScope(overrides: [
    apiClientProvider.overrideWithValue(client),
    complaintOrdersProvider
        .overrideWith((ref) async => OrderListResult(orders: [
              Order.fromJson({
                'id': 'order',
                'orderCode': 'DH-1',
                'status': 'Delivered',
                'paymentMethod': payment
              })
            ])),
    complaintTargetsProvider('order').overrideWith((ref) async => [
          ComplaintTarget(
              shipmentId: 'shipment',
              shipmentCode: 'PH-1',
              allocationId: 'allocation',
              sku: 'SKU001',
              productName: 'Sữa',
              batchCode: 'BATCH-1',
              labelCode: 'TEM-1',
              expectedQuantity: 5,
              receivedQuantity: received,
              cartonCodes: ['A-1'])
        ])
  ], child: const MaterialApp(home: ComplaintFormScreen(orderCode: 'DH-1'))));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String text) async {
  final label = find.text(text).hitTestable();
  await tester.tap(label.evaluate().isEmpty
      ? find.widgetWithText(AppSelectField<String>, text)
      : label.last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('long reason and handling names are shown in full',
      (tester) async {
    const reason =
        'Thiếu thùng khi giao do sắp xếp nhầm chuyến và chưa kiểm đếm lại';
    const handling =
        'Giảm công nợ của đơn hàng này theo đúng số thùng còn thiếu thực tế';
    final transport = _Transport()
      ..reasons = [
        {
          ...shortageReason,
          'name': reason,
          'options': [
            {'code': 'DebtOffset', 'name': handling}
          ],
        }
      ];
    await _pump(tester, transport);
    // A lone reason and its lone option are selected by the form.
    for (final name in [reason, handling]) {
      final text = tester.renderObject<RenderBox>(find.descendant(
          of: find.byType(AppSelectField<String>), matching: find.text(name)));
      expect(text.size.height, greaterThan(30));
      expect(text.size.height, text.getMinIntrinsicHeight(text.size.width));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Back asks before dropping a started request', (tester) async {
    await _pump(tester, _Transport(), received: 5);
    await _tap(tester, 'Chọn lý do');
    await _tap(tester, 'Thiếu thùng khi giao');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Bỏ dữ liệu đang nhập?'), findsOneWidget);
  });

  testWidgets(
      'no shortage blocks submission while allowing a damaged carton claim',
      (tester) async {
    await _pump(tester, _Transport(), received: 5);
    await _tap(tester, 'Chọn lý do');
    await _tap(tester, 'Thiếu thùng khi giao');
    await _tap(tester, 'Chọn hình thức xử lý');
    await _tap(tester, 'Giảm công nợ');
    expect(find.textContaining('không có thùng thiếu'), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Gửi yêu cầu'))
            .onPressed,
        isNull);
    await _tap(tester, 'Thiếu thùng khi giao');
    await _tap(tester, 'Rách niêm phong');
    await _tap(tester, 'Chọn hình thức xử lý');
    await _tap(tester, 'Trừ tiền thùng hỏng');
    expect(find.text('Quét QR thùng'), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Gửi yêu cầu'))
            .onPressed,
        isNotNull);
  });

  testWidgets(
      'reason drives only its active options and resets handling, quantity and collection',
      (tester) async {
    final transport = _Transport();
    await _pump(tester, transport);
    expect(find.text('Hình thức xử lý mong muốn'), findsOneWidget);
    await _tap(tester, 'Chọn lý do');
    expect(find.text('Đã tắt'), findsNothing);
    expect(find.text('Trả hàng còn nguyên tem'), findsNothing);
    await _tap(tester, 'Thiếu thùng khi giao');
    expect(find.text('Số thùng thiếu · SKU001'), findsOneWidget);
    await _tap(tester, 'Chọn hình thức xử lý');
    expect(find.text('Hoàn tiền đã trả'), findsNothing);
    expect(find.text('Giảm công nợ'), findsWidgets);
    expect(find.text('Đổi thùng nguyên vẹn'), findsNothing);
    await _tap(tester, 'Giao bù thùng thiếu');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Số thùng thiếu · SKU001'), '1');
    await _tap(tester, 'Thiếu thùng khi giao');
    await _tap(tester, 'Rách niêm phong');
    expect(find.text('Số thùng thiếu · SKU001'), findsNothing);
    expect(find.text('Quét QR thùng'), findsOneWidget);
    expect(find.text('Giao bù thùng thiếu'), findsNothing);
    expect(
        tester
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Gửi yêu cầu'))
            .onPressed,
        isNull);
    await _tap(tester, 'Chọn hình thức xử lý');
    expect(find.text('Trừ tiền thùng hỏng'), findsWidgets);
    await _tap(tester, 'Đổi thùng nguyên vẹn');
    await _tap(tester, 'Cần công ty đến thu hồi hàng');
    await _tap(tester, 'Rách niêm phong');
    await _tap(tester, 'Thiếu thùng khi giao');
    expect(find.text('1'), findsNothing);
    expect(find.byType(CheckboxListTile), findsNothing);
    await _tap(tester, 'Thiếu thùng khi giao');
    await _tap(tester, 'Rách niêm phong');
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isFalse);
    await _tap(tester, 'Khiếu nại đơn hàng');
    await _tap(tester, 'Trả hàng');
    expect(find.text('Trả hàng còn nguyên tem'), findsOneWidget);
    expect(find.text('Cấn trừ công nợ'), findsOneWidget);
    expect(find.text('Đổi thùng nguyên vẹn'), findsNothing);
    expect(transport.reads, 1);
  });

  testWidgets(
      'prepaid replacement submits preference separately and reloads stale reasons',
      (tester) async {
    final transport = _Transport();
    await _pump(tester, transport, payment: 'Prepaid');
    await _tap(tester, 'Chọn lý do');
    await _tap(tester, 'Thiếu thùng khi giao');
    await _tap(tester, 'Chọn hình thức xử lý');
    expect(find.text('Giảm công nợ'), findsNothing);
    expect(find.text('Hoàn tiền đã trả'), findsWidgets);
    await _tap(tester, 'Giao bù thùng thiếu');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Số thùng thiếu · SKU001'), '1');
    transport.reasons = [];
    await _tap(tester, 'Gửi yêu cầu');
    final body = transport.posts.single;
    expect(body['issueType'], 'Shortage');
    expect(body['reasonCode'], 'MISSING_BOX');
    expect(body['reasonVersion'], 1);
    expect(body['requestedHandling'], 'Replacement');
    expect(body['settlementMethod'], 'CashRefund');
    expect(body['actualQty'], 4);
    expect(transport.reads, 2);
    expect(find.text('Gửi yêu cầu'), findsNothing);
    expect(find.text('Giao bù thùng thiếu'), findsNothing);
  });

  testWidgets('unavailable configuration blocks submission until retry',
      (tester) async {
    final transport = _Transport()..fail = true;
    await _pump(tester, transport);
    expect(find.text('Gửi yêu cầu'), findsNothing);
    transport.fail = false;
    await _tap(tester, 'Thử lại');
    expect(find.text('Chọn lý do'), findsOneWidget);
    expect(transport.reads, 2);
  });
}
