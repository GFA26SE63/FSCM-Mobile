import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/core/auth/session.dart';
import 'package:fscm_mobile/core/auth/user_role.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/features/warehouse/pallets/pallet_management_screen.dart';
import 'package:fscm_mobile/features/warehouse/pallets/warehouse_pallets_api.dart';

class MoveTransport implements ApiTransport {
  MoveTransport({this.largeSource = false});
  final bool largeSource;
  final requests = <ApiRequest>[];
  bool timeout = false;
  int? failStatus;
  @override
  Future<ApiResponse> send(ApiRequest r) async {
    requests.add(r);
    if (r.method == 'POST') {
      if (timeout) throw const ApiException.timeout();
      if (failStatus != null) {
        return ApiResponse(
            statusCode: failStatus!,
            data: {'detail': 'Pallet contents changed'});
      }
    }
    if (r.path == '/warehouse-pallets' && r.method == 'GET') {
      return const ApiResponse(statusCode: 200, data: []);
    }
    final source = r.query?['code'] == 'SOURCE';
    return ApiResponse(statusCode: 200, data: {
      'id': source ? 'source' : 'target',
      'warehouseId': 'wh',
      'code': source ? 'SOURCE' : 'WPL-NEW',
      'contentToken': source ? 'source-token' : 'target-token',
      'cartons': source && largeSource
          ? List.generate(1001, (i) => {'code': 'C$i', 'batchCode': 'B'})
          : source
              ? [
                  {'code': 'A', 'batchCode': 'B1'},
                  {'code': 'B', 'batchCode': 'B2'}
                ]
              : []
    });
  }
}

Future<MoveTransport> mount(WidgetTester tester,
    {bool largeSource = false}) async {
  final transport = MoveTransport(largeSource: largeSource);
  final client = ApiClient(transport: transport, tokenReader: () => null);
  addTearDown(client.dispose);
  await tester.pumpWidget(ProviderScope(overrides: [
    currentUserProvider.overrideWithValue(const AppUser(
        id: 'k',
        fullName: 'K',
        phone: '',
        role: UserRole.warehouseKeeper,
        warehouseIds: ['wh'])),
    warehousePalletsApiProvider.overrideWithValue(WarehousePalletsApi(client)),
  ], child: const MaterialApp(home: PalletManagementScreen())));
  await tester.pumpAndSettle();
  return transport;
}

