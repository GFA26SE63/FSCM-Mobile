import 'json_utils.dart';

const deliveryFulfillmentLabels = {
  'Planning': 'Đang lập lịch',
  'Scheduled': 'Đã lên lịch',
  'Processing': 'Đang chuẩn bị hàng',
  'Delivering': 'Đang giao',
  'PartiallyDelivered': 'Đã giao một phần',
  'Delivered': 'Đã giao đủ',
  'ShortClosed': 'Đã đóng phần thiếu',
  'Completed': 'Hoàn tất',
  'Cancelled': 'Đã hủy',
};

const deliveryPaymentLabels = {
  'Unpaid': 'Chưa thanh toán',
  'PartiallyPaid': 'Đã trả một phần',
  'Paid': 'Đã thanh toán',
  'Overdue': 'Quá hạn',
  'RefundPending': 'Chờ hoàn tiền',
};

/// Server snapshot. Prices, balances and shelf life are never recalculated
/// on the device from a delivery date or a paid flag.
class DeliveryBilling {
  DeliveryBilling.fromJson(Map<String, dynamic> json)
      : purchaseOrderCode = asStrOrNull(json['purchaseOrderCode']),
        salesOrderCode = asStr(json['salesOrderCode']),
        fulfillmentStatus = asStr(json['fulfillmentStatus']),
        paymentStatus = asStr(json['paymentStatus']),
        quoteStatus = asStr(json['quoteStatus']),
        quotedAmount = asDouble(json['quotedAmount']),
        invoicedAmount = asDouble(json['invoicedAmount']),
        paidAmount = asDouble(json['paidAmount']),
        outstandingAmount = asDouble(json['outstandingAmount']),
        creditAmount = asDouble(json['creditAmount']),
        lines = mapList(json['lines'], DeliveryQuoteLine.fromJson),
        invoices = mapList(json['invoices'], DeliveryInvoice.fromJson);

  static DeliveryBilling? tryParse(Object? value) {
    final json = asMap(value);
    return json.isEmpty ? null : DeliveryBilling.fromJson(json);
  }

  final String? purchaseOrderCode;
  final String salesOrderCode, fulfillmentStatus, paymentStatus, quoteStatus;
  final double quotedAmount,
      invoicedAmount,
      paidAmount,
      outstandingAmount,
      creditAmount;
  final List<DeliveryQuoteLine> lines;
  final List<DeliveryInvoice> invoices;

  DeliveryInvoice? invoiceFor(String executionOrderId) {
    if (executionOrderId.isEmpty) return null;
    return invoices
        .where((i) => i.executionOrderId == executionOrderId)
        .firstOrNull;
  }
}

class DeliveryQuoteLine {
  DeliveryQuoteLine.fromJson(Map<String, dynamic> json)
      : waveId = asStr(json['waveId']),
        productId = asStr(json['productId']),
        sku = asStr(json['sku']),
        quantity = asDouble(json['quantity']),
        sourceKind = asStr(json['sourceKind']),
        productionDate = asDate(json['productionDate']),
        expirationDate = asDate(json['expirationDate']),
        deliveryDate = asDate(json['deliveryDate']),
        baseUnitPrice = asDouble(json['baseUnitPrice']),
        remainingPercent = json['remainingPercent'] == null
            ? null
            : asDouble(json['remainingPercent']),
        ceilingUnitPrice = asDouble(json['ceilingUnitPrice']),
        projectedAmount = asDouble(json['projectedAmount']),
        mlorEligible = asBool(json['mlorEligible']);

  final String waveId, productId, sku, sourceKind;
  final DateTime? productionDate, expirationDate, deliveryDate;
  final double quantity;
  final double baseUnitPrice, ceilingUnitPrice, projectedAmount;
  final double? remainingPercent;
  final bool mlorEligible;
}

class DeliveryInvoice {
  DeliveryInvoice.fromJson(Map<String, dynamic> json)
      : id = asStr(json['id']),
        invoiceCode = asStr(json['invoiceCode']),
        executionOrderId = asStr(json['executionOrderId']),
        documentCode = asStr(json['documentCode']),
        issuedAt = asDate(json['issuedAt']),
        status = asStr(json['status']),
        paymentMethod = asStr(json['paymentMethod']),
        paymentStatus = asStr(json['paymentStatus']),
        dueDate = asDate(json['dueDate']),
        amount = asDouble(json['amount']),
        paidAmount = asDouble(json['paidAmount']),
        outstandingAmount = asDouble(json['outstandingAmount']),
        creditAmount = asDouble(json['creditAmount']),
        lines = mapList(json['lines'], DeliveryInvoiceLine.fromJson);

  final String id,
      invoiceCode,
      executionOrderId,
      documentCode,
      status,
      paymentMethod,
      paymentStatus;
  final DateTime? issuedAt, dueDate;
  final double amount, paidAmount, outstandingAmount, creditAmount;
  final List<DeliveryInvoiceLine> lines;
}

class DeliveryInvoiceLine {
  DeliveryInvoiceLine.fromJson(Map<String, dynamic> json)
      : productId = asStr(json['productId']),
        sku = asStr(json['sku']),
        batchCode = asStr(json['batchCode']),
        quantity = asDouble(json['quantity']),
        remainingPercent = json['remainingPercent'] == null
            ? null
            : asDouble(json['remainingPercent']),
        ceilingUnitPrice = asDouble(json['ceilingUnitPrice']),
        actualUnitPrice = asDouble(json['actualUnitPrice']),
        unitPrice = asDouble(json['unitPrice']),
        amount = asDouble(json['amount']);

  final String productId, sku, batchCode;
  final double quantity;
  final double? remainingPercent;
  final double ceilingUnitPrice, actualUnitPrice, unitPrice, amount;
}
