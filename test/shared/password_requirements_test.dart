import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/password_requirements.dart';

void main() {
  group('PasswordPolicy', () {
    test('accepts a password meeting every backend rule', () {
      expect(PasswordPolicy.isValid('Fscm@Retail2026'), isTrue);
    });

    test('rejects each missing rule', () {
      expect(PasswordPolicy.isValid('Fscm@Retai1'), isFalse); // 11 chars
      expect(PasswordPolicy.isValid('fscm@retail2026'), isFalse); // no upper
      expect(PasswordPolicy.isValid('FSCM@RETAIL2026'), isFalse); // no lower
      expect(PasswordPolicy.isValid('Fscm@Retailxyz'), isFalse); // no digit
      expect(PasswordPolicy.isValid('FscmRetail2026'), isFalse); // no special
    });

    test('treats Vietnamese letters as letters, like the backend', () {
      // "ă" is a letter, not a special character.
      expect(PasswordPolicy.isValid('Matkhaumoiă2026'), isFalse);
      expect(PasswordPolicy.isValid('Mật khẩu 2026!'), isTrue);
    });
  });

  testWidgets('checklist ticks only the rules the input satisfies',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: PasswordRequirementsChecklist(password: 'abc1')),
    ));
    // lower + digit met; length, upper, special not met.
    expect(find.byIcon(AppIcons.success), findsNWidgets(2));
    expect(find.byIcon(AppIcons.radioOff), findsNWidgets(3));

    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
          body: PasswordRequirementsChecklist(password: 'Fscm@Retail2026')),
    ));
    await tester.pumpAndSettle();
    expect(find.byIcon(AppIcons.success), findsNWidgets(5));
  });

  testWidgets('new password and confirmation are above the checklist',
      (tester) async {
    final password = TextEditingController();
    final confirm = TextEditingController();
    addTearDown(password.dispose);
    addTearDown(confirm.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NewPasswordFields(
          password: password,
          confirm: confirm,
          enabled: true,
        ),
      ),
    ));
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(2));
    expect(tester.widget<TextField>(fields.first).controller, password);
    expect(tester.widget<TextField>(fields.last).controller, confirm);
    expect(
        tester.getBottomLeft(fields.last).dy,
        lessThan(
            tester.getTopLeft(find.byType(PasswordRequirementsChecklist)).dy));
    await tester.enterText(fields.first, 'Fscm@Retail2026');
    await tester.pumpAndSettle();
    expect(find.byIcon(AppIcons.success), findsNWidgets(5));

    bool obscured(int index) =>
        tester.widget<TextField>(fields.at(index)).obscureText;
    expect([obscured(0), obscured(1)], [true, true]);
    await tester.tap(find.byTooltip('Hiện mật khẩu').last);
    await tester.pumpAndSettle();
    expect([obscured(0), obscured(1)], [true, false]);
    await tester.tap(find.byTooltip('Hiện mật khẩu'));
    await tester.pumpAndSettle();
    expect([obscured(0), obscured(1)], [false, false]);
    await tester.tap(find.byTooltip('Ẩn mật khẩu').first);
    await tester.pumpAndSettle();
    expect([obscured(0), obscured(1)], [true, false]);
    expect(password.text, 'Fscm@Retail2026');
  });
}
