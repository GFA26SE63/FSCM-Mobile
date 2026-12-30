import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_transport.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/features/sales/kpi/widgets/monthly_goals.dart';

class _Transport implements ApiTransport {
  _Transport(this.rows);
  final List<Map<String, dynamic>> rows;
  @override
  Future<ApiResponse> send(ApiRequest request) async =>
      ApiResponse(statusCode: 200, data: rows);
}

Future<void> _pump(WidgetTester tester, List<Map<String, dynamic>> rows) async {
  final client =
      ApiClient(transport: _Transport(rows), tokenReader: () => null);
  addTearDown(client.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      currentUserProvider.overrideWithValue(null),
      apiClientProvider.overrideWithValue(client),
    ],
    child: const MaterialApp(home: Scaffold(body: MonthlyGoals())),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('monthly goals renders each group row', (tester) async {
    await _pump(tester, [
      {
        'groupName': 'Nhóm Mẫu',
        'revenue': 1000000,
        'revenueTarget': 2000000,
        'revenueAttainment': 0.5,
        'submittedRetailers': 3,
        'approvedRetailers': 2,
        'approvedRetailerTarget': null,
        'referralAttainment': null,
      }
    ]);
    expect(tester.takeException(), isNull);
    expect(find.text('Nhóm Mẫu'), findsOneWidget);
  });

  testWidgets('month picker changes the shown month', (tester) async {
    await _pump(tester, []);
    await tester.tap(find.textContaining('▾'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Năm trước'));
    await tester.pumpAndSettle();
    final year =
        tester.widget<Text>(find.textContaining('Năm ')).data!.split(' ').last;
    await tester.tap(find.text('Tháng 3'));
    await tester.pumpAndSettle();
    expect(find.text('Tháng 3/$year ▾'), findsOneWidget);
  });

  testWidgets('monthly goals shows the empty message', (tester) async {
    await _pump(tester, []);
    expect(tester.takeException(), isNull);
    expect(find.text('Chưa có dữ liệu cho tháng này.'), findsOneWidget);
  });
}
