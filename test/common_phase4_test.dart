import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/core/auth/screen_permissions.dart';
import 'package:fscm_mobile/core/auth/session.dart';
import 'package:fscm_mobile/data/models/app_notification.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/data/repositories/notification_repository.dart';
import 'package:fscm_mobile/features/common/notifications/notifications_screen.dart';
import 'package:fscm_mobile/features/common/profile/profile_screen.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/password_requirements.dart';

class _Notes extends StateNotifier<AsyncValue<NotificationsState>>
    implements NotificationsController {
  _Notes()
      : super(AsyncData(NotificationsState(
            local: const <AppNotification>[],
            server: <AppNotification>[
              AppNotification(
                  id: 'n1',
                  text: 'Đơn DH-001 đã được duyệt.',
                  createdAt: DateTime(2026, 11, 20)),
            ],
            page: 1,
            hasMore: false)));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pump(WidgetTester tester, Widget home, double scale,
    [List<Override> overrides = const []]) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = const Size(320, 2000);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: buildAppTheme(),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: home,
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('notifications keep their title and mark-all (x$scale)',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, const NotificationsScreen(), scale,
          [notificationsProvider.overrideWith((ref) => _Notes())]);
      final inBar = find.descendant(
          of: find.byType(AppBar), matching: find.text('Đánh dấu đã đọc'));
      // At very large text the button moves into the page so the title fits.
      expect(inBar, scale > 1.6 ? findsNothing : findsOneWidget);
      expect(find.text('Đánh dấu đã đọc'), findsOneWidget);
      expect(find.text('Thông báo'), findsOneWidget);
      // One TalkBack stop per row, saying that it is unread.
      expect(find.bySemanticsLabel(RegExp(r'Chưa đọc[\s\S]*DH-001')), findsOne);
      expect(tester.takeException(), isNull);
      handle.dispose();
    });

    testWidgets('password label is never cut off (x$scale)', (tester) async {
      final handle = tester.ensureSemantics();
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await _pump(
          tester,
          Scaffold(
            body: PasswordField(
                controller: controller,
                label: 'Mật khẩu hiện tại',
                enabled: true,
                autofillHint: AutofillHints.password),
          ),
          scale);
      final decoration =
          tester.widget<TextField>(find.byType(TextField)).decoration!;
      // Above the field, where it may wrap, instead of inside it.
      expect(decoration.labelText, scale > 1.6 ? isNull : 'Mật khẩu hiện tại');
      expect(find.bySemanticsLabel(RegExp('Mật khẩu hiện tại')), findsOne);
      handle.dispose();
    });
  }

  testWidgets('every account entry has its own icon', (tester) async {
    final user = AppUser.fromJson(<String, dynamic>{
      'id': 'u1',
      'fullName': 'A',
      'role': 'Admin',
      'permissions': <String>[
        for (final path in mobileDestinations.keys)
          if (screenPermissionFor(path) case final permission?) permission,
      ],
    });
    await _pump(tester, const ProfileScreen(), 1.0,
        [currentUserProvider.overrideWithValue(user)]);
    final icons = <IconData>[
      for (final icon in tester.widgetList<Icon>(find.byType(Icon)))
        if (icon.icon != AppIcons.next) icon.icon!,
    ];
    expect(icons, isNot(contains(AppIcons.apps)));
    expect(icons.toSet().length, icons.length, reason: '$icons');
  });
}
