import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/shared/widgets/app_select.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/core/auth/session.dart';
import 'package:fscm_mobile/core/auth/user_role.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/features/warehouse/documents/warehouse_documents_api.dart';
import 'package:fscm_mobile/features/warehouse/returns/warehouse_returns_api.dart';
import 'package:fscm_mobile/features/warehouse/returns/warehouse_returns_screen.dart';
import 'package:go_router/go_router.dart';

const _reason = 'Khách hẹn trả sau';
const _longReason = 'Thiếu trong quá trình thu hồi/vận chuyển';

/// Keeps one return of four cartons, two of them already received.
class _Warehouse implements ApiTransport {
  final writes = <ApiRequest>[];
  Map<String, dynamic>? supplement;
  String? closureReason;

  Map<String, dynamic> get original => {
        'id': 'original',
        'code': 'PNK-TRA-1',
        'status': closureReason == null ? 'AwaitingSupplement' : 'Posted',
        if (closureReason != null) 'closure': {'reason': closureReason},
        'sourceKind': 'Claim',
        'expectedQuantity': 4,
        'receivedQuantity': supplement?['status'] == 'Posted' ? 3 : 2,
        'version': supplement?['status'] == 'Posted' ? 4 : 3,
        'discrepancyReason': _reason,
        'firstPostedAt': '2026-12-20T02:00:00Z',
        'cartons': [
          for (final code in ['C1', 'C2'])
            {
              'qrCode': code,
              'quantity': 1,
              'inspectedQuantity': 1,
              'disposition': 'Accepted',
              'posted': true
            },
        ],
        'supplements': [
          if (supplement case final row?)
            {
              'receiptId': row['id'],
              'code': row['code'],
              'number': 1,
              'status': row['status'],
              'receivedQuantity': row['receivedQuantity'],
              'discrepancyReason': _reason,
              'postedAt': row['postedAt'],
            }
        ],
      };

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    if (request.method == 'GET') {
      return ApiResponse(
          statusCode: 200,
          data: [original, if (supplement != null) supplement]);
    }
    if (!request.path.contains('/returns/')) {
      return const ApiResponse(statusCode: 200, data: {
        'data': {
          'receivingReasonOptions': {
            'quarantineReasons': [],
            'quarantineLocations': [],
            'discrepancyReasons': [
              {'label': 'Thất lạc'},
              {'label': _reason},
              {'label': _longReason},
            ],
          }
        }
      });
    }
    writes.add(request);
    if (request.path.endsWith('/supplements')) {
      supplement ??= {
        'id': 'extra',
        'code': 'PNK-TRA-1-BS1',
        'status': 'Open',
        'sourceKind': 'ClaimSupplement',
        'expectedQuantity': 2,
        'receivedQuantity': 0,
        'version': 1,
        'original': {'receiptId': 'original', 'code': 'PNK-TRA-1', 'number': 1},
        'cartons': [
          for (final code in ['C3', 'C4']) {'qrCode': code, 'quantity': 1},
        ],
      };
    } else if (request.path.endsWith('/inspect')) {
      supplement = {
        ...supplement!,
        'version': 2,
        'cartons': [
          {
            'qrCode': 'C3',
            'quantity': 1,
            'inspectedQuantity': 1,
            'disposition': 'Accepted'
          },
          {'qrCode': 'C4', 'quantity': 1},
        ],
      };
    } else {
      supplement = {
        ...supplement!,
        'version': 3,
        'status': 'Posted',
        'receivedQuantity': 1,
        'postedAt': '2026-12-28T02:00:00Z',
        'cartons': [
          {
            'qrCode': 'C3',
            'quantity': 1,
            'inspectedQuantity': 1,
            'disposition': 'Accepted',
            'posted': true
          },
          {'qrCode': 'C4', 'quantity': 1, 'disposition': 'Missing'},
        ],
      };
    }
    return ApiResponse(statusCode: 200, data: supplement);
  }
}

