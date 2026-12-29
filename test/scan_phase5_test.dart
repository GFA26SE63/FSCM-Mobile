import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';
import 'package:fscm_mobile/shared/widgets/scan_guide.dart';

import 'fixtures/app_font.dart';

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
    home: Scaffold(body: ListView(children: [child])),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFont);
  setUp(() {
    final messenger =
        TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('dev.steenbakker.mobile_scanner/scanner/method'),
        (call) async => throw PlatformException(code: 'genericError'));
    messenger.setMockStreamHandler(
        const EventChannel('dev.steenbakker.mobile_scanner/scanner/event'),
        MockStreamHandler.inline(onListen: (_, __) {}));
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('manual code label is never cut off (x$scale)', (tester) async {
      final handle = tester.ensureSemantics();
      final codes = <String>[];
      await _pump(tester, QrScanView(onCode: codes.add), scale);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.decoration!.labelText,
          scale > 1.6 ? isNull : 'Hoặc nhập mã thủ công');
      expect(find.bySemanticsLabel(RegExp('Hoặc nhập mã')), findsOne);
      // Typing a code still works.
      await tester.enterText(find.byType(TextField), 'abc');
      await tester.ensureVisible(find.text('OK'));
      await tester.tap(find.text('OK'));
      expect(codes, hasLength(1));
      handle.dispose();
    });
  }

  testWidgets('scan guide is one line until opened', (tester) async {
    const text = 'Quét mã QR trên thùng hàng để nhận hàng của đơn đó.';
    await _pump(tester, const ScanGuide(text), 2.0);
    expect(find.text('Hướng dẫn quét'), findsOneWidget);
    expect(find.text(text), findsNothing);
    await tester.tap(find.text('Hướng dẫn quét'));
    await tester.pumpAndSettle();
    expect(find.text(text), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
