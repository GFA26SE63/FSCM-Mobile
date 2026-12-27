import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/core/auth/session.dart';
import 'package:fscm_mobile/core/auth/user_role.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/features/warehouse/documents/warehouse_documents_api.dart';
import 'package:fscm_mobile/features/warehouse/documents/warehouse_documents_screen.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';

class CartonScanTransport implements ApiTransport {
  final requests = <ApiRequest>[];
  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    return const ApiResponse(statusCode: 200, data: {
      'document': {'id': 'doc', 'version': 8},
      'lines': [],
      'cartons': []
    });
  }
}

const keeper = AppUser(
    id: 'keeper',
    fullName: 'Keeper',
    phone: '',
    role: UserRole.warehouseKeeper,
    warehouseIds: ['wh']);
void main() {
  testWidgets('warehouse operations has no pallet management entry',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
        overrides: [currentUserProvider.overrideWith((ref) => keeper)],
        child: const MaterialApp(home: WarehouseOperationsScreen())));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.pallet), findsNothing);
  });
  for (final kind in ['Picking', 'Issue']) {
    for (final reason in ['Order', 'Transfer']) {
      testWidgets('$reason $kind records only the individual scanned carton',
          (tester) async {
        final transport = CartonScanTransport();
        final client = ApiClient(transport: transport, tokenReader: () => null);
        addTearDown(client.dispose);
        final work = WarehouseWork({
          'document': {
            'id': 'doc',
            'warehouseId': 'wh',
            'kind': kind,
            'reason': reason,
            'status': 'Open',
            'version': 7
          },
          'lines': [
            {'quantity': 2}
          ],
          'cartons': [],
          'demoCartonIds': [
            'CID-F01-20260827-A-0001-0001',
            'CID-F01-20260827-A-0001-0002'
          ]
        });
        await tester.pumpWidget(ProviderScope(overrides: [
          currentUserProvider.overrideWith((ref) => keeper),
          warehouseDocumentProvider('doc').overrideWith((ref) async => work),
          warehouseDocumentsProvider.overrideWith((ref) async => [work]),
          warehouseNamesProvider
              .overrideWith((ref) async => {'wh': 'Warehouse'}),
          warehouseDocumentsApiProvider
              .overrideWithValue(WarehouseDocumentsApi(client)),
        ], child: const MaterialApp(home: WarehouseDocumentScreen(id: 'doc'))));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('open-pallet-picker')), findsNothing);
        expect(find.byIcon(Icons.pallet), findsNothing);
        await tester.ensureVisible(find.text('Quét carton thực tế'));
        await tester.tap(find.text('Quét carton thực tế'));
        await tester.pumpAndSettle();
        final scanner = tester.widget<QrScanView>(find.byType(QrScanView));
        // The server sends codes only while the admin demo switch is on.
        expect(scanner.demoCodes,
            ['CID-F01-20260827-A-0001-0001', 'CID-F01-20260827-A-0001-0002']);
        scanner.onCode('CID-F01-20260827-A-0001-0001');
        await tester.pumpAndSettle();
        final scans =
            transport.requests.where((r) => r.path.endsWith('/scans')).toList();
        expect(scans, hasLength(1));
        expect(scans.single.body,
            {'cartonId': 'CID-F01-20260827-A-0001-0001', 'expectedVersion': 7});
      });
    }
  }
}
