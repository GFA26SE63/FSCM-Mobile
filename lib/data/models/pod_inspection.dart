import 'dart:typed_data';
import 'package:fscm_mobile/data/models/json_utils.dart';

class ReceiptCarton {
  ReceiptCarton.fromJson(Map<String, dynamic> j)
      : code = asStr(j['qrCode']),
        lineId = asStr(j['orderLineId']),
        batchId = asStr(j['batchId']),
        sku = asStr(j['sku']),
        quantity = asInt(j['quantity']);
  final String code, lineId, batchId, sku;
  final int quantity;
  String get key => '$lineId:$batchId';
}

class ReceiptOptions {
  ReceiptOptions.fromJson(Map<String, dynamic> j)
      : usesInvoice = asBool(j['usesReceiptInvoice']),
        cartons = asMapList(j['cartons']).map(ReceiptCarton.fromJson).toList();
  final bool usesInvoice;
  final List<ReceiptCarton> cartons;
}

class PodPhoto {
  const PodPhoto(this.name, this.type, this.bytes);
  final String name, type;
  final Uint8List bytes;
}

/// Frozen request + local evidence. Saving never writes a receipt to the server.
class PodDraft {
  const PodDraft(
      {required this.operationKey,
      required this.body,
      required this.photos,
      this.sent = false});
  final String operationKey;
  final Map<String, dynamic> body;
  final List<PodPhoto> photos;
  final bool sent;
  PodDraft sending(bool value) => PodDraft(
      operationKey: operationKey, body: body, photos: photos, sent: value);
  List<String> get codes => (body['qrCodes'] as List).cast<String>();
  List<String> get damagedCodes =>
      (asMap(body['inspection'])['damagedQrCodes'] as List).cast<String>();
  String get reason => asStr(asMap(body['inspection'])['reason']);
  String? get custody => asStrOrNull(asMap(body['inspection'])['goodsCustody']);
  int get received => asMapList(body['lines'])
      .fold(0, (sum, l) => sum + asInt(l['receivedQuantity']));
  int get damaged => damagedCodes.length;
  int get accepted => received - damaged;
}
