import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/money.dart';
import 'package:fscm_mobile/data/models/debt_checkout.dart';
import 'package:fscm_mobile/data/models/receivable.dart';
import 'package:fscm_mobile/data/repositories/loyalty_repository.dart';
import 'package:fscm_mobile/data/repositories/finance_repository.dart';
import 'package:fscm_mobile/features/retailer/payments/payments_screen.dart';

import 'fixtures/app_font.dart';

class _PendingFinance implements FinanceRepository {
  _PendingFinance(this.blocking);

  final DebtCheckout blocking;

  @override
  Future<DebtCheckout> createDebtCheckout({
    required bool payAll,
    required List<String> paymentIds,
    required String operationKey,
  }) async =>
      throw const ApiException(kind: ApiErrorKind.conflict, message: 'pending');

  @override
  Future<List<DebtCheckout>> pendingDebtCheckouts() async => [blocking];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// True when the whole string is painted on a single line.
bool _oneLine(WidgetTester tester, Finder finder) {
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  final length = paragraph.text.toPlainText().length;
  return paragraph
          .getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: length))
          .map((box) => box.top.round())
          .toSet()
          .length ==
      1;
}

void main() {
  setUpAll(loadAppFont);

  for (final (name, size, scale, codes, amount) in [
    (
      'long codes and a large amount at 320x640 x2.0',
      const Size(320, 640),
      2.0,
      ['DH-20261227-000001', 'DH-20261227-000002'],
      987654321000,
    ),
    (
      'an everyday amount at 360x780 x1.0',
      const Size(360, 780),
      1.0,
      ['DH-000001'],
      1250000
    ),
  ]) {
    testWidgets('pending checkout dialog shows $name', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final debt = Receivable.fromJson({
        'paymentId': 'payment-1',
        'orderId': 'order-1',
        'orderCode': codes.first,
        'method': 'Credit',
        'status': 'Unpaid',
        'adjustedAmount': amount,
        'confirmedAmount': 0,
        'outstandingAmount': amount,
      });
      final checkout = DebtCheckout.fromJson({
        'id': 'checkout-1',
        'status': 'Pending',
        'amount': amount,
        'checkoutUrl': 'https://pay.example.test/checkout-1',
        'allocations': [
          for (final code in codes)
            {'paymentId': 'payment-1', 'orderCode': code, 'amount': amount},
        ],
      });
      await tester.pumpWidget(ProviderScope(
        overrides: [
          retailerReceivablesProvider.overrideWith((ref, status) async =>
              ([debt]).where((r) => r.isPaid == (status == 'Paid')).toList()),
          complaintsProvider.overrideWith((ref) async => const []),
          financeRepositoryProvider
              .overrideWithValue(_PendingFinance(checkout)),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!),
          home: const PaymentsScreen(),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trả toàn bộ công nợ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thanh toán với PayOS'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final dialog = find.byType(AlertDialog);
      final orders =
          find.descendant(of: dialog, matching: find.text(codes.join(', ')));
      final money = find.descendant(
          of: dialog, matching: find.text(Money.format(amount)));
      expect(orders, findsOneWidget);
      expect(money, findsOneWidget);
      // Digits of the amount stay together and inside the dialog.
      expect(_oneLine(tester, money), isTrue);
      final bounds = tester.getRect(
          find.descendant(of: dialog, matching: find.byType(Material)).first);
      expect(tester.getRect(money).right, lessThanOrEqualTo(bounds.right));
      expect(tester.getRect(money).left, greaterThanOrEqualTo(bounds.left));

      for (final label in [
        'Tiếp tục giao dịch cũ',
        'Hủy giao dịch cũ và tạo mới',
        'Quay lại',
      ]) {
        expect(find.text(label).hitTestable(), findsOneWidget, reason: label);
      }
      await tester.tap(find.text('Quay lại'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
