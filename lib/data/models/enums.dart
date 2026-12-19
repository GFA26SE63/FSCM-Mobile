import 'package:fscm_mobile/core/utils/status_tone.dart';

/// Status vocabulary from SPEC section 9: `code` is the API value,
/// `label` the Vietnamese UI text.

enum OrderStatus {
  allocating('Allocating', 'Đang phân bổ', StatusTone.info),
  awaitingAllocationApproval(
      'AwaitingAllocationApproval', 'Chờ duyệt phân bổ', StatusTone.info),
  quoted('Quoted', 'Chờ xác nhận báo giá', StatusTone.primary),
  allocationFailed('AllocationFailed', 'Phân bổ lỗi', StatusTone.danger),
  outOfStock('OutOfStock', 'Thiếu hàng', StatusTone.danger),
  allocationConflict('AllocationConflict', 'Xung đột tồn', StatusTone.warning),
  paymentPending('PaymentPending', 'Chờ thanh toán', StatusTone.warning),
  convertedToPo(
      'ConvertedToPo', 'Đã phát hành đơn thực hiện', StatusTone.primary),
  picking('Picking', 'Đang soạn hàng', StatusTone.purple),
  issued('Issued', 'Đã xuất kho', StatusTone.primary),
  delivering('Delivering', 'Đang giao', StatusTone.purple),
  delivered('Delivered', 'Đã giao', StatusTone.success),
  completed('Completed', 'Hoàn tất', StatusTone.success),
  deliveryRejected(
      'DeliveryRejected', 'Giao không thành công', StatusTone.danger),
  quoteRejected('QuoteRejected', 'Báo giá bị từ chối', StatusTone.danger),
  quoteExpired('QuoteExpired', 'Báo giá hết hạn', StatusTone.neutral),
  withdrawn('Withdrawn', 'Đã hủy', StatusTone.neutral),
  cancelled('Cancelled', 'Đã hủy', StatusTone.neutral),
  rejected('Rejected', 'Đã từ chối', StatusTone.danger);

  const OrderStatus(this.code, this.label, this.tone);
  final String code;
  final String label;
  final StatusTone tone;

  /// Status shown in order progress and on the Sales and Retailer order lists.
  /// Several internal steps share one displayed stage:
  /// - Đã đặt: created (online or offline), allocation not finished yet.
  /// - Chờ xác nhận báo giá: quote issued, awaiting a decision.
  /// - Chờ thanh toán: prepaid quote accepted, payment still pending.
  /// - Đã xác nhận báo giá: credit approved or prepaid paid, until every
  ///   warehouse part has been handed to a driver and vehicle.
  /// - Đang giao → Đã nhận (every part scanned and confirmed) → Hoàn tất
  ///   (paid in full, no open complaint, complaint window elapsed).
  /// Exits (out of stock, rejected, expired…) keep their own wording.
  String get retailerLabel => switch (this) {
        allocating => 'Đã đặt',
        convertedToPo || picking || issued => 'Đã xác nhận báo giá',
        delivering => 'Đang giao',
        delivered => 'Đã nhận',
        completed => 'Hoàn tất',
        _ => label,
      };

  String get deliveryLabel => switch (this) {
        quoted => 'Chờ xác nhận đợt giao',
        convertedToPo => 'Đã xác nhận đợt giao',
        quoteRejected => 'Đã từ chối đợt giao',
        quoteExpired => 'Quá hạn xác nhận đợt giao',
        _ => label,
      };

  StatusTone get retailerTone => switch (this) {
        allocating => StatusTone.info,
        quoted || paymentPending => StatusTone.warning,
        convertedToPo || picking || issued => StatusTone.primary,
        delivering => StatusTone.purple,
        delivered || completed => StatusTone.success,
        _ => tone,
      };

  /// Not yet delivered / closed (retailer "đang xử lý" tab).
  bool get isActive =>
      this == allocating ||
      this == awaitingAllocationApproval ||
      this == quoted ||
      this == paymentPending ||
      this == convertedToPo ||
      this == picking ||
      this == issued ||
      this == delivering;

  /// Retailer may still scan the QR to confirm receipt.
  bool get canConfirmReceipt => this == delivering;

  /// A warehouse part may already be Delivering here: parts ship one warehouse at a time
  /// (baseline 3.9, 27/11), so the order can still be ConvertedToPo/Picking/Issued.
  bool get mayHavePartInDelivery =>
      this == convertedToPo ||
      this == picking ||
      this == issued ||
      this == delivering;

