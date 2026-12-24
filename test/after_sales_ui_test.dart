import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/core/auth/session.dart';
import 'package:fscm_mobile/core/auth/user_role.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/data/models/complaint.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/data/repositories/loyalty_repository.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/features/retailer/complaints/complaint_form_screen.dart';
import 'package:fscm_mobile/features/retailer/complaints/complaints_screen.dart';
import 'package:fscm_mobile/features/warehouse/returns/warehouse_returns_api.dart';
import 'package:fscm_mobile/features/warehouse/returns/warehouse_returns_screen.dart';
import 'package:fscm_mobile/features/retailer/receive/pod_inspection_dialog.dart';
import 'package:fscm_mobile/data/models/pod_inspection.dart';
import 'package:fscm_mobile/data/models/delivery_shipment.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:fscm_mobile/data/models/delivery_billing.dart';
import 'package:fscm_mobile/shared/widgets/delivery_billing_view.dart';

const cid = 'CID-F01-20261221-A-0001-0001';
const orderCode = 'DO-DH-00001919-06';
final _capture = GlobalKey();

Future<void> capture(WidgetTester tester, String name) async {
  if (!const bool.fromEnvironment('CAPTURE_AFTER_SALES_UI')) return;
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final boundary =
        _capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final directory = Directory('../tmp/pdfs/after-sales-ui');
    await directory.create(recursive: true);
    await File('${directory.path}/$name.png')
        .writeAsBytes(bytes.buffer.asUint8List());
    image.dispose();
  });
}

Widget screen(Widget home, List<Override> overrides) => ProviderScope(
    overrides: overrides,
    child: RepaintBoundary(
        key: _capture,
        child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildAppTheme(),
            home: home)));

class _Reasons implements ApiTransport {
  final requests = <ApiRequest>[];
  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    return const ApiResponse(statusCode: 200, data: {
      'data': {
        'receivingReasonOptions': {
          'quarantineReasons': [
            {'label': 'Hàng hư hỏng'}
          ],
          'quarantineLocations': [
            {'label': 'Khu cách ly Bình Tân'}
          ],
          'discrepancyReasons': [
            {'label': 'Thu hồi chưa đủ'}
          ],
        }
      }
    });
  }
}

