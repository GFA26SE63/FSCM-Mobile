import 'package:fscm_mobile/data/models/delivery_billing.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/data/models/price_quote.dart';
import 'package:fscm_mobile/data/models/timeline_entry.dart';

/// Batch allocation of an order line (result of the FEFO allocation engine).
///
/// F98: when the server sends a price snapshot (`allocationFragments`) the
/// per-batch prices below are copied as-is. They are never recomputed on the
/// device; `hasPriceSnapshot` tells the UI whether they can be shown.
class BatchAllocation {
  const BatchAllocation({
    required this.batchCode,
    required this.qty,
    this.expiry,
    this.warehouseName = '',
    this.labelCode = '',
    this.hasPriceSnapshot = false,
    this.listUnitPrice = 0,
    this.promotionDiscountPerUnit = 0,
    this.baseUnitPrice = 0,
    this.remainingShelfLifePercent = 0,
    this.shelfLifeDiscountPerUnit = 0,
    this.finalUnitPrice = 0,
    this.netAmount = 0,
    this.discountReason = '',
    this.estimatedArrivalAt,
  });

  factory BatchAllocation.fromJson(Map<String, dynamic> j) {
    final snapshot = j['finalUnitPrice'] != null && j['netAmount'] != null;
    return BatchAllocation(
      batchCode: asStr(j['batchCode']),
      qty: asInt(j['qty'] ?? j['quantity'] ?? j['allocatedQuantity']),
      expiry: asDate(j['expiry'] ?? j['batchExpirationDate']),
      warehouseName: asStr(j['warehouseName'] ?? j['warehouseCode']),
      labelCode: asStr(j['labelCode']),
      hasPriceSnapshot: snapshot,
      listUnitPrice: asDouble(j['listUnitPrice']),
      promotionDiscountPerUnit: asDouble(j['ordinaryPromotionDiscountPerUnit']),
      baseUnitPrice: asDouble(j['baseUnitPrice']),
      remainingShelfLifePercent: asDouble(j['remainingShelfLifePercent']),
      shelfLifeDiscountPerUnit: asDouble(j['shelfLifeDiscountPerUnit']),
      finalUnitPrice: asDouble(j['finalUnitPrice']),
      netAmount: asDouble(j['netAmount']),
      discountReason: asStr(j['discountReason']),
      estimatedArrivalAt: asDate(j['estimatedArrivalAt']),
    );
  }

  final String batchCode;
  final int qty;
  final DateTime? expiry;
  final String warehouseName;
  final String labelCode;
  final bool hasPriceSnapshot;
  final double listUnitPrice;
  final double promotionDiscountPerUnit;

  /// Unit price after the quantity promotion (before the shelf-life discount).
  final double baseUnitPrice;

  /// Remaining shelf life of this batch at the estimated arrival, in percent.
  final double remainingShelfLifePercent;
  final double shelfLifeDiscountPerUnit;
  final double finalUnitPrice;
  final double netAmount;
  final String discountReason;
  final DateTime? estimatedArrivalAt;

  /// Shelf-life discount as a percentage of the post-promotion price.
  double get shelfLifeDiscountPercent =>
      baseUnitPrice <= 0 ? 0 : shelfLifeDiscountPerUnit / baseUnitPrice * 100;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'batchCode': batchCode,
        'qty': qty,
        'expiry': isoOrNull(expiry),
        'warehouseName': warehouseName,
        'labelCode': labelCode,
        if (hasPriceSnapshot) ...<String, dynamic>{
          'listUnitPrice': listUnitPrice,
          'ordinaryPromotionDiscountPerUnit': promotionDiscountPerUnit,
          'baseUnitPrice': baseUnitPrice,
          'remainingShelfLifePercent': remainingShelfLifePercent,
          'shelfLifeDiscountPerUnit': shelfLifeDiscountPerUnit,
          'finalUnitPrice': finalUnitPrice,
          'netAmount': netAmount,
          'discountReason': discountReason,
          'estimatedArrivalAt': isoOrNull(estimatedArrivalAt),
        },
      };
}

