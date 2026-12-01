import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/core/auth/session.dart';
import 'package:fscm_mobile/core/auth/user_role.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/core/network/network_monitor.dart';
import 'package:fscm_mobile/data/local/app_database.dart';
import 'package:fscm_mobile/data/local/daos/sync_state_dao.dart';
import 'package:fscm_mobile/data/local/local_providers.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/data/repositories/order_configuration_repository.dart';

class _MemoryState extends SyncStateDao {
  _MemoryState() : super(AppDatabase());
  final values = <String, String>{};
  @override
  Future<String?> get(String key) async => values[key];
  @override
  Future<void> set(String key, String value) async => values[key] = value;
}

class _Network extends StateNotifier<NetworkState> implements NetworkMonitor {
  _Network() : super(const NetworkState(deviceOnline: true));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DelayedTransport implements ApiTransport {
  final result = Completer<ApiResponse>();
  @override
  Future<ApiResponse> send(ApiRequest request) => result.future;
}

void main() {
  testWidgets('logging out during preparation still rejects the old response',
      (tester) async {
    final transport = _DelayedTransport();
    final client = ApiClient(transport: transport, tokenReader: () => 'token');
    final state = _MemoryState();
    final user = StateProvider<AppUser?>((ref) => const AppUser(
        id: 'sales', fullName: 'Sales', phone: '', role: UserRole.sales));
    final container = ProviderContainer(overrides: [
      currentUserProvider.overrideWith((ref) => ref.watch(user)),
      apiClientProvider.overrideWithValue(client),
      syncStateDaoProvider.overrideWithValue(state),
      networkMonitorProvider.overrideWith((ref) => _Network()),
    ]);
    addTearDown(container.dispose);
    addTearDown(client.dispose);
    final request = container.read(orderStepProvider.future);
    // A real account change invalidates the old provider; Riverpod may cancel
    // its future before requireSession can return a business exception.
    final expectation = expectLater(
        request, throwsA(anyOf(isA<ApiException>(), isA<StateError>())));
    await tester.pump();
    container.read(user.notifier).state = null;
    await tester.pump();
    transport.result.complete(const ApiResponse(statusCode: 200, data: [
      {'key': 'order.order_step_cartons', 'isActive': true, 'value': 2}
    ]));
    await tester.pumpAndSettle();
    await expectation;
    expect(state.values, isEmpty);
  });

  testWidgets(
      'background step preparation survives frames without a screen listener',
      (tester) async {
    final transport = _DelayedTransport();
    final client = ApiClient(transport: transport, tokenReader: () => 'token');
    final state = _MemoryState();
    final container = ProviderContainer(overrides: [
      currentUserProvider.overrideWithValue(const AppUser(
          id: 'sales', fullName: 'Sales', phone: '', role: UserRole.sales)),
      apiClientProvider.overrideWithValue(client),
      syncStateDaoProvider.overrideWithValue(state),
      networkMonitorProvider.overrideWith((ref) => _Network()),
    ]);
    addTearDown(container.dispose);
    addTearDown(client.dispose);
    final request = container.read(orderStepProvider.future);
    final expectation = expectLater(request, completion(2));
    // Just like refreshSnapshot: no order screen is watching this provider yet.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    transport.result.complete(const ApiResponse(statusCode: 200, data: [
      {'key': 'order.order_step_cartons', 'isActive': true, 'value': 2}
    ]));
    await tester.pumpAndSettle();
    await expectation;
    expect(state.values['order_step.v1.sales'], '2');
  });
}
