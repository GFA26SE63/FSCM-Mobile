import 'package:fscm_mobile/core/utils/status_labels.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';

String documentTypeTitle(Map<String, dynamic> d) {
  final kind = d['kind'];
  final reason = d['reason'];
  if (kind == 'Request' && reason == 'Transfer') return 'Lệnh điều chuyển kho';
  if (kind == 'Issue' && reason == 'Transfer') return 'Phiếu xuất luân chuyển';
  if (kind == 'Receipt' && reason == 'Transfer') {
    return 'Phiếu nhập luân chuyển';
  }
  if (kind == 'Request' && reason == 'Order') return 'Lệnh xuất bán hàng';
  if (kind == 'Issue' && reason == 'Order') return 'Phiếu xuất bán hàng';
  if (kind == 'Receipt' && reason == 'Factory') return 'Phiếu nhập từ nhà máy';
  if (kind == 'Request') return 'Lệnh xuất / điều chuyển';
  if (kind == 'Issue') return 'Phiếu xuất kho';
  if (kind == 'Receipt') return 'Phiếu nhập kho';
  if (kind == 'Picking') return 'Phiếu soạn hàng';
  return asStr(kind);
}

String warehouseStatus(Object? value) => switch (value) {
      'Open' => 'Chờ thực hiện',
      'Prepared' => 'Đã soạn đủ',
      'Posted' => 'Đã ghi sổ',
      'Executed' => 'Đã thực hiện',
      'Fulfilled' => 'Đã thực hiện',
      'Cancelled' => 'Đã hủy',
      _ => unknownStatusLabel,
    };

String receiptDispositionLabel(Object? value) => switch (value) {
      'Accepted' => 'Đạt',
      'Damaged' => 'Hỏng — cách ly',
      'Missing' => 'Thiếu',
      _ => asStr(value),
    };

/// A posted transfer issue opened from "Nhập luân chuyển" by a keeper of its
/// destination warehouse: the receipt has not been opened yet.
bool isIncomingTransfer(
  String? mode,
  Map<String, dynamic> doc,
  List<String>? warehouseIds,
) =>
    mode == 'transferReceipt' &&
    doc['kind'] == 'Issue' &&
    doc['reason'] == 'Transfer' &&
    doc['status'] == 'Posted' &&
    (warehouseIds?.contains(doc['destinationWarehouseId']) ?? false);

/// Whether the document's operating warehouse is in the keeper's scope.
bool ownsDocument(List<String>? warehouseIds, Map<String, dynamic> doc) =>
    warehouseIds?.contains(doc['warehouseId']) ?? false;