class OrderLine {
  const OrderLine({
    required this.sku,
    required this.name,
    required this.qty,
    required this.unitPrice,
    this.grossAmount,
    this.discount = 0,
    this.discountPct = 0,
    this.promoId = '',
    this.promoName = '',
    this.promoPct,
    this.campaignDiscount,
    this.shelfLifeDiscount = 0,
    this.shelfLifeSource = '',
    this.batches = const <BatchAllocation>[],
  });

  factory OrderLine.fromJson(Map<String, dynamic> j) {
    final fragments = asMapList(j['allocationFragments']);
    final ordinaryPromotion = asMap(j['ordinaryPromotion']);
    final discount = asInt(j['discount'] ?? j['discountAmount']);
    final hasShelfLife = j['discountSourceType'] == 'ShelfLife';
    final hasBreakdown = hasShelfLife ||
        j['campaignDiscount'] != null ||
        ordinaryPromotion.containsKey('discountAmount');
    final campaignDiscount = hasBreakdown
        ? asInt(j['campaignDiscount'] ?? ordinaryPromotion['discountAmount'])
            .clamp(0, discount)
            .toInt()
        : null;
    var promotionName =
        asStr(j['promoName'] ?? ordinaryPromotion['name'], 'Khuyến mãi');
    if (j['promoName'] == null &&
        asStr(ordinaryPromotion['name']).isEmpty &&
        hasShelfLife) {
      promotionName = (campaignDiscount ?? 0) > 0
          ? 'Khuyến mãi và giảm giá HSD'
          : 'Giảm giá theo HSD';
    }
    return OrderLine(
      sku: asStr(j['sku']),
      name: asStr(j['name'] ?? j['productName']),
      qty: asInt(j['qty'] ?? j['quantity'] ?? j['orderedQuantity']),
      unitPrice: asDouble(j['unitPrice']),
      grossAmount: j['grossAmount'] == null ? null : asInt(j['grossAmount']),
      discount: discount,
      discountPct: asDouble(j['discountPct'] ?? j['discountPercent']),
      promoId: asStr(j['promoId'] ??
          ordinaryPromotion['promotionId'] ??
          ordinaryPromotion['code'] ??
          j['discountSourceCode']),
      promoName: promotionName,
      promoPct: j['promoPct'] != null
          ? asDouble(j['promoPct'])
          : ordinaryPromotion['discountPercent'] == null
              ? null
              : asDouble(ordinaryPromotion['discountPercent']),
      campaignDiscount: campaignDiscount,
      shelfLifeDiscount: hasShelfLife
          ? discount - (campaignDiscount ?? 0)
          : asInt(j['shelfLifeDiscount']),
      shelfLifeSource: asStr(j['shelfLifeSource'] ??
          (hasShelfLife ? j['discountSourceCode'] : null)),
      batches: mapList(
          j['batches'] ?? (fragments.isNotEmpty ? fragments : j['allocations']),
          BatchAllocation.fromJson),
    );
  }

  final String sku;
  final String name;
  final int qty;
  final num unitPrice;
  final int? grossAmount;
  final int discount;
  final double discountPct;
  final String promoId;
  final String promoName;

  /// Rate of the promotion itself (`ordinaryPromotion.discountPercent`).
  /// Unlike [discountPct] (whole-line discount incl. HSD), null when unknown.
  final double? promoPct;

  /// Null preserves legacy/offline lines whose discount has no component breakdown.
  final int? campaignDiscount;
  final int shelfLifeDiscount;
  final String shelfLifeSource;
  final List<BatchAllocation> batches;

