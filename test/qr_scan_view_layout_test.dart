import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';

import 'fixtures/app_font.dart';

const _message = 'Không mở được camera. Cấp quyền camera';

void main() {
  setUpAll(loadAppFont);

  // There is no camera in a test: the plugin answers with an error.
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

  // 200 is the POD dialog, 260 the default used by every other screen.
  for (final (height, scale) in [(260.0, 2.0), (200.0, 2.0), (260.0, 1.0)]) {
    testWidgets('camera error stays readable at height $height x$scale',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      final codes = <String>[];
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!),
        home: Scaffold(
          body: ListView(padding: const EdgeInsets.all(16), children: [
            QrScanView(
              onCode: codes.add,
              height: height,
              hint: 'Quét đúng QR của thùng đến muộn',
            ),
            const SizedBox(height: 800),
          ]),
        ),
      ));
      await tester.pumpAndSettle();

      final message = find.textContaining(_message);
      expect(message, findsOneWidget);
      // Nothing is drawn over the message while there is no camera picture.
      expect(find.text('Quét đúng QR của thùng đến muộn'), findsNothing);
      // The message starts inside the preview box, so it can be read from
      // its first line (and scrolled if it is taller than the box).
      final box = tester.getRect(find.byType(ClipRRect).first);
      expect(tester.getRect(message).top, greaterThanOrEqualTo(box.top));
      expect(tester.getRect(message).bottom, lessThanOrEqualTo(box.bottom));
      expect(tester.takeException(), isNull);

      // Swiping over the preview scrolls the page, not a box inside it.
      final page = tester.state<ScrollableState>(find.byType(Scrollable).first);
      await tester.dragFrom(box.center, const Offset(0, -150));
      await tester.pumpAndSettle();
      expect(page.position.pixels, greaterThan(0));
      page.position.jumpTo(0);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'TEM-001011');
      await tester.tap(find.text('OK'));
      await tester.pump();
      expect(codes, ['TEM-001011']);
    });
  }
}
