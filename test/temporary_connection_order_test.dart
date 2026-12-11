import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:fscm_mobile/core/auth/session.dart';
import 'package:fscm_mobile/core/auth/user_role.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/core/network/network_monitor.dart';
import 'package:fscm_mobile/data/local/app_database.dart';
import 'package:fscm_mobile/data/local/daos/offline_order_dao.dart';
import 'package:fscm_mobile/data/local/local_providers.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/offline_order.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/features/sales/sync/sync_queue_screen.dart';
import 'package:fscm_mobile/sync/sync_queue_logic.dart';
import 'package:fscm_mobile/sync/sync_service.dart';
import 'fixtures/offline_submission_fixture.dart';
import 'fixtures/mobile_snapshot_fixture.dart';
import 'package:fscm_mobile/data/models/sync_snapshot.dart';
import 'package:fscm_mobile/data/repositories/catalog_repository.dart';
import 'package:fscm_mobile/data/repositories/order_configuration_repository.dart';
import 'package:fscm_mobile/features/sales/orders/order_create_screen.dart';
import 'package:fscm_mobile/features/sales/orders/order_confirm_sheet.dart';
import 'package:fscm_mobile/data/remote/orders_api.dart';
import 'package:fscm_mobile/shared/widgets/quantity_stepper.dart';

class _Online implements Connectivity {
  _Online({this.online = true});
  final bool online;
  final events = StreamController<List<ConnectivityResult>>.broadcast();
  @override
  Future<List<ConnectivityResult>> checkConnectivity() async =>
      [online ? ConnectivityResult.wifi : ConnectivityResult.none];
  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => events.stream;
}

