import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/features/warehouse/documents/factory_carton_count.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';

void main() {
  testWidgets('scans continuously and lists each valid carton once',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: FactoryCartonCountScreen(
        line: const {'batchCode': 'B1', 'cartonCount': 3},
        expectedCodes: () async => ['CID-1', 'CID-2'],
      ),
    ));
    final scan = tester.widget<QrScanView>(find.byType(QrScanView)).onCode;
    for (final code in ['cid-1', 'CID-2', 'CID-1', 'CID-9']) {
      scan(code);
    }
    await tester.pump();

    expect(find.text('Đã quét 2 thùng'), findsOneWidget);
    expect(find.text('CID-1'), findsOneWidget);
    expect(find.text('CID-9'), findsNothing);
    expect(find.byType(Checkbox), findsNWidgets(2));

    await tester.ensureVisible(find.byTooltip('Xóa thùng CID-1'));
    await tester.tap(find.byTooltip('Xóa thùng CID-1'));
    await tester.pump();
    expect(find.text('Đã quét 1 thùng'), findsOneWidget);
    expect(find.text('CID-1'), findsNothing);
  });

  testWidgets('confirms a replacement carton without asking for a reason',
      (tester) async {
    Map<String, dynamic>? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await Navigator.of(context)
              .push<Map<String, dynamic>>(MaterialPageRoute(
            builder: (_) => FactoryCartonCountScreen(
              supplement: true,
              line: const {'batchCode': 'B1', 'cartonCount': 1},
              receivingOptions: const {
                'discrepancyReasons': ['Nhà máy giao thiếu']
              },
              expectedCodes: () async => ['CID-1'],
            ),
          )),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    tester.widget<QrScanView>(find.byType(QrScanView)).onCode('CID-1');
    await tester.pump();

    await tester.ensureVisible(find.text('Xác nhận'));
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();

    expect(result?['reason'], 'Nhận bổ sung từ nhà máy');
    expect(result?['cartonCodes'], ['CID-1']);
  });

  testWidgets('confirms a whole missing line only after asking',
      (tester) async {
    Map<String, dynamic>? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await Navigator.of(context)
              .push<Map<String, dynamic>>(MaterialPageRoute(
            builder: (_) => FactoryCartonCountScreen(
              line: const {'batchCode': 'B1', 'cartonCount': 2},
              expectedCodes: () async => ['CID-1', 'CID-2'],
            ),
          )),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(
        find.widgetWithText(TextFormField, 'Lý do đối chiếu'), 'Xe thiếu hàng');
    await tester.ensureVisible(find.text('Xác nhận'));
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    await tester.tap(find.text('Xác nhận').last);
    await tester.pumpAndSettle();

    expect(result?['receivedCount'], 0);
    expect(result?['missingCodes'], isEmpty);
    expect(result?.containsKey('receivedCodes'), isFalse);
  });
}
