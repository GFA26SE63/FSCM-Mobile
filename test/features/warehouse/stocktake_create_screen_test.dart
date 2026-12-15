import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/data/models/stocktake.dart';
import 'package:fscm_mobile/data/remote/stocktakes_api.dart';
import 'package:fscm_mobile/features/warehouse/stocktakes/stocktake_create_screen.dart';
import 'package:fscm_mobile/shared/widgets/warehouse_picker_field.dart';

class _Stocktakes extends Fake implements StocktakesApi {
  List<String> batches = ['A', 'B'];

  @override
  Future<List<StocktakeWarehouse>> warehouses() async => [
        StocktakeWarehouse.fromJson(
            {'id': '1', 'code': 'WH-1', 'name': 'Bến Cát'}),
        StocktakeWarehouse.fromJson(
            {'id': '2', 'code': 'WH-2', 'name': 'Bình Tân'}),
      ];

  @override
  Future<List<StocktakeCandidate>> candidates(String warehouseId) async => [
        if (warehouseId == '1')
          for (final id in batches)
            StocktakeCandidate.fromJson({
              'batchId': id,
              'batchCode': id,
              'sku': 'SKU001',
              'productName': 'Sữa'
            }),
      ];

  @override
  Future<Stocktake> create(Map<String, dynamic> input) async =>
      throw const FormatException('Tải lại danh sách lô.');
}

Future<void> _choose(WidgetTester tester, String query, String label) async {
  await tester.tap(find.byType(WarehousePickerField));
  await tester.pumpAndSettle();
  final search = find.descendant(
      of: find.byType(BottomSheet), matching: find.byType(TextField));
  await tester.enterText(search, query);
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(ListTile, label));
  await tester.pumpAndSettle();
}

Future<_Stocktakes> _pump(WidgetTester tester) async {
  final api = _Stocktakes();
  tester.view.physicalSize = const Size(430, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(ProviderScope(
    overrides: [stocktakesApiProvider.overrideWithValue(api)],
    child: const MaterialApp(home: StocktakeCreateScreen()),
  ));
  await tester.pumpAndSettle();
  await _choose(tester, 'ben cat', 'WH-1 · Bến Cát');
  await tester.tap(find.text('A · SKU001'));
  await tester.pumpAndSettle();
  return api;
}

void main() {
  testWidgets('refresh after failed create keeps only still-eligible batches',
      (tester) async {
    final api = await _pump(tester);
    await tester.tap(find.text('B · SKU001'));
    await tester.pumpAndSettle();
    expect(find.text('Đã chọn 2/100 lô'), findsOneWidget);
    await tester.tap(find.text('Tạo phiếu'));
    await tester.pumpAndSettle();
    api.batches = ['A'];
    await tester.tap(find.text('Tải lại dữ liệu'));
    await tester.pumpAndSettle();
    expect(find.text('Đã chọn 1/100 lô'), findsOneWidget);
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isTrue);
    expect(find.text('B · SKU001'), findsNothing);
  });

  testWidgets('cancel leaves selection intact and empty states are distinct',
      (tester) async {
    await _pump(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ở lại'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Tìm lô'), 'xyz');
    await tester.pumpAndSettle();
    expect(find.text('Không tìm thấy lô khớp với từ khóa.'), findsOneWidget);
    await _choose(tester, 'WH-2', 'WH-2 · Bình Tân');
    await tester.tap(find.text('Giữ kho hiện tại'));
    await tester.pumpAndSettle();
    expect(find.text('WH-1 · Bến Cát'), findsOneWidget);
    expect(find.text('Đã chọn 1/100 lô'), findsOneWidget);
    await _choose(tester, 'WH-2', 'WH-2 · Bình Tân');
    await tester.tap(find.text('Đổi kho'));
    await tester.pumpAndSettle();
    expect(find.text('Không có lô đủ điều kiện kiểm kê.'), findsOneWidget);
    expect(find.text('Đã chọn 0/100 lô'), findsOneWidget);
  });
}
