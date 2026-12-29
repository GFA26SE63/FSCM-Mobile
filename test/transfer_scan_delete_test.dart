import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/transfer.dart';
import 'package:fscm_mobile/data/repositories/warehouse_repository.dart';
import 'package:fscm_mobile/features/warehouse/transfers/transfer_detail_screen.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';

void main() {
  testWidgets('removes one scanned label, then the whole scan', (tester) async {
    tester.view.physicalSize = const Size(400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const transfer = Transfer(
      code: 'DC-261229-01',
      kind: TransferKind.nearExpiryRotation,
      status: TransferStatus.inTransit,
      fromWarehouse: 'A',
      toWarehouse: 'B',
      lines: [
        TransferLine(
            sku: 'S1',
            name: 'P1',
            batchCode: 'L1',
            qty: 1,
            labelCode: 'TEM-000001'),
        TransferLine(
            sku: 'S2',
            name: 'P2',
            batchCode: 'L2',
            qty: 1,
            labelCode: 'TEM-000002'),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        transferDetailProvider.overrideWith((ref, code) async => transfer),
      ],
      child:
          const MaterialApp(home: TransferDetailScreen(code: 'DC-261229-01')),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quét tem để nhận (0/2)'));
    await tester.pump();
    final scanner = tester.widget<QrScanView>(find.byType(QrScanView));

    Future<void> confirm() async {
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Xóa'));
      await tester.pumpAndSettle();
    }

    scanner.onCode('TEM-000001');
    await tester.pump();
    await tester.tap(find.byTooltip('Xóa tem TEM-000001'));
    await confirm();
    expect(find.text('Quét tem để nhận (0/2)'), findsOneWidget);

    scanner.onCode('TEM-000001');
    scanner.onCode('TEM-000002');
    await tester.pump();
    await tester.tap(find.text('Xóa lượt quét'));
    await confirm();
    expect(find.text('Quét tem để nhận (0/2)'), findsOneWidget);
    expect(find.text('Xóa lượt quét'), findsNothing);
  });
}
