import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/core/auth/session.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/data/remote/stocktakes_api.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/features/warehouse/stocktakes/stocktake_detail_screen.dart';
import 'package:fscm_mobile/features/warehouse/stocktakes/stocktakes_screen.dart';
import 'package:fscm_mobile/features/warehouse/stocktakes/stocktake_create_screen.dart';
import 'stocktake_model_test.dart' show stocktakeFixture;

class _Server implements ApiTransport {
  String status = 'Draft';
  bool conflict = false;
  bool saved = false;
  bool failCreate = false;
  final requests = <ApiRequest>[];
  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    if (request.method == 'POST' &&
        request.path == '/stocktakes' &&
        failCreate) {
      throw const ApiException.timeout();
    }
    if (request.path.endsWith('/refresh')) status = 'Draft';
    if (request.path.endsWith('/counts') && conflict) {
      return const ApiResponse(
          statusCode: 409,
          data: {'detail': 'Tồn kho đã thay đổi. Kiểm đếm lại.'});
    }
    if (request.path.endsWith('/submit')) status = 'Submitted';
    if (request.path.endsWith('/counts')) saved = true;
    final doc = stocktakeFixture(status: status);
    if (saved) {
      final lines = doc['lines'] as List;
      lines[0]['actualQuantity'] = 5;
      lines[1]['actualQuantity'] = 3;
      for (final label in lines[1]['labels'] as List) {
        label['counted'] = true;
      }
    }
    return ApiResponse(
        statusCode: 200,
        data: switch (request.path) {
          '/stocktakes/warehouses' => [
              {'id': 'w-1', 'code': 'WH-A', 'name': 'Kho A'}
            ],
          '/stocktakes/candidates' => [
              {
                'batchId': 'b-1',
                'batchCode': 'LOT-1',
                'sku': 'SKU-1',
                'physicalQuantity': 5
              }
            ],
          '/stocktakes' => {
              'items': [doc],
              'totalCount': 22,
              'page': 1,
              'pageSize': 20
            },
          _ => doc,
        });
  }
}

