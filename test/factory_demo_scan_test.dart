import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/features/warehouse/documents/factory_carton_count.dart';

void main() {
  testWidgets(
      'factory count fast scan adds the typed number of expected cartons',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: FactoryCartonCountScreen(
      line: const {'cartonCount': 3, 'batchCode': 'B1'},
      demo: true,
      expectedCodes: () async => ['CID-1', 'CID-2', 'CID-3'],
    )));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextField, 'Số thùng'), '2');
    final button = find.text('Quét nhanh (demo) · còn 3');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    await tester.pump();
    expect(find.text('Đã quét 2 thùng'), findsOneWidget);
    expect(find.text('CID-3'), findsNothing);
    expect(find.text('Quét nhanh (demo) · còn 1'), findsOneWidget);
  });
}
