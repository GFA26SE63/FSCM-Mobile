import 'json_utils.dart';

const stocktakeStatusLabels = {
  'Draft': 'Nháp',
  'Submitted': 'Chờ duyệt',
  'Approved': 'Đã duyệt',
  'Rejected': 'Từ chối',
  'Cancelled': 'Đã hủy',
};

class StocktakeWarehouse {
  StocktakeWarehouse.fromJson(Map<String, dynamic> json)
      : id = asStr(json['id']),
        code = asStr(json['code']),
        name = asStr(json['name']);
  final String id, code, name;
}

class StocktakeCandidate {
  StocktakeCandidate.fromJson(Map<String, dynamic> json)
      : batchId = asStr(json['batchId']),
        batchCode = asStr(json['batchCode']),
        sku = asStr(json['sku']),
        productName = asStr(json['productName']),
        expirationDate = asStr(json['expirationDate']),
        physicalQuantity = asDouble(json['physicalQuantity']),
        reservedQuantity = asDouble(json['reservedQuantity']),
        lockedQuantity = asDouble(json['lockedQuantity']),
        qrTracked = asBool(json['qrTracked']);
  final String batchId, batchCode, sku, productName, expirationDate;
  final double physicalQuantity, reservedQuantity, lockedQuantity;
  final bool qrTracked;
}

class Stocktake {
  Stocktake.fromJson(Map<String, dynamic> json)
      : id = asStr(json['id']),
        code = asStr(json['code']),
        warehouseId = asStr(json['warehouseId']),
        warehouseName = asStr(json['warehouseName']),
        status = asStr(json['status']),
        version = asInt(json['version']),
        createdByName = asStr(json['createdByName']),
        createdAt = asStr(json['createdAt']),
        snapshotAt = asStr(json['snapshotAt']),
        submittedAt = asStr(json['submittedAt']),
        reviewedAt = asStr(json['reviewedAt']),
        reviewedByName = asStr(json['reviewedByName']),
        note = asStr(json['note']),
        reviewNote = asStr(json['reviewNote']),
        lineCount = asInt(json['lineCount']),
        differenceCount = asInt(json['differenceCount']),
        lines = mapList(json['lines'], StocktakeLine.fromJson);
  final String id,
      code,
      warehouseId,
      warehouseName,
      status,
      createdByName,
      createdAt,
      snapshotAt,
      submittedAt,
      reviewedAt,
      reviewedByName,
      note,
      reviewNote;
  final int version, lineCount, differenceCount;
  final List<StocktakeLine> lines;
  bool get stale => lines.any((line) => line.stale);
  bool get live => const ['Draft', 'Submitted', 'Rejected'].contains(status);
  String get statusLabel => stocktakeStatusLabels[status] ?? status;
}

class StocktakeLine {
  StocktakeLine.fromJson(Map<String, dynamic> json)
      : id = asStr(json['id']),
        batchId = asStr(json['batchId']),
        batchCode = asStr(json['batchCode']),
        sku = asStr(json['sku']),
        productName = asStr(json['productName']),
        expirationDate = asStr(json['expirationDate']),
        systemQuantity = asDouble(json['systemQuantity']),
        reservedQuantity = asDouble(json['reservedQuantity']),
        lockedQuantity = asDouble(json['lockedQuantity']),
        actualQuantity = json['actualQuantity'] == null
            ? null
            : asDouble(json['actualQuantity']),
        reason = asStr(json['reason']),
        qrTracked = asBool(json['qrTracked']),
        stale = asBool(json['stale']),
        labels = mapList(json['labels'], StocktakeLabel.fromJson);
  final String id, batchId, batchCode, sku, productName, expirationDate, reason;
  final double systemQuantity, reservedQuantity, lockedQuantity;
  final double? actualQuantity;
  final bool qrTracked, stale;
  final List<StocktakeLabel> labels;
}

class StocktakeLabel {
  StocktakeLabel.fromJson(Map<String, dynamic> json)
      : id = asStr(json['id']),
        qrCode = asStr(json['qrCode']),
        quantity = asDouble(json['quantity']),
        status = asStr(json['status']),
        counted = asBool(json['counted']),
        recoverable = asBool(json['recoverable']);
  final String id, qrCode, status;
  final double quantity;
  final bool counted, recoverable;
}

class StocktakePage {
  StocktakePage.fromJson(Map<String, dynamic> json)
      : items = mapList(json['items'], Stocktake.fromJson),
        totalCount = asInt(json['totalCount']),
        page = asInt(json['page'], 1),
        pageSize = asInt(json['pageSize'], 20);
  final List<Stocktake> items;
  final int totalCount, page, pageSize;
  bool get hasMore => page * pageSize < totalCount;
}
