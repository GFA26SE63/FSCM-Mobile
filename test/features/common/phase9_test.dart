import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/shared/widgets/chip_filter_bar.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/search_picker_field.dart';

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
    home: Scaffold(body: child),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFont);

  testWidgets('guidance is open normally and folds at text 2.0',
      (tester) async {
    const guide = GuideBanner(title: 'Quy trình', text: 'Gửi rồi chờ duyệt.');
    await _pump(tester, guide, 1);
    expect(find.text('Gửi rồi chờ duyệt.'), findsOneWidget);
    await _pump(tester, guide, 2);
    expect(find.text('Gửi rồi chờ duyệt.'), findsNothing);
    await tester.tap(find.text('Quy trình'));
    await tester.pumpAndSettle();
    expect(find.text('Gửi rồi chờ duyệt.'), findsOneWidget);
  });

  testWidgets('dialog actions: main one on top, apart, same width',
      (tester) async {
    await _pump(
        tester,
        AlertDialog(
          title: const Text('t'),
          actions: stackActions([
            TextButton(onPressed: () {}, child: const Text('Hủy')),
            FilledButton(onPressed: () {}, child: const Text('Lưu')),
          ]),
        ),
        1);
    final save = tester.getRect(find.byType(FilledButton));
    final cancel = tester.getRect(find.byType(TextButton));
    expect(cancel.top - save.bottom, greaterThanOrEqualTo(8));
    expect(cancel.width, save.width);
  });

  testWidgets('few filter chips start at the left edge', (tester) async {
    await _pump(
        tester,
        Column(children: [
          ChipFilterBar<int>(
              options: const [ChipOption(0, 'Tất cả'), ChipOption(1, 'Sữa')],
              selected: 0,
              onSelected: (_) {}),
        ]),
        1);
    expect(tester.getRect(find.byType(ChoiceChip).first).left, 16);
  });

  testWidgets('picker label is whole at text 2.0', (tester) async {
    await _pump(
        tester,
        SearchPickerField<String>(
            label: 'Đơn đã giao / đang nhận hàng',
            options: const ['a'],
            labelOf: (v) => v,
            onChanged: (_) {}),
        2);
    final decoration =
        tester.widget<InputDecorator>(find.byType(InputDecorator)).decoration;
    expect(decoration.labelText, isNull);
    expect(find.text('Đơn đã giao / đang nhận hàng'), findsOneWidget);
  });

  test('no English domain words or raw errors in Vietnamese UI text', () {
    final bad = <String>[];
    final words = RegExp(r'\b(allocation|scope|Retailer)\b');
    final vietnamese = RegExp('[à-ỹđĐ]');
    for (final file in Directory('lib/features')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].trimLeft().startsWith('//')) continue;
        for (final m in RegExp(r"'([^']*)'").allMatches(lines[i])) {
          final text = m[1]!.replaceAll(RegExp(r'\$\{[^}]*\}?|\$\w+'), '');
          if (vietnamese.hasMatch(text) && words.hasMatch(text)) {
            bad.add('${file.path}:${i + 1} $text');
          }
        }
      }
    }
    expect(bad, isEmpty);
    expect(
        File('lib/data/repositories/auth_repository.dart').readAsStringSync(),
        isNot(contains(r'thất bại: $e')));
  });
}
