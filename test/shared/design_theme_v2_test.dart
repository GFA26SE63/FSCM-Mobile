import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/chip_filter_bar.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/quantity_stepper.dart';
import 'package:fscm_mobile/shared/widgets/status_chip.dart';

import '../fixtures/app_font.dart';

Widget _app(Widget body, double scale) => MaterialApp(
      theme: buildAppTheme(),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: Scaffold(body: ListView(children: [body])),
    );

void main() {
  setUpAll(loadAppFont);

  test('theme maps the v2.0 tokens', () {
    final t = buildAppTheme();
    final input = t.inputDecorationTheme;
    expect((input.focusedBorder! as OutlineInputBorder).borderSide.width, 2);
    expect((input.enabledBorder! as OutlineInputBorder).borderSide.color,
        AppColors.border);
    expect(t.filledButtonTheme.style!.disabledForegroundColorOf,
        AppColors.disabledForeground);
    expect((t.dialogTheme.shape! as RoundedRectangleBorder).borderRadius,
        AppRadius.dialogAll);
    expect(t.badgeTheme.backgroundColor, AppColors.badge);
    expect(t.badgeTheme.textColor, AppColors.onBadge);
    expect(t.badgeTheme.textStyle!.fontSize, 12);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('shared controls are 48 dp and fit 320 dp at x$scale',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(
          Column(children: [
            TextButton(onPressed: () {}, child: const Text('Đóng')),
            FilledButton(onPressed: () {}, child: const Text('Xác nhận')),
            IconButton(
                onPressed: () {},
                tooltip: 'Tải lại',
                icon: const Icon(AppIcons.refresh)),
            ChipFilterBar<int>(options: const [
              ChipOption(1, 'Tất cả'),
              ChipOption(2, 'Chờ duyệt'),
            ], selected: 1, onSelected: (_) {}),
            QuantityStepper(value: 2, onChanged: (_) {}),
            QuantityStepper(value: 2, editable: true, onChanged: (_) {}),
            const StatusChip(
                label: 'Đang vận chuyển', tone: StatusTone.warning),
            const InfoBanner(text: 'Dữ liệu đã đồng bộ lúc 10:00.'),
          ]),
          scale));
      await tester.pumpAndSettle();

      for (final type in [TextButton, FilledButton, IconButton, ChoiceChip]) {
        for (final e in find.byType(type).evaluate()) {
          expect(e.size!.height, greaterThanOrEqualTo(48), reason: '$type');
        }
      }
      for (final e in find.byType(IconButton).evaluate()) {
        expect(e.size!.width, greaterThanOrEqualTo(48), reason: 'IconButton');
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('navigation labels never scale past 1.3', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!),
      home: Scaffold(
        bottomNavigationBar: NavigationBar(destinations: const [
          NavigationDestination(icon: Icon(Icons.list), label: 'Đơn hàng'),
          NavigationDestination(
              icon: Icon(AppIcons.accountSelected), label: 'Tài khoản'),
        ]),
      ),
    ));
    final label = tester.element(find.text('Đơn hàng'));
    expect(MediaQuery.textScalerOf(label).scale(10), lessThanOrEqualTo(13));
  });
}

extension on ButtonStyle {
  Color? get disabledForegroundColorOf =>
      foregroundColor?.resolve({WidgetState.disabled});
}
