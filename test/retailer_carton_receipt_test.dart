import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/data/local/pod_draft_store.dart';
import 'package:fscm_mobile/data/models/pod_inspection.dart';
import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/core/auth/session.dart';
import 'package:fscm_mobile/core/auth/user_role.dart';
import 'package:fscm_mobile/core/config/device_identity.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/core/utils/id_format.dart';
import 'package:fscm_mobile/data/local/app_database.dart';
import 'package:fscm_mobile/data/local/daos/offline_order_dao.dart';
import 'package:fscm_mobile/data/local/daos/sync_state_dao.dart';
import 'package:fscm_mobile/data/models/delivery_shipment.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/remote/orders_api.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/features/retailer/receive/receive_screen.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// M-28: Retailer shipment receipt is by CARTON QR code (CID; TEM where the
/// label has that code). A batch code is never a carton; the Backend
/// (`ShipmentService.ConfirmReceiptAsync`) is the only judge of membership and
/// completeness. Camera decoding is NOT exercised: the manual-entry field
/// feeds the same `onCode` callback as the camera.
const _cid1 = 'CID-F01-20260827-A-0001-0001';
const _cid2 = 'CID-F01-20260827-A-0001-0002'; // same batch as _cid1
const _batchCode = 'WH-GV-SKU002-12102026';

class _Recorder implements ApiTransport {
  _Recorder(this.receiptReply, {this.readBackStatus});
  final String? readBackStatus;
  final FutureOr<ApiResponse> Function() receiptReply;
  final List<ApiRequest> requests = <ApiRequest>[];

  List<ApiRequest> get receipts => [
        for (final r in requests)
          if (r.path.endsWith('/receipt')) r
      ];

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    if (request.path.endsWith('/receipt')) return receiptReply();
    if (request.path.endsWith('/pod')) {
      return const ApiResponse(statusCode: 200, data: <String, dynamic>{});
    }
    // The order read back once the receipt is stored.
    if (readBackStatus != null && request.path.contains('/orders/by-code/')) {
      return ApiResponse(statusCode: 200, data: <String, dynamic>{
        'id': 'order-1',
        'orderCode': 'DH-001057',
        'status': readBackStatus,
      });
    }
    return const ApiResponse(statusCode: 500, data: <String, dynamic>{});
  }
}

/// A POD result that was already sent once and awaits its retry.
class _StoredPod implements PodDraftStore {
  _StoredPod(this.draft);
  final PodDraft draft;

  @override
  Future<PodDraft?> read(String shipment) async => draft;

  @override
  Future<void> clear(String shipment) async {}

