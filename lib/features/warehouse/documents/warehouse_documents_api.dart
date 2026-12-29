import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/graphql_client.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';

bool isFactoryCartonLine(Object? code) => asStr(code).startsWith('CDL-');

enum WarehouseOperation {
  factoryReceipt('Yêu cầu nhập kho'),
  transferReceipt('Nhập luân chuyển'),
  orderIssue('Xuất bán hàng'),
  transferIssue('Xuất luân chuyển');

  const WarehouseOperation(this.title);
  final String title;
  bool includes(Map<String, dynamic> d) => switch (this) {
        factoryReceipt => d['reason'] == 'Factory' && d['kind'] == 'Receipt',
        transferReceipt => d['reason'] == 'Transfer' && d['kind'] == 'Receipt',
        orderIssue => d['reason'] == 'Order',
        transferIssue => d['reason'] == 'Transfer' && d['kind'] != 'Receipt',
      };
}

class WarehouseWork {
  WarehouseWork(Map<String, dynamic> json)
      : document = asMap(json['document']),
        lines = asMapList(json['lines']),
        cartons = asMapList(json['cartons']),
        transferSupplements = asMapList(json['transferSupplements']),
        transportStatus = asStrOrNull(json['transportStatus']),
        demoCartonIds = (json['demoCartonIds'] as List?)
            ?.map(asStr)
            .toList(growable: false);
  final Map<String, dynamic> document;
  final List<Map<String, dynamic>> lines, cartons, transferSupplements;
  final String? transportStatus;

  /// Demo fast-scan codes (receipt: unscanned cartons; issue: available
  /// cartons; factory receipt: empty, only signals the switch); null unless the
  /// admin demo fast-scan switch is on.
  final List<String>? demoCartonIds;
  String get id => asStr(document['id']);
  int get version => asInt(document['version']);
  bool get factory => document['reason'] == 'Factory';
  bool get pending => const ['Open', 'Prepared'].contains(document['status']);
  bool get historic =>
      (document['kind'] == 'Request' &&
          document['reason'] == 'Transfer' &&
          document['status'] == 'Cancelled') ||
      (document['kind'] != 'Request' &&
          document['kind'] != 'Picking' &&
          !pending);
}

final warehouseDocumentsApiProvider = Provider((ref) {
  ref.watch(currentUserProvider);
  return WarehouseDocumentsApi(ref.watch(apiClientProvider));
});

/// Names of all warehouses (GET /warehouses, any signed-in role). Documents only
/// carry ids, and a transfer's other warehouse is outside the keeper's scope.
/// A failure leaves names empty so screens fall back to the id.
final warehouseNamesProvider =
    FutureProvider.autoDispose<Map<String, String>>((ref) async {
  try {
    final rows = asMapList(await ref
        .watch(warehouseDocumentsApiProvider)
        .client
        .get('/warehouses'));
    return {for (final w in rows) asStr(w['id']): asStr(w['name'])};
  } catch (_) {
    return const {};
  }
});

final warehouseDocumentsProvider = FutureProvider.autoDispose(
    (ref) => ref.watch(warehouseDocumentsApiProvider).list());
final factoryRequestsProvider = FutureProvider.autoDispose(
    (ref) => ref.watch(warehouseDocumentsApiProvider).factoryRequests());
final factoryArrivalsProvider = FutureProvider.autoDispose((ref) async {
  final requests = await ref.watch(factoryRequestsProvider.future);
  return [
    for (final request in requests) ...asMapList(request['pallets']),
  ];
});
final warehouseDocumentProvider = FutureProvider.autoDispose
    .family<WarehouseWork, String>(
        (ref, id) => ref.watch(warehouseDocumentsApiProvider).get(id));

class WarehouseDocumentsApi {
  WarehouseDocumentsApi(this.client);
  final ApiClient client;
  static const base = '/warehouse-documents';
  Future<List<WarehouseWork>> list() async =>
      asMapList(await client.get(base)).map(WarehouseWork.new).toList();
  Future<WarehouseWork> get(String id) async =>
      WarehouseWork(asMap(await client.get('$base/$id')));
  Future<Map<String, dynamic>> factoryReceiptHistory(String id) =>
      GraphQlClient(client).query(r'''
      query FactoryReceiptHistory($id: UUID!) {
        warehouseReceiptReports(id: $id) {
          palletCode batchCode
          cartons { cartonCode disposition reason quarantineLocation }
        }
        warehousePalletScans(id: $id) { palletCode scannedByName scannedAt }
      }
    ''', variables: {'id': id}, operationName: 'FactoryReceiptHistory');

  /// Enabled picklist values configured in system configuration for factory
  /// receiving. Keys: `locations`, `discrepancyReasons`.
  Future<Map<String, List<String>>> factoryReceivingOptions(
      {bool forReturns = false}) async {
    final result = await GraphQlClient(client).query('''
      query FactoryReceivingReasonOptions {
          receivingReasonOptions: ${forReturns ? 'returnReceivingReasonOptions' : 'receivingReasonOptions'} {
            quarantineReasons { label }
          quarantineLocations { label }
          discrepancyReasons { label }
        }
      }
    ''', operationName: 'FactoryReceivingReasonOptions');
    final options = asMap(result['receivingReasonOptions']);
    List<String> labels(String key) =>
        asMapList(options[key]).map((item) => asStr(item['label'])).toList();
    return {
      'quarantineReasons': labels('quarantineReasons'),
      'locations': labels('quarantineLocations'),
      'discrepancyReasons': labels('discrepancyReasons'),
    };
  }