void main() {
  testWidgets('issued invoice opens its stored lines and HTML print action',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final billing = DeliveryBilling.fromJson({
      'salesOrderCode': 'DH-00001919',
      'purchaseOrderCode': 'PO-1919',
      'quoteStatus': 'Accepted',
      'paymentStatus': 'Paid',
      'fulfillmentStatus': 'PartiallyDelivered',
      'invoicedAmount': 780,
      'invoices': [
        {
          'id': 'invoice',
          'invoiceCode': 'INV-DEMO-001',
          'executionOrderId': 'do',
          'documentCode': orderCode,
          'issuedAt': '2026-12-21T10:00:00Z',
          'status': 'Issued',
          'paymentMethod': 'Prepaid',
          'paymentStatus': 'Paid',
          'amount': 780,
          'paidAmount': 780,
          'lines': [
            {
              'sku': 'SKU003',
              'batchCode': 'BID-F01-20261221-A-0001',
              'quantity': 3,
              'unitPrice': 260,
              'amount': 780,
              'remainingPercent': 95,
              'ceilingUnitPrice': 260,
              'actualUnitPrice': 260
            }
          ],
        }
      ],
    });
    await tester.pumpWidget(screen(
        Scaffold(
            body: ListView(children: [
          DeliveryBillingSummary(billing: billing, waves: const [])
        ])),
        []));
    await capture(tester, '08-invoice-list');
    await tester.tap(find.textContaining('INV-DEMO-001'));
    await tester.pumpAndSettle();
    expect(find.text('In / Lưu PDF hóa đơn'), findsOneWidget);
    await capture(tester, '07-invoice');
    expect(tester.takeException(), isNull);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (!const bool.fromEnvironment('CAPTURE_AFTER_SALES_UI')) return;
    final loader = FontLoader('BeVietnamPro');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/BeVietnamPro-$weight.ttf'));
    }
    await loader.load();
    final iconFile = File.fromUri(File(Platform.resolvedExecutable)
        .parent
        .parent
        .parent
        .uri
        .resolve('material_fonts/MaterialIcons-Regular.otf'));
    if (await iconFile.exists()) {
      final icons = FontLoader('MaterialIcons')
        ..addFont(iconFile
            .readAsBytes()
            .then((bytes) => ByteData.sublistView(bytes)));
      await icons.load();
    }
  });
  testWidgets(
      'POD shortage draft saves its own CID mapping without submitting a receipt',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final camera = MobileScannerController(autoStart: false);
    addTearDown(camera.dispose);
    PodDraft? saved;
    final shipment = DeliveryShipment.fromJson({
      'id': 'shipment',
      'shipmentCode': 'SHIP-001821',
      'status': 'Delivering',
      'version': 4,
      'totalQuantity': 2,
      'lines': [
        {
          'orderLineId': 'line',
          'batchId': 'batch',
          'sku': 'SKU003',
          'quantity': 2
        }
      ],
    });
    final options = ReceiptOptions.fromJson({
      'usesReceiptInvoice': true,
      'cartons': [
        for (final code in [cid, 'CID-F01-20261221-A-0001-0002'])
          {
            'qrCode': code,
            'orderLineId': 'line',
            'batchId': 'batch',
            'sku': 'SKU003',
            'quantity': 1
          },
      ]
    });
    await tester.pumpWidget(screen(
        Builder(
            builder: (context) => Scaffold(
                    body: TextButton(
                  onPressed: () async {
                    saved = await showDialog<PodDraft>(
                        context: context,
                        builder: (_) => PodInspectionDialog(
                            shipment: shipment,
                            options: options,
                            scanned: {cid},
                            camera: camera));
                  },
                  child: const Text('Mở kiểm hàng'),
                ))),
        []));
    await tester.tap(find.text('Mở kiểm hàng'));
    await tester.pumpAndSettle();
    await capture(tester, '06-pod-kiem-hang');
    await tester.enterText(
        find.widgetWithText(TextField, 'Lý do / tình trạng hàng'),
        'Xe giao thiếu một thùng');
    await tester.tap(find.text('Lưu kết quả kiểm hàng'));
    await tester.pumpAndSettle();
    expect(saved!.received, 1);
    expect(saved!.accepted, 1);
    expect(saved!.body['expectedVersion'], 4);
    expect(saved!.codes, [cid]);
    expect(saved!.sent, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty requests can refresh using the icon and pull gesture',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var reads = 0;
    await tester.pumpWidget(screen(const ComplaintsScreen(), [
      complaintsProvider.overrideWith((ref) async {
        reads++;
        return <Complaint>[];
      }),
    ]));
    await tester.pumpAndSettle();
    await capture(tester, '01-yeu-cau');
    expect(find.byTooltip('Tải lại yêu cầu'), findsOneWidget);
    await tester.tap(find.byTooltip('Tải lại yêu cầu'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(reads, 3);
    expect(find.text('Tạo yêu cầu'), findsOneWidget);
  });

  testWidgets('menu request picker exposes the eligible execution DO',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final order = Order.fromJson({
      'id': 'do',
      'orderCode': orderCode,
      'status': 'Delivered',
      'paymentMethod': 'Credit'
    });
    await tester.pumpWidget(screen(
        const ComplaintFormScreen(
            orderCode: orderCode, initialShipmentId: 'shipment'),
        [
          complaintReasonsProvider
              .overrideWith((ref) async => ComplaintReasonTree.fromJson(const {
                    'version': 0,
                    'reasons': [
                      {
                        'code': 'Shortage',
                        'name': 'Thiếu hàng',
                        'requestType': 'Complaint',
                        'issueType': 'Shortage',
                        'isActive': true,
                        'options': [
                          {'code': 'Replacement', 'name': 'Giao bù hàng'},
                          {'code': 'DebtOffset', 'name': 'Cấn trừ công nợ'},
                          {'code': 'CashRefund', 'name': 'Hoàn tiền'},
                        ]
                      },
                      {
                        'code': 'Damaged',
                        'name': 'Hàng hỏng / không sử dụng được',
                        'requestType': 'Complaint',
                        'issueType': 'Damaged',
                        'isActive': true,
                        'options': [
                          {'code': 'Replacement', 'name': 'Đổi hàng'},
                        ]
                      }
                    ],
                  })),
          complaintOrdersProvider
              .overrideWith((ref) async => OrderListResult(orders: [order])),
          complaintTargetsProvider('do').overrideWith((ref) async => [
                ComplaintTarget(
                    shipmentId: 'shipment',
                    shipmentCode: 'SHIP-001821',
                    allocationId: 'allocation',
                    sku: 'SKU003',
                    productName: 'Sữa chua uống',
                    batchCode: 'BID-F01-20261221-A-0001',
                    labelCode: cid,
                    expectedQuantity: 3,
                    claimDeadline: DateTime(2027, 4, 1, 20, 40),
                    receivedQuantity: 2,
                    remainingClaimableQuantity: 2,
                    remainingReturnableQuantity: 2,
                    cartonCodes: [cid]),
              ]),
        ]));
    await tester.pumpAndSettle();
    expect(find.text(orderCode), findsOneWidget);
    expect(find.textContaining('SHIP-001821'), findsWidgets);
    await capture(tester, '02-tao-yeu-cau-do');
    await tester.tap(
        find.widgetWithText(DropdownButtonFormField<String>, 'Chọn lý do'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thiếu hàng').last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -205));
    await tester.pumpAndSettle();
    expect(find.text('Hình thức xử lý mong muốn'), findsOneWidget);
    await tester.tap(find.widgetWithText(
        DropdownButtonFormField<String>, 'Chọn hình thức xử lý'));
    await tester.pumpAndSettle();
    expect(find.text('Giao bù hàng'), findsWidgets);
    expect(find.text('Cấn trừ công nợ'), findsWidgets);
    expect(find.text('Hoàn tiền'), findsNothing);
    await capture(tester, '03-boi-hoan');
    await tester.tap(find.text('Giao bù hàng').last);
    await tester.pumpAndSettle();
    expect(find.text('Giao bù hàng'), findsOneWidget);
    await capture(tester, '03-yeu-cau-giao-bu');
  });

  for (final (legacyMissing, cartonQuantity) in [
    (false, 1),
    (true, 1),
    (false, 3)
  ]) {
    testWidgets(
        'return inspection uses active configured reason and quarantine location (legacy missing: $legacyMissing, quantity: $cartonQuantity)',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final transport = _Reasons();
      final client =
          ApiClient(transport: transport, tokenReader: () => 'fixture');
      addTearDown(client.dispose);
      final receipt = WarehouseReturn.fromJson({
        'id': 'return',
        'code': 'PNK-TRA-DEMO',
        'status': 'Open',
        'sourceKind': 'Claim',
        'expectedQuantity': cartonQuantity,
        'version': 1,
        'cartons': [
          {
            'qrCode': cid,
            'quantity': cartonQuantity,
            if (legacyMissing) 'disposition': 'Missing',
            if (legacyMissing) 'inspectedQuantity': 0
          }
        ],
      });
      await tester
          .pumpWidget(screen(const WarehouseReturnDetailScreen(id: 'return'), [
        currentUserProvider.overrideWithValue(const AppUser(
            id: 'keeper',
            fullName: 'Thủ kho kiểm thử',
            phone: '',
            role: UserRole.warehouseKeeper,
            permissions: [
              listWarehouseReturns,
              inspectWarehouseReturn,
              postWarehouseReturn
            ])),
        apiClientProvider.overrideWithValue(client),
        warehouseReturnsProvider.overrideWith((ref) async => [receipt]),
      ]));
      await tester.pumpAndSettle();
      await capture(tester, '04-nhap-tra');
      await tester.tap(find.text(cid));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'Trong đó cách ly'),
          cartonQuantity == 1 ? findsNothing : findsOneWidget);
      if (legacyMissing) {
        await tester.tap(find.text('Lưu carton'));
        await tester.pumpAndSettle();
        expect(find.text('Chọn kết quả kiểm đếm'), findsWidgets);
        expect(find.byType(AlertDialog), findsOneWidget);
      }
      expect((transport.requests.single.body as Map)['query'],
          contains('returnReceivingReasonOptions'));
      final resultField = find.byType(DropdownButtonFormField<String>).first;
      final quantityField =
          find.widgetWithText(TextFormField, 'Thùng thực nhận');
      await capture(tester, '07-popup-nhap-tra-da-can-chinh');
      expect(
          tester.getTopLeft(quantityField).dy -
              tester.getBottomLeft(resultField).dy,
          greaterThanOrEqualTo(16));
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      expect(find.text('Thiếu'), findsNothing);
      await capture(tester, '08-ket-qua-chi-con-dat-cach-ly');
      await tester.tap(find.text('Cách ly').last);
      await tester.pumpAndSettle();
      expect(find.byType(DropdownButtonFormField<String>), findsNWidgets(3));
      await capture(tester, '05-dropdown-cach-ly');
      await tester.tap(find.byType(DropdownButtonFormField<String>).at(1));
      await tester.pumpAndSettle();
      expect(find.text('Hàng hư hỏng'), findsOneWidget);
      await capture(tester, '09-mo-dropdown-ly-do-cach-ly');
      await tester.tap(find.text('Hàng hư hỏng'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle();
      expect(find.text('Khu cách ly Bình Tân'), findsOneWidget);
      await capture(tester, '10-mo-dropdown-vi-tri-cach-ly');
      expect(tester.takeException(), isNull);
    });
  }
}
