import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/data/repositories/notification_repository.dart';
import 'package:fscm_mobile/core/auth/session.dart';
import 'package:fscm_mobile/core/auth/user_role.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/features/warehouse/home/wk_home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/features/warehouse/documents/warehouse_documents_api.dart';
import 'package:fscm_mobile/features/warehouse/documents/factory_requests_screen.dart';
import 'package:fscm_mobile/features/warehouse/documents/warehouse_documents_screen.dart';
import 'package:fscm_mobile/features/warehouse/returns/replacement_picking_screen.dart';
import 'package:fscm_mobile/features/warehouse/returns/warehouse_returns_api.dart';
import 'package:fscm_mobile/features/warehouse/returns/warehouse_returns_screen.dart';

class RecordingTransport implements ApiTransport {
  final requests = <ApiRequest>[];
  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    if (request.body case {'operationName': 'FactoryReceiptHistory'}) {
      return const ApiResponse(statusCode: 200, data: {
        'data': {
          'warehouseReceiptReports': [
            {
              'batchCode': 'LOT-1',
              'palletCode': 'PID-1',
              'cartons': [
                {'cartonCode': 'CID-1', 'disposition': 'Accepted'}
              ],
            },
          ],
          'warehousePalletScans': [],
        },
      });
    }
    if (request.body case {'operationName': 'FactoryPendingDispatches'}) {
      return const ApiResponse(statusCode: 200, data: {
        'data': {
          'factoryPendingDispatches': [
            {
              'key': 'dispatch:dn-1',
              'pallets': [
                {'palletCode': 'PID-1'},
                {'palletCode': 'PID-2'},
              ],
            },
          ],
        },
      });
    }
    return ApiResponse(
        statusCode: 200,
        data: request.path.endsWith('/pallet-scans')
            ? {
                'id': 'scan',
                'palletCode': 'PID-1',
                'documentVersion': 7,
                'manifest': {'cartons': []}
              }
            : {
                'document': {'id': 'receipt', 'version': 8},
                'lines': [],
                'cartons': []
              });
  }
}

