import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/data/remote/stocktakes_api.dart';
import 'stocktake_model_test.dart' show stocktakeFixture;

class StocktakeTransport implements ApiTransport {
  final requests = <ApiRequest>[];
  bool failCreate = false;
  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    if (request.method == 'POST' &&
        request.path == '/stocktakes' &&
        failCreate) {
      throw const ApiException.timeout();
    }
    final data = switch (request.path) {
      '/stocktakes/warehouses' => [
          {'id': 'w-1', 'code': 'WH-A', 'name': 'Kho A'}
        ],
      '/stocktakes/candidates' => [
          {'batchId': 'b-1', 'batchCode': 'LOT-1', 'physicalQuantity': 5}
        ],
      '/stocktakes' when request.method == 'GET' => {
          'items': [stocktakeFixture()],
          'totalCount': 41,
          'page': 2,
          'pageSize': 20
        },
      _ => stocktakeFixture(),
    };
    return ApiResponse(statusCode: 200, data: data);
  }
}

void main() {
  test('uses deployed REST contract, scope endpoints and expected versions',
      () async {
    final transport = StocktakeTransport();
    final client = ApiClient(transport: transport, tokenReader: () => 'token');
    addTearDown(client.dispose);
    final api = StocktakesApi(client);
    final page = await api.list(warehouseId: 'w-1', status: 'Draft', page: 2);
    expect(page.hasMore, isTrue);
    expect(transport.requests.last.query,
        {'warehouseId': 'w-1', 'status': 'Draft', 'page': 2, 'pageSize': 20});
    expect((await api.warehouses()).single.name, 'Kho A');
    expect((await api.candidates('w-1')).single.physicalQuantity, 5);
    expect(transport.requests.last.query, {'warehouseId': 'w-1'});
    await api.get('st-1');
    await api.save('st-1', 4, [
      {
        'lineId': 'legacy',
        'actualQuantity': null,
        'reason': null,
        'countedLabelIds': []
      }
    ]);
    expect(transport.requests.last.method, 'PUT');
    expect(transport.requests.last.path, '/stocktakes/st-1/counts');
    expect((transport.requests.last.body as Map)['expectedVersion'], 4);
    for (final action in ['submit', 'refresh', 'cancel']) {
      await api.action('st-1', action, 5);
      expect(transport.requests.last.path, '/stocktakes/st-1/$action');
      expect(
          transport.requests.last.body, {'expectedVersion': 5, 'note': null});
    }
  });
  test(
      'uncertain create retry reuses UUID and identical body; changed payload starts a new operation',
      () async {
    final transport = StocktakeTransport()..failCreate = true;
    final client = ApiClient(transport: transport, tokenReader: () => null);
    addTearDown(client.dispose);
    final attempt = StocktakeCreateAttempt();
    final api = StocktakesApi(client);
    Future<void> send(String note) async {
      await api.create(
          attempt.payload(warehouseId: 'w-1', batchIds: ['b-1'], note: note));
    }

    await expectLater(send('Kiểm kê'), throwsA(isA<ApiException>()));
    final first = transport.requests.last.body;
    transport.failCreate = false;
    await send('Kiểm kê');
    expect(transport.requests.last.body, first);
    expect((first as Map)['operationId'], matches(RegExp(r'^[0-9a-f-]{36}$')));
    await send('Nội dung mới');
    expect((transport.requests.last.body as Map)['operationId'],
        isNot(first['operationId']));
  });
}
