import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/features/warehouse/documents/warehouse_documents_api.dart';
import 'package:fscm_mobile/features/warehouse/pallets/warehouse_pallets_api.dart';

class PalletTransport implements ApiTransport {
  final requests = <ApiRequest>[];
  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    return ApiResponse(
        statusCode: 200,
        data: request.path.endsWith('/pick-pallet')
            ? {
                'document': {'id': 'doc', 'version': 9},
                'lines': [],
                'cartons': []
              }
            : {
                'id': 'pallet',
                'warehouseId': 'wh',
                'code': 'WPL-1',
                'version': 3,
                'contentToken': 'snapshot',
                'cartons': [
                  {'code': 'A', 'sku': 'SKU', 'batchCode': 'B1'},
                  {'code': 'B', 'sku': 'SKU', 'batchCode': 'B2'},
                  {'code': 'C', 'sku': 'SKU', 'batchCode': 'B2'}
                ]
              });
  }
}

void main() {
  test(
      'pallet picking permits 1000 cartons and rejects larger previews in either mode',
      () {
    final allowed = WarehousePallet({
      'code': 'P',
      'contentToken': 'snapshot',
      'cartons': List.generate(1000, (i) => {'code': 'C$i'})
    });
    expect(PalletPickSelection(pallet: allowed).validation, isNull);
    final oversized = WarehousePallet({
      'code': 'P',
      'contentToken': 'snapshot',
      'cartons': List.generate(1001, (i) => {'code': 'C$i'})
    });
    expect(PalletPickSelection(pallet: oversized).validation, contains('1000'));
    expect(
        PalletPickSelection(
            pallet: oversized,
            negative: true,
            quantity: 1000,
            retained: {'C0'}).validation,
        contains('1000'));
  });
  test('preview preserves mixed batch identities and warehouse query',
      () async {
    final transport = PalletTransport();
    final client = ApiClient(transport: transport, tokenReader: () => null);
    addTearDown(client.dispose);
    final pallet = await WarehousePalletsApi(client).detail('wh', 'WPL-1');
    expect(pallet.cartons.map((c) => c['batchCode']), ['B1', 'B2', 'B2']);
    expect(transport.requests.single.query,
        {'warehouseId': 'wh', 'code': 'WPL-1'});
    expect(transport.requests.single.path, '/warehouse-pallets/detail');
  });

  for (final reason in ['Order', 'Transfer']) {
    test('$reason negative pick sends exact retained identities and version',
        () async {
      final transport = PalletTransport();
      final client = ApiClient(transport: transport, tokenReader: () => null);
      addTearDown(client.dispose);
      final api = WarehousePalletsApi(client);
      final work = WarehouseWork({
        'document': {
          'id': 'doc',
          'kind': 'Issue',
          'reason': reason,
          'status': 'Open',
          'version': 8
        }
      });
      final pallet = await api.pickingPreview(work.id, 'WPL-1');
      final selection = PalletPickSelection(
          pallet: pallet, negative: true, quantity: 2, retained: {'B'});
      expect(selection.validation, isNull);
      expect(selection.pickedCodes, ['A', 'C']);
      final result = await api.pick(
          work.id,
          selection.payload(
              operationId: 'retry-id', expectedVersion: work.version));
      expect(result.version, 9);
      expect(
          transport.requests.last.path, '/warehouse-documents/doc/pick-pallet');
      expect(transport.requests.last.body, {
        'operationId': 'retry-id',
        'palletCode': 'WPL-1',
        'contentToken': 'snapshot',
        'mode': 'Negative',
        'quantity': 2,
        'excludedCartonCodes': ['B'],
        'expectedVersion': 8
      });
    });
  }

  test('full picks all and negative requires exact distinct valid complement',
      () {
    final pallet = WarehousePallet({
      'code': 'P',
      'contentToken': 'token',
      'cartons': [
        {'code': 'A'},
        {'code': 'B'},
        {'code': 'C'}
      ]
    });
    expect(
        PalletPickSelection(pallet: pallet)
            .payload(operationId: 'id', expectedVersion: 1),
        {
          'operationId': 'id',
          'palletCode': 'P',
          'contentToken': 'token',
          'mode': 'Full',
          'quantity': 3,
          'excludedCartonCodes': [],
          'expectedVersion': 1
        });
    for (final selection in [
      PalletPickSelection(
          pallet: pallet,
          negative: true,
          quantity: 0,
          retained: {'A', 'B', 'C'}),
      PalletPickSelection(pallet: pallet, negative: true, quantity: 3),
      PalletPickSelection(
          pallet: pallet, negative: true, quantity: 1, retained: {'B'}),
      PalletPickSelection(
          pallet: pallet, negative: true, quantity: 2, retained: {'X'}),
    ]) {
      expect(selection.validation, isNotNull);
    }
  });

  test('move and create retain caller operation ids and snapshot tokens',
      () async {
    final transport = PalletTransport();
    final client = ApiClient(transport: transport, tokenReader: () => null);
    addTearDown(client.dispose);
    final api = WarehousePalletsApi(client);
    await api.create({'operationId': 'create-id', 'warehouseId': 'wh'});
    expect(transport.requests.last.body,
        {'operationId': 'create-id', 'warehouseId': 'wh'});
    final body = {
      'operationId': 'move-id',
      'warehouseId': 'wh',
      'sourceCode': null,
      'destinationCode': 'P',
      'sourceToken': null,
      'destinationToken': 'snapshot',
      'cartonCodes': ['A'],
      'moveAll': false
    };
    await api.move(body);
    expect(transport.requests.last.path, '/warehouse-pallets/move');
    expect(transport.requests.last.body, body);
  });
}