  bool get isRejectedOrCancelled =>
      this == quoteRejected ||
      this == quoteExpired ||
      this == deliveryRejected ||
      this == withdrawn ||
      this == cancelled ||
      this == rejected ||
      this == allocationFailed ||
      this == outOfStock ||
      this == allocationConflict;

  static OrderStatus fromCode(String? code) {
    final c = (code ?? '').toLowerCase();
    for (final s in OrderStatus.values) {
      if (s.code.toLowerCase() == c) return s;
    }
    return OrderStatus.allocating;
  }
}

enum PaymentMethod {
  unselected('', 'Chưa chọn phương thức'),
  prepaid('Prepaid', 'Trả trước (chuyển khoản)'),
  credit('Credit', 'Công nợ - trả sau');

  const PaymentMethod(this.code, this.label);
  final String code;
  final String label;

  static PaymentMethod fromCode(String? code) {
    final c = (code ?? '').toLowerCase();
    for (final p in PaymentMethod.values) {
      if (p.code.toLowerCase() == c) return p;
    }
    return PaymentMethod.unselected;
  }

  String labelWithTerm(int creditTerm) => this == credit && creditTerm > 0
      ? 'Công nợ - trả sau $creditTerm ngày'
      : label;
}

/// State of an entry in the OfflineOrderQueue table.
enum SyncStatus {
  pending('pending', 'Bản nháp', StatusTone.neutral),
  syncing('syncing', 'Đang gửi', StatusTone.info),
  needsConfirmation('needs_confirmation', 'Cần xác nhận', StatusTone.warning),
  failed('failed', 'Gửi lỗi', StatusTone.danger),
  synced('synced', 'Đã gửi', StatusTone.success),
  rejected('rejected', 'Bị từ chối', StatusTone.danger);

  const SyncStatus(this.code, this.label, this.tone);
  final String code;
  final String label;
  final StatusTone tone;

  bool get isUnsent => this != SyncStatus.synced && this != SyncStatus.rejected;

  static SyncStatus fromCode(String? code) {
    for (final s in SyncStatus.values) {
      if (s.code == code) return s;
    }
    return SyncStatus.pending;
  }
}

enum ReceivableStatus {
  unpaid('Unpaid', 'Chưa thu', StatusTone.info),
  partiallyPaid('PartiallyPaid', 'Đã thu một phần', StatusTone.warning),
  paid('Paid', 'Đã thu đủ', StatusTone.success),
  overdue('Overdue', 'Quá hạn', StatusTone.danger),
  cancelled('Cancelled', 'Đã hủy', StatusTone.neutral);

  const ReceivableStatus(this.code, this.label, this.tone);
  final String code;
  final String label;
  final StatusTone tone;

  static ReceivableStatus fromCode(String? code) {
    final c = (code ?? '').toLowerCase();
    for (final s in ReceivableStatus.values) {
      if (s.code.toLowerCase() == c) return s;
    }
    return ReceivableStatus.unpaid;
  }
}

enum PickingStatus {
  pending('Pending', 'Chưa soạn hàng', StatusTone.info),
  picking('InProgress', 'Đang soạn hàng', StatusTone.purple),
  completed('Completed', 'Đã soạn xong', StatusTone.success),
  exception('Exception', 'Có ngoại lệ', StatusTone.danger);

  const PickingStatus(this.code, this.label, this.tone);
  final String code;
  final String label;
  final StatusTone tone;

  static PickingStatus fromCode(String? code) {
    final c = (code ?? '').toLowerCase();
    if (c == 'picking') return PickingStatus.picking;
    if (c == 'shipped') return PickingStatus.completed;
    for (final s in PickingStatus.values) {
      if (s.code.toLowerCase() == c) return s;
    }
    return PickingStatus.pending;
  }
}

enum LabelStatus {
  available('Available', 'Sẵn sàng', StatusTone.primary),
  inStock('InStock', 'Trong kho', StatusTone.primary),
  picked('Picked', 'Đã soạn', StatusTone.purple),
  inTransit('InTransit', 'Đang vận chuyển', StatusTone.warning),
  delivered('Delivered', 'Đã giao', StatusTone.success),
  missing('Missing', 'Thiếu khi giao', StatusTone.danger),
  invalidated('Invalidated', 'Đã vô hiệu hóa', StatusTone.danger),
  split('Split', 'Đã tách · không dùng lại', StatusTone.neutral),
  expired('Expired', 'Hết hạn', StatusTone.danger),
  cancelled('Cancelled', 'Đã hủy', StatusTone.neutral),
  unknown('Unknown', 'Không xác định', StatusTone.neutral);