  int get base => grossAmount ?? (qty * unitPrice).round();
  int get net => base - discount;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'sku': sku,
        'name': name,
        'qty': qty,
        'unitPrice': unitPrice,
        'grossAmount': base,
        'discount': discount,
        'discountPct': discountPct,
        'promoId': promoId,
        'promoName': promoName,
        if (promoPct != null) 'promoPct': promoPct,
        'campaignDiscount': campaignDiscount,
        'shelfLifeDiscount': shelfLifeDiscount,
        'shelfLifeSource': shelfLifeSource,
        'batches': batches.map((b) => b.toJson()).toList(),
      };
}

/// Order as shown to Sales and Retailer. Offline orders that are still in
/// the local queue are mapped to this model too (see `OrderRepository`).
class Order {
  const Order({
    this.id = '',
    this.isDemandOrder = false,
    this.parentSalesOrderId = '',
    this.deliveryWaveId,
    this.awaitingStaffReview = false,
    this.fulfillmentStatus,
    this.paymentStatus,
    this.retailerId = '',
    this.allocationState = '',
    this.allocationResult,
    this.finalPricePendingAllocation = false,
    this.lineCount = 0,
    this.totalCartons = 0,
    required this.code,
    required this.retailerCode,
    required this.retailerName,
    required this.status,
    required this.createdAt,
    this.serverReceivedAt,
    required this.lines,
    required this.total,
    required this.discount,
    this.createdByName = '',
    this.createdByUserId = '',
    this.payment = PaymentMethod.unselected,
    this.version = 0,
    this.creditTerm = 0,
    this.rejectReason = '',
    this.isOffline = false,
    this.offlineCode = '',
    this.syncStatus,
    this.syncedAt,
    this.syncMode = '',
    this.promoChanged = false,
    this.changeReason = '',
    this.localFinal,
    this.vehiclePlate = '',
    this.driverName = '',
    this.driverPhone = '',
    this.departedAt,
    this.paid = false,
    this.confirmedAmount = 0,
    this.paidAt,
    this.dueDate,
    this.pointsEarned = 0,
    this.pointsPending = false,
    this.labelCodes = const <String>[],
    this.timeline = const <TimelineEntry>[],
  });

