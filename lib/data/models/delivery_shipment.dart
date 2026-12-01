import 'package:fscm_mobile/core/utils/status_labels.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';

class DeliveryShipmentLine {
  const DeliveryShipmentLine({
    required this.orderLineId,
    required this.batchId,
    required this.sku,
    required this.batchCode,
    required this.quantity,
  });

  factory DeliveryShipmentLine.fromJson(Map<String, dynamic> json) =>
      DeliveryShipmentLine(
        orderLineId: asStr(json['orderLineId']),
        batchId: asStr(json['batchId']),
        sku: asStr(json['sku']),
        batchCode: asStr(json['batchCode']),
        quantity: asDouble(json['quantity']),
      );

  final String orderLineId;
  final String batchId;
  final String sku;
  final String batchCode;
  final double quantity;
}

class DeliveryShipment {
  const DeliveryShipment({
    required this.id,
    required this.code,
    required this.warehouseCode,
    required this.warehouseName,
    required this.status,
    required this.totalQuantity,
    required this.receivedQuantity,
    required this.version,
    required this.lines,
    this.driverName = '',
    this.driverPhone = '',
    this.plateNumber = '',
    this.dispatchedAt,
    this.receivedAt,
    this.exceptionReason = '',
    this.onVehicleQuantity,
    this.missingQuantity,
    this.scheduledRetryAt,
    this.retryQuantity,
    this.returnStatus = '',
    this.returnSourceKind = '',
    this.lossDocumentStatus = '',
    this.retryOfShipmentId = '',
    this.hasReceipt = true,
    this.returnedQuantity = 0,
    this.replacementCaseId = '',
    this.backorderPart = 0,
    this.demoQrCodes = const <String>[],
  });

  factory DeliveryShipment.fromJson(Map<String, dynamic> json) =>
      DeliveryShipment(
        id: asStr(json['id']),
        code: asStr(json['shipmentCode']),
        warehouseCode: asStr(json['warehouseCode']),
        warehouseName: asStr(json['warehouseName']),
        status: asStr(json['status']),
        driverName: asStr(json['driverName']),
        driverPhone: asStr(json['driverPhone']),
        plateNumber: asStr(json['plateNumber']),
        dispatchedAt: asDate(json['dispatchedAt']),
        receivedAt: asDate(json['receivedAt']),
        exceptionReason: asStr(json['exceptionReason']),
        onVehicleQuantity: json['deliveryOutcome'] == null
            ? null
            : asDouble(asMap(json['deliveryOutcome'])['onVehicleQuantity']),
        missingQuantity: json['deliveryOutcome'] == null
            ? null
            : asDouble(asMap(json['deliveryOutcome'])['missingQuantity']),
        scheduledRetryAt:
            asDate(asMap(json['deliveryOutcome'])['scheduledRetryAt']),
        retryQuantity: json['retryQuantity'] == null
            ? null
            : asDouble(json['retryQuantity']),
        returnStatus: asStr(asMap(json['warehouseReturn'])['status']),
        returnSourceKind: asStr(asMap(json['warehouseReturn'])['sourceKind']),
        lossDocumentStatus: asStr(asMap(json['lossDocument'])['status']),
        retryOfShipmentId: asStr(json['retryOfShipmentId']),
        hasReceipt: json['receipt'] != null,
        returnedQuantity:
            asDouble(asMap(json['warehouseReturn'])['receivedQuantity']),
        replacementCaseId: asStr(json['replacementCaseId']),
        backorderPart: asInt(json['backorderPart']),
        totalQuantity: asDouble(json['totalQuantity']),
        receivedQuantity: asDouble(json['receivedQuantity']),
        version: asInt(json['version']),
        lines: asMapList(json['lines'])
            .map(DeliveryShipmentLine.fromJson)
            .toList(growable: false),
        demoQrCodes: (json['demoQrCodes'] as List? ?? const <Object?>[])
            .map(asStr)
            .toList(growable: false),
      );

  final String id;
  final String code;
  final String warehouseCode;
  final String warehouseName;
  final String status;
  final String driverName;
  final String driverPhone;
  final String plateNumber;
  final DateTime? dispatchedAt;
  final DateTime? receivedAt;
  final String exceptionReason;
  final double? onVehicleQuantity;
  final double? missingQuantity;
  final DateTime? scheduledRetryAt;
  final double? retryQuantity;
  final String returnStatus, returnSourceKind, retryOfShipmentId;
  final String lossDocumentStatus;

  String get effectiveLossStatus {
    if (lossDocumentStatus.isNotEmpty) return lossDocumentStatus;
    return returnSourceKind == 'DeliveryLoss' ? returnStatus : '';
  }

  final bool hasReceipt;
  final double returnedQuantity;
  final String replacementCaseId;
  final int backorderPart;
  String get displayCode {
    if (retryOfShipmentId.isNotEmpty) return 'Giao lại từ kho · $code';
    if (replacementCaseId.isNotEmpty) return 'Giao bù / đổi · $code';
    if (backorderPart > 0) return 'Giao bù · $code';
    return code;
  }

  double get quantityToReceive => retryQuantity ?? totalQuantity;

  /// Expected carton QR codes, sent only while the admin demo fast-scan switch is on.
  final List<String> demoQrCodes;

  String get statusLabel => switch (status) {
        'WaitingToPick' => 'Chờ soạn hàng',
        'Ready' => 'Đã soạn xong',
        'Issued' => 'Đã xuất kho',
        'Delivering' => 'Đang giao',
        'Received' => 'Đã nhận hàng',
        'Exception' => 'Có sự cố giao hàng',
        'ClosedUndelivered' => 'Đã chốt phần ngừng giao',
        _ => unknownStatusLabel,
      };
  final double totalQuantity;
  final double receivedQuantity;
  final int version;
  final List<DeliveryShipmentLine> lines;

  bool get canReceive => status == 'Delivering';
}
