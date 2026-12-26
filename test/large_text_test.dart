import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/data/models/loyalty.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/features/retailer/loyalty/widgets/loyalty_ledger_tile.dart';
import 'package:fscm_mobile/features/sales/orders/sales_orders_screen.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/shared/widgets/payos_checkout_result_page.dart';

import 'fixtures/loyalty_fixture.dart';

/// U02: at large text, values move under their labels instead of being
/// squeezed beside them.
Future<void> _pump(WidgetTester tester, Widget home, double scale) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 900);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
    theme: buildAppTheme(),
    builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!),
    home: home,
  )));
  await tester.pump();
}

bool _below(WidgetTester tester, String value, String label) =>
    tester.getTopLeft(find.text(value)).dy >=
    tester.getBottomLeft(find.text(label)).dy;

void main() {
  for (final scale in <double>[1.0, 2.0]) {
    final large = scale > 1.3;

    testWidgets('KvRow stacks only at large text (x$scale)', (tester) async {
      await _pump(
          tester, const Scaffold(body: KvRow('Còn phải trả', '12 VND')), scale);
      expect(_below(tester, '12 VND', 'Còn phải trả'), large);
    });

    testWidgets('sales order tile stacks date and amount (x$scale)',
        (tester) async {
      final order = Order.fromJson(<String, dynamic>{
        'id': 'o1',
        'orderCode': 'DH-001057',
        'status': 'Picking',
        'createdAt': '2026-12-24T12:00:00+07:00',
        'finalAmount': 12345678,
      });
      await _pump(
          tester,
          Scaffold(body: ListView(children: [SalesOrderTile(order: order)])),
          scale);
      expect(_below(tester, '12.345.678 VND', '24/12/2026 12:00'), large);
    });

    testWidgets('ledger tile moves points under the date (x$scale)',
        (tester) async {
      final entry = PointLedgerEntry.fromJson(
          loyaltyLedgerFixture(type: 'Earn', points: 987654));
      await _pump(
          tester,
          Scaffold(body: ListView(children: [LoyaltyLedgerTile(entry: entry)])),
          scale);
      final date = tester.getBottomLeft(find.textContaining('/2026')).dy;
      expect(tester.getTopLeft(find.text('+987654 điểm')).dy >= date, large);
    });
  }

  testWidgets('PayOS amount stays on one line at large text', (tester) async {
    await _pump(
        tester,
        PayOsCheckoutResultPage(
          checkoutUrl: '',
          initial: const PayOsCheckoutSnapshot(
              state: PayOsCheckoutState.paid,
              amount: 987654321,
              summary: 'Đơn DH-1'),
          homeRoute: '/home',
          reviewRoute: '/order',
          reviewLabel: 'Xem lại',
          openUrl: (_) async => true,
          refresh: () async => const PayOsCheckoutSnapshot(
              state: PayOsCheckoutState.paid,
              amount: 987654321,
              summary: 'Đơn DH-1'),
          onTerminal: () {},
        ),
        2.0);
    final paragraph = tester.renderObject<RenderParagraph>(find.descendant(
        of: find.text('987.654.321 VND'), matching: find.byType(RichText)));
    final boxes = paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: 15));
    expect(boxes.map((b) => b.top).toSet(), hasLength(1));
  });
}
