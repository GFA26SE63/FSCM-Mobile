import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/features/warehouse/documents/warehouse_documents_api.dart';

final warehousePalletsApiProvider = Provider((ref) =>
    WarehousePalletsApi(ref.watch(warehouseDocumentsApiProvider).client));

const maxPalletCartons = 1000;

class WarehousePallet {
  WarehousePallet(Map<String, dynamic> json)
      : id = asStr(json['id']),
        warehouseId = asStr(json['warehouseId']),
        code = asStr(json['code']),
        contentToken = asStr(json['contentToken']),
        cartons = asMapList(json['cartons']);
  final String id, warehouseId, code, contentToken;
  final List<Map<String, dynamic>> cartons;
  List<String> get codes => cartons.map((c) => asStr(c['code'])).toList();
}

class PalletPickSelection {
  PalletPickSelection(
      {required this.pallet,
      this.negative = false,
      this.quantity,
      Set<String> retained = const {}})
      : retained = Set.unmodifiable(retained);
  final WarehousePallet pallet;
  final bool negative;
  final int? quantity;
  final Set<String> retained;
  List<String> get pickedCodes => pallet.codes
      .where((code) => !negative || !retained.contains(code))
      .toList();
  String? get validation {
    if (pallet.cartons.length > maxPalletCartons) {
      return 'Chỉ lấy theo pallet tối đa 1000 thùng. Quét từng thùng hoặc tách thành pallet nhỏ hơn.';
    }
    if (pallet.cartons.isEmpty || pallet.contentToken.isEmpty) {
      return 'Pallet trống hoặc chưa có dữ liệu. Hãy quét lại.';
    }
    if (pallet.cartons.any((carton) =>
        (!negative || !retained.contains(asStr(carton['code']))) &&
        carton['status'] != null &&
        carton['status'] != 'Available')) {
      return 'Để lại các thùng bị khóa hoặc không khả dụng khi lấy một phần pallet.';
    }
    if (!negative) return null;
    if (quantity == null ||
        quantity! < 1 ||
        quantity! >= pallet.cartons.length) {
      return 'Nhập số thùng lấy lớn hơn 0 và nhỏ hơn tổng pallet.';
    }
    if (retained.any((code) => !pallet.codes.contains(code))) {
      return 'Có thùng giữ lại không thuộc pallet đã quét.';
    }
    if (retained.length != pallet.cartons.length - quantity!) {
      return 'Quét đủ ${pallet.cartons.length - quantity!} thùng giữ lại trên pallet.';
    }
    return null;
  }

  Map<String, dynamic> payload(
          {required String operationId, required int expectedVersion}) =>
      {
        'operationId': operationId,
        'palletCode': pallet.code,
        'contentToken': pallet.contentToken,
        'mode': negative ? 'Negative' : 'Full',
        'quantity': negative ? quantity : pallet.cartons.length,
        'excludedCartonCodes': negative ? retained.toList() : <String>[],
        'expectedVersion': expectedVersion,
      };
}

class WarehousePalletsApi {
  WarehousePalletsApi(this.client);
  final ApiClient client;
  Future<List<Map<String, dynamic>>> list(String warehouseId) async =>
      asMapList(await client
          .get('/warehouse-pallets', query: {'warehouseId': warehouseId}));
  Future<WarehousePallet> detail(String warehouseId, String code) async =>
      WarehousePallet(asMap(await client.get('/warehouse-pallets/detail',
          query: {'warehouseId': warehouseId, 'code': code})));
  Future<WarehousePallet> create(Map<String, dynamic> body) async =>
      WarehousePallet(
          asMap(await client.post('/warehouse-pallets', body: body)));
  Future<WarehousePallet> move(Map<String, dynamic> body) async =>
      WarehousePallet(
          asMap(await client.post('/warehouse-pallets/move', body: body)));
  Future<WarehousePallet> pickingPreview(
          String documentId, String code) async =>
      WarehousePallet(asMap(await client.get(
          '/warehouse-documents/$documentId/picking-pallet',
          query: {'code': code})));
  Future<WarehouseWork> pick(
          String documentId, Map<String, dynamic> body) async =>
      WarehouseWork(asMap(await client
          .post('/warehouse-documents/$documentId/pick-pallet', body: body)));
}
