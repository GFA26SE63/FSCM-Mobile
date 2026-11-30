import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/data/models/stocktake.dart';
import 'package:fscm_mobile/features/warehouse/stocktakes/stocktake_counts.dart';

Map<String, dynamic> stocktakeFixture(
        {String status = 'Draft', bool stale = false}) =>
    {
      'id': 'st-1',
      'code': 'KK-001',
      'warehouseId': 'w-1',
      'warehouseName': 'Kho A',
      'status': status,
      'version': 4,
      'snapshotAt': '2026-11-30T01:00:00Z',
      'lines': [
        {
          'id': 'legacy',
          'batchId': 'b-1',
          'batchCode': 'LOT-1',
          'sku': 'SKU-1',
          'productName': 'Sữa',
          'systemQuantity': 5,
          'reservedQuantity': 1,
          'lockedQuantity': 1,
          'actualQuantity': null,
          'qrTracked': false,
          'stale': stale,
          'labels': []
        },
        {
          'id': 'qr',
          'batchId': 'b-2',
          'batchCode': 'LOT-2',
          'sku': 'SKU-2',
          'productName': 'Bánh',
          'systemQuantity': 3,
          'actualQuantity': null,
          'qrTracked': true,
          'stale': false,
          'labels': [
            {
              'id': 'l-1',
              'qrCode': 'QR-ONE',
              'quantity': 2,
              'status': 'Available',
              'counted': false,
              'recoverable': false
            },
            {
              'id': 'l-2',
              'qrCode': 'QR-TWO',
              'quantity': 1,
              'status': 'Missing',
              'counted': false,
              'recoverable': true
            },
          ]
        },
      ],
    };

void main() {
  late Stocktake document;
  late StocktakeCounts counts;
  setUp(() {
    document = Stocktake.fromJson(stocktakeFixture());
    counts = StocktakeCounts(document.lines);
  });
  test('all lines are saved and blank is distinct from explicit zero', () {
    expect(counts.payload().map((e) => e['actualQuantity']), [null, null]);
    counts.setQuantity('legacy', '0');
    counts.setReason('legacy', 'Không có hàng');
    counts.confirmZero('qr');
    counts.setReason('qr', 'Không có hàng');
    expect(
        counts.payload(complete: true).map((e) => e['actualQuantity']), [0, 0]);
    counts.setQuantity('legacy', '');
    expect(() => counts.payload(complete: true), throwsFormatException);
  });
  test(
      'QR totals use existing label quantities and reject foreign or duplicate scans',
      () {
    counts.scan(' QR-ONE ');
    expect(counts.actual(document.lines[1]), 2);
    expect(() => counts.scan('QR-ONE'), throwsFormatException);
    expect(() => counts.scan('FOREIGN'), throwsFormatException);
    counts.scan('QR-TWO');
    expect(counts.actual(document.lines[1]), 3);
    expect(counts.payload()[1]['countedLabelIds'], ['l-1', 'l-2']);
    counts.toggleLabel('qr', 'l-1', false);
    counts.toggleLabel('qr', 'l-2', false);
    expect(counts.actual(document.lines[1]), isNull);
  });
  test(
      'requires integer range and discrepancy reason, but permits incomplete drafts',
      () {
    for (final invalid in ['-1', '1.5', '1e2', '1000000000', 'bad']) {
      counts.setQuantity('legacy', invalid);
      expect(counts.payload, throwsFormatException, reason: invalid);
    }
    counts.setQuantity('legacy', '4');
    expect(counts.payload().first['actualQuantity'], 4);
    expect(() => counts.payload(complete: true), throwsFormatException);
    counts.setReason('legacy', ' Hỏng một thùng ');
    expect(counts.payload().first['reason'], 'Hỏng một thùng');
  });
  test('reload restores saved zero and counted labels', () {
    final json = stocktakeFixture();
    final lines = json['lines'] as List;
    lines[0]['actualQuantity'] = 0;
    lines[0]['reason'] = 'Hết hàng';
    lines[1]['actualQuantity'] = 2;
    lines[1]['reason'] = 'Thiếu một thùng';
    lines[1]['labels'][0]['counted'] = true;
    final saved = Stocktake.fromJson(json);
    final restored = StocktakeCounts(saved.lines);
    expect(restored.payload(complete: true).map((e) => e['actualQuantity']),
        [0, 2]);
    expect(restored.dirty, isFalse);
  });
}
