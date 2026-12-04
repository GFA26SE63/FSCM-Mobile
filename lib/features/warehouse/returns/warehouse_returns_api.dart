import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';

const listWarehouseReturns = 'api:WarehouseDocuments.ListReturns';
const inspectWarehouseReturn = 'api:WarehouseDocuments.InspectReturn';
const postWarehouseReturn = 'api:WarehouseDocuments.PostReturn';
const listReplacementPicking = 'api:WarehouseDocuments.ListReplacementIssues';
const saveReplacementPicking = 'api:WarehouseDocuments.SaveReplacementPicking';
const issueReplacement = 'api:WarehouseDocuments.IssueReplacement';

final warehouseReturnsApiProvider = Provider((ref) {
  ref.watch(currentUserProvider);
  return WarehouseReturnsApi(ref.watch(apiClientProvider));
});

final warehouseReturnsProvider = FutureProvider.autoDispose(
    (ref) => ref.watch(warehouseReturnsApiProvider).list());
final replacementPickingProvider = FutureProvider.autoDispose(
    (ref) => ref.watch(warehouseReturnsApiProvider).listPicking());

class ReturnCarton {
  ReturnCarton.fromJson(Map<String, dynamic> json)
      : qrCode = asStr(json['qrCode']),
        quantity = asInt(json['quantity']),
        inspectedQuantity = json['inspectedQuantity'] == null
            ? null
            : asInt(json['inspectedQuantity']),
        quarantineQuantity = asInt(json['quarantineQuantity']),
        disposition = asStrOrNull(json['disposition']),
        note = asStr(json['note']),
        location = asStr(json['location']),
        posted = asBool(json['posted']);

  final String qrCode, note, location;
  final String? disposition;
  final int quantity, quarantineQuantity;
  final int? inspectedQuantity;
  final bool posted;

  int get counted => switch (disposition) {
        'Accepted' ||
        'Quarantined' ||
        'Disposed' ||
        'Released' =>
          inspectedQuantity ?? quantity,
        _ => 0,
      };

  String get statusLabel => switch (disposition) {
        'Accepted' => 'Đạt, nhập tồn',
        'Quarantined' => 'Cách ly',
        'Missing' => 'Thiếu',
        'Disposed' => 'Đã tiêu hủy',
        'Released' => 'Đã nhập tồn sau cách ly',
        _ => 'Chưa kiểm',
      };
}

class WarehouseReturn {
  WarehouseReturn.fromJson(Map<String, dynamic> json)
      : id = asStr(json['id']),
        code = asStr(json['code']),
        warehouseId = asStr(json['warehouseId']),
        status = asStr(json['status']),
        sourceKind = asStr(json['sourceKind']),
        expectedQuantity = asInt(json['expectedQuantity']),
        receivedQuantity = asInt(json['receivedQuantity']),
        version = asInt(json['version']),
        retryAt = asDate(json['collectionRetryAt']),
        cartons = mapList(json['cartons'], ReturnCarton.fromJson);

  final String id, code, warehouseId, status, sourceKind;
  final int expectedQuantity, receivedQuantity, version;
  final DateTime? retryAt;
  final List<ReturnCarton> cartons;

  bool get isClaim => sourceKind == 'Claim';
  bool get editable => status == 'Open' || status == 'Collected';
  int get counted => status == 'Posted'
      ? receivedQuantity
      : cartons.fold(0, (total, carton) => total + carton.counted);
  String get statusLabel => status == 'Posted' ? 'Đã ghi sổ' : 'Chờ kiểm đếm';
}

class ReplacementPicking {
  ReplacementPicking.fromJson(Map<String, dynamic> json)
      : claimId = asStr(json['claimId']),
        orderCode = asStr(json['orderCode']),
        sku = asStr(json['sku']),
        warehouseId = asStr(json['warehouseId']),
        outstanding = asInt(json['outstandingQuantity']),
        version = asInt(json['version']),
        pickingVersion = asInt(json['pickingVersion']),
        pickedCartons = mapList(json['pickedCartons'], ReturnCarton.fromJson);

  final String claimId, orderCode, sku, warehouseId;
  final int outstanding, version, pickingVersion;
  final List<ReturnCarton> pickedCartons;
  int get pickedQuantity =>
      pickedCartons.fold(0, (total, carton) => total + carton.quantity);
  List<String> get codes =>
      pickedCartons.map((carton) => carton.qrCode).toList();

  ReplacementPicking withDraft(Map<String, dynamic> draft) =>
      ReplacementPicking.fromJson({
        'claimId': claimId,
        'orderCode': orderCode,
        'sku': sku,
        'warehouseId': warehouseId,
        'outstandingQuantity': outstanding,
        'version': version,
        ...draft,
      });
}

class WarehouseReturnsApi {
  WarehouseReturnsApi(this.client);
  final ApiClient client;
  static const _returns = '/warehouse-documents/returns';
  static const _picking = '/warehouse-documents/replacement-issues';

  Future<List<WarehouseReturn>> list() async =>
      mapList(await client.get(_returns), WarehouseReturn.fromJson);

  Future<WarehouseReturn> inspect(WarehouseReturn receipt,
          {required String qrCode,
          required String disposition,
          int? quantity,
          int? quarantineQuantity,
          String? note,
          String? location}) async =>
      WarehouseReturn.fromJson(
          asMap(await client.post('$_returns/${receipt.id}/inspect', body: {
        'expectedVersion': receipt.version,
        'qrCode': qrCode,
        'disposition': disposition,
        if (quantity != null) 'quantity': quantity,
        if (quarantineQuantity != null)
          'quarantineQuantity': quarantineQuantity,
        if (note != null) 'note': note,
        if (location != null) 'location': location,
      })));

  Future<WarehouseReturn> post(WarehouseReturn receipt,
          {String? reason, DateTime? retryAt}) async =>
      WarehouseReturn.fromJson(
          asMap(await client.post('$_returns/${receipt.id}/post', body: {
        'expectedVersion': receipt.version,
        if (reason != null) 'discrepancyReason': reason,
        if (retryAt != null) 'retryAt': retryAt.toUtc().toIso8601String(),
      })));

  Future<List<ReplacementPicking>> listPicking() async =>
      mapList(await client.get(_picking), ReplacementPicking.fromJson);

  Future<ReplacementPicking> savePicking(
      ReplacementPicking candidate, List<String> codes) async {
    final draft = await client.put('$_picking/${candidate.claimId}/picking',
        body: {'expectedVersion': candidate.pickingVersion, 'qrCodes': codes});
    return candidate.withDraft(asMap(draft));
  }

  Future<String> completePicking(ReplacementPicking candidate) async =>
      asStr(asMap(await client.post('$_picking/${candidate.claimId}', body: {
        'expectedVersion': candidate.version,
        'qrCodes': candidate.codes,
      }))['shipmentCode']);
}
