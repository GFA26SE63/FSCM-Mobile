import 'json_utils.dart';

class DeliveryPlanInfo {
  const DeliveryPlanInfo(
      {required this.status,
      required this.version,
      required this.orderedQuantity,
      required this.receivedQuantity,
      required this.remainingQuantity,
      required this.waves});

  factory DeliveryPlanInfo.fromJson(Map<String, dynamic> json) =>
      DeliveryPlanInfo(
          status: asStr(json['status']),
          version: asInt(json['version']),
          orderedQuantity: asInt(json['orderedQuantity']),
          receivedQuantity: asInt(json['receivedQuantity']),
          remainingQuantity: asInt(json['remainingQuantity']),
          waves: mapList(json['waves'], DeliveryWaveInfo.fromJson));

  final String status;
  final int version;
  final int orderedQuantity;
  final int receivedQuantity;
  final int remainingQuantity;
  final List<DeliveryWaveInfo> waves;
}

class DeliveryWaveInfo {
  const DeliveryWaveInfo(
      {required this.id,
      required this.sequence,
      required this.warehouseCode,
      required this.deliveryDate,
      required this.executionStatus,
      required this.documentCode,
      required this.officialAmount,
      required this.paymentStatus,
      required this.lines});

  factory DeliveryWaveInfo.fromJson(Map<String, dynamic> json) =>
      DeliveryWaveInfo(
          id: asStr(json['id']),
          sequence: asInt(json['sequence']),
          warehouseCode: asStr(json['warehouseCode']),
          deliveryDate: asDate(json['deliveryDate']),
          executionStatus: asStr(json['executionStatus']),
          documentCode: asStr(json['documentCode']),
          officialAmount: json['officialAmount'] == null
              ? null
              : asInt(json['officialAmount']),
          paymentStatus: asStr(json['paymentStatus']),
          lines: asMapList(json['lines']));

  final String id;
  final int sequence;
  final String warehouseCode;
  final DateTime? deliveryDate;
  final String executionStatus;
  final String documentCode;
  final int? officialAmount;
  final String paymentStatus;
  final List<Map<String, dynamic>> lines;
}
