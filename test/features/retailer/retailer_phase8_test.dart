import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fscm_mobile/data/remote/quotes_api.dart';
import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/core/utils/money.dart';
import 'package:fscm_mobile/data/models/complaint.dart';
import 'package:fscm_mobile/data/models/receivable.dart';
import 'package:fscm_mobile/data/repositories/loyalty_repository.dart';
import 'package:fscm_mobile/data/repositories/finance_repository.dart';
import 'package:fscm_mobile/features/retailer/orders/widgets/retailer_quote_panel.dart';
import 'package:fscm_mobile/features/retailer/payments/payments_screen.dart';
import 'package:fscm_mobile/features/sales/debts/debts_screen.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/widgets/money_text.dart';

import '../../fixtures/app_font.dart';
import '../../fixtures/retailer_order_fixture.dart';

Future<void> _pump(WidgetTester tester, Widget home, double scale,
    [List<Override> overrides = const []]) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = const Size(320, 640);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: buildAppTheme(),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: home,
    ),
  ));
  await tester.pumpAndSettle();
}

final _debt = Receivable.fromJson(<String, dynamic>{
  'id': 'payment-1',
  'orderId': 'order-1',
  'orderCode': 'DH-000001',
  'status': 'Unpaid',
  'adjustedAmount': 98765432,
  'outstandingAmount': 98765432,
  'collectibleAmount': 98765432,
});

final _debts = <Override>[
  receivablesProvider.overrideWith((ref) async => [_debt]),
  complaintsProvider.overrideWith((ref) async => const <Complaint>[]),
];

void main() {
  setUpAll(loadAppFont);

  testWidgets('an amount never breaks between digits', (tester) async {
    await _pump(
        tester,
        const Scaffold(
          body: SizedBox(
              width: 200,
              child: MoneyText(197530864, style: TextStyle(fontSize: 24))),
        ),
        2);
    final text = find.text('197.530.864 VND');
    expect(tester.renderObject<RenderBox>(text).size.height, lessThan(80));
    expect(tester.getRect(text).right, lessThanOrEqualTo(200.5));
  });

  testWidgets('quote at text 2.0: actions stack, primary first',
      (tester) async {
    final order = retailerOrderFixture();
    final quote = retailerQuoteFixture();
    await _pump(
        tester,
        Scaffold(
            body:
                SingleChildScrollView(child: RetailerQuotePanel(order: order))),
        2,
        [
          orderQuotesProvider(order.id).overrideWith((ref) async => [quote])
        ]);
    final accept = tester.getRect(find.text('Chấp nhận báo giá'));
    final reject = tester.getRect(find.text('Từ chối báo giá'));
    expect(reject.top, greaterThan(accept.bottom));
    expect(
        find.ancestor(
            of: find.text(Money.format(quote.totalAmount)),
            matching: find.byType(MoneyText)),
        findsOneWidget);

    // Declining cannot be undone, so its confirmation is red.
    await tester.ensureVisible(find.text('Từ chối báo giá'));
    await tester.tap(find.text('Từ chối báo giá'));
    await tester.pumpAndSettle();
    final confirm = tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, 'Từ chối'));
    expect(confirm.style!.backgroundColor!.resolve({}), AppColors.danger);
    expect(tester.takeException(), isNull);
  });

  testWidgets('quote actions go away when it expires on screen',
      (tester) async {
    final order = retailerOrderFixture();
    final quote = retailerQuoteFixture(
        expiresAt: DateTime.now().add(const Duration(seconds: 1)));
    await _pump(
        tester,
        Scaffold(
            body:
                SingleChildScrollView(child: RetailerQuotePanel(order: order))),
        1,
        [
          orderQuotesProvider(order.id).overrideWith((ref) async => [quote])
        ]);
    expect(find.text('Chấp nhận báo giá'), findsOneWidget);
    // The quote compares with the real clock; its timer runs on test time.
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1200)));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Chấp nhận báo giá'), findsNothing);
    expect(find.text('Từ chối báo giá'), findsNothing);
    expect(find.textContaining('đã hết hạn'), findsOneWidget);
  });

  testWidgets('payments at text 2.0: a debt and both actions are in view',
      (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, const PaymentsScreen(), 2, _debts);
    expect(find.text('DH-000001').hitTestable(), findsOneWidget);
    expect(find.text('Trả các khoản đã chọn'), findsOneWidget);
    expect(find.text('Trả toàn bộ công nợ').hitTestable(), findsOneWidget);
    // TalkBack hears which debt the box selects and how much it is.
    expect(find.bySemanticsLabel(RegExp('DH-000001.*98.765.432 VND')),
        findsWidgets);
    // Search and filters are one tap away.
    await tester.tap(find.text('Tìm và lọc'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Quá hạn', skipOffstage: false), findsOneWidget);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('sales debts at text 2.0: a debt is in view', (tester) async {
    await _pump(tester, const DebtsScreen(), 2, _debts);
    expect(find.textContaining('DH-000001').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Cách thu nợ'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Hạn trả = ngày giao'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