  factory Order.fromJson(Map<String, dynamic> j) {
    final payment = asMap(j['payment']);
    final legacyMethod = j['payment'] is String ? j['payment'] : null;
    return Order(
      id: asStr(j['id']),
      isDemandOrder: asBool(j['isDemandOrder']),
      parentSalesOrderId: asStr(j['parentSalesOrderId']),
      deliveryWaveId: asStrOrNull(j['deliveryWaveId']),
      awaitingStaffReview: asBool(j['awaitingStaffReview']),
      fulfillmentStatus: asStrOrNull(j['fulfillmentStatus']),
      paymentStatus: asStrOrNull(j['paymentStatus']),
      retailerId: asStr(j['retailerId']),
      allocationState: asStr(j['allocationState']),
      allocationResult: asStrOrNull(j['allocationResult']),
      finalPricePendingAllocation: asBool(j['finalPricePendingAllocation']),
      lineCount: asInt(j['lineCount']),
      totalCartons: asInt(j['totalCartons']),
      code: asStr(j['code'] ?? j['orderCode']),
      retailerCode: asStr(j['retailerCode']),
      retailerName: asStr(j['retailerName']),
      status: OrderStatus.fromCode(asStrOrNull(j['status'])),
      createdAt: asDate(j['createdAt']) ?? DateTime.now(),
      serverReceivedAt: asDate(j['serverReceivedAt']),
      lines: mapList(j['lines'], OrderLine.fromJson),
      total: asInt(j['total'] ?? j['subtotalAmount'] ?? j['finalAmount']),
      discount: asInt(j['discount'] ?? j['discountAmount']),
      createdByName: asStr(j['createdByName']),
      createdByUserId: asStr(j['createdByUserId']),
      payment: PaymentMethod.fromCode(
          asStrOrNull(payment['method'] ?? j['paymentMethod'] ?? legacyMethod)),
      creditTerm: asInt(j['creditTerm'] ?? j['creditTermDays']),
      rejectReason: asStr(j['rejectReason'] ?? j['rejectionReason']),
      version: asInt(j['version']),
      isOffline: asBool(j['isOffline']) || asStr(j['source']) == 'Offline',
      offlineCode: asStr(j['offlineCode']),
      syncStatus: j['syncStatus'] == null
          ? null
          : SyncStatus.fromCode(asStrOrNull(j['syncStatus'])),
      syncedAt: asDate(j['syncedAt']),
      syncMode: asStr(j['syncMode']),
      promoChanged: asBool(
        j['promoChanged'] ?? j['hasOfflineDifference'],
      ),
      changeReason: asStr(
        j['changeReason'],
        asBool(j['hasOfflineDifference'])
            ? 'Giá hệ thống khác với bản tạm tính khi lưu ngoại tuyến.'
            : '',
      ),
      localFinal: (j['localFinal'] ?? j['offlineEstimatedAmount']) == null
          ? null
          : asInt(j['localFinal'] ?? j['offlineEstimatedAmount']),
      vehiclePlate: asStr(j['vehiclePlate']),
      driverName: asStr(j['driverName']),
      driverPhone: asStr(j['driverPhone']),
      departedAt: asDate(j['departedAt']),
      paid: payment.containsKey('status')
          ? asStr(payment['status']).toLowerCase() == 'paid'
          : asBool(j['paid']),
      confirmedAmount:
          asInt(payment['confirmedAmount'] ?? j['confirmedAmount']),
      paidAt: asDate(payment['paidDate'] ?? payment['paidAt'] ?? j['paidAt']),
      dueDate: asDate(payment['dueDate'] ?? j['dueDate']),
      pointsEarned: asInt(j['pointsEarned']),
      pointsPending: asBool(j['pointsPending']),
      labelCodes: asStrList(j['labelCodes']),
      timeline: mapList(j['timeline'] ?? j['history'], TimelineEntry.fromJson),
    );
  }

  bool get canPayOnline =>
      payment == PaymentMethod.prepaid &&
      status == OrderStatus.paymentPending &&
      !paid;

  final String id;
  final bool isDemandOrder;
  final String parentSalesOrderId;
  final String? deliveryWaveId;
  final bool awaitingStaffReview;
  final String? fulfillmentStatus;
  final String? paymentStatus;
  bool get isDeliveryOrder => !isDemandOrder && parentSalesOrderId.isNotEmpty;
  String? get fulfillmentLabel => deliveryFulfillmentLabels[fulfillmentStatus];
  String? get billingPaymentLabel => deliveryPaymentLabels[paymentStatus];
  bool get isActive => !isDemandOrder || fulfillmentLabel == null
      ? status.isActive
      : !const {'Delivered', 'ShortClosed', 'Completed', 'Cancelled'}
          .contains(fulfillmentStatus);
  final String retailerId;
  final String allocationState;
  final String? allocationResult;
  final bool finalPricePendingAllocation;
  final int lineCount;
  final int totalCartons;
  final String code;
  final String retailerCode;
  final String retailerName;
  final OrderStatus status;
  final DateTime createdAt;
  final DateTime? serverReceivedAt;
  final List<OrderLine> lines;
  final int total;
  final int discount;
  final String createdByName;

  /// Backend `OrderDetailResult.CreatedByUserId` (the detail has no name).
  final String createdByUserId;
  final PaymentMethod payment;
  final int version;
  final int creditTerm;
  final String rejectReason;

  /// Created while offline (code `OFF-{device}-{0000}` until synced).
  final bool isOffline;
  final String offlineCode;

  /// Only set for orders still in the local queue.
  final SyncStatus? syncStatus;
  final DateTime? syncedAt;
  final String syncMode;

  /// Server re-priced the order differently from the offline estimate.
  final bool promoChanged;
  final String changeReason;
  final int? localFinal;