Future<void> confirm(WidgetTester tester) async {
  await tester.scrollUntilVisible(
      find.byKey(const Key('confirm-pallet-move')), 150,
      scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(find.byKey(const Key('confirm-pallet-move')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('confirm-pallet-move')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Xác nhận chuyển thùng'));
  await tester.pumpAndSettle();
}

Future<void> scan(WidgetTester tester, String key, String code) async {
  await tester.scrollUntilVisible(find.byKey(Key(key)), 150,
      scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).last, code);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
      'large source keeps target scanner reachable and blocks merge all over 1000',
      (tester) async {
    await mount(tester, largeSource: true);
    await scan(tester, 'scan-source-pallet', 'SOURCE');
    await scan(tester, 'scan-target-pallet', 'WPL-NEW');
    await tester.scrollUntilVisible(find.byType(CheckboxListTile), 150,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
        find.byKey(const Key('confirm-pallet-move')), 150,
        scrollable: find.byType(Scrollable).first);
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('confirm-pallet-move')))
            .onPressed,
        isNull);
    expect(
        find.textContaining('Mỗi lần chỉ chuyển tối đa 1000'), findsOneWidget);
  });
  testWidgets(
      'merge all uses both scanned snapshots and clears them on conflict',
      (tester) async {
    final transport = await mount(tester);
    await scan(tester, 'scan-source-pallet', 'SOURCE');
    await scan(tester, 'scan-target-pallet', 'WPL-NEW');
    await tester.scrollUntilVisible(find.byType(CheckboxListTile), 150,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    transport.failStatus = 409;
    await confirm(tester);
    final body = transport.requests
        .firstWhere((r) => r.path == '/warehouse-pallets/move')
        .body as Map;
    expect(body['moveAll'], true);
    expect(body['cartonCodes'], []);
    expect(body['sourceToken'], 'source-token');
    expect(body['destinationToken'], 'target-token');
    expect(find.textContaining('Hãy quét lại pallet nguồn và đích'),
        findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('confirm-pallet-move')))
            .onPressed,
        isNull);
    expect(find.byType(CheckboxListTile), findsNothing);
  });

  testWidgets(
      'unassigned cartons send null source and retry exact move payload',
      (tester) async {
    final transport = await mount(tester);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await scan(tester, 'scan-target-pallet', 'WPL-NEW');
    await scan(tester, 'scan-moving-carton', 'A');
    transport.timeout = true;
    await confirm(tester);
    final first = transport.requests.last.body as Map;
    expect(first['sourceCode'], isNull);
    expect(first['sourceToken'], isNull);
    expect(first['cartonCodes'], ['A']);
    expect(first['operationId'], isNotEmpty);
    await tester.scrollUntilVisible(find.text('Thử lại thao tác pallet'), 150,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Thử lại thao tác pallet'));
    await tester.pumpAndSettle();
    transport.timeout = false;
    await tester.tap(find.text('Thử lại thao tác pallet'));
    await tester.pumpAndSettle();
    final calls = transport.requests
        .where((r) => r.path == '/warehouse-pallets/move')
        .toList();
    expect(calls, hasLength(2));
    expect(calls.last.body, first);
  });

  testWidgets('uncertain empty pallet creation retries same operation',
      (tester) async {
    final transport = await mount(tester);
    transport.timeout = true;
    await tester.scrollUntilVisible(
        find.byKey(const Key('create-target-pallet')), 150,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(const Key('create-target-pallet')));
    await tester.pumpAndSettle();
    final first = transport.requests.last.body;
    await tester.scrollUntilVisible(find.text('Thử lại thao tác pallet'), 150,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Thử lại thao tác pallet'));
    await tester.pumpAndSettle();
    transport.timeout = false;
    await tester.tap(find.text('Thử lại thao tác pallet'));
    await tester.pumpAndSettle();
    final calls = transport.requests
        .where((r) => r.path == '/warehouse-pallets' && r.method == 'POST')
        .toList();
    expect(calls, hasLength(2));
    expect(calls.last.body, first);
  });
  testWidgets(
      'split scans source, creates target and moves only selected carton',
      (tester) async {
    final transport = MoveTransport();
    final client = ApiClient(transport: transport, tokenReader: () => null);
    addTearDown(client.dispose);
    await tester.pumpWidget(ProviderScope(overrides: [
      currentUserProvider.overrideWithValue(const AppUser(
          id: 'k',
          fullName: 'K',
          phone: '',
          role: UserRole.warehouseKeeper,
          warehouseIds: ['wh'])),
      warehousePalletsApiProvider
          .overrideWithValue(WarehousePalletsApi(client)),
    ], child: const MaterialApp(home: PalletManagementScreen())));
    await tester.pumpAndSettle();
    await scan(tester, 'scan-source-pallet', 'SOURCE');
    await tester.scrollUntilVisible(
        find.byKey(const Key('create-target-pallet')), 150,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(const Key('create-target-pallet')));
    await tester.pumpAndSettle();
    expect(find.textContaining('WPL-NEW'), findsWidgets);
    expect(transport.requests.where((r) => r.path == '/warehouse-pallets/move'),
        isEmpty);
    await tester.scrollUntilVisible(
        find.byKey(const Key('scan-moving-carton')), 150,
        scrollable: find.byType(Scrollable).first);
    expect(
        tester
            .widget<OutlinedButton>(find.byKey(const Key('scan-moving-carton')))
            .onPressed,
        isNull);
    await scan(tester, 'scan-target-pallet', 'WPL-NEW');
    await scan(tester, 'scan-moving-carton', 'A');
    await tester.scrollUntilVisible(
        find.byKey(const Key('confirm-pallet-move')), 150,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const Key('confirm-pallet-move')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-pallet-move')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận chuyển thùng'));
    await tester.pumpAndSettle();
    final body = transport.requests
        .firstWhere((r) => r.path == '/warehouse-pallets/move')
        .body as Map;
    expect(body['sourceCode'], 'SOURCE');
    expect(body['destinationCode'], 'WPL-NEW');
    expect(body['sourceToken'], 'source-token');
    expect(body['destinationToken'], 'target-token');
    expect(body['cartonCodes'], ['A']);
    expect(body['moveAll'], false);
  });
}
