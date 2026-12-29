import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/features/warehouse/stocktakes/stocktakes_screen.dart';
import 'package:fscm_mobile/features/warehouse/widgets/wk_widgets.dart';
import 'package:fscm_mobile/shared/widgets/app_select.dart';
import 'package:fscm_mobile/shared/widgets/labeled_field.dart';

import '../../fixtures/app_font.dart';

Future<void> _pump(WidgetTester tester, Widget child, double scale) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = const Size(320, 640);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: buildAppTheme(),
    builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: c!),
    home: Scaffold(
        body: ListView(padding: const EdgeInsets.all(16), children: [child])),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFont);

  test('stocktake errors never show the exception itself', () {
    expect(
        stocktakeError(const ApiException(
            kind: ApiErrorKind.server, message: 'Hệ thống đang bận.')),
        'Hệ thống đang bận.');
    expect(stocktakeError(const FormatException('Số không hợp lệ.')),
        'Số không hợp lệ.');
    expect(stocktakeError(StateError('boom')), isNot(contains('boom')));
  });

  testWidgets('a document code stays on one line at text 2.0', (tester) async {
    const code = 'PXNM-0000012345';
    await _pump(
        tester,
        WkDocumentCard(
            code: code, subtitle: 'Kho', statusLabel: 'Chờ', onTap: () {}),
        2);
    final text = tester.renderObject<RenderBox>(find.text(code));
    expect(text.size.height, lessThan(50));
    expect(tester.getRect(find.text(code)).right, lessThanOrEqualTo(320));
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('a labelled field keeps its whole label (x$scale)',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
          tester,
          LabeledField('Vị trí cách ly',
              builder: (label) =>
                  TextField(decoration: InputDecoration(labelText: label))),
          scale);
      expect(
          tester
              .widget<TextField>(find.byType(TextField))
              .decoration!
              .labelText,
          scale > 1.6 ? isNull : 'Vị trí cách ly');
      expect(find.bySemanticsLabel(RegExp('Vị trí cách ly')), findsOne);
      handle.dispose();
    });
  }

  testWidgets('a field note wraps instead of losing its rule', (tester) async {
    const note = 'Để trống = chưa đếm; 0 = không có hàng trong lô này';
    await _pump(tester,
        const TextField(decoration: InputDecoration(helperText: note)), 1);
    final text = tester.renderObject<RenderParagraph>(find.text(note));
    expect(text.didExceedMaxLines, isFalse);
  });

  testWidgets('a chosen value leaves no room for the hidden hint',
      (tester) async {
    Future<double> height(String? hint) async {
      await _pump(
          tester,
          AppSelectField<String>(
              key: ValueKey(hint),
              label: 'Kết quả',
              hint: hint,
              value: 'a',
              options: const {'a': 'Đạt'},
              onChanged: (_) {}),
          2);
      return tester.getSize(find.byType(InputDecorator)).height;
    }

    expect(await height('Chọn kết quả kiểm đếm cho carton này'),
        await height(null));
  });
}
