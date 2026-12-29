import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/app_select.dart';

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('shows the choice and changes it from a sheet (x$scale)',
        (tester) async {
      final handle = tester.ensureSemantics();
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      var value = 'new';
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => AppSelect<String>(
              label: 'Sắp xếp',
              icon: AppIcons.sort,
              value: value,
              options: const {'new': 'Đơn mới nhất', 'old': 'Đơn cũ nhất'},
              onChanged: (v) => setState(() => value = v),
            ),
          ),
        ),
      ));

      expect(find.text('Đơn mới nhất'), findsOneWidget);
      expect(find.text('Đơn cũ nhất'), findsNothing);
      expect(find.bySemanticsLabel('Sắp xếp: Đơn mới nhất'), findsOneWidget);
      expect(tester.getSize(find.byType(OutlinedButton)).height,
          greaterThanOrEqualTo(48));

      await tester.tap(find.byType(OutlinedButton));
      await tester.pumpAndSettle();
      expect(find.text('Sắp xếp'), findsOneWidget); // sheet title
      // The current choice carries a check mark, not colour alone.
      expect(find.byIcon(AppIcons.check), findsOneWidget);

      await tester.tap(find.text('Đơn cũ nhất'));
      await tester.pumpAndSettle();
      expect(value, 'old');
      expect(find.byType(BottomSheet), findsNothing);
      expect(tester.takeException(), isNull);
      handle.dispose();
    });
  }

  testWidgets('a filter names itself, offers "all" (null) and can be disabled',
      (tester) async {
    String? value = 'open';
    var enabled = true;
    late StateSetter update;
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: StatefulBuilder(builder: (context, setState) {
          update = setState;
          return AppSelect<String?>(
            label: 'Trạng thái',
            icon: AppIcons.filter,
            showLabel: true,
            value: value,
            options: const {null: 'Tất cả', 'open': 'Đang mở'},
            onChanged: enabled ? (v) => setState(() => value = v) : null,
          );
        }),
      ),
    ));
    expect(find.text('Trạng thái: Đang mở'), findsOneWidget);

    // Dismissing the sheet changes nothing.
    await tester.tap(find.byType(OutlinedButton));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(value, 'open');

    await tester.tap(find.byType(OutlinedButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tất cả'));
    await tester.pumpAndSettle();
    expect(value, isNull);
    expect(find.text('Trạng thái: Tất cả'), findsOneWidget);

    update(() => enabled = false);
    await tester.pump();
    expect(tester.widget<OutlinedButton>(find.byType(OutlinedButton)).enabled,
        isFalse);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('form field: picks from a sheet and validates (x$scale)',
        (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      final form = GlobalKey<FormState>();
      String? value;
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!),
        home: Scaffold(
          body: Form(
            key: form,
            // The parent does not rebuild: the field shows the choice itself.
            child: ListView(children: [
              AppSelectField<String>(
                label: 'Lý do chênh lệch',
                value: value,
                options: const {'short': 'Nhà máy giao thiếu', 'x': 'Đã khóa'},
                disabledValues: const {'x'},
                validator: (v) => v == null ? 'Chọn lý do' : null,
                onChanged: (v) => value = v,
              ),
            ]),
          ),
        ),
      ));
      expect(form.currentState!.validate(), isFalse);
      await tester.pumpAndSettle();
      expect(find.text('Chọn lý do'), findsOneWidget);

      await tester.tap(find.byType(AppSelectField<String>));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<ListTile>(find.widgetWithText(ListTile, 'Đã khóa'))
              .enabled,
          isFalse);
      await tester.tap(find.text('Nhà máy giao thiếu'));
      await tester.pumpAndSettle();
      expect(value, 'short');
      expect(find.text('Nhà máy giao thiếu'), findsOneWidget);
      expect(form.currentState!.validate(), isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
