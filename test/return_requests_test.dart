import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/shared/widgets/app_select.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/data/models/complaint.dart';
import 'package:fscm_mobile/data/remote/complaints_api.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/data/repositories/loyalty_repository.dart';
import 'package:fscm_mobile/features/retailer/complaints/complaint_form_screen.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';

import 'fixtures/complaint_reasons.dart';

class RequestTransport implements ApiTransport {
  final requests = <ApiRequest>[];
  bool loseResponse = true;
  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    if (loseResponse) {
      loseResponse = false;
      throw const ApiException.network();
    }
    return const ApiResponse(statusCode: 200, data: {
      'id': 'request-1',
      'code': 'KN-1',
      'requestType': 'Return',
      'status': 'Open',
      'reviewStatus': 'Submitted'
    });
  }
}

void main() {
  testWidgets(
      'return form scans multiple SKUs in the selected shipment and blocks excess cartons',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final order = Order.fromJson({
      'id': 'order',
      'orderCode': 'DH-1',
      'status': 'Delivered',
      'paymentMethod': 'Credit'
    });
    await tester.pumpWidget(ProviderScope(
        overrides: [
          fixtureComplaintReasons,
          complaintOrdersProvider
              .overrideWith((ref) async => OrderListResult(orders: [order])),
          complaintTargetsProvider('order').overrideWith((ref) async => [
                const ComplaintTarget(
                    shipmentId: 'shipment',
                    shipmentCode: 'PH-1',
                    allocationId: 'allocation',
                    sku: 'SKU001',
                    productName: 'Sữa',
                    batchCode: 'BATCH-1',
                    labelCode: 'TEM-1',
                    expectedQuantity: 10,
                    receivedQuantity: 8,
                    remainingClaimableQuantity: 6,
                    remainingReturnableQuantity: 3,
                    cartonCodes: ['A-1', 'A-2', 'A-3', 'A-4']),
                const ComplaintTarget(
                    shipmentId: 'shipment',
                    shipmentCode: 'PH-1',
                    allocationId: 'other-allocation',
                    sku: 'SKU002',
                    productName: 'Nước',
                    batchCode: 'BATCH-2',
                    labelCode: 'B-1',
                    expectedQuantity: 1,
                    cartonCodes: ['B-1']),
                const ComplaintTarget(
                    shipmentId: 'other-shipment',
                    shipmentCode: 'PH-2',
                    allocationId: 'outside',
                    sku: 'SKU001',
                    productName: 'Sữa',
                    batchCode: 'BATCH-1',
                    labelCode: 'OTHER-1',
                    expectedQuantity: 1,
                    cartonCodes: ['OTHER-1']),
              ])
        ],
        child: const MaterialApp(
            home: ComplaintFormScreen(
                orderCode: 'DH-1', initialShipmentId: 'shipment'))));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(AppSelectField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trả hàng').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quét QR thùng'));
    await tester.pumpAndSettle();
    final scan = tester.widget<QrScanView>(find.byType(QrScanView)).onCode;
    for (final code in ['A-1', 'A-1', 'A-2', 'A-3', 'A-4', 'B-1', 'OTHER-1']) {
      scan(code);
    }
    await tester.pump();
    expect(find.text('Đã chọn 4 thùng'), findsOneWidget);
    expect(find.text('SKU001 · A-1'), findsOneWidget);
    expect(find.text('SKU002 · B-1'), findsOneWidget);
    expect(find.text('Đã quét thành công thùng B-1.'), findsOneWidget);
    expect(find.textContaining('A-4'), findsNothing);
    expect(find.textContaining('OTHER-1'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  const request = NewComplaint(
      orderCode: 'DH-1',
      sku: 'SKU001',
      labelCode: 'TEM-1',
      actualQty: 2,
      issueType: 'Damaged',
      note: 'Return two',
      shipmentId: 'shipment',
      allocationId: 'allocation',
      cartonCodes: ['TEM-1', 'TEM-2'],
      requestType: 'Return',
      settlementMethod: 'CashRefund',
      affectedQuantity: 2,
      requiresCollection: true);
  test(
      'lost request response reuses the operation ID and exact received part on retry',
      () async {
    final transport = RequestTransport();
    final client = ApiClient(transport: transport, tokenReader: () => 'access');
    addTearDown(client.dispose);
    final api = ComplaintsApi(client);
    await expectLater(api.create(request), throwsA(isA<ApiException>()));
    final result = await api.create(request);
    expect(result.id, 'request-1');
    final first = transport.requests[0].body as Map;
    expect(transport.requests[1].body, first);
    expect(first['requestId'], isNotEmpty);
    expect(first['affectedQuantity'], 2);
    expect(first['actualQty'], 2);
    expect(first['requestType'], 'Return');
    expect(first['settlementMethod'], 'CashRefund');
    expect(first['shipmentId'], 'shipment');
    expect(first['cartonCodes'], ['TEM-1', 'TEM-2']);
    expect(first['allocationId'], 'allocation');
    expect(first['requiresCollection'], true);
  });
  test(
      'web evidence uploads bytes with original filename and image MIME without filesystem access',
      () async {
    final transport = RequestTransport()..loseResponse = false;
    final client = ApiClient(transport: transport, tokenReader: () => 'access');
    addTearDown(client.dispose);
    await ComplaintsApi(client).addEvidence('request-1', 'blob:unreadable',
        bytes: Uint8List.fromList([1, 2, 3]), fileName: 'proof.png');
    final sent = transport.requests.single;
    expect(sent.path, '/complaints/request-1/evidence');
    final file = (sent.body as FormData).files.single.value;
    expect(file.filename, 'proof.png');
    expect(file.contentType.toString(), 'image/png');
    expect(file.length, 3);
  });
  test(
      'request progress distinguishes approved physical pending, finance pending and completed',
      () {
    Complaint parse(Map<String, dynamic> extra) => Complaint.fromJson({
          'status': 'Approved',
          'reviewStatus': 'Approved',
          'requestType': 'Return',
          ...extra
        });
    expect(parse({}).statusText, 'Đã duyệt · chờ xử lý hàng');
    expect(parse({'physicalHandlingCompleted': true}).statusText,
        'Đã duyệt · chờ chốt tài chính');
    final done = parse({
      'status': 'Resolved',
      'reviewStatus': 'Resolved',
      'financialAdjustmentApplied': true,
      'debtOffsetAmount': 400000,
      'refundAmount': 100000,
      'refundId': 'refund',
      'approvedQuantity': 5,
      'handledQuantity': 4,
      'documents': [
        {'kind': 'ReturnOrder', 'status': 'Completed'}
      ]
    });
    expect(done.statusText, 'Đã xử lý xong');
    expect(done.debtOffsetAmount, 400000);
    expect(done.refundAmount, 100000);
    expect(done.documents.single['kind'], 'ReturnOrder');
    expect(done.handledQuantity, 4);
    expect(done.acceptsEvidence, false);
  });
  test(
      'received targets preserve independent compensation and physical-return budgets',
      () {
    final target = ComplaintTarget.fromJson({
      'expectedQuantity': 10,
      'receivedQuantity': 8,
      'remainingClaimableQuantity': 6,
      'remainingReturnableQuantity': 3
    });
    expect(target.remainingClaimableQuantity, 6);
    expect(target.remainingReturnableQuantity, 3);
    final body = const NewComplaint(
            orderCode: 'DH-1',
            sku: 'SKU001',
            labelCode: 'TEM-1',
            actualQty: 1,
            issueType: 'Damaged',
            note: 'Dispose externally',
            requestType: 'DamagedCollection',
            settlementMethod: 'None',
            affectedQuantity: 1,
            requiresCollection: true)
        .toJson();
    expect(body['settlementMethod'], 'None');
    expect(body['affectedQuantity'], 1);
  });
}