  const LabelStatus(this.code, this.label, this.tone);

  final String code;
  final String label;
  final StatusTone tone;

  static LabelStatus fromCode(String? code) {
    final normalized = (code ?? '').trim().toLowerCase();

    for (final status in LabelStatus.values) {
      if (status.code.toLowerCase() == normalized) {
        return status;
      }
    }

    return LabelStatus.unknown;
  }
}

enum TransferKind {
  replenishment('Replenishment', 'Bổ sung tồn kho'),
  nearExpiryRotation('NearExpiryRotation', 'Luân chuyển cận hạn');

  const TransferKind(this.code, this.label);
  final String code;
  final String label;

  static TransferKind fromCode(String? code) {
    final c = (code ?? '').toLowerCase();
    for (final k in TransferKind.values) {
      if (k.code.toLowerCase() == c) return k;
    }
    return TransferKind.replenishment;
  }
}

enum TransferStatus {
  inTransit('InTransit', 'Đang vận chuyển', StatusTone.warning),
  received('Received', 'Đã nhận', StatusTone.success),
  cancelled('Cancelled', 'Đã hủy', StatusTone.neutral);

  const TransferStatus(this.code, this.label, this.tone);
  final String code;
  final String label;
  final StatusTone tone;

  static TransferStatus fromCode(String? code) {
    final c = (code ?? '').toLowerCase();
    for (final s in TransferStatus.values) {
      if (s.code.toLowerCase() == c) return s;
    }
    return TransferStatus.inTransit;
  }
}

enum GiftRequestStatus {
  requested('Pending', 'Chờ duyệt', StatusTone.info),
  approved('Approved', 'Đã duyệt', StatusTone.primary),
  delivered('Delivered', 'Chờ xác nhận nhận quà', StatusTone.purple),
  done('Completed', 'Hoàn tất', StatusTone.success),
  rejected('Rejected', 'Bị từ chối', StatusTone.danger),
  unknown('Unknown', 'Chưa rõ trạng thái', StatusTone.info);

  const GiftRequestStatus(this.code, this.label, this.tone);
  final String code;
  final String label;
  final StatusTone tone;

  static GiftRequestStatus fromCode(String? code) {
    final c = (code ?? '').toLowerCase();
    for (final s in GiftRequestStatus.values) {
      if (s.code.toLowerCase() == c) return s;
    }
    return GiftRequestStatus.unknown;
  }
}

enum PointKind {
  earned('Earned', 'Đã cộng'),
  pending('Pending', 'Chờ cộng'),
  held('Held', 'Đang giữ'),
  refunded('Refunded', 'Hoàn điểm'),
  redeemed('Redeemed', 'Đã đổi'),
  adjusted('EarnedAdjusted', 'Điều chỉnh điểm'),
  pendingCancelled('PendingEarnCancelled', 'Hủy điểm chờ cộng'),
  expired('Expired', 'Hết hạn'),
  unknown('Unknown', 'Giao dịch khác');

  const PointKind(this.code, this.label);
  final String code;
  final String label;

  static PointKind fromCode(String? code) {
    final c = (code ?? '').toLowerCase();
    if (c == 'pendingearn') return PointKind.pending;
    if (c == 'redemptionheld') return PointKind.held;
    if (c == 'redemptionrejected') return PointKind.refunded;
    if (c == 'redemptioncompleted') return PointKind.redeemed;
    for (final k in PointKind.values) {
      if (k.code.toLowerCase() == c) return k;
    }
    return PointKind.unknown;
  }
}

enum ComplaintStatus {
  open('Open', 'Chờ xử lý', StatusTone.info),
  inProgress('InProgress', 'Đang xử lý', StatusTone.purple),
  approved('Approved', 'Đã chấp nhận', StatusTone.success),
  resolved('Resolved', 'Đã xử lý', StatusTone.success),
  rejected('Rejected', 'Từ chối', StatusTone.danger),
  cancelled('Cancelled', 'Đã hủy', StatusTone.neutral);

  const ComplaintStatus(this.code, this.label, this.tone);
  final String code;
  final String label;
  final StatusTone tone;

  static ComplaintStatus fromCode(String? code) {
    final c = (code ?? '').toLowerCase();
    for (final s in ComplaintStatus.values) {
      if (s.code.toLowerCase() == c) return s;
    }
    return ComplaintStatus.open;
  }
}
// Retailer declaration status lives in retailer_declaration.dart
// (DeclarationStatus, matching backend RetailerStatuses).
