import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/core/auth/screen_permissions.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/features/warehouse/returns/warehouse_returns_api.dart';

class _Transport implements ApiTransport {
  final requests = <ApiRequest>[];

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    if (request.path.endsWith('/picking')) {
      return const ApiResponse(statusCode: 200, data: {
        'pickingVersion': 8,
        'pickedCartons': [
          {'qrCode': 'NEW-1', 'quantity': 1}
        ],
      });
    }
    final receipt = {
      'id': 'return',
      'version': 3,
      'expectedQuantity': 5,
      'cartons': [
        {
          'qrCode': 'OLD',
          'quantity': 4,
          'inspectedQuantity': 2,
          'disposition': 'Accepted'
        },
        {'qrCode': 'MISSING', 'quantity': 1, 'disposition': 'Missing'},
      ],
    };
    return ApiResponse(
        statusCode: 200, data: request.method == 'GET' ? [receipt] : receipt);
  }
}

void main() {
  test('return and replacement screens use existing warehouse permissions', () {
    expect(
        screenPermissionFor('/wk/returns/return-id'), 'mobile-wk-operations');
    expect(screenPermissionFor('/wk/replacement-picking/claim-id'),
        'mobile-wk-picking');
  });

  test('return API preserves partial counts and versions', () async {
    final transport = _Transport();
    final client = ApiClient(transport: transport, tokenReader: () => null);
    addTearDown(client.dispose);
    final api = WarehouseReturnsApi(client);
    final receipt = (await api.list()).single;
    expect(receipt.counted, 2);
    await api.inspect(receipt,
        qrCode: 'OLD',
        disposition: 'Accepted',
        quantity: 2,
        quarantineQuantity: 1,
        note: 'Móp',
        location: 'A');
    await api.post(receipt, reason: 'Thiếu');
    await api.openSupplement(receipt);
    expect(transport.requests[1].path,
        '/warehouse-documents/returns/return/inspect');
    expect(transport.requests[1].body, {
      'expectedVersion': 3,
      'qrCode': 'OLD',
      'disposition': 'Accepted',
      'quantity': 2,
      'quarantineQuantity': 1,
      'note': 'Móp',
      'location': 'A',
    });
    expect(transport.requests[2].body, {
      'expectedVersion': 3,
      'discrepancyReason': 'Thiếu',
    });
    expect(transport.requests[3].path,
        '/warehouse-documents/returns/return/supplements');
    expect(transport.requests[3].body, {'expectedVersion': 3});
  });

  test(
      'replacement picking saves a versioned draft and completes a partial issue',
      () async {
    final transport = _Transport();
    final client = ApiClient(transport: transport, tokenReader: () => null);
    addTearDown(client.dispose);
    final api = WarehouseReturnsApi(client);
    final candidate = ReplacementPicking.fromJson({
      'claimId': 'claim',
      'version': 2,
      'pickingVersion': 7,
      'outstandingQuantity': 3,
    });
    final saved = await api.savePicking(candidate, ['NEW-1']);
    expect(saved.pickedQuantity, 1);
    expect(saved.pickingVersion, 8);
    await api.completePicking(saved);
    expect(transport.requests[0].method, 'PUT');
    expect(transport.requests[0].body, {
      'expectedVersion': 7,
      'qrCodes': ['NEW-1']
    });
    expect(transport.requests[1].body, {
      'expectedVersion': 2,
      'qrCodes': ['NEW-1']
    });
  });
}