void main() {
  Future<void> mount(WidgetTester tester, _Server server, Widget screen,
      List<String> actions) async {
    final client = ApiClient(transport: server, tokenReader: () => null);
    addTearDown(client.dispose);
    await tester.pumpWidget(ProviderScope(overrides: [
      currentUserProvider.overrideWithValue(AppUser.fromJson({
        'id': 'keeper',
        'role': 'WarehouseKeeper',
        'permissions': [
          'stocktakes',
          for (final a in actions) 'api:Stocktakes.$a'
        ]
      })),
      stocktakesApiProvider.overrideWithValue(StocktakesApi(client)),
    ], child: MaterialApp(home: screen)));
    await tester.pumpAndSettle();
  }

  testWidgets('keyboard and validation fit on a small stocktake screen',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await mount(
        tester,
        _Server(),
        const StocktakeDetailScreen(stocktakeId: 'st-1'),
        ['Get', 'SaveCounts', 'Submit', 'Refresh', 'Cancel']);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Gửi duyệt'));
    await tester.tap(find.text('Gửi duyệt'));
    await tester.pumpAndSettle();
    expect(find.textContaining('chưa kiểm đếm'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving a dirty count needs explicit discard confirmation',
      (tester) async {
    await mount(
        tester,
        _Server(),
        Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                            builder: (_) => const StocktakeDetailScreen(
                                stocktakeId: 'st-1'))),
                    child: const Text('Mở phiếu')))),
        ['Get', 'SaveCounts']);
    await tester.tap(find.text('Mở phiếu'));
    await tester.pumpAndSettle();
    final quantity = find.byKey(const ValueKey('quantity-legacy'));
    await tester.ensureVisible(quantity);
    await tester.enterText(quantity, '4');
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Rời phiếu kiểm kê?'), findsOneWidget);
    await tester.tap(find.text('Quay lại'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(quantity).controller?.text, '4');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bỏ kết quả và rời phiếu'));
    await tester.pumpAndSettle();
    expect(find.text('Mở phiếu'), findsOneWidget);
    expect(find.text('KK-001'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('uncertain create keeps the exact selected request for retry',
      (tester) async {
    final server = _Server()..failCreate = true;
    await mount(tester, server, const StocktakeCreateScreen(),
        ['Create', 'Candidates', 'Warehouses']);
    await tester.tap(find.text('Tìm mã hoặc tên kho'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('WH-A · Kho A').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.ensureVisible(find.text('Tạo phiếu'));
    await tester.tap(find.text('Tạo phiếu'));
    await tester.pumpAndSettle();
    expect(server.requests.where((r) => r.method == 'POST'), hasLength(1));
    final first = server.requests.last.body;
    await tester.scrollUntilVisible(find.text('Thử tạo lại'), 180,
        scrollable: find
            .descendant(
                of: find.byType(ListView), matching: find.byType(Scrollable))
            .first);
    await tester.tap(find.text('Thử tạo lại'));
    await tester.pumpAndSettle();
    expect(server.requests.last.body, first);
    expect(server.requests.where((r) => r.method == 'POST'), hasLength(2));
  });

  testWidgets('rejected refresh requires confirmation then becomes draft',
      (tester) async {
    final server = _Server()..status = 'Rejected';
    await mount(
        tester,
        server,
        const StocktakeDetailScreen(stocktakeId: 'st-1'),
        ['Get', 'SaveCounts', 'Refresh']);
    expect(find.text('Lưu kiểm đếm'), findsNothing);
    // No raw timestamps, and the rarer actions end the page.
    expect(find.textContaining(RegExp(r'\d{4}-\d\d-\d\d')), findsNothing);
    await tester.scrollUntilVisible(find.text('Làm mới và kiểm đếm lại'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Làm mới và kiểm đếm lại'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Làm mới và kiểm đếm lại'));
    await tester.pumpAndSettle();
    expect(server.requests.where((r) => r.method == 'POST'), isEmpty);
    await tester.tap(find.text('Xác nhận kiểm đếm lại'));
    await tester.pumpAndSettle();
    expect(find.text('Lưu kiểm đếm'), findsOneWidget);
    expect(server.requests.last.path, '/stocktakes/st-1/refresh');
  });

  testWidgets('list uses server paging and filters at narrow width',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final server = _Server();
    await mount(tester, server, const StocktakesScreen(),
        ['List', 'Warehouses', 'Get']);
    expect(find.text('KK-001'), findsOneWidget);
    expect(find.text('Tạo phiếu'), findsNothing);
    await tester.ensureVisible(find.byTooltip('Trang sau'));
    await tester.tap(find.byTooltip('Trang sau'));
    await tester.pumpAndSettle();
    expect(
        server.requests
            .lastWhere((r) => r.path == '/stocktakes')
            .query?['page'],
        2);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Submitted is read only with no mobile review actions',
      (tester) async {
    final server = _Server()..status = 'Submitted';
    await mount(
        tester,
        server,
        const StocktakeDetailScreen(stocktakeId: 'st-1'),
        ['Get', 'SaveCounts', 'Submit', 'Approve', 'Reject']);
    expect(find.text('Lưu kiểm đếm'), findsNothing);
    expect(find.text('Gửi duyệt'), findsNothing);
    expect(find.text('Phê duyệt'), findsNothing);
    expect(find.text('Từ chối'), findsNothing);
    expect(find.textContaining('Portal'), findsWidgets);
  });
  testWidgets(
      'submit-only role can submit saved clean counts without SaveCounts',
      (tester) async {
    final server = _Server()..saved = true;
    await mount(tester, server,
        const StocktakeDetailScreen(stocktakeId: 'st-1'), ['Get', 'Submit']);
    await tester.tap(find.text('Gửi duyệt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận gửi duyệt'));
    await tester.pumpAndSettle();
    expect(server.requests.where((r) => r.path.endsWith('/counts')), isEmpty);
    expect(
        server.requests.where((r) => r.path.endsWith('/submit')), hasLength(1));
  });
  testWidgets(
      '409 keeps unsaved edits and blocks repeat save until explicit reload',
      (tester) async {
    final server = _Server()..conflict = true;
    await mount(
        tester,
        server,
        const StocktakeDetailScreen(stocktakeId: 'st-1'),
        ['Get', 'SaveCounts', 'Submit', 'Refresh']);
    final quantity = find.byKey(const ValueKey('quantity-legacy'));
    await tester.ensureVisible(quantity);
    await tester.enterText(quantity, '5');
    await tester.tap(find.text('Lưu kiểm đếm'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(quantity).controller?.text, '5');
    expect(find.text('Tải lại phiếu'), findsOneWidget);
    expect(
        tester
            .widget<OutlinedButton>(
                find.widgetWithText(OutlinedButton, 'Lưu kiểm đếm'))
            .onPressed,
        isNull);
    expect(
        server.requests.where((r) => r.path.endsWith('/counts')), hasLength(1));
  });
}