void main() {
  const keeper = AppUser(
      id: 'keeper',
      fullName: 'Thủ kho',
      phone: '',
      role: UserRole.warehouseKeeper,
      warehouseIds: ['source', 'destination']);
  testWidgets(
      'factory receipt opens carton history directly under its production lot',
      (tester) async {
    final transport = RecordingTransport();
    final client = ApiClient(transport: transport, tokenReader: () => null);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        // No real SQLite behind the bell: its lock timer outlives FakeAsync.
        unreadNotificationsProvider.overrideWithValue(0),
        currentUserProvider.overrideWith((ref) => keeper),
        warehouseDocumentsApiProvider
            .overrideWith((ref) => WarehouseDocumentsApi(client)),
        warehouseDocumentProvider('receipt')
            .overrideWith((ref) async => WarehouseWork({
                  'document': {
                    'id': 'receipt',
                    'warehouseId': 'destination',
                    'kind': 'Receipt',
                    'reason': 'Factory',
                    'status': 'Posted',
                    'code': 'PNK-1',
                  },
                })),
      ],
      child: const MaterialApp(
        home: WarehouseDocumentScreen(id: 'receipt', mode: 'factoryReceipt'),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Lô LOT-1'), findsOneWidget);
    expect(find.text('PID-1'), findsNothing);
    await tester.tap(find.text('Lô LOT-1'));
    await tester.pumpAndSettle();
    expect(find.text('PID-1'), findsNothing);
    expect(find.text('CID-1'), findsOneWidget);
  });
  test('confirming a factory carton count posts to the carton receipt endpoint',
      () async {
    final transport = RecordingTransport();
    final client = ApiClient(transport: transport, tokenReader: () => null);
    addTearDown(client.dispose);
    final api = WarehouseDocumentsApi(client);
    final work = WarehouseWork({
      'document': {'id': 'receipt', 'version': 7}
    });
    await api.countFactoryCartons(work, 'attempt', {
      'lineId': 'line',
      'receivedCount': 3,
      'missingCodes': ['CID-1'],
    });
    final request = transport.requests.single;
    expect(request.method, 'POST');
    expect(request.path, '/warehouse-documents/receipt/receive-cartons');
    expect(request.body, {
      'expectedVersion': 7,
      'requestId': 'attempt',
      'line': {
        'lineId': 'line',
        'receivedCount': 3,
        'missingCodes': ['CID-1'],
      },
    });
  });

  test('home counts pallets from the same GraphQL request as the factory list',
      () async {
    final transport = RecordingTransport();
    final client = ApiClient(transport: transport, tokenReader: () => null);
    addTearDown(client.dispose);
    final container = ProviderContainer(overrides: [
      // No real SQLite behind the bell: its lock timer outlives FakeAsync.
      unreadNotificationsProvider.overrideWithValue(0),
      warehouseDocumentsApiProvider
          .overrideWith((ref) => WarehouseDocumentsApi(client)),
    ]);
    addTearDown(container.dispose);
    final pallets =
        container.listen(factoryArrivalsProvider.future, (_, __) {});
    final requests =
        container.listen(factoryRequestsProvider.future, (_, __) {});
    expect((await requests.read()).single['key'], 'dispatch:dn-1');
    expect((await pallets.read()).map((pallet) => pallet['palletCode']),
        ['PID-1', 'PID-2']);
    final request = transport.requests.single;
    expect(request.method, 'POST');
    expect(request.path, endsWith('/graphql'));
  });
  testWidgets('factory request opens one receipt only after counting starts',
      (tester) async {
    final transport = RecordingTransport();
    final client = ApiClient(transport: transport, tokenReader: () => null);
    addTearDown(client.dispose);
    final router =
        GoRouter(initialLocation: FactoryRequestsScreen.path, routes: [
      GoRoute(
          path: FactoryRequestsScreen.path,
          builder: (_, __) => const FactoryRequestsScreen(),
          routes: [
            GoRoute(
                path: ':key',
                builder: (_, state) => FactoryRequestsScreen(
                    requestKey: state.pathParameters['key'])),
          ]),
      GoRoute(
          path: '/wk/document/:id',
          builder: (_, state) => Scaffold(
              body: Text(
                  '${state.pathParameters['id']}:${state.uri.queryParameters['scan']}'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(overrides: [
      // No real SQLite behind the bell: its lock timer outlives FakeAsync.
      unreadNotificationsProvider.overrideWithValue(0),
      currentUserProvider.overrideWith((ref) => keeper),
      warehouseNamesProvider
          .overrideWith((ref) async => {'source': 'Kho nguồn'}),
      warehouseDocumentsApiProvider
          .overrideWith((ref) => WarehouseDocumentsApi(client)),
      factoryRequestsProvider.overrideWith((ref) async => [
            {
              'key': 'dispatch:dn-1',
              'dispatchNoteId': 'dn-1',
              'dispatchCode': 'PXN-1',
              'destinationWarehouseId': 'source',
              'pallets': [
                {
                  'palletCode': 'PID-1',
                  'batchCode': 'LOT-1',
                  'sku': 'SKU1',
                  'cartonCount': 2
                },
                {
                  'palletCode': 'PID-2',
                  'batchCode': 'LOT-2',
                  'sku': 'SKU2',
                  'cartonCount': 1
                },
              ],
            }
          ]),
    ], child: MaterialApp.router(routerConfig: router)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PXN-1'));
    await tester.pumpAndSettle();
    expect(find.text('LOT-1'), findsOneWidget);
    expect(find.text('LOT-2'), findsOneWidget);
    expect(transport.requests, isEmpty);
    await tester.tap(find.text('Bắt đầu kiểm đếm'));
    await tester.pumpAndSettle();
    final request = transport.requests.single;
    expect(request.method, 'POST');
    expect(request.path, '/warehouse-documents/factory-receipts/from-dispatch');
    expect(request.body, {'dispatchNoteId': 'dn-1'});
    expect(find.text('receipt:0'), findsOneWidget);
  });
  WarehouseWork issue(String state) => WarehouseWork({
        'document': {
          'id': 'draft',
          'code': 'PXK-DRAFT',
          'kind': 'Issue',
          'reason': 'Transfer',
          'status': state,
          'warehouseId': 'source',
          'destinationWarehouseId': 'destination',
          'version': 1
        },
        'lines': [
          {'sku': 'SKU', 'productName': 'Sữa', 'quantity': 1}
        ],
        'cartons': []
      });
  for (final state in ['Open', 'Posted', 'Cancelled']) {
    testWidgets('issue $state only offers scanning while the PXK is pending',
        (tester) async {
      final t = RecordingTransport();
      await tester.pumpWidget(ProviderScope(
          overrides: [
            // No real SQLite behind the bell: its lock timer outlives FakeAsync.
            unreadNotificationsProvider.overrideWithValue(0),
            currentUserProvider.overrideWith((ref) => keeper),
            warehouseDocumentProvider('draft')
                .overrideWith((ref) async => issue(state)),
            warehouseDocumentsApiProvider.overrideWith((ref) =>
                WarehouseDocumentsApi(
                    ApiClient(transport: t, tokenReader: () => null))),
          ],
          child: const MaterialApp(
              home: WarehouseDocumentScreen(
                  id: 'draft', mode: 'transferIssue'))));
      await tester.pumpAndSettle();
      expect(find.text('Quét carton thực tế'),
          state == 'Open' ? findsOneWidget : findsNothing);
      expect(find.text('Mở phiếu nhập luân chuyển'), findsNothing);
      if (state == 'Open') {
        final button = tester.widget<FilledButton>(find.widgetWithText(
            FilledButton, 'Xác nhận xuất luân chuyển & ghi sổ PXK'));
        expect(button.onPressed, isNull);
      } else {
        expect(
            find.text('Xác nhận xuất luân chuyển & ghi sổ PXK'), findsNothing);
      }
      expect(t.requests.where((r) => r.method == 'POST'), isEmpty);
    });
  }
  testWidgets('clearing the scan removes every scanned carton in turn',
      (tester) async {
    tester.view.physicalSize = const Size(400, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final t = RecordingTransport();
    final work = WarehouseWork({
      'document': issue('Open').document,
      'lines': issue('Open').lines,
      'cartons': [
        {'cartonId': 'CID-1', 'scannedAt': '2026-12-29T01:00:00Z'},
        {'cartonId': 'CID-2', 'scannedAt': '2026-12-29T01:00:00Z'},
        {'cartonId': 'CID-3'},
      ]
    });
    await tester.pumpWidget(ProviderScope(
        overrides: [
          unreadNotificationsProvider.overrideWithValue(0),
          currentUserProvider.overrideWith((ref) => const AppUser(
              id: 'keeper',
              fullName: 'Thủ kho',
              phone: '',
              role: UserRole.warehouseKeeper,
              warehouseIds: ['source'],
              permissions: ['api:WarehouseDocuments.RemoveCarton'])),
          warehouseDocumentProvider('draft').overrideWith((ref) async => work),
          warehouseDocumentsApiProvider.overrideWith((ref) =>
              WarehouseDocumentsApi(
                  ApiClient(transport: t, tokenReader: () => null))),
        ],
        child: const MaterialApp(
            home: WarehouseDocumentScreen(
                id: 'draft', mode: 'transferIssue'))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xóa lượt quét'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Quét nhầm');
    await tester.tap(find.text('Xác nhận xóa'));
    await tester.pumpAndSettle();
    final removed = t.requests
        .where((r) => r.path.endsWith('/remove-carton'))
        .map((r) => r.body as Map)
        .toList();
    expect(removed.map((b) => b['cartonCode']), ['CID-1', 'CID-2']);
    // The second removal carries the version returned by the first.
    expect(removed.map((b) => b['expectedVersion']), [1, 8]);
  });

  test('cancelled transfer requests remain in history', () {
    final work = issue('Cancelled');
    work.document['kind'] = 'Request';
    expect(work.historic, isTrue);
    expect(work.pending, isFalse);
  });
  testWidgets('home lists only pending documents and no legacy picking lists',
      (tester) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      // No real SQLite behind the bell: its lock timer outlives FakeAsync.
      unreadNotificationsProvider.overrideWithValue(0),
      currentUserProvider.overrideWith((ref) => keeper),
      warehouseDocumentsProvider.overrideWith((ref) async {
        final open = issue('Open');
        open.document['sourceDocumentId'] = 'parent';
        final done = issue('Posted');
        done.document['code'] = 'PXK-HISTORY';
        return [
          open,
          done,
          WarehouseWork({
            'document': {
              'id': 'parent',
              'code': 'YCK-HIDDEN',
              'kind': 'Request',
              'reason': 'Transfer',
              'status': 'Open',
              'warehouseId': 'source'
            }
          })
        ];
      }),
      factoryArrivalsProvider
          .overrideWith((ref) async => <Map<String, dynamic>>[]),
    ], child: const MaterialApp(home: WkHomeScreen())));
    await tester.pumpAndSettle();
    expect(find.text('Picking list cần lấy'), findsNothing);
    await tester.scrollUntilVisible(find.text('PXK-DRAFT'), 150,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('PXK-DRAFT'), findsOneWidget);
    expect(find.text('PXK-HISTORY'), findsNothing);
    expect(find.text('YCK-HIDDEN'), findsNothing);
    for (final op in WarehouseOperation.values) {
      expect(find.text(op.title), findsOneWidget);
    }
  });

  test('picked carton quarantine sends the QR, reason and physical location',
      () async {
    final transport = RecordingTransport();
    final api = WarehouseDocumentsApi(
        ApiClient(transport: transport, tokenReader: () => null));
    await api.removePickedCarton(
        issue('Prepared'), 'CID-PICKED', 'Rách vỏ', 'Q-01');
    final request = transport.requests.single;
    expect(request.path, endsWith('/draft/remove-carton'));
    expect(request.body, {
      'cartonCode': 'CID-PICKED',
      'expectedVersion': 1,
      'reason': 'Rách vỏ',
      'quarantineLocation': 'Q-01',
    });
  });

  test('removing a scanned carton sends no quarantine location', () async {
    final t = RecordingTransport();
    final api =
        WarehouseDocumentsApi(ApiClient(transport: t, tokenReader: () => null));
    await api.removePickedCarton(issue('Prepared'), 'CID-PICKED', 'Quét nhầm');
    expect(t.requests.single.body, {
      'cartonCode': 'CID-PICKED',
      'expectedVersion': 1,
      'reason': 'Quét nhầm',
    });
  });

  test('transfer scans and posting remain separate versioned requests',
      () async {
    final t = RecordingTransport();
    final api =
        WarehouseDocumentsApi(ApiClient(transport: t, tokenReader: () => null));
    final work = WarehouseWork({
      'document': {'id': 'inbound', 'version': 3}
    });
    await api.scanCarton(work, 'CID-2');
    expect(t.requests.single.path, '/warehouse-documents/inbound/scans');
    expect(t.requests.single.body, {'cartonId': 'CID-2', 'expectedVersion': 3});
    await api.post(work);
    expect(t.requests.last.path, '/warehouse-documents/inbound/post');
  });
  test(
      'transfer supplement posts the late QR separately with the original version',
      () async {
    final transport = RecordingTransport();
    final api = WarehouseDocumentsApi(
        ApiClient(transport: transport, tokenReader: () => null));
    final work = WarehouseWork({
      'document': {'id': 'inbound', 'version': 7},
    });
    final lateCarton = {
      'cartonCode': 'CID-LATE',
      'reason': 'Thùng tìm lại trên xe',
      'quarantineLocation': 'Hàng chờ kiểm',
    };
    await api.post(work, transferSupplement: lateCarton);
    expect(transport.requests.single.path, '/warehouse-documents/inbound/post');
    expect(transport.requests.single.body, {
      'expectedVersion': 7,
      'transferSupplement': lateCarton,
    });
  });
  test('warehouse work exposes authoritative transfer transport status', () {
    final waiting = WarehouseWork({
      'document': {'id': 'issue'},
      'transportStatus': 'Approved'
    });
    final moving = WarehouseWork({
      'document': {'id': 'issue'},
      'transportStatus': 'InTransit'
    });
    expect(waiting.transportStatus, 'Approved');
    expect(moving.transportStatus, 'InTransit');
  });
  test('the four operations distinguish transfer receipts from transfer issues',
      () {
    expect(
        WarehouseOperation.transferReceipt
            .includes({'reason': 'Transfer', 'kind': 'Receipt'}),
        isTrue);
    expect(
        WarehouseOperation.transferIssue
            .includes({'reason': 'Transfer', 'kind': 'Receipt'}),
        isFalse);
    expect(
        WarehouseOperation.transferIssue
            .includes({'reason': 'Transfer', 'kind': 'Picking'}),
        isTrue);
    expect(
        WarehouseOperation.factoryReceipt
            .includes({'reason': 'Transfer', 'kind': 'Receipt'}),
        isFalse);
  });
  testWidgets(
      'warehouse entry points scroll and navigate separately on a phone',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(initialLocation: '/wk/operations', routes: [
      GoRoute(
          path: '/wk/operations',
          builder: (_, __) => const WarehouseOperationsScreen()),
      GoRoute(
          path: FactoryRequestsScreen.path,
          builder: (_, __) => const Scaffold(body: Text('Factory requests'))),
      GoRoute(
          path: '/wk/documents/:operation',
          builder: (_, s) => Scaffold(
              body: Text('Selected ${s.pathParameters['operation']}'))),
      GoRoute(
          path: WarehouseReturnsScreen.path,
          builder: (_, __) => const Scaffold(body: Text('Return receipts'))),
      GoRoute(
          path: ReplacementPickingScreen.path,
          builder: (_, __) =>
              const Scaffold(body: Text('Replacement picking'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(overrides: [
      // No real SQLite behind the bell: its lock timer outlives FakeAsync.
      unreadNotificationsProvider.overrideWithValue(0),
      currentUserProvider.overrideWithValue(const AppUser(
        id: 'keeper',
        fullName: 'Thủ kho',
        phone: '',
        role: UserRole.warehouseKeeper,
        permissions: [
          'mobile-wk-operations',
          'mobile-wk-picking',
          listWarehouseReturns,
          listReplacementPicking,
        ],
      )),
    ], child: MaterialApp.router(routerConfig: router)));
    await tester.pumpAndSettle();
    final factory = find.text(FactoryRequestsScreen.title);
    final receipt = find.text(WarehouseOperation.factoryReceipt.title);
    expect(
        tester.getTopLeft(factory).dy, lessThan(tester.getTopLeft(receipt).dy));
    await tester.tap(factory);
    await tester.pumpAndSettle();
    expect(find.text('Factory requests'), findsOneWidget);
    router.pop();
    for (final operation in WarehouseOperation.values) {
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text(operation.title), 150,
          scrollable: find.byType(Scrollable).first);
      expect(find.text(operation.title), findsOneWidget);
      await tester.tap(find.text(operation.title));
      await tester.pumpAndSettle();
      expect(find.text('Selected ${operation.name}'), findsOneWidget);
      router.pop();
    }
    for (final entry in {
      'Soạn hàng bù / đổi': 'Replacement picking',
      'Nhập trả': 'Return receipts',
    }.entries) {
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
          find.text(entry.key), entry.key == 'Nhập trả' ? -150 : 150,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(entry.key));
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget);
      router.pop();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Order Request document displays helpful banner for warehouse keeper',
      (tester) async {
    final t = RecordingTransport();
    final orderRequest = WarehouseWork({
      'document': {
        'id': 'yck-order',
        'code': 'YCK-ORDER-1',
        'kind': 'Request',
        'reason': 'Order',
        'status': 'Open',
        'warehouseId': 'source',
        'version': 1
      },
      'lines': [
        {'sku': 'SKU1', 'productName': 'Sữa tươi', 'quantity': 5}
      ],
      'cartons': []
    });
    await tester.pumpWidget(ProviderScope(
        overrides: [
          // No real SQLite behind the bell: its lock timer outlives FakeAsync.
          unreadNotificationsProvider.overrideWithValue(0),
          currentUserProvider.overrideWith((ref) => keeper),
          warehouseDocumentProvider('yck-order')
              .overrideWith((ref) async => orderRequest),
          warehouseDocumentsApiProvider.overrideWith((ref) =>
              WarehouseDocumentsApi(
                  ApiClient(transport: t, tokenReader: () => null))),
        ],
        child: const MaterialApp(
            home:
                WarehouseDocumentScreen(id: 'yck-order', mode: 'orderIssue'))));
    await tester.pumpAndSettle();
    expect(
        find.text(
            'Đây là Lệnh xuất bán hàng do Admin phát hành từ đơn hàng của Đại lý. Nhấn "Bắt đầu xuất kho & quét QR" để mở phiếu xuất và quét từng carton.'),
        findsOneWidget);
    expect(find.text('Bắt đầu xuất kho & quét QR'), findsOneWidget);
  });
}
