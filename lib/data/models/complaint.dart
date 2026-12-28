import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';

typedef ComplaintHandling = ({String code, String name});

class ComplaintReasonTree {
  ComplaintReasonTree.fromJson(Map<String, dynamic> json)
      : version = json['version'] as int,
        reasons = [
          for (final reason in asMapList(json['reasons'] as List))
            if (asBool(reason['isActive'])) ComplaintReason.fromJson(reason),
        ];

  final int version;
  final List<ComplaintReason> reasons;
}

class ComplaintReason {
  ComplaintReason.fromJson(Map<String, dynamic> json)
      : code = json['code'] as String,
        name = json['name'] as String,
        requestType = json['requestType'] as String,
        issueType = json['issueType'] as String,
        options = [
          for (final option in asMapList(json['options']))
            (code: option['code'] as String, name: option['name'] as String),
        ];

  final String code, name, requestType, issueType;
  final List<ComplaintHandling> options;
  bool get isShortage => issueType == 'Shortage';

  List<ComplaintHandling> optionsFor(String settlement) => [
        for (final option in options)
          if (option.code == 'Replacement' || option.code == settlement) option,
      ];
}

/// Complaint `KN-yyMMdd-nn` about a delivered order line.
class Complaint {
  const Complaint({
    this.origin = 'AfterReceipt',
    this.goodsCustody = '',
    this.id = '',
    this.reviewStatus = '',
    this.resolutionType,
    this.evidenceRequestReason = '',
    this.evidenceSuppliedAt = '',
    this.adjustmentAmount = 0,
    this.finalUnitPrice = 0,
    this.requestType = 'Complaint',
    this.reasonCode = '',
    this.reasonName = '',
    this.requestedHandling = '',
    this.requestedHandlingName = '',
    this.settlementMethod = 'DebtOffset',
    this.approvedSettlementMethod = '',
    this.requestedQuantity = 0,
    this.approvedQuantity,
    this.handledQuantity,
    this.physicalHandlingCompleted = false,
    this.financialAdjustmentApplied = false,
    this.debtOffsetAmount = 0,
    this.refundAmount = 0,
    this.refundId = '',
    this.refundStatus = '',
    this.warehouseReturnStatus = '',
    this.collectionRetryAt,
    this.returnRemainingQrCodes = const [],
    this.zeroCollectionWaived = false,
    this.warehouseReturnCode = '',
    this.replacementStatus = '',
    this.salesOrderId = '',
    this.documents = const [],
    required this.code,
    required this.orderCode,
    required this.sku,
    required this.name,
    required this.expectedQty,
    required this.actualQty,
    required this.issueType,
    required this.status,
    this.labelCode = '',
    this.shipmentCode = '',
    this.cartonCodes = const [],
    this.note = '',
    this.createdAt,
    this.response = '',
  });

