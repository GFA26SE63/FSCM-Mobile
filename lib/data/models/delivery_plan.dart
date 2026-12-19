import 'delivery_billing.dart';
import 'json_utils.dart';

class DeliveryPlanInfo {
  const DeliveryPlanInfo(
      {required this.status,
      required this.version,
      required this.orderedQuantity,
      required this.receivedQuantity,
      required this.remainingQuantity,
      required this.waves,
      this.billing,
      this.cutoffAt,
      this.plannedAt,
      this.impactReason = '',
      this.requiresReconfirmation = false,
      this.termsAcknowledgement = '',
      this.terms = const {},
      this.demandLines = const [],
      this.cancelledQuantity = 0,
      this.proposedCancelledQuantity = 0,
      this.customerConfirmationValid = false,
      this.holdStatus = '',
      this.withdrawAllowed});

  factory DeliveryPlanInfo.fromJson(Map<String, dynamic> json) =>
      DeliveryPlanInfo(
          billing: DeliveryBilling.tryParse(json['billing']),
          termsAcknowledgement: asStr(json['termsAcknowledgement']),
          terms: asMap(json['terms']),
          demandLines: asMapList(json['demandLines']),
          cancelledQuantity: asInt(json['cancelledQuantity']),
          proposedCancelledQuantity: asInt(json['proposedCancelledQuantity']),
          customerConfirmationValid: json['customerConfirmationValid'] == true,
          holdStatus: asStr(json['holdStatus']),
          withdrawAllowed: json['canWithdraw'] as bool?,
          cutoffAt: asDate(json['cutoffAt']),
          plannedAt: asDate(json['plannedAt']),
          impactReason: asStr(json['impactReason']),
          requiresReconfirmation: json['requiresReconfirmation'] == true,
          status: asStr(json['status']),
          version: asInt(json['version']),
          orderedQuantity: asInt(json['orderedQuantity']),
          receivedQuantity: asInt(json['receivedQuantity']),
          remainingQuantity: asInt(json['remainingQuantity']),
          waves: mapList(json['waves'], DeliveryWaveInfo.fromJson));

  final DeliveryBilling? billing;
  bool get canConfirm =>
      status == 'Approved' &&
      (billing == null || billing!.quoteStatus == 'Issued');
  bool get requiresAcknowledgement =>
      billing != null || termsAcknowledgement.isNotEmpty;
  final String termsAcknowledgement;
  final Map<String, dynamic> terms;
  final List<Map<String, dynamic>> demandLines;
  final int cancelledQuantity;
  final int proposedCancelledQuantity;
  final bool customerConfirmationValid;
  final String holdStatus;
  final DateTime? cutoffAt;
  final DateTime? plannedAt;
  final String impactReason;
  final bool requiresReconfirmation;
  final bool? withdrawAllowed;
  bool get canWithdraw =>
      withdrawAllowed ??
      (!['Completed', 'Withdrawn', 'Cancelled', 'Rejected'].contains(status) &&
          waves.every((wave) =>
              wave.executionOrderId.isEmpty ||
              ['Withdrawn', 'Cancelled', 'QuoteRejected', 'QuoteExpired']
                  .contains(wave.executionStatus)));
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
      required this.lines,
      this.booking = const {},
      this.executionOrderId = '',
      this.prepareAllowed});

  factory DeliveryWaveInfo.fromJson(Map<String, dynamic> json) =>
      DeliveryWaveInfo(
          booking: asMap(json['booking']),
          executionOrderId: asStr(json['executionOrderId']),
          prepareAllowed: json['canPrepare'] as bool?,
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

  final Map<String, dynamic> booking;
  final String executionOrderId;
  final bool? prepareAllowed;
  bool get canPrepare =>
      prepareAllowed ??
      (lines.isNotEmpty &&
          lines.every((line) => line['sourceKind'] == 'Inventory'));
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