class _NoRefresh extends StateNotifier<SyncState> implements SyncService {
  _NoRefresh() : super(const SyncState());
  @override
  Future<void> refreshSnapshot() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Transport implements ApiTransport {
  num quantity = 6;
  int checks = 0;
  final paths = <String>[];
  final bodies = <Object?>[];
  final revisions = <ApiRequest>[];
  Future<void> Function()? beforePost;
  @override
  Future<ApiResponse> send(ApiRequest request) async {
    paths.add(request.path);
    if (request.path.endsWith('/revise-shortage')) {
      revisions.add(request);
      return const ApiResponse(statusCode: 200, data: {
        'id': 'original-order',
        'orderCode': 'DH-ORIGINAL',
        'status': 'Allocating',
        'createdAt': '2026-12-01T01:00:00Z',
        'finalAmount': 1000,
      });
    }
    if (request.path == '/orders/availability') {
      checks++;
      return ApiResponse(statusCode: 200, data: {
        'items': [
          {'sku': 'SKU001', 'eligibleQuantity': quantity},
          if (((request.body as Map)['productIds'] as List).length > 1)
            {'sku': 'SKU002', 'eligibleQuantity': quantity}
        ],
      });
    }
    if (request.path == '/orders/sync') {
      await beforePost?.call();
      bodies.add(request.body);
      if (bodies.length == 1) return const ApiResponse(statusCode: 503);
      return const ApiResponse(statusCode: 201, data: {
        'id': '44444444-4444-4444-8444-444444444444',
        'orderCode': 'DH-1',
        'status': 'OutOfStock',
        'createdAt': '2026-12-01T01:00:00Z',
        'finalAmount': 1000,
      });
    }
    return const ApiResponse(statusCode: 503);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
      'shortage revision survives storage and retries the same order and version',
      () async {
    final json = submissionDraft().payload.toJson()
      ..['revisionOrderId'] = 'original-order'
      ..['revisionExpectedVersion'] = 7
      ..['serverBaseUrl'] = 'https://test.invalid';
    final payload = OfflineOrderPayload.fromJson(
        jsonDecode(jsonEncode(json)) as Map<String, dynamic>);
    final transport = _Transport();
    final client = ApiClient(transport: transport, tokenReader: () => 'token');
    addTearDown(client.dispose);
    final api = OrdersApi(client);
    final first = await api.submitOffline(payload);
    await api.submitOffline(OfflineOrderPayload.fromJson(payload.toJson()));
    expect(first.serverOrder!.id, 'original-order');
    expect(transport.revisions.map((request) => request.path),
        everyElement('/orders/original-order/revise-shortage'));
    expect(transport.revisions, hasLength(2));
    expect(transport.revisions.first.body, payload.toRequestJson());
    expect(transport.revisions.last.body, transport.revisions.first.body);
    expect((transport.revisions.first.body as Map)['expectedVersion'], 7);
    expect(payload.serverBaseUrl, 'https://test.invalid');
  });
  testWidgets('Retailer quantity edits leave server availability unchanged',
      (tester) async {
    final raw = mobileSnapshotFixture();
    (raw['retailers'] as List).removeLast();
    (raw['prices'] as List).first['effectiveFrom'] = '2020-01-01T00:00:00Z';
    (raw['prices'] as List).first['effectiveTo'] = '2099-01-01T00:00:00Z';
    final catalog = CatalogData.fromSnapshot(SyncSnapshot.fromJson(raw));
    final transport = _Transport()..quantity = 200;
    final client = ApiClient(transport: transport, tokenReader: () => 'token');
    final network = _Online();
    addTearDown(client.dispose);
    addTearDown(network.events.close);

    await tester.pumpWidget(ProviderScope(overrides: [
      currentUserProvider.overrideWithValue(const AppUser(
          id: 'r-user',
          fullName: 'Điểm bán',
          phone: '',
          role: UserRole.retailer,
          permissions: ['mobile-rt-order-create'])),
      apiClientProvider.overrideWithValue(client),
      catalogProvider.overrideWith((ref) async => catalog),
      orderStepProvider.overrideWith((ref) async => 1),
      syncServiceProvider.overrideWith((ref) => _NoRefresh()),
      networkMonitorProvider
          .overrideWith((ref) => NetworkMonitor(connectivity: network)),
    ], child: const MaterialApp(home: OrderCreateScreen())));
    await tester.pumpAndSettle();
    final stock = find.byKey(const ValueKey('available-stock-SKU001'));
    expect(tester.widget<Text>(stock).data, 'Có thể cấp: 200 thùng');
    expect(transport.checks, 1);
    final initialRequests = List<String>.of(transport.paths);

    final add = find.byIcon(Icons.add).first;
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    final stepper = find.byType(QuantityStepper).first;
    expect(tester.widget<QuantityStepper>(stepper).value, 2);
    expect(tester.widget<Text>(stock).data, 'Có thể cấp: 200 thùng');
    expect(find.text('Có thể cấp: 198 thùng'), findsNothing);
    await tester.tap(find.byIcon(Icons.remove).first);
    await tester.pumpAndSettle();
    expect(tester.widget<QuantityStepper>(stepper).value, 1);
    expect(tester.widget<Text>(stock).data, 'Có thể cấp: 200 thùng');
    expect(transport.paths, initialRequests);
  });

  testWidgets('Retailer can send from confirmation only while online',
      (tester) async {
    final raw = mobileSnapshotFixture();
    (raw['retailers'] as List).removeLast();
    (raw['prices'] as List).first['effectiveFrom'] = '2020-01-01T00:00:00Z';
    (raw['prices'] as List).first['effectiveTo'] = '2099-01-01T00:00:00Z';
    final catalog = CatalogData.fromSnapshot(SyncSnapshot.fromJson(raw));
    final network = _Online(online: false);
    addTearDown(network.events.close);
    await tester.pumpWidget(ProviderScope(overrides: [
      currentUserProvider.overrideWithValue(const AppUser(
          id: 'r-user',
          fullName: 'Điểm bán',
          phone: '',
          role: UserRole.retailer,
          permissions: ['mobile-rt-order-create'])),
      catalogProvider.overrideWith((ref) async => catalog),
      orderStepProvider.overrideWith((ref) async => 1),
      syncServiceProvider.overrideWith((ref) => _NoRefresh()),
      networkMonitorProvider
          .overrideWith((ref) => NetworkMonitor(connectivity: network)),
    ], child: const MaterialApp(home: OrderCreateScreen())));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byIcon(Icons.add), 200,
        scrollable: find.byType(Scrollable).first);
    final addProduct = find.byIcon(Icons.add).first;
    await tester.ensureVisible(addProduct);
    await tester.pumpAndSettle();
    await tester.tap(addProduct);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xem giỏ & đặt hàng'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Gửi yêu cầu đặt hàng'), 250,
        scrollable: find.descendant(
            of: find.byType(OrderConfirmSheet),
            matching: find.byType(Scrollable)));
    final sendButton =
        find.widgetWithText(FilledButton, 'Gửi yêu cầu đặt hàng');
    expect(tester.widget<FilledButton>(sendButton).onPressed, isNull);
    expect(find.text('Lưu bản nháp trên máy'), findsNothing);
    network.events.add([ConnectivityResult.wifi]);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(sendButton).onPressed, isNotNull);

    network.events.add([ConnectivityResult.none]);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(sendButton).onPressed, isNull);
    expect(find.text('Lưu bản nháp trên máy'), findsNothing);
    expect(find.text('Điểm bán cần kết nối mạng để gửi đơn.'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  for (final role in [UserRole.sales, UserRole.retailer]) {
    test(
        '$role shortage keeps editable draft; unknown POST replays without stock precheck',
        () async {
      final name =
          'temporary_${role.name}_${DateTime.now().microsecondsSinceEpoch}.db';
      final db = AppDatabase(databaseName: name);
      final dao = OfflineOrderDao(db);
      final transport = _Transport();
      final client =
          ApiClient(transport: transport, tokenReader: () => 'token');
      final network = _Online();
      final user = AppUser(
          id: 'owner',
          fullName: 'Người đặt',
          phone: '',
          role: role,
          permissions: [
            role == UserRole.sales
                ? 'mobile-sales-sync'
                : 'mobile-rt-order-create'
          ]);
      final container = ProviderContainer(overrides: [
        currentUserProvider.overrideWithValue(user),
        appDatabaseProvider.overrideWithValue(db),
        apiClientProvider.overrideWithValue(client),
        networkMonitorProvider
            .overrideWith((ref) => NetworkMonitor(connectivity: network)),
      ]);
      addTearDown(() async {
        container.dispose();
        client.dispose();
        await network.events.close();
        await db.close();
        await deleteDatabase(p.join(await getDatabasesPath(), name));
      });
      final entry = submissionDraft();
      await dao.insert(entry, ownerId: user.id);
      final service = container.read(syncServiceProvider.notifier);
      if (role == UserRole.retailer) {
        expect(canManageOrderDrafts(user), isFalse);
        expect(await service.sendDraft(entry.clientRequestId), isFalse);
        expect(transport.bodies, isEmpty);
        return;
      }
      expect(canManageOrderDrafts(user), isTrue);
      expect(await service.sendDraft(entry.clientRequestId), isFalse);
      final shortage =
          (await dao.byId(entry.clientRequestId, ownerId: user.id))!;
      expect(SyncQueueLogic.canEdit(shortage), isTrue);
      expect(shortage.error, contains('hiện có 6'));
      expect(transport.bodies, isEmpty);
      transport.quantity = 10;
      transport.beforePost = () async {
        final persisted =
            (await dao.byId(entry.clientRequestId, ownerId: user.id))!;
        expect(persisted.status, SyncStatus.syncing);
        expect(SyncQueueLogic.canEdit(persisted), isFalse);
      };
      expect(await service.sendDraft(entry.clientRequestId), isFalse);
      final uncertain =
          (await dao.byId(entry.clientRequestId, ownerId: user.id))!;
      expect(SyncQueueLogic.canEdit(uncertain), isFalse);
      final checks = transport.checks;
      transport.quantity =
          0; // Could be reserved by the interrupted request itself.
      expect(await service.sendDraft(entry.clientRequestId), isTrue);
      expect(transport.checks, checks);
      expect(jsonEncode(transport.bodies[0]), jsonEncode(transport.bodies[1]));
      final received =
          (await dao.byId(entry.clientRequestId, ownerId: user.id))!;
      expect(received.status, SyncStatus.synced);
      expect(received.serverOrder!.status, OrderStatus.outOfStock);
    });
  }

  testWidgets('draft page has two tabs and no bulk catalog sync button',
      (tester) async {
    final network = _Online();
    addTearDown(network.events.close);
    await tester.pumpWidget(ProviderScope(overrides: [
      currentUserProvider.overrideWithValue(null),
      offlineQueueProvider.overrideWith((ref) async => <OfflineOrder>[]),
      networkMonitorProvider
          .overrideWith((ref) => NetworkMonitor(connectivity: network)),
    ], child: const MaterialApp(home: SyncQueueScreen())));
    await tester.pumpAndSettle();
    expect(find.byType(Tab), findsNWidgets(2));
    expect(find.text('Chưa gửi (0)'), findsOneWidget);
    expect(find.text('Cập nhật dữ liệu đồng bộ'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
