import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/features/common/auth/splash_screen.dart';
import 'package:fscm_mobile/features/sales/orders/widgets/order_product_filters.dart';
import 'package:fscm_mobile/shared/widgets/labeled_field.dart';
import 'package:fscm_mobile/shared/widgets/quantity_stepper.dart';

import '../fixtures/app_font.dart';

Future<void> _pump(WidgetTester tester, Widget home, [double scale = 1]) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = const Size(360, 780);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: buildAppTheme(),
    builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!),
    home: home,
  ));
  await tester.pump();
}

void main() {
  setUpAll(loadAppFont);

  for (final editable in [true, false]) {
    testWidgets('quantity stepper is labelled and 48 dp (editable: $editable)',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
          tester,
          Scaffold(
            body: Center(
              child: QuantityStepper(
                  value: 2,
                  editable: editable,
                  label: 'SKU001',
                  onChanged: (_) {}),
            ),
          ));
      expect(find.byTooltip('Giảm SKU001'), findsOneWidget);
      expect(find.byTooltip('Tăng SKU001'), findsOneWidget);
      expect(
          tester.getCenter(find.text('2')).dy,
          moreOrLessEquals(tester.getCenter(find.byTooltip('Tăng SKU001')).dy,
              epsilon: 1.5));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  }

  testWidgets('category filter buttons are labelled', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(
        tester,
        Scaffold(
          body: OrderProductFilters(
              categories: const ['Sữa'],
              category: '',
              sort: OrderProductSort.sku,
              onApply: (_, __) {}),
        ));
    await tester.tap(find.byTooltip('Lọc và sắp xếp sản phẩm'));
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('splash text has enough contrast', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, const ProviderScope(child: SplashScreen()));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });

  testWidgets('a long label moves above its field at text 1.3', (tester) async {
    Future<String?> inside(String label, double scale) async {
      await _pump(
          tester,
          Scaffold(
              body: LabeledField(label,
                  builder: (text) =>
                      TextField(decoration: InputDecoration(labelText: text)))),
          scale);
      return tester
          .widget<TextField>(find.byType(TextField))
          .decoration!
          .labelText;
    }

    expect(await inside('Hoặc nhập mã thủ công', 1.3), isNull);
    expect(await inside('Hoặc nhập mã thủ công', 1), isNotNull);
    expect(await inside('Lý do', 1.3), isNotNull);
  });
}
