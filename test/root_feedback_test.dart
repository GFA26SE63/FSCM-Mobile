import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fscm_mobile/app/app.dart';

Future<RootFeedbackController> _pumpFeedbackHost(WidgetTester tester) async {
  final feedback = RootFeedbackController();
  await tester.pumpWidget(MaterialApp(
    builder: (context, child) => ToastHost(controller: feedback, child: child!),
    home: const Scaffold(body: SizedBox()),
  ));
  return feedback;
}

void main() {
  testWidgets('deduplicates repeated non-critical feedback', (tester) async {
    final feedback = await _pumpFeedbackHost(tester);

    feedback.show('Đã lưu thay đổi.');
    feedback.show('Đã lưu thay đổi.');
    await tester.pump();

    expect(find.text('Đã lưu thay đổi.'), findsOneWidget);
  });

  testWidgets(
      'latest carton feedback replaces the previous scan for five seconds',
      (tester) async {
    final feedback = await _pumpFeedbackHost(tester);
    const duration = Duration(seconds: 5);

    feedback.show('Đã quét CID-001', latestDuration: duration);
    await tester.pumpAndSettle();
    feedback.show('Đã quét CID-002', latestDuration: duration);
    await tester.pumpAndSettle();

    expect(find.text('Đã quét CID-001'), findsNothing);
    expect(find.text('Đã quét CID-002'), findsOneWidget);
    expect(feedback.current.value!.duration, duration);
  });

  testWidgets('an error preempts success and preserves later errors',
      (tester) async {
    final feedback = await _pumpFeedbackHost(tester);

    feedback.show('Đã cập nhật.');
    await tester.pump();
    feedback.show('Không thể lưu.', error: true);
    feedback.show('Mất kết nối.', error: true);
    await tester.pumpAndSettle();

    expect(find.text('Không thể lưu.'), findsOneWidget);
    expect(find.text('Đã cập nhật.'), findsNothing);

    feedback.dismiss(feedback.current.value!);
    await tester.pumpAndSettle();

    expect(find.text('Mất kết nối.'), findsOneWidget);
  });

  testWidgets('swipe up dismisses, and a screen may hide undo from dispose',
      (tester) async {
    final feedback = await _pumpFeedbackHost(tester);
    Widget app(Widget home) => MaterialApp(
          builder: (context, child) =>
              ToastHost(controller: feedback, child: child!),
          home: home,
        );
    feedback.show('Đã lưu.');
    await tester.pumpAndSettle();
    await tester.drag(find.text('Đã lưu.'), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(find.byType(ToastCard), findsNothing);

    await tester.pumpWidget(app(_HidesUndoOnDispose(feedback)));
    feedback.showUndo('Đã bỏ Sữa.', onUndo: () {});
    await tester.pumpAndSettle();
    await tester.pumpWidget(app(const SizedBox()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(ToastCard), findsNothing);
  });
}

class _HidesUndoOnDispose extends StatefulWidget {
  const _HidesUndoOnDispose(this.feedback);
  final RootFeedbackController feedback;

  @override
  State<_HidesUndoOnDispose> createState() => _HidesUndoOnDisposeState();
}

class _HidesUndoOnDisposeState extends State<_HidesUndoOnDispose> {
  @override
  void dispose() {
    widget.feedback.hideUndo();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
