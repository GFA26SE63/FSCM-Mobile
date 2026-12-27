import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';

/// Material icons the owner approved keeping (report 18): file -> names.
const _allowed = <String, Set<String>>{
  'lib/shared/widgets/map_location_picker.dart': {'location_pin'},
  'lib/features/common/notifications/notifications_screen.dart': {'circle'},
};

Iterable<(String, String)> _sources() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'))
    .map((f) => (f.path.replaceAll(r'\', '/'), f.readAsStringSync()));

void main() {
  test('lib uses no Material icon outside the approved exceptions', () {
    final found = <String>[
      for (final (path, source) in _sources())
        for (final m
            in RegExp(r'\b(?:Cupertino)?Icons\.(\w+)').allMatches(source))
          if (!(_allowed[path]?.contains(m.group(1)) ?? false))
            '$path: ${m.group(0)}',
    ];
    expect(found, isEmpty, reason: 'Use AppIcons (lib/shared/icons).');
  });

  test('only app_icons names Lucide glyphs', () {
    final found = <String>[
      for (final (path, source) in _sources())
        if (path != 'lib/shared/icons/app_icons.dart' &&
            RegExp(r'LucideIcons\d*\.(?!forceCompileTimeTreeShaking)')
                .hasMatch(source))
          path,
    ];
    expect(found, isEmpty);
  });

  test('main forces tree shaking of every Lucide font', () {
    expect(File('lib/main.dart').readAsStringSync(),
        contains('LucideIcons.forceCompileTimeTreeShaking();'));
  });

  test('icon sizes and navigation theme', () {
    expect([
      AppIconSize.small,
      AppIconSize.medium,
      AppIconSize.normal,
      AppIconSize.large,
      AppIconSize.emptyState,
    ], [
      16,
      20,
      24,
      28,
      40
    ]);
    expect(AppSizes.navIcon, AppIconSize.normal);
    expect(buildAppTheme().navigationBarTheme.indicatorColor,
        AppColors.primarySoft);
    expect(AppIcons.homeSelected.fontFamily, 'Lucide600');
    expect(AppIcons.home.fontFamily, 'Lucide');
  });

  testWidgets('back and close buttons use Lucide and keep their tooltips',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: const Scaffold(
        body: Column(children: [BackButton(), CloseButton()]),
      ),
    ));
    expect(find.byIcon(AppIcons.back), findsOneWidget);
    expect(find.byIcon(AppIcons.close), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byTooltip('Close'), findsOneWidget);
  });
}