  // Delivery snapshot (vehicle + driver master data, SPEC section 2).
  final String vehiclePlate;
  final String driverName;
  final String driverPhone;
  final DateTime? departedAt;

  final bool paid;

  /// Money already collected on the order; a credit order with any is closed to new requests.
  final int confirmedAmount;
  final DateTime? paidAt;
  final DateTime? dueDate;
  final int pointsEarned;
  final bool pointsPending;

  /// Labels (TEM) shipped for this order - the retailer scans them.
  final List<String> labelCodes;
  final List<TimelineEntry> timeline;

  int get finalAmount => total - discount;
  bool get hasDelivery => vehiclePlate.isNotEmpty;
  bool get isLocalQueued =>
      syncStatus != null && syncStatus != SyncStatus.synced;

  String get displayCode => code.isNotEmpty ? code : offlineCode;

  String get itemsSummary => lines.isEmpty
      ? '$lineCount mã hàng · $totalCartons thùng'
      : lines.map((l) => '${l.name} ×${l.qty}').join(' · ');

  /// Keep campaign names separate from the shared shelf-life table/version.
  List<AppliedPromo> get appliedPromos {
    final grouped = <String, AppliedPromo>{};
    void add(
        String key, String name, String typeLabel, int amount, OrderLine line) {
      if (amount <= 0) return;
      final prior = grouped[key];
      final detail = '${line.sku} × ${line.qty}';
      grouped[key] = AppliedPromo(
          id: key,
          name: name,
          typeLabel: typeLabel,
          detail: prior == null ? detail : '${prior.detail} · $detail',
          amount: (prior?.amount ?? 0) + amount);
    }

    for (final line in lines) {
      final name = line.promoName.isEmpty ? 'Khuyến mãi' : line.promoName;
      add('campaign:${line.promoId.isEmpty ? name : line.promoId}', name,
          'Khuyến mãi số lượng', line.campaignDiscount ?? line.discount, line);
    }
    for (final line in lines) {
      add('shelf-life:${line.shelfLifeSource}', 'Giảm giá theo HSD',
          'Tính sau khuyến mãi số lượng', line.shelfLifeDiscount, line);
    }
    return grouped.values.toList();
  }

