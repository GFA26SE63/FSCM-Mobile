import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/features/warehouse/documents/warehouse_documents_api.dart';
import 'package:fscm_mobile/features/warehouse/pallets/warehouse_pallets_api.dart';
import 'package:fscm_mobile/features/warehouse/pallets/pallet_picker_screen.dart';
import 'package:fscm_mobile/features/warehouse/documents/warehouse_documents_screen.dart';
import 'package:fscm_mobile/core/auth/session.dart';
import 'package:fscm_mobile/core/auth/user_role.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';

class PickTransport implements ApiTransport {
  final requests = <ApiRequest>[];
  int? failStatus;
  bool timeout = false;
  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    if (request.path.endsWith('/pick-pallet')) {
      if (timeout) throw const ApiException.timeout();
      if (failStatus != null) {
        return ApiResponse(
            statusCode: failStatus!,
            data: {'detail': 'Pallet contents changed'});
      }
      return const ApiResponse(statusCode: 200, data: {
        'document': {'id': 'doc', 'version': 8},
        'cartons': [],
        'lines': []
      });
    }
    if (request.path == '/warehouse-documents/doc') {
      return const ApiResponse(statusCode: 200, data: {
        'document': {
          'id': 'doc',
          'warehouseId': 'wh',
          'kind': 'Issue',
          'reason': 'Transfer',
          'status': 'Open',
          'version': 8
        }
      });
    }
    return const ApiResponse(statusCode: 200, data: {
      'id': 'p',
      'code': 'P',
      'warehouseId': 'wh',
      'contentToken': 'token',
      'cartons': [
        {'code': 'A', 'sku': 'SKU', 'batchCode': 'B1'},
        {'code': 'B', 'sku': 'SKU', 'batchCode': 'B2'},
        {'code': 'C', 'sku': 'SKU', 'batchCode': 'B2'}
      ]
    });
  }
}