Future<void> _pump(WidgetTester tester, _Warehouse warehouse,
    {bool maySupplement = true}) async {
  await tester.binding.setSurfaceSize(const Size(375, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final client = ApiClient(transport: warehouse, tokenReader: () => 'fixture');
  addTearDown(client.dispose);
  final router =
      GoRouter(initialLocation: WarehouseReturnsScreen.path, routes: [
    GoRoute(
        path: WarehouseReturnsScreen.path,
        builder: (_, __) => const WarehouseReturnsScreen(),
        routes: [
          GoRoute(
              path: ':id',
              builder: (_, s) =>
                  WarehouseReturnDetailScreen(id: s.pathParameters['id']!)),
        ]),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(overrides: [
    currentUserProvider.overrideWithValue(AppUser(
        id: 'keeper',
        fullName: 'Thủ kho',
        phone: '',
        role: UserRole.warehouseKeeper,
        permissions: [
          listWarehouseReturns,
          inspectWarehouseReturn,
          postWarehouseReturn,
          if (maySupplement) openReturnSupplement,
        ])),
    apiClientProvider.overrideWithValue(client),
    warehouseNamesProvider.overrideWith((ref) async => {}),
  ], child: MaterialApp.router(routerConfig: router)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('receives a missing carton on a linked supplement',
      (tester) async {
    final warehouse = _Warehouse();
    await _pump(tester, warehouse);
    expect(find.text('Chờ nhận bổ sung 2 thùng'), findsOneWidget);
    await tester.tap(find.text('PNK-TRA-1'));
    await tester.pumpAndSettle();
    expect(find.text('Đã nhận 2/4 thùng · thiếu 2 thùng'), findsOneWidget);
    expect(find.text('Quét carton'), findsNothing);

    await tester.tap(find.text('Nhận bổ sung hàng thu hồi'));
    await tester.pumpAndSettle();
    expect(find.text('Bổ sung lần 1 cho phiếu gốc PNK-TRA-1'), findsOneWidget);
    final empty =
        find.widgetWithText(OutlinedButton, 'Ghi sổ phiếu bổ sung (0 thùng)');
    expect(tester.widget<OutlinedButton>(empty).onPressed, isNull);

    await tester.tap(find.text('C3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu carton'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ghi sổ phiếu bổ sung (1 thùng)'));
    await tester.pumpAndSettle();
    expect(find.text('Lý do vẫn còn thiếu'), findsOneWidget);
    expect(find.text(_reason), findsOneWidget);
    expect(find.textContaining('Hẹn'), findsNothing);
    await tester.tap(find.text('Xác nhận ghi sổ'));
    await tester.pumpAndSettle();

    expect(warehouse.writes.first.body, {'expectedVersion': 3});
    expect(
        warehouse.writes.last.path, '/warehouse-documents/returns/extra/post');
    expect(warehouse.writes.last.body,
        {'expectedVersion': 2, 'discrepancyReason': _reason});
    // The original keeps its own numbers and cartons.
    expect(find.text('Đã nhận 2/4 thùng · thiếu 2 thùng'), findsOneWidget);
    expect(find.textContaining('Còn 1 thùng chờ nhận bổ sung'), findsOneWidget);
    expect(find.text('C3'), findsNothing);
    final link = find.text('Bổ sung lần 1 · PNK-TRA-1-BS1');
    await tester.scrollUntilVisible(link, 150,
        scrollable: find.byType(Scrollable).last);
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.text('Đã nhận 1/2 thùng · thiếu 1 thùng'), findsOneWidget);
    expect(find.text('C3'), findsOneWidget);
    expect(find.text('C1'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('PNK-TRA-1'));
    await tester.pumpAndSettle();
    expect(find.text('Phiếu nhận bổ sung'), findsOneWidget);

    for (var i = 0; i < 3; i++) {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
    expect(find.text('Chờ nhận bổ sung 1 thùng'), findsOneWidget);
    expect(find.textContaining('Đã nhận 2/4 thùng · thiếu 2 thùng'),
        findsOneWidget);
    expect(find.text('PNK-TRA-1-BS1'), findsOneWidget);
    expect(find.textContaining('Đã nhận 1/2 thùng · thiếu 1 thùng'),
        findsOneWidget);
    expect(find.text('Bổ sung lần 1 cho PNK-TRA-1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a reason on two lines is shown in full', (tester) async {
    await _pump(tester, _Warehouse());
    await tester.tap(find.text('PNK-TRA-1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nhận bổ sung hàng thu hồi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('C3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu carton'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ghi sổ phiếu bổ sung (1 thùng)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_reason));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_longReason).last);
    await tester.pumpAndSettle();
    final text = tester.getRect(find.text(_longReason));
    final field = tester.getRect(find.ancestor(
        of: find.text(_longReason),
        matching: find.byType(AppSelectField<String>)));
    expect(text.height, greaterThan(30));
    expect(text.top, greaterThanOrEqualTo(field.top));
    expect(text.bottom, lessThanOrEqualTo(field.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('hides the supplement action without its permission',
      (tester) async {
    await _pump(tester, _Warehouse(), maySupplement: false);
    await tester.tap(find.text('PNK-TRA-1'));
    await tester.pumpAndSettle();
    expect(find.text('Đã nhận 2/4 thùng · thiếu 2 thùng'), findsOneWidget);
    expect(find.text('Nhận bổ sung hàng thu hồi'), findsNothing);
  });

  testWidgets('a closed collection takes no more cartons', (tester) async {
    await _pump(tester, _Warehouse()..closureReason = 'Thất lạc');
    expect(find.text('Đã chốt, thiếu 2 thùng'), findsOneWidget);
    await tester.tap(find.text('PNK-TRA-1'));
    await tester.pumpAndSettle();
    expect(find.text('Lý do chốt thu hồi: Thất lạc'), findsOneWidget);
    expect(find.text('Nhận bổ sung hàng thu hồi'), findsNothing);
  });
}