  Order copyWith({
    OrderStatus? status,
    bool? paid,
    DateTime? paidAt,
    int? pointsEarned,
    bool? pointsPending,
    List<TimelineEntry>? timeline,
  }) =>
      Order(
        id: id,
        isDemandOrder: isDemandOrder,
        parentSalesOrderId: parentSalesOrderId,
        deliveryWaveId: deliveryWaveId,
        awaitingStaffReview: awaitingStaffReview,
        fulfillmentStatus: fulfillmentStatus,
        paymentStatus: paymentStatus,
        retailerId: retailerId,
        allocationState: allocationState,
        allocationResult: allocationResult,
        finalPricePendingAllocation: finalPricePendingAllocation,
        lineCount: lineCount,
        totalCartons: totalCartons,
        code: code,
        retailerCode: retailerCode,
        retailerName: retailerName,
        status: status ?? this.status,
        createdAt: createdAt,
        serverReceivedAt: serverReceivedAt,
        lines: lines,
        total: total,
        discount: discount,
        createdByName: createdByName,
        createdByUserId: createdByUserId,
        payment: payment,
        version: version,
        creditTerm: creditTerm,
        rejectReason: rejectReason,
        isOffline: isOffline,
        offlineCode: offlineCode,
        syncStatus: syncStatus,
        syncedAt: syncedAt,
        syncMode: syncMode,
        promoChanged: promoChanged,
        changeReason: changeReason,
        localFinal: localFinal,
        vehiclePlate: vehiclePlate,
        driverName: driverName,
        driverPhone: driverPhone,
        departedAt: departedAt,
        paid: paid ?? this.paid,
        confirmedAmount: confirmedAmount,
        paidAt: paidAt ?? this.paidAt,
        dueDate: dueDate,
        pointsEarned: pointsEarned ?? this.pointsEarned,
        pointsPending: pointsPending ?? this.pointsPending,
        labelCodes: labelCodes,
        timeline: timeline ?? this.timeline,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'isDemandOrder': isDemandOrder,
        'parentSalesOrderId': parentSalesOrderId,
        if (deliveryWaveId != null) 'deliveryWaveId': deliveryWaveId,
        if (awaitingStaffReview) 'awaitingStaffReview': true,
        if (fulfillmentStatus != null) 'fulfillmentStatus': fulfillmentStatus,
        if (paymentStatus != null) 'paymentStatus': paymentStatus,
        'retailerId': retailerId,
        'allocationState': allocationState,
        'allocationResult': allocationResult,
        'finalPricePendingAllocation': finalPricePendingAllocation,
        'lineCount': lineCount,
        'totalCartons': totalCartons,
        'code': code,
        'retailerCode': retailerCode,
        'retailerName': retailerName,
        'status': status.code,
        'createdAt': isoOrNull(createdAt),
        'serverReceivedAt': isoOrNull(serverReceivedAt),
        'lines': lines.map((l) => l.toJson()).toList(),
        'total': total,
        'discount': discount,
        'createdByName': createdByName,
        'createdByUserId': createdByUserId,
        'payment': payment.code,
        'version': version,
        'creditTerm': creditTerm,
        'rejectReason': rejectReason,
        'isOffline': isOffline,
        'offlineCode': offlineCode,
        'syncStatus': syncStatus?.code,
        'syncedAt': isoOrNull(syncedAt),
        'syncMode': syncMode,
        'promoChanged': promoChanged,
        'changeReason': changeReason,
        'localFinal': localFinal,
        'vehiclePlate': vehiclePlate,
        'driverName': driverName,
        'driverPhone': driverPhone,
        'departedAt': isoOrNull(departedAt),
        'paid': paid,
        'confirmedAmount': confirmedAmount,
        'paidAt': isoOrNull(paidAt),
        'dueDate': isoOrNull(dueDate),
        'pointsEarned': pointsEarned,
        'pointsPending': pointsPending,
        'labelCodes': labelCodes,
        'timeline': timeline.map((t) => t.toJson()).toList(),
      };
}

/// Request body of `POST /orders` (online order creation).
class NewOrderRequest {
  factory NewOrderRequest.fromJson(Map<String, dynamic> json) =>
      NewOrderRequest(
        clientOrderKey: asStr(json['clientOrderKey']),
        retailerId: asStr(json['retailerId']),
        lines: mapList(json['lines'], CartLine.fromJson),
        deliveryAddress: asStrOrNull(json['deliveryAddress']),
        note: asStrOrNull(json['note']),
      );

  const NewOrderRequest({
    required this.clientOrderKey,
    required this.retailerId,
    required this.lines,
    this.deliveryAddress,
    this.note,
  });

  final String clientOrderKey;
  final String retailerId;
  final List<CartLine> lines;
  final String? deliveryAddress;
  final String? note;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'clientOrderKey': clientOrderKey,
        'retailerId': retailerId,
        'paymentMethod': null,
        'deliveryAddress': deliveryAddress,
        'note': note,
        'lines': lines.map((l) => l.toJson()).toList(),
      };
}

/// SKU + quantity (cartons) in the cart or in a request body.
class CartLine {
  const CartLine({this.productId = '', required this.sku, required this.qty});

  factory CartLine.fromJson(Map<String, dynamic> j) => CartLine(
        productId: asStr(j['productId']),
        sku: asStr(j['sku']),
        qty: asInt(j['qty'] ?? j['quantity']),
      );

  final String productId;
  final String sku;
  final int qty;

  CartLine withQty(int q) => CartLine(productId: productId, sku: sku, qty: q);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'productId': productId,
        'sku': sku,
        'quantity': qty,
        'qty': qty,
      };
}