  Future<List<Map<String, dynamic>>> factoryRequests() async {
    final result = await GraphQlClient(client).query('''
      query FactoryPendingDispatches {
        factoryPendingDispatches {
          key dispatchNoteId dispatchCode destinationWarehouseId dispatchedAt
          vehicleNumber driverName receiptDocumentId
          pallets { palletCode batchCode sku productName cartonCount }
        }
      }
    ''', operationName: 'FactoryPendingDispatches');
    return asMapList(result['factoryPendingDispatches']);
  }

  Future<WarehouseWork> prepareFactoryRequest(
      Map<String, dynamic> request) async {
    final dispatchId = asStrOrNull(request['dispatchNoteId']);
    return WarehouseWork(asMap(await client.post(
        '$base/factory-receipts/${dispatchId == null ? 'from-line' : 'from-dispatch'}',
        body: dispatchId == null
            ? {
                'lineCode':
                    asStr(asMapList(request['pallets']).first['palletCode'])
              }
            : {'dispatchNoteId': dispatchId})));
  }

  Future<WarehouseWork> child(String id) async =>
      WarehouseWork(asMap(await client.post('$base/$id/create-document',
          headers: {'Idempotency-Key': 'mobile-child-$id'})));
  Future<Map<String, dynamic>> factoryCartonExpectation(String id) async {
    final result = await GraphQlClient(client).query(r'''
      query FactoryCartonExpectation($id: UUID!) {
        warehouseExpectedPallets(id: $id) {
          dispatchCode allReceived
          pallets {
            palletId palletCode batchCode sku productName cartonCount expirationDate received
            acceptedCount missingCount damagedCount excessCount missing
          }
        }
      }
    ''', variables: {'id': id});
    return asMap(result['warehouseExpectedPallets']);
  }

  Future<void> countFactoryCartons(
      WarehouseWork work, String requestId, Map<String, dynamic> line) async {
    await client.post('$base/${work.id}/receive-cartons', body: {
      'expectedVersion': work.version,
      'requestId': requestId,
      'line': line,
    });
  }

  Future<List<Map<String, dynamic>>> factorySupplements(String id) async {
    final result = await GraphQlClient(client).query(r'''
      query FactorySupplementReports($id: UUID!) {
        warehouseReceiptReports(id: $id, includeReplacementDispatches: true) {
          palletCode batchCode missingCartonCodes outstandingReplacementCartonCodes
          supplements { palletCode closedDispatchCartonCount }
          replacementDispatches { code palletCodes lines { code batchCode cartonCount } }
        }
      }
    ''', variables: {'id': id});
    return asMapList(result['warehouseReceiptReports']);
  }

  Future<List<String>> factoryReceiptCartonCodes(String id, String lineCode,
      {String? originalLineCode}) async {
    final result = await GraphQlClient(client).query(r'''
      query FactoryReceiptCartonCodes($id: UUID!, $lineCode: String!, $originalLineCode: String) {
        warehouseReceiptCartonCodes(id: $id, lineCode: $lineCode, originalLineCode: $originalLineCode)
      }
    ''', variables: {
      'id': id,
      'lineCode': lineCode,
      'originalLineCode': originalLineCode,
    });
    return (result['warehouseReceiptCartonCodes'] as List).map(asStr).toList();
  }

  Future<void> receiveFactorySupplement(WarehouseWork work, String lineCode,
      Map<String, dynamic> supplement) async {
    await client.post('$base/${work.id}/receive-carton-supplement', body: {
      'palletCode': lineCode,
      'expectedVersion': work.version,
      'cartons': <Object>[],
      'supplement': supplement,
    });
  }

  /// Same relabelling as the web "Chuẩn bị nhãn một thùng cho hàng tồn" button.
  Future<WarehouseWork> prepareCartons(WarehouseWork work) async =>
      WarehouseWork(
          asMap(await client.post('$base/${work.id}/prepare-cartons')));
  Future<WarehouseWork> scanCarton(WarehouseWork work, String code) async =>
      WarehouseWork(asMap(await client.post('$base/${work.id}/scans',
          body: {'cartonId': code, 'expectedVersion': work.version})));

  /// Takes a scanned carton off a picking document. A [location] quarantines it;
  /// without one it goes back to available stock.
  Future<WarehouseWork> removePickedCarton(
          WarehouseWork work, String code, String reason,
          [String? location]) async =>
      WarehouseWork(
          asMap(await client.post('$base/${work.id}/remove-carton', body: {
        'cartonCode': code,
        'expectedVersion': work.version,
        'reason': reason,
        if (location != null) 'quarantineLocation': location,
      })));

  Future<WarehouseWork> post(WarehouseWork work,
          {List<Map<String, dynamic>>? cartonExceptions,
          Map<String, dynamic>? transferSupplement}) async =>
      WarehouseWork(asMap(await client.post('$base/${work.id}/post', body: {
        'expectedVersion': work.version,
        if (cartonExceptions != null) 'cartonExceptions': cartonExceptions,
        if (transferSupplement != null)
          'transferSupplement': transferSupplement,
      })));
}