  factory Complaint.fromJson(Map<String, dynamic> j) => Complaint(
        origin: asStr(j['origin'], 'AfterReceipt'),
        goodsCustody: asStr(j['goodsCustody']),
        id: asStr(j['id']),
        reviewStatus: asStr(j['reviewStatus']),
        resolutionType: asStrOrNull(j['resolutionType']),
        evidenceRequestReason: asStr(j['evidenceRequestReason']),
        evidenceSuppliedAt: asStr(j['evidenceSuppliedAt']),
        adjustmentAmount: asDouble(j['adjustmentAmount']),
        finalUnitPrice: asDouble(j['finalUnitPrice']),
        requestType: asStr(j['requestType']).isEmpty
            ? 'Complaint'
            : asStr(j['requestType']),
        reasonCode: asStr(j['reasonCode']),
        reasonName: asStr(j['reasonName']),
        requestedHandling: asStr(j['requestedHandling']),
        requestedHandlingName: asStr(j['requestedHandlingName']),
        settlementMethod: asStr(j['settlementMethod']),
        approvedSettlementMethod: asStr(j['approvedSettlementMethod']),
        requestedQuantity: asInt(j['requestedQuantity']),
        approvedQuantity:
            j['approvedQuantity'] == null ? null : asInt(j['approvedQuantity']),
        handledQuantity:
            j['handledQuantity'] == null ? null : asInt(j['handledQuantity']),
        physicalHandlingCompleted: j['physicalHandlingCompleted'] == true,
        financialAdjustmentApplied: j['financialAdjustmentApplied'] == true,
        debtOffsetAmount: asDouble(j['debtOffsetAmount']),
        refundAmount: asDouble(j['refundAmount']),
        refundId: asStr(j['refundId']),
        refundStatus: asStr(j['refundStatus']),
        warehouseReturnStatus: asStr(j['warehouseReturnStatus']),
        collectionRetryAt: asDate(j['collectionRetryAt']),
        returnRemainingQrCodes:
            (j['returnRemainingQrCodes'] as List? ?? const [])
                .map(asStr)
                .toList(),
        zeroCollectionWaived: j['zeroCollectionWaived'] == true,
        warehouseReturnCode: asStr(j['warehouseReturnCode']),
        replacementStatus: asStr(j['replacementStatus']),
        salesOrderId: asStr(j['salesOrderId']),
        documents: asMapList(j['documents']),
        code: asStr(j['code']),
        orderCode: asStr(j['orderCode']),
        sku: asStr(j['sku']),
        name: asStr(j['name'] ?? j['productName']),
        expectedQty: asInt(j['expectedQty'] ?? j['expectedQuantity']),
        actualQty: asInt(j['actualQty'] ?? j['actualQuantity']),
        issueType: asStr(j['issueType']),
        status: ComplaintStatus.fromCode(asStrOrNull(j['status'])),
        labelCode: asStr(j['labelCode']),
        shipmentCode: asStr(j['shipmentCode']),
        cartonCodes: asStrList(j['cartonCodes']),
        note: asStr(j['note']),
        createdAt: asDate(j['createdAt']),
        response: asStr(j['response']),
      );

  final String id;
  final String origin, goodsCustody;

  /// Raw backend status: Submitted | UnderReview | Approved | Rejected | Resolved.
  final String reviewStatus;

  /// Replacement or FinancialAdjustment once an admin approved the claim.
  final String? resolutionType;
  final String evidenceRequestReason;

