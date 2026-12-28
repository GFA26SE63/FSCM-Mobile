import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fscm_mobile/app/app.dart';
import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/notification_bell.dart';

Future<void> _pump(WidgetTester tester, Widget home,
    {double scale = 1,
    Size size = const Size(360, 780),
    double keyboard = 0,
    double gestureBar = 0}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size
    ..viewInsets = FakeViewPadding(bottom: keyboard)
    ..viewPadding = FakeViewPadding(bottom: gestureBar)
    ..padding = FakeViewPadding(bottom: keyboard > 0 ? 0 : gestureBar);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: buildAppTheme(),
    builder: (context, child) => MediaQuery(
      data:
          MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: AppFrame(child: child!),
    ),
    home: home,
  ));
  await tester.pumpAndSettle();
}

Widget _bellScreen(int count) => Scaffold(
      appBar: AppHeader(
        title: const Text('Đơn hàng'),
        actions: [NotificationBell(count: count, onPressed: () {})],
      ),
    );

void main() {
  // Badge width depends on real glyph widths, not the square test font.
  setUpAll(() async {
    final font = FontLoader('BeVietnamPro');
    for (final weight in ['Regular', 'SemiBold', 'Bold']) {
      final bytes =
          File('assets/fonts/BeVietnamPro-$weight.ttf').readAsBytesSync();
      font.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await font.load();
  });

  group('notification bell', () {
    testWidgets('no badge and no unread label at zero', (tester) async {
      await _pump(tester, _bellScreen(0));
      expect(find.byType(Badge), findsNothing);
      expect(find.byTooltip('Thông báo'), findsOneWidget);
    });

    for (final (count, shown) in [(3, '3'), (99, '99'), (128, '99+')]) {
      testWidgets('$count unread leaves the bell readable at text scale 2.0',
          (tester) async {
        final handle = tester.ensureSemantics();
        await _pump(tester, _bellScreen(count),
            scale: 2, size: const Size(320, 640));
        expect(find.text(shown), findsOneWidget);
        expect(
            find.bySemanticsLabel('$count thông báo chưa đọc'), findsOneWidget);
        final icon = tester.getRect(find.byIcon(AppIcons.notifications));
        final badge = tester.getRect(find.byType(Badge));
        // Only the upper-right quarter of the glyph may be covered.
        expect(badge.left, greaterThanOrEqualTo(icon.center.dx));
        expect(badge.bottom, lessThanOrEqualTo(icon.center.dy));
        expect(badge.right, lessThanOrEqualTo(320));
        final button = tester.getSize(find.byType(IconButton));
        expect(button.width, greaterThanOrEqualTo(48));
        expect(button.height, greaterThanOrEqualTo(48));
        handle.dispose();
      });
    }
  });

  group('header', () {
    testWidgets('long title wraps to two lines and the bar grows',
        (tester) async {
      const title = 'Nhận hàng · DH-000003';
      await _pump(tester, Scaffold(appBar: AppHeader(title: const Text(title))),
          scale: 2, size: const Size(320, 640));
      final text = tester.renderObject<RenderBox>(find.text(title));
      expect(text.size.height, greaterThan(40));
      expect(tester.getSize(find.byType(AppBar)).height,
          greaterThan(AppSizes.header));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a squeezed title stays on one line instead of breaking words',
        (tester) async {
      await _pump(
          tester,
          Scaffold(
              appBar: AppHeader(title: const Text('Thông báo'), actions: [
            TextButton(onPressed: () {}, child: const Text('Đánh dấu đã đọc'))
          ])),
          scale: 2,
          size: const Size(320, 640));
      expect(tester.getSize(find.text('Thông báo')).height, lessThan(40));
    });

    testWidgets('keeps the standard height at normal text', (tester) async {
      await _pump(tester, Scaffold(appBar: AppHeader(title: const Text('A'))));
      expect(tester.getSize(find.byType(AppBar)).height, AppSizes.header);
    });
  });

  group('scaffold and footer', () {
    testWidgets('body stays above the system gesture bar', (tester) async {
      await _pump(
          tester, const AppScaffold(body: SizedBox.expand(key: Key('body'))),
          gestureBar: 48);
      expect(tester.getRect(find.byKey(const Key('body'))).bottom, 780 - 48);
    });

    testWidgets('action bar moves above the keyboard', (tester) async {
      await _pump(
          tester,
          AppScaffold(
            body: const TextField(),
            bottomNavigationBar: ActionBar(
                child: FilledButton(
                    onPressed: () {}, child: const Text('Xác nhận'))),
          ),
          keyboard: 300);
      expect(tester.getRect(find.byType(FilledButton)).bottom,
          lessThanOrEqualTo(780 - 300));
    });

    testWidgets('a tall action bar is capped and scrolls', (tester) async {
      await _pump(
          tester,
          AppScaffold(
            body: const SizedBox(),
            bottomNavigationBar: ActionBar(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < 6; i++)
                FilledButton(onPressed: () {}, child: Text('Nút $i')),
            ])),
          ),
          scale: 2,
          size: const Size(320, 640));
      expect(tester.getSize(find.byType(ActionBar)).height,
          lessThanOrEqualTo(640 / 3 + 1));
      await tester.ensureVisible(find.text('Nút 5'));
      await tester.tap(find.text('Nút 5'));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('toast sits below the app bar', (tester) async {
    final controller = RootFeedbackController();
    await _pump(
        tester,
        ToastHost(
          controller: controller,
          child: Scaffold(appBar: AppHeader(title: const Text('Đơn hàng'))),
        ));
    controller.show('Đã lưu');
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(ToastCard)).top,
        greaterThanOrEqualTo(tester.getRect(find.byType(AppBar)).bottom));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('an undo toast does not drop the error on screen',
      (tester) async {
    final controller = RootFeedbackController();
    await tester.pumpWidget(MaterialApp(
        home: ToastHost(controller: controller, child: const Scaffold())));
    controller.show('Mất kết nối', error: true);
    controller.showUndo('Đã bỏ sản phẩm', onUndo: () {});
    expect(controller.current.value?.message, 'Đã bỏ sản phẩm');
    controller.dismiss(controller.current.value!);
    expect(controller.current.value?.message, 'Mất kết nối');
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 7));
  });
}