Future<void> enterScan(WidgetTester tester, String button, String code) async {
  await tester.scrollUntilVisible(find.byKey(Key(button)), 150,
      scrollable: find.byType(Scrollable).first);
  await tester.tap(find.byKey(Key(button)));
  await tester.pumpAndSettle();
  // The scanner page also accepts hardware/manual input.
  await tester.enterText(find.byType(TextField).last, code);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

Future<PickTransport> mount(WidgetTester tester, String reason) async {
  final transport = PickTransport();
  final client = ApiClient(transport: transport, tokenReader: () => null);
  addTearDown(client.dispose);
  await tester.pumpWidget(ProviderScope(
      overrides: [
        warehousePalletsApiProvider
            .overrideWithValue(WarehousePalletsApi(client)),
        warehouseDocumentsApiProvider
            .overrideWithValue(WarehouseDocumentsApi(client)),
      ],
      child: MaterialApp(
          home: PalletPickerScreen(
              work: WarehouseWork({
        'document': {
          'id': 'doc',
          'kind': 'Issue',
          'reason': reason,
          'warehouseId': 'wh',
          'status': 'Open',
          'version': 7
        }
      })))));
  await tester.pumpAndSettle();
  return transport;
}

void main() {
  testWidgets('camera reports only one result while scan route closes',
      (tester) async {
    await mount(tester, 'Order');
    await tester.tap(find.byKey(const Key('scan-picking-pallet')));
    await tester.pumpAndSettle();
    final scanner = tester.widget<QrScanView>(find.byType(QrScanView));
    scanner.onCode('P');
    scanner.onCode('OTHER');
    await tester.pumpAndSettle();
    expect(find.byType(PalletPickerScreen), findsOneWidget);
    expect(find.byKey(const Key('confirm-pallet-pick')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('uncertain retry keeps the same operation and immutable payload',
      (tester) async {
    final transport = await mount(tester, 'Transfer');
    transport.timeout = true;
    await enterScan(tester, 'scan-picking-pallet', 'P');
    await tester.ensureVisible(find.byKey(const Key('confirm-pallet-pick')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-pallet-pick')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận lấy hàng'));
    await tester.pumpAndSettle();
    final first = transport.requests.last.body as Map;
    expect(first['operationId'], isNotEmpty);
    expect(
        tester
            .widget<OutlinedButton>(
                find.byKey(const Key('scan-picking-pallet')))
            .onPressed,
        isNull);
    await tester.scrollUntilVisible(find.text('Thử lại thao tác lấy hàng'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Thử lại thao tác lấy hàng'));
    await tester.pumpAndSettle();
    transport.timeout = false;
    await tester.tap(find.text('Thử lại thao tác lấy hàng'));
    await tester.pumpAndSettle();
    expect(transport.requests.where((r) => r.path.endsWith('/pick-pallet')),
        hasLength(2));
    expect(transport.requests.last.body, first);
  });

  testWidgets(
      'conflict clears snapshot and next scan uses refreshed document version',
      (tester) async {
    final transport = await mount(tester, 'Order');
    transport.failStatus = 409;
    await enterScan(tester, 'scan-picking-pallet', 'P');
    await tester.ensureVisible(find.byKey(const Key('confirm-pallet-pick')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-pallet-pick')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận lấy hàng'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('confirm-pallet-pick')), findsNothing);
    expect(find.textContaining('Hãy quét lại pallet'), findsOneWidget);
    transport.failStatus = null;
    await enterScan(tester, 'scan-picking-pallet', 'P');
    await tester.ensureVisible(find.byKey(const Key('confirm-pallet-pick')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-pallet-pick')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận lấy hàng'));
    await tester.pumpAndSettle();
    expect((transport.requests.last.body as Map)['expectedVersion'], 8);
  });

  for (final kind in ['Picking', 'Issue', 'Receipt', 'Request']) {
    for (final reason in ['Order', 'Transfer']) {
      testWidgets(
          '$reason $kind exposes pallet picking only for open issue work',
          (tester) async {
        final transport = PickTransport();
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
          }
        });
        await tester.pumpWidget(ProviderScope(overrides: [
          currentUserProvider.overrideWithValue(const AppUser(
              id: 'keeper',
              fullName: 'Keeper',
              phone: '',
              role: UserRole.warehouseKeeper,
              warehouseIds: ['wh'])),
          warehouseDocumentProvider('doc').overrideWith((ref) async => work),
          warehouseDocumentsProvider.overrideWith((ref) async => [work]),
          warehouseNamesProvider
              .overrideWith((ref) async => {'wh': 'Warehouse'}),
          warehouseDocumentsApiProvider
              .overrideWithValue(WarehouseDocumentsApi(client)),
        ], child: const MaterialApp(home: WarehouseDocumentScreen(id: 'doc'))));
        await tester.pumpAndSettle();
        if (kind == 'Issue' || kind == 'Picking') {
          expect(find.byKey(const Key('open-pallet-picker')), findsOneWidget);
          expect(find.text('Quét carton thực tế'), findsOneWidget);
          await tester.tap(find.byKey(const Key('open-pallet-picker')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('scan-picking-pallet')), findsOneWidget);
        } else {
          expect(find.byKey(const Key('open-pallet-picker')), findsNothing);
        }
      });
    }
  }
  for (final reason in ['Order', 'Transfer']) {
    testWidgets('$reason full pallet previews all cartons before confirmation',
        (tester) async {
      final transport = await mount(tester, reason);
      await enterScan(tester, 'scan-picking-pallet', 'P');
      expect(find.textContaining('Lấy 3'), findsWidgets);
      expect(transport.requests.where((r) => r.method == 'POST'), isEmpty);
      await tester.ensureVisible(find.byKey(const Key('confirm-pallet-pick')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-pallet-pick')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận lấy hàng'));
      await tester.pumpAndSettle();
      expect((transport.requests.last.body as Map)['mode'], 'Full');
      expect((transport.requests.last.body as Map)['quantity'], 3);
    });
    testWidgets('$reason negative needs retained scans and sends complement',
        (tester) async {
      final transport = await mount(tester, reason);
      await enterScan(tester, 'scan-picking-pallet', 'P');
      await tester.tap(find.text('Lấy một phần'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('pallet-pick-quantity')), '2');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
          find.byKey(const Key('confirm-pallet-pick')), 150,
          scrollable: find.byType(Scrollable).first);
      expect(
          tester
              .widget<FilledButton>(
                  find.byKey(const Key('confirm-pallet-pick')))
              .onPressed,
          isNull);
      await enterScan(tester, 'scan-retained-carton', 'X');
      await tester.scrollUntilVisible(
          find.textContaining('không thuộc pallet'), -150,
          scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('không thuộc pallet'), findsOneWidget);
      await enterScan(tester, 'scan-retained-carton', 'B');
      await enterScan(tester, 'scan-retained-carton', 'B');
      await tester.scrollUntilVisible(find.textContaining('đã quét'), -150,
          scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('đã quét'), findsOneWidget);
      await tester.scrollUntilVisible(
          find.byKey(const Key('confirm-pallet-pick')), 150,
          scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(find.byKey(const Key('confirm-pallet-pick')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-pallet-pick')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận lấy hàng'));
      await tester.pumpAndSettle();
      expect(
          (transport.requests.last.body as Map)['excludedCartonCodes'], ['B']);
      expect((transport.requests.last.body as Map)['quantity'], 2);
    });
  }
}