  /// When the latest evidence request was answered; empty while still waiting.
  final String evidenceSuppliedAt;
  final double adjustmentAmount;
  final double finalUnitPrice;
  final String requestType,
      reasonCode,
      reasonName,
      requestedHandling,
      requestedHandlingName,
      settlementMethod,
      approvedSettlementMethod,
      refundId,
      refundStatus,
      warehouseReturnStatus,
      warehouseReturnCode,
      replacementStatus,
      salesOrderId;
  final DateTime? collectionRetryAt;
  final List<String> returnRemainingQrCodes;
  final bool zeroCollectionWaived;
  String get replacementProgress => switch (replacementStatus) {
        'Received' => 'Đã nhận hàng thay thế',
        'Cancelled' => 'Đã đóng hồ sơ, dừng đổi hàng',
        'Approved' when zeroCollectionWaived && handledQuantity == 0 =>
          'Đã duyệt miễn thu hồi và cho phép đổi',
        'Shipped' => 'Đang giao hàng thay thế',
        'Preparing' => 'Đã xuất hàng thay thế',
        'Approved' => 'Đã duyệt giao bù hoặc đổi hàng',
        _ => '',
      };
  String get refundProgress => switch (refundStatus) {
        'Refunded' => 'Đã hoàn tiền',
        'AwaitingVerification' => 'Chờ xác minh chuyển tiền',
        'EvidenceRejected' => 'Cần bổ sung bằng chứng chuyển tiền',
        _ => 'Chờ chi trả',
      };
  String get returnProgress => switch (warehouseReturnStatus) {
        'Posted' when zeroCollectionWaived && handledQuantity == 0 =>
          'Kho xác nhận thu hồi 0 thùng',
        'Posted' => 'Kho đã ghi sổ hàng về',
        'Collected' => 'Đã lấy hàng, chờ kho nhận',
        'Open' || 'AwaitingSupplement' => 'Chờ lấy hàng hoặc giao tại kho',
        _ => '',
      };
  final int requestedQuantity;
  final int? approvedQuantity, handledQuantity;
  final bool physicalHandlingCompleted, financialAdjustmentApplied;
  final double debtOffsetAmount, refundAmount;
  final List<Map<String, dynamic>> documents;
  String get typeText => requestType == 'Return'
      ? 'Trả hàng'
      : requestType == 'DamagedCollection'
          ? 'Thu hồi hàng hỏng'
          : 'Khiếu nại đơn hàng';
  String get requestedHandlingText => requestedHandlingName.isNotEmpty
      ? requestedHandlingName
      : _settlementLabel(
          requestedHandling.isEmpty ? settlementMethod : requestedHandling);
  String get approvedSettlementText => resolutionType == 'Replacement'
      ? 'Đổi hàng / giao bù'
      : _settlementLabel(approvedSettlementMethod);
  static String _settlementLabel(String method) => switch (method) {
        'CashRefund' => 'Hoàn tiền',
        'Replacement' => 'Đổi hàng / giao bù',
        'None' => 'Chỉ thu hồi, không bồi hoàn',
        'DebtOffset' => 'Cấn trừ công nợ',
        _ => 'Chưa có thông tin',
      };
  final String code;
  final String orderCode;
  final String sku;
  final String name;
  final int expectedQty;
  final int actualQty;
  final String issueType;
  final ComplaintStatus status;
  final String labelCode;
  final String shipmentCode;
  final List<String> cartonCodes;
  final String note;
  final DateTime? createdAt;
  final String response;

  int get shortfall => expectedQty - actualQty;

  /// Admin / operator asked for more evidence and none was sent since.
  bool get needsEvidence =>
      reviewStatus == 'UnderReview' && evidenceSuppliedAt.isEmpty;

  /// Evidence can be added while the claim has no final decision.
  bool get acceptsEvidence =>
      status == ComplaintStatus.open || reviewStatus == 'UnderReview';

  /// The retailer can withdraw a claim until it is approved or rejected.
  bool get canCancel =>
      reviewStatus == 'Submitted' || reviewStatus == 'UnderReview';

  bool get isRefund =>
      origin != 'POD' && resolutionType == 'FinancialAdjustment';

  /// No final outcome yet (not resolved, rejected or cancelled); the order's
  /// debt may still change, so the retailer cannot pay it yet.
  bool get isUnresolved =>
      reviewStatus != 'Resolved' &&
      status != ComplaintStatus.resolved &&
      status != ComplaintStatus.rejected &&
      status != ComplaintStatus.cancelled;

  String get statusText {
    if (needsEvidence) return 'Cần bổ sung bằng chứng';
    if (status == ComplaintStatus.rejected) return 'Bị từ chối';
    if (status == ComplaintStatus.cancelled) return 'Đã hủy';
    if (reviewStatus == 'Resolved' || status == ComplaintStatus.resolved) {
      return 'Đã xử lý xong';
    }
    if (status == ComplaintStatus.approved) {
      return physicalHandlingCompleted
          ? (origin == 'POD'
              ? 'Đã duyệt · chờ chốt xử lý'
              : 'Đã duyệt · chờ chốt tài chính')
          : 'Đã duyệt · chờ xử lý hàng';
    }
    return 'Đang chờ xem xét';
  }

  StatusTone get statusTone => needsEvidence ? StatusTone.warning : status.tone;
}

/// Request body of `POST /complaints`.
class NewComplaint {
  const NewComplaint({
    required this.orderCode,
    required this.sku,
    required this.labelCode,
    required this.actualQty,
    required this.issueType,
    required this.note,
    this.shipmentId,
    this.allocationId,
    this.requestType = 'Complaint',
    this.reasonCode,
    this.requestedHandling,
    this.reasonVersion,
    this.settlementMethod = 'DebtOffset',
    this.affectedQuantity,
    this.requiresCollection = false,
    this.cartonCodes = const [],
  });

