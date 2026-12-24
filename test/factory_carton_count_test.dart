import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/app/app.dart';
import 'package:fscm_mobile/features/warehouse/documents/factory_carton_count.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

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
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(find.text('Đã quét 2 thùng'), findsOneWidget);

    await tester.tap(find.byTooltip('Xóa thùng CID-1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xóa'));
    await tester.pumpAndSettle();
    expect(find.text('Đã quét 1 thùng'), findsOneWidget);
    expect(find.text('CID-1'), findsNothing);
  });

  testWidgets('clearing the whole count asks first', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: FactoryCartonCountScreen(
        line: const {'batchCode': 'B1', 'cartonCount': 2},
        expectedCodes: () async => ['CID-1'],
      ),
    ));
    tester.widget<QrScanView>(find.byType(QrScanView)).onCode('CID-1');
    await tester.pumpAndSettle();
    final clear = find.text('Xóa lượt quét');
    await tester.ensureVisible(clear);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(find.text('Đã quét 1 thùng'), findsOneWidget);

    await tester.ensureVisible(clear);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xóa'));
    await tester.pumpAndSettle();
    expect(find.text('CID-1'), findsNothing);
  });

  testWidgets('warns when a carton is scanned twice', (tester) async {
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) =>
          ToastHost(controller: rootFeedback, child: child!),
      home: FactoryCartonCountScreen(
        line: const {'batchCode': 'B1', 'cartonCount': 2},
        expectedCodes: () async => ['CID-1'],
      ),
    ));
    final scan = tester.widget<QrScanView>(find.byType(QrScanView)).onCode;
    scan('CID-1');
    await tester.pumpAndSettle();
    scan('cid-1');
    await tester.pumpAndSettle();
    expect(find.text('Thùng CID-1 đã được quét.'), findsOneWidget);
  });

  testWidgets('a code held in view is reported once until it leaves',
      (tester) async {
    var reports = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: QrScanView(onCode: (_) => reports++)),
    ));
    final detect =
        tester.widget<MobileScanner>(find.byType(MobileScanner)).onDetect!;
    void see() =>
        detect(const BarcodeCapture(barcodes: [Barcode(rawValue: 'CID-1')]));
    for (var i = 0; i < 6; i++) {
      see();
      await tester.pump(const Duration(seconds: 1));
    }
    expect(reports, 1);
    await tester.pump(const Duration(seconds: 2));
    see();
    expect(reports, 2);
    await tester.pump(const Duration(seconds: 2));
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
