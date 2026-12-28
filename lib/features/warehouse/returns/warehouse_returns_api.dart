import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';

const listWarehouseReturns = 'api:WarehouseDocuments.ListReturns';
const inspectWarehouseReturn = 'api:WarehouseDocuments.InspectReturn';
const postWarehouseReturn = 'api:WarehouseDocuments.PostReturn';
const openReturnSupplement = 'api:WarehouseDocuments.OpenReturnSupplement';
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

/// A later collection of cartons missing from the original return receipt.
class ReturnSupplement {
  ReturnSupplement.fromJson(Map<String, dynamic> json)
      : receiptId = asStr(json['receiptId']),
        code = asStr(json['code']),
        number = asInt(json['number']),
        posted = asStr(json['status']) == 'Posted',
        receivedQuantity = asInt(json['receivedQuantity']),
        discrepancyReason = asStr(json['discrepancyReason']),
        postedAt = asDate(json['postedAt']);

  final String receiptId, code, discrepancyReason;
  final int number, receivedQuantity;
  final bool posted;
  final DateTime? postedAt;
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
        discrepancyReason = asStr(json['discrepancyReason']),
        closureReason = asStr(asMap(json['closure'])['reason']),
        firstPostedAt = asDate(json['firstPostedAt']),
        originalId = asStr(asMap(json['original'])['receiptId']),
        originalCode = asStr(asMap(json['original'])['code']),
        supplementNumber = asInt(asMap(json['original'])['number']),
        supplements = mapList(json['supplements'], ReturnSupplement.fromJson),
        cartons = mapList(json['cartons'], ReturnCarton.fromJson);

  final String id, code, warehouseId, status, sourceKind, discrepancyReason;

  /// Why an administrator ended a short collection; empty while it is open.
  final String closureReason;

  /// The receipt this one adds to; empty unless this is a supplement.
  final String originalId, originalCode;
  final int supplementNumber;
  final List<ReturnSupplement> supplements;
  final int expectedQuantity, receivedQuantity, version;
  final DateTime? retryAt, firstPostedAt;
  final List<ReturnCarton> cartons;

  bool get isSupplement => sourceKind == 'ClaimSupplement';
  bool get isClaim => sourceKind == 'Claim' || isSupplement;
  bool get awaiting => status == 'AwaitingSupplement';

  /// Cartons nobody has brought back yet, after every supplement.
  int get remaining =>
      expectedQuantity - (recorded ? receivedQuantity : counted);

  /// Cartons missing on this receipt only.
  int get missing => expectedQuantity - counted;
  bool get editable => status == 'Open' || status == 'Collected';
  bool get recorded => status == 'Posted' || awaiting;

  /// Cartons received on this receipt only; the server total of an original
  /// also includes its supplements.
  int get counted => recorded
      ? receivedQuantity -
          supplements.fold(0, (total, row) => total + row.receivedQuantity)
      : cartons.fold(0, (total, carton) => total + carton.counted);
  String get statusLabel => switch (status) {
        'Posted' when closureReason.isNotEmpty =>
          'Đã chốt, thiếu $remaining thùng',
        'Posted' => 'Đã ghi sổ',
        'AwaitingSupplement' => 'Chờ nhận bổ sung $remaining thùng',
        _ => 'Chờ kiểm đếm',
      };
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
          {String? reason}) async =>
      WarehouseReturn.fromJson(
          asMap(await client.post('$_returns/${receipt.id}/post', body: {
        'expectedVersion': receipt.version,
        if (reason != null) 'discrepancyReason': reason,
      })));

  /// Opens the next supplement, or returns the one still being counted.
  Future<WarehouseReturn> openSupplement(WarehouseReturn receipt) async =>
      WarehouseReturn.fromJson(asMap(await client.post(
          '$_returns/${receipt.id}/supplements',
          body: {'expectedVersion': receipt.version})));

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
