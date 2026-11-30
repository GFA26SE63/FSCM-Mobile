import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/data/models/stocktake.dart';

final stocktakesApiProvider =
    Provider((ref) => StocktakesApi(ref.watch(apiClientProvider)));

class StocktakesApi {
  StocktakesApi(this.client);
  final ApiClient client;
  static const _base = '/stocktakes';
  Future<StocktakePage> list(
          {String? warehouseId,
          String? status,
          int page = 1,
          int pageSize = 20}) async =>
      StocktakePage.fromJson(asMap(await client.get(_base, query: {
        'warehouseId': warehouseId,
        'status': status,
        'page': page,
        'pageSize': pageSize,
      })));
  Future<List<StocktakeWarehouse>> warehouses() async => mapList(
      await client.get('$_base/warehouses'), StocktakeWarehouse.fromJson);
  Future<List<StocktakeCandidate>> candidates(String warehouseId) async =>
      mapList(
          await client
              .get('$_base/candidates', query: {'warehouseId': warehouseId}),
          StocktakeCandidate.fromJson);
  Future<Stocktake> get(String id) async =>
      Stocktake.fromJson(asMap(await client.get('$_base/$id')));
  Future<Stocktake> create(Map<String, dynamic> input) async =>
      Stocktake.fromJson(asMap(await client.post(_base, body: input)));
  Future<Stocktake> save(String id, int expectedVersion,
          List<Map<String, dynamic>> lines) async =>
      Stocktake.fromJson(asMap(await client.put('$_base/$id/counts',
          body: {'expectedVersion': expectedVersion, 'lines': lines})));
  Future<Stocktake> action(String id, String action, int expectedVersion,
      {String? note}) async {
    if (!const ['submit', 'refresh', 'cancel'].contains(action)) {
      throw ArgumentError.value(action);
    }
    return Stocktake.fromJson(asMap(await client.post('$_base/$id/$action',
        body: {'expectedVersion': expectedVersion, 'note': note})));
  }
}

/// An uncertain create is retried with the same operation and exact request.
class StocktakeCreateAttempt {
  String? _fingerprint;
  Map<String, dynamic>? _payload;
  Map<String, dynamic> payload(
      {required String warehouseId,
      required List<String> batchIds,
      required String note}) {
    if (warehouseId.isEmpty ||
        batchIds.isEmpty ||
        batchIds.length > 100 ||
        batchIds.toSet().length != batchIds.length) {
      throw const FormatException('Chọn kho và từ 1 đến 100 lô khác nhau.');
    }
    if (note.trim().length > 1000) {
      throw const FormatException('Ghi chú tối đa 1.000 ký tự.');
    }
    final input = {
      'warehouseId': warehouseId,
      'batchIds': List<String>.of(batchIds),
      'note': note.trim().isEmpty ? null : note.trim()
    };
    final fingerprint = jsonEncode(input);
    if (_fingerprint != fingerprint) {
      _fingerprint = fingerprint;
      _payload = Map<String, dynamic>.unmodifiable(
          {'operationId': const Uuid().v4(), ...input});
    }
    return _payload!;
  }
}
