import 'package:fscm_mobile/data/models/stocktake.dart';

class StocktakeCountEdit {
  StocktakeCountEdit(StocktakeLine line)
      : quantity = line.actualQuantity?.toStringAsFixed(0) ?? '',
        reason = line.reason,
        labelIds = {
          for (final label in line.labels.where((label) => label.counted))
            label.id
        };
  String quantity, reason;
  final Set<String> labelIds;
}

/// Keeps edits separate from the server snapshot until a successful save.
class StocktakeCounts {
  StocktakeCounts(this.lines)
      : edits = {for (final line in lines) line.id: StocktakeCountEdit(line)};
  final List<StocktakeLine> lines;
  final Map<String, StocktakeCountEdit> edits;
  bool dirty = false;
  void setQuantity(String id, String quantity) {
    edits[id]!.quantity = quantity;
    dirty = true;
  }

  void setReason(String id, String reason) {
    edits[id]!.reason = reason;
    dirty = true;
  }

  void confirmZero(String id) {
    edits[id]!
      ..quantity = '0'
      ..labelIds.clear();
    dirty = true;
  }

  void clearCount(String id) {
    edits[id]!
      ..quantity = ''
      ..labelIds.clear();
    dirty = true;
  }

  double _qrQuantity(StocktakeLine line) {
    double sum = 0;
    for (final id in edits[line.id]!.labelIds) {
      final found = line.labels.where((label) => label.id == id);
      if (found.isEmpty) {
        throw FormatException('${line.batchCode}: mã QR không thuộc lô.');
      }
      sum += found.single.quantity;
    }
    return sum;
  }

  num? actual(StocktakeLine line) {
    final edit = edits[line.id]!;
    if (line.qrTracked) {
      return edit.labelIds.isEmpty && edit.quantity.isEmpty
          ? null
          : _qrQuantity(line);
    }
    if (edit.quantity.trim().isEmpty) return null;
    final value = int.tryParse(edit.quantity.trim());
    if (!RegExp(r'^\d+$').hasMatch(edit.quantity.trim()) ||
        value == null ||
        value > 999999999) {
      throw FormatException(
          '${line.batchCode}: nhập số thùng nguyên từ 0 đến 999.999.999.');
    }
    return value;
  }

  void toggleLabel(String lineId, String labelId, bool selected) {
    final line = lines.firstWhere((line) => line.id == lineId);
    if (!line.qrTracked || !line.labels.any((label) => label.id == labelId)) {
      throw const FormatException('Mã QR không thuộc phiếu này.');
    }
    final edit = edits[lineId]!;
    if (selected) {
      edit.labelIds.add(labelId);
    } else {
      edit.labelIds.remove(labelId);
    }
    // Removing the last QR returns to uncounted; zero needs explicit confirmation.
    edit.quantity = edit.labelIds.isEmpty ? '' : _qrQuantity(line).toString();
    dirty = true;
  }

  void scan(String raw) {
    for (final line in lines.where((line) => line.qrTracked)) {
      for (final label in line.labels) {
        if (label.qrCode != raw.trim()) continue;
        if (edits[line.id]!.labelIds.contains(label.id)) {
          throw const FormatException('Thùng này đã được kiểm đếm.');
        }
        toggleLabel(line.id, label.id, true);
        return;
      }
    }
    throw const FormatException(
        'Mã QR không thuộc các lô trong phiếu kiểm kê này.');
  }

  List<Map<String, dynamic>> payload({bool complete = false}) =>
      lines.map((line) {
        final edit = edits[line.id]!;
        final value = actual(line);
        if (complete && value == null) {
          throw FormatException(
              '${line.batchCode}: chưa kiểm đếm; nhập 0 nếu không có hàng.');
        }
        final reason = edit.reason.trim();
        if (reason.length > 1000) {
          throw FormatException('${line.batchCode}: lý do tối đa 1.000 ký tự.');
        }
        if (complete &&
            value != null &&
            value != line.systemQuantity &&
            reason.isEmpty) {
          throw FormatException(
              '${line.batchCode}: cần nhập lý do chênh lệch.');
        }
        return {
          'lineId': line.id,
          'actualQuantity': value,
          'reason': reason.isEmpty ? null : reason,
          'countedLabelIds':
              line.qrTracked ? edit.labelIds.toList() : <String>[]
        };
      }).toList();
}