  final String orderCode;
  final String sku;
  final String labelCode;
  final int actualQty;
  final String issueType;
  final String note;
  final String requestType, settlementMethod;
  final String? reasonCode, requestedHandling;
  final int? reasonVersion;
  final int? affectedQuantity;
  final bool requiresCollection;

  final String? shipmentId;
  final String? allocationId;
  final List<String> cartonCodes;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'orderCode': orderCode,
        'sku': sku,
        'labelCode': labelCode,
        'actualQty': actualQty,
        'issueType': issueType,
        'note': note,
        'requestType': requestType,
        if (reasonCode != null) 'reasonCode': reasonCode,
        if (requestedHandling != null) 'requestedHandling': requestedHandling,
        if (reasonVersion != null) 'reasonVersion': reasonVersion,
        'settlementMethod': settlementMethod,
        if (affectedQuantity != null) 'affectedQuantity': affectedQuantity,
        'requiresCollection': requiresCollection,
        if (shipmentId != null) 'shipmentId': shipmentId,
        if (allocationId != null) 'allocationId': allocationId,
        if (cartonCodes.isNotEmpty) 'cartonCodes': cartonCodes,
      };
}

class ComplaintTarget {
  const ComplaintTarget(
      {required this.shipmentId,
      required this.shipmentCode,
      required this.allocationId,
      required this.sku,
      required this.productName,
      required this.batchCode,
      required this.labelCode,
      required this.expectedQuantity,
      this.receivedQuantity,
      this.remainingClaimableQuantity,
      this.remainingReturnableQuantity,
      this.cartonCodes = const [],
      this.allowsManualQuantity = false,
      this.isRedelivery = false,
      this.claimDeadline});
  factory ComplaintTarget.fromJson(Map<String, dynamic> j) => ComplaintTarget(
      shipmentId: asStr(j['shipmentId']),
      shipmentCode: asStr(j['shipmentCode']),
      allocationId: asStr(j['allocationId']),
      sku: asStr(j['sku']),
      productName: asStr(j['productName']),
      batchCode: asStr(j['batchCode']),
      labelCode: asStr(j['labelCode']),
      cartonCodes: asStrList(j['cartonCodes']),
      allowsManualQuantity: asBool(j['allowsManualQuantity']),
      expectedQuantity: asInt(j['expectedQuantity']),
      receivedQuantity:
          j['receivedQuantity'] == null ? null : asInt(j['receivedQuantity']),
      remainingClaimableQuantity: j['remainingClaimableQuantity'] == null
          ? null
          : asInt(j['remainingClaimableQuantity']),
      remainingReturnableQuantity: j['remainingReturnableQuantity'] == null
          ? null
          : asInt(j['remainingReturnableQuantity']),
      isRedelivery: j['isRedelivery'] == true,
      claimDeadline: asDate(j['claimDeadline']));
  final String shipmentId,
      shipmentCode,
      allocationId,
      sku,
      productName,
      batchCode,
      labelCode;
  final List<String> cartonCodes;
  final bool allowsManualQuantity;
  final int expectedQuantity;
  final bool isRedelivery;
  final int? receivedQuantity,
      remainingClaimableQuantity,
      remainingReturnableQuantity;

  /// Last moment a request can be sent for this delivered part.
  final DateTime? claimDeadline;
}

/// One evidence image of a claim; [url] is a short-lived read URL.
class ComplaintEvidence {
  const ComplaintEvidence(
      {required this.id,
      required this.fileName,
      required this.url,
      this.uploadedAt});

  factory ComplaintEvidence.fromJson(Map<String, dynamic> j) =>
      ComplaintEvidence(
          id: asStr(j['id']),
          fileName: asStr(j['fileName']),
          url: asStr(j['url']),
          uploadedAt: asDate(j['uploadedAt']));

  final String id, fileName, url;
  final DateTime? uploadedAt;
}
