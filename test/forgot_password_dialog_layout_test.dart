import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/features/common/auth/forgot_password_dialog.dart';

import 'fixtures/app_font.dart';

class _FakeAuth extends StateNotifier<AuthState> implements AuthController {
  _FakeAuth() : super(const AuthState(status: AuthStatus.unauthenticated));

  final List<String> requested = <String>[];

  @override
  Future<void> requestPasswordReset(String email) async => requested.add(email);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<_FakeAuth> _open(WidgetTester tester,
    {required Size size, double scale = 1, double keyboard = 0}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
  addTearDown(tester.view.reset);
  final auth = _FakeAuth();
  await tester.pumpWidget(ProviderScope(
    overrides: [authControllerProvider.overrideWith((ref) => auth)],
    child: MaterialApp(
      theme: buildAppTheme(),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: Builder(
        builder: (context) => TextButton(
            onPressed: () => showForgotPasswordDialog(context, ''),
            child: const Text('open')),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return auth;
}

/// Both actions are on screen, above the keyboard, and at least 48dp tall.
void _expectUsable(
    WidgetTester tester, Iterable<String> labels, double bottom) {
  for (final label in labels) {
    final button = find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));
    expect(button.hitTestable(), findsOneWidget, reason: label);
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    expect(tester.getRect(button).bottom, lessThanOrEqualTo(bottom));
  }
}

void main() {
  setUpAll(loadAppFont);

  for (final (name, size, scale, keyboard) in [
    ('320x640 x2.0 with keyboard', const Size(320, 640), 2.0, 280.0),
    ('360x780 x1.0', const Size(360, 780), 1.0, 0.0),
  ]) {
    testWidgets('forgot password dialog fits at $name', (tester) async {
      final auth =
          await _open(tester, size: size, scale: scale, keyboard: keyboard);
      final visible = size.height - keyboard;
      final email = find.widgetWithText(TextFormField, 'Email');
      expect(tester.takeException(), isNull);
      _expectUsable(tester, ['Hủy', 'Gửi liên kết'], visible);

      // Validation error state.
      await tester.tap(find.text('Gửi liên kết'));
      await tester.pumpAndSettle();
      expect(find.text('Nhập email hợp lệ'), findsOneWidget);
      expect(tester.takeException(), isNull);
      _expectUsable(tester, ['Hủy', 'Gửi liên kết'], visible);

      // The field can be reached and typed into.
      await tester.ensureVisible(email);
      await tester.pumpAndSettle();
      await tester.tap(email);
      await tester.enterText(email, 'an@example.com');
      await tester.tap(find.text('Gửi liên kết'));
      await tester.pumpAndSettle();

      expect(auth.requested, ['an@example.com']);
      expect(find.textContaining('Nếu email thuộc'), findsOneWidget);
      expect(tester.takeException(), isNull);
      _expectUsable(tester, ['Đóng'], visible);
      await tester.tap(find.text('Đóng'));
      await tester.pumpAndSettle();
      expect(find.byType(ForgotPasswordDialog), findsNothing);
    });
  }
}