  @override
  Future<void> save(String shipment, PodDraft draft) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _user = AppUser(
    id: 'u1',
    fullName: 'Retailer',
    phone: '',
    role: UserRole.retailer,
    retailerCode: '1001');

DeliveryShipment _shipment({
  String id = 's1',
  String warehouseCode = 'WH-A',
  String status = 'Delivering',
  String? replacementCaseId,
}) =>
    DeliveryShipment.fromJson(<String, dynamic>{
      'id': id,
      'shipmentCode': 'GH-$id',
      'warehouseCode': warehouseCode,
      'warehouseName': 'Kho $warehouseCode',
      'status': status,
      'replacementCaseId': replacementCaseId,
      'version': 5,
      'totalQuantity': 2.0,
      'receivedQuantity': 0,
      'lines': [
        {
          'orderLineId': 'line-1',
          'batchId': 'batch-1',
          'sku': 'SKU002',
          'batchCode': _batchCode,
          'quantity': 2.0,
        }
      ],
    });

Future<_Recorder> _pump(WidgetTester tester,
    {double width = 390,
    double height = 2400,
    double scale = 1.0,
    String orderStatus = 'Delivering',
    bool resetPreferences = true,
    List<DeliveryShipment>? shipments,
    String? initialShipmentId,
    String? readBackStatus,
    PodDraft? sentPod,
    FutureOr<ApiResponse> Function()? receiptReply}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  if (resetPreferences) {
    SharedPreferences.setMockInitialValues({'device_code': 'TEST'});
  }
  final name = 'carton_receipt_${DateTime.now().microsecondsSinceEpoch}.db';
  final database = AppDatabase(databaseName: name);
  final transport = _Recorder(
      receiptReply ??
          () => const ApiResponse(statusCode: 200, data: <String, dynamic>{}),
      readBackStatus: readBackStatus);
  final client = ApiClient(transport: transport, tokenReader: () => 'token');
  final repository = OrderRepository(
    api: OrdersApi(client),
    queue: OfflineOrderDao(database),
    syncState: SyncStateDao(database),
    device: DeviceIdentity(await SharedPreferences.getInstance()),
    ownerId: 'u1',
    isSales: false,
    isCurrentUser: () => true,
  );
  // The database is never opened here (the receipt does not touch it).
  addTearDown(client.dispose);
  final order = Order.fromJson(<String, dynamic>{
    'id': 'order-1',
    'orderCode': 'DH-001057',
    'status': orderStatus,
    // POD inspection exists for delivery orders only.
    if (sentPod != null) 'parentSalesOrderId': 'order-0',
  });
  await tester.pumpWidget(ProviderScope(
    overrides: [
      currentUserProvider.overrideWithValue(_user),
      orderRepositoryProvider.overrideWithValue(repository),
      orderDetailProvider('DH-001057').overrideWith((ref) async => order),
      deliveryShipmentsProvider('order-1')
          .overrideWith((ref) async => shipments ?? [_shipment()]),
      if (sentPod != null) ...[
        podDraftStoreProvider.overrideWithValue(_StoredPod(sentPod)),
        receiptOptionsProvider('s1').overrideWith(
            (ref) async => ReceiptOptions.fromJson(<String, dynamic>{
                  'usesReceiptInvoice': true,
                  'cartons': <dynamic>[],
                })),
      ],
    ],
    child: MaterialApp(
      theme: buildAppTheme(),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: RtReceiveScreen(
          code: 'DH-001057', initialShipmentId: initialShipmentId),
    ),
  ));
  await tester.pumpAndSettle();
  return transport;
}

Future<void> _enter(WidgetTester tester, String code) async {
  await tester.enterText(find.byType(TextField), code);
  await tester.tap(find.widgetWithText(FilledButton, 'OK'));
  await tester.pumpAndSettle();
}

void main() {
  for (final status in ['Delivered', 'Completed']) {
    testWidgets('receives delivering replacement after order is $status',
        (tester) async {
      final transport = await _pump(tester,
          orderStatus: status,
          initialShipmentId: 'replacement',
          shipments: [
            _shipment(id: 'original', status: 'Received'),
            _shipment(id: 'replacement', replacementCaseId: 'claim-1'),
          ]);
      await _enter(tester, _cid1);
      await _enter(tester, _cid2);
      await tester
          .tap(find.widgetWithText(FilledButton, 'Xác nhận phần giao WH-A'));
      await tester.pumpAndSettle();
      expect(transport.receipts, hasLength(1));
      expect(transport.receipts.single.path,
          endsWith('/shipments/replacement/receipt'));
    });

    for (final shipmentStatus in ['Ready', 'Received']) {
      testWidgets(
          'does not receive $shipmentStatus replacement of $status order',
          (tester) async {
        final transport = await _pump(tester, orderStatus: status, shipments: [
          _shipment(status: shipmentStatus, replacementCaseId: 'claim-1'),
        ]);
        expect(find.byType(QrScanView), findsNothing);
        expect(find.text('Chưa có phần giao nào đang vận chuyển để xác nhận.'),
            findsOneWidget);
        expect(transport.receipts, isEmpty);
      });
    }
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets(
        'footer scrolls with the page only at very large text (x$scale)',
        (tester) async {
      await _pump(tester, width: 320, height: 640, scale: scale);
      final confirm = find.text('Xác nhận phần giao WH-A');
      if (scale > 1.6) {
        // The list is lazy: the button exists once scrolled to.
        expect(confirm, findsNothing);
        await tester.scrollUntilVisible(confirm, 300,
            scrollable: find.byType(Scrollable).first);
      }
      // Pinned: not part of any scroll view. At 2.0 it ends the list.
      expect(find.ancestor(of: confirm, matching: find.byType(Scrollable)),
          scale > 1.6 ? findsWidgets : findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('removing a scanned carton asks first', (tester) async {
    await _pump(tester);
    await _enter(tester, _cid1);

    await tester.tap(find.byTooltip('Xóa mã này'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Xóa mã này'), findsOneWidget);

    await tester.tap(find.byTooltip('Xóa mã này'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xóa'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Xóa mã này'), findsNothing);
  });

  group('identifier rules', () {
    test('only carton codes pass; batch, pallet and unit codes are explained',
        () {
      expect(IdFormat.cartonScanError(_cid1), isNull);
      expect(IdFormat.cartonScanError('TEM-000187'), isNull);
      expect(IdFormat.cartonScanError(_batchCode), contains('mã lô hàng'));
      expect(IdFormat.cartonScanError('PID-F01-20260827-A-0001-0001'),
          contains('mã pallet'));
      expect(IdFormat.cartonScanError('UID-F01-20260827-A-0001-000001'),
          contains('mã sản phẩm'));
      expect(IdFormat.cartonScanError('hello'), contains('Không nhận diện'));
      expect(IdFormat.cartonScanError('CID-F01-20260827-A-0001'),
          contains('Không nhận diện'));
    });
  });

  for (final width in <double>[360, 390]) {
    for (final scale in <double>[1.0, 1.3, 1.6]) {
      testWidgets('carton wording and counter fit (${width.toInt()}dp x$scale)',
          (tester) async {
        await _pump(tester, width: width, scale: scale);
        expect(find.textContaining('Quét mã thùng (CID)'), findsOneWidget);
        expect(find.textContaining('Phần giao này có 2 thùng'), findsOneWidget);
        expect(find.text('Quét mã QR trên thùng hàng'), findsOneWidget);
        expect(find.text('Số thùng đã quét (0)'), findsOneWidget);
        expect(find.textContaining('tem'), findsNothing);
        await _enter(tester, _cid1);
        expect(find.text('Số thùng đã quét (1)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets(
      'a part in delivery is receivable while another warehouse still picks',
      (tester) async {
    // Baseline 3.9 (27/11): parts ship per warehouse, so the order can stay
    // Picking while this part is already Delivering.
    await _pump(tester, orderStatus: 'Picking');
    expect(find.textContaining('chưa thể xác nhận nhận hàng'), findsNothing);
    expect(find.textContaining('Phần giao này có 2 thùng'), findsOneWidget);
  });

  testWidgets('scanned cartons survive leaving and reopening the screen',
      (tester) async {
    await _pump(tester);
    await _enter(tester, _cid1);
    await _enter(tester, _cid2);
    await tester.pumpWidget(const SizedBox());

    await _pump(tester, resetPreferences: false);

    expect(find.text('Số thùng đã quét (2)'), findsOneWidget);
    expect(find.textContaining('Đã khôi phục 2/2 thùng'), findsOneWidget);
    await tester.tap(find.text('Quét lại từ đầu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xóa'));
    await tester.pumpAndSettle();
    expect(find.text('Số thùng đã quét (0)'), findsOneWidget);
  });

  testWidgets('opens on the tapped part; switching keeps the camera session',
      (tester) async {
    final parts = [
      _shipment(),
      _shipment(id: 's2', warehouseCode: 'WH-B'),
    ];
    await _pump(tester, shipments: parts, initialShipmentId: 's2');
    expect(find.text('Xác nhận phần giao WH-B'), findsOneWidget);

    // A draft on WH-B puts the restore banner above the scanner.
    await _enter(tester, _cid1);
    await tester.pumpWidget(const SizedBox());
    await _pump(tester,
        shipments: parts, initialShipmentId: 's2', resetPreferences: false);
    expect(find.textContaining('Đã khôi phục'), findsOneWidget);
    final scanner = tester.state(find.byType(QrScanView));

    await tester.tap(find.textContaining('Kho WH-A'));
    await tester.pumpAndSettle();

    expect(find.text('Xác nhận phần giao WH-A'), findsOneWidget);
    expect(find.textContaining('Đã khôi phục'), findsNothing);
    expect(identical(tester.state(find.byType(QrScanView)), scanner), isTrue);
  });

  test('receive route carries the tapped shipment', () {
    expect(AppRoutes.rtReceive('o1', shipmentId: 's2'),
        '/retailer/receive/o1?shipmentId=s2');
    expect(AppRoutes.rtReceive('o1'), '/retailer/receive/o1');
  });

  testWidgets('leaving mid-scan asks: keep draft above discard',
      (tester) async {
    await _pump(tester);
    await _enter(tester, _cid1);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    final keep = find.text('Lưu nháp và thoát');
    final discard = find.text('Bỏ các thùng đã quét');
    expect(keep, findsOneWidget);
    expect(discard, findsOneWidget);
    expect(tester.getTopLeft(keep).dy, lessThan(tester.getTopLeft(discard).dy));
    expect(find.textContaining('đã quét 1/2 thùng'), findsOneWidget);

    // Tapping outside stays on the screen with the scans intact.
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(keep, findsNothing);
    expect(find.text('Số thùng đã quét (1)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('batch / pallet / garbage codes are rejected with a reason',
      (tester) async {
    await _pump(tester);
    for (final bad in [
      _batchCode,
      'PID-F01-20260827-A-0001-0001',
      'khong-phai-ma'
    ]) {
      await _enter(tester, bad);
    }
    expect(find.text('Số thùng đã quét (0)'), findsOneWidget);
    await _enter(tester, _batchCode);
    expect(find.textContaining('mã lô hàng'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Xác nhận phần giao WH-A'),
        findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Xác nhận phần giao WH-A'))
            .onPressed,
        isNull);
  });

  testWidgets('CIDs of one batch count individually; duplicates do not',
      (tester) async {
    await _pump(tester);
    await _enter(tester, '  ${_cid1.toLowerCase()} ');
    await _enter(tester, _cid2);
    expect(find.text('Số thùng đã quét (2)'), findsOneWidget);
    await _enter(tester, _cid1);
    expect(find.textContaining('đã được quét'), findsOneWidget);
    expect(find.text('Số thùng đã quét (2)'), findsOneWidget);
  });

  testWidgets('cannot leave or submit twice while awaiting receipt',
      (tester) async {
    final reply = Completer<ApiResponse>();
    final transport = await _pump(tester, receiptReply: () => reply.future);
    await _enter(tester, _cid1);
    await _enter(tester, _cid2);
    await tester.tap(find.text('Xác nhận phần giao WH-A'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final busy = find.widgetWithText(FilledButton, 'Đang xác nhận...');
    expect(tester.widget<FilledButton>(busy).onPressed, isNull);
    expect(find.byType(AlertDialog), findsNothing);
    expect(transport.receipts, hasLength(1));
    reply.complete(
        const ApiResponse(statusCode: 200, data: <String, dynamic>{}));
    await tester.pumpAndSettle();
    expect(busy, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('confirm sends exactly the scanned CIDs once (contract payload)',
      (tester) async {
    final t = await _pump(tester);
    await _enter(tester, _cid1);
    await _enter(tester, _cid2);
    await tester
        .tap(find.widgetWithText(FilledButton, 'Xác nhận phần giao WH-A'));
    await tester.pumpAndSettle();

    expect(t.receipts, hasLength(1));
    final r = t.receipts.single;
    expect(r.path, '/shipments/s1/receipt');
    expect(r.headers['Idempotency-Key'], isNotEmpty);
    final body = r.body! as Map<String, dynamic>;
    expect(body['qrCodes'], [_cid1, _cid2]);
    expect(body['expectedVersion'], 5);
    expect(body['lines'], [
      {
        'orderLineId': 'line-1',
        'batchId': 'batch-1', // contract key of the shipment line, not scanned
        'receivedQuantity': 2.0,
        'damagedQuantity': 0,
      }
    ]);
    // A scan is never a batch id.
    expect(
        (body['qrCodes'] as List).any((c) => IdFormat.isBatch('$c')), isFalse);
  });

  testWidgets(
      'refusing a shipment records that its cartons remain on the vehicle',
      (tester) async {
    final transport = await _pump(tester,
        receiptReply: () => const ApiResponse(statusCode: 409, data: {
              'title': 'Shipment changed. Refresh and retry.',
            }));
    await tester.tap(find.text('Từ chối nhận toàn bộ phần giao'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Lý do'), 'Hẹn lại');
    await tester.ensureVisible(find.text('Từ chối nhận'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Từ chối nhận'));
    await tester.pumpAndSettle();

    final body = transport.receipts.single.body! as Map<String, dynamic>;
    final outcome = body['outcome'] as Map<String, dynamic>;
    expect(outcome['attemptId'], isNotEmpty);
    expect(outcome['expectedVersion'], 5);
    expect(outcome['reason'], 'Hẹn lại');
    expect(outcome['acceptedQrCodes'], isEmpty);
    expect(outcome['remainingOnVehicle'], isTrue);
  });

  testWidgets(
      'receipt actions fit a small phone and remain reachable by scroll',
      (tester) async {
    await _pump(tester, width: 360, height: 760, scale: 1.6);
    final primary =
        find.widgetWithText(FilledButton, 'Xác nhận phần giao WH-A');
    expect(primary.hitTestable(), findsOneWidget);
    await tester.scrollUntilVisible(find.byType(TextField), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.enterText(find.byType(TextField), _cid1);
    await Scrollable.ensureVisible(
        tester.element(find.widgetWithText(FilledButton, 'OK')),
        alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'OK'));
    await tester.pumpAndSettle();
    final partial =
        find.widgetWithText(OutlinedButton, 'Chỉ nhận 1 thùng đã quét');
    await tester.scrollUntilVisible(partial, 200,
        scrollable: find.byType(Scrollable).first);
    expect(partial.hitTestable(), findsOneWidget);
    final refusal =
        find.widgetWithText(OutlinedButton, 'Từ chối nhận toàn bộ phần giao');
    await tester.scrollUntilVisible(refusal, 150,
        scrollable: find.byType(Scrollable).first);
    expect(refusal.hitTestable(), findsOneWidget);
    expect(primary.hitTestable(), findsOneWidget);
    expect(find.ancestor(of: partial, matching: find.byType(ListView)),
        findsOneWidget);
    expect(find.ancestor(of: refusal, matching: find.byType(ListView)),
        findsOneWidget);
    await tester.ensureVisible(partial);
    await tester.pumpAndSettle();
    await tester.tap(partial);
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    final reason = find.widgetWithText(TextFormField, 'Lý do');
    await tester.ensureVisible(reason);
    await tester.enterText(reason, 'Thùng bị hỏng');
    await tester.pumpAndSettle();
    final submit = find.widgetWithText(FilledButton, 'Xác nhận nhận một phần');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    expect(submit.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a carton from another shipment is explained in Vietnamese',
      (tester) async {
    // Exact body returned by the dev API for a foreign carton.
    await _pump(tester,
        receiptReply: () =>
            const ApiResponse(statusCode: 400, data: <String, dynamic>{
              'type': 'https://fscm.dev/problems/validation_error',
              'title': 'Every scanned QR label must belong to this shipment.',
              'status': 400,
              'code': 'validation_error',
            }));
    await _enter(tester, _cid1);
    await tester
        .tap(find.widgetWithText(FilledButton, 'Xác nhận phần giao WH-A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận nhận thiếu'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Có thùng không thuộc phần giao này'),
        findsOneWidget);
    expect(find.text('Số thùng đã quét (1)'), findsOneWidget);
  });

  testWidgets(
      'Backend rejection is explained in Vietnamese; scans are kept; '
      'no retry', (tester) async {
    final t = await _pump(tester,
        receiptReply: () =>
            const ApiResponse(statusCode: 400, data: <String, dynamic>{
              'title': 'Validation failed',
              'detail':
                  'Receipt must scan every QR label dispatched for this shipment exactly once.'
            }));
    await _enter(tester, _cid1);
    await tester
        .tap(find.widgetWithText(FilledButton, 'Xác nhận phần giao WH-A'));
    await tester.pumpAndSettle();
    // 1 of 2 cartons: the shortage popup comes first; "Quét tiếp" sends nothing.
    expect(find.textContaining('1/2 thùng (thiếu 1 thùng)'), findsOneWidget);
    await tester.tap(find.text('Quét tiếp'));
    await tester.pumpAndSettle();
    expect(t.receipts, isEmpty);
    await tester
        .tap(find.widgetWithText(FilledButton, 'Xác nhận phần giao WH-A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận nhận thiếu'));
    await tester.pumpAndSettle();

    expect(t.receipts, hasLength(1)); // no automatic retry
    expect(find.textContaining('Chưa quét đủ hoặc có mã không thuộc phần giao'),
        findsOneWidget);
    expect(find.text('Số thùng đã quét (1)'), findsOneWidget); // can scan more
    expect(
        tester
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Xác nhận phần giao WH-A'))
            .onPressed,
        isNotNull);
    expect(find.text('Đã xác nhận một phần giao của DH-001057'), findsNothing);
  });

  // F-02: the title follows the receiving outcome the server reports.
  for (final (status, title) in [
    ('Delivered', 'Đã hoàn tất nhận hàng của DH-001057'),
    ('Completed', 'Đã hoàn tất nhận hàng của DH-001057'),
    ('Delivering', 'Đã xác nhận một phần giao của DH-001057'),
  ]) {
    testWidgets('result title when the order reads back as $status',
        (tester) async {
      final t = await _pump(tester, readBackStatus: status);
      await _enter(tester, _cid1);
      await _enter(tester, _cid2);
      await tester
          .tap(find.widgetWithText(FilledButton, 'Xác nhận phần giao WH-A'));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      expect(find.textContaining('một phần giao'),
          status == 'Delivering' ? findsOneWidget : findsNothing);
      expect(t.receipts, hasLength(1));
    });
  }

  testWidgets('result title after a POD inspection claims no completion',
      (tester) async {
    await _pump(tester,
        sentPod: const PodDraft(
            operationKey: 'op-1',
            body: <String, dynamic>{
              'expectedVersion': 5,
              'qrCodes': <String>[_cid1, _cid2],
              'lines': [
                {'receivedQuantity': 2},
              ],
              'inspection': {'damagedQrCodes': <String>[], 'reason': ''},
            },
            photos: [],
            sent: true));
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpAndSettle();
    expect(find.text('Đã ghi nhận kết quả kiểm hàng của DH-001057'),
        findsOneWidget);
    expect(find.textContaining('một phần giao của'), findsNothing);
  });
}
