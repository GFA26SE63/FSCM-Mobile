import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/features/sales/orders/widgets/order_product_filters.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/app_select.dart';

void main() {
  testWidgets(
      'filters apply together; closing preserves the previous selection',
      (tester) async {
    String? appliedCategory;
    OrderProductSort? appliedSort;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: OrderProductFilters(
        categories: const ['Sữa', 'Đồ uống'],
        category: '',
        sort: OrderProductSort.sku,
        onApply: (category, sort) {
          appliedCategory = category;
          appliedSort = sort;
        },
      ),
    )));
    await tester.tap(find.byIcon(AppIcons.filter));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'UỐNG');
    await tester.pumpAndSettle();
    expect(find.text('Sữa'), findsNothing);
    await tester.tap(find.text('Đồ uống').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Đóng'));
    await tester.pumpAndSettle();
    expect(appliedCategory, isNull);

    await tester.tap(find.byIcon(AppIcons.filter));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Đồ');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đồ uống').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(AppSelect<OrderProductSort>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Giá cao đến thấp').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Áp dụng'));
    await tester.pumpAndSettle();
    expect(appliedCategory, 'Đồ uống');
    expect(appliedSort, OrderProductSort.priceHighToLow);
    expect(tester.takeException(), isNull);
  });
}
