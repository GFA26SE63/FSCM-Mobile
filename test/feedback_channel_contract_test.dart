import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('screens use the shared root feedback channel only', () {
    final dartFiles = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));

    for (final file in dartFiles) {
      final normalizedPath = file.path.replaceAll('\\', '/');
      final source = file.readAsStringSync();
      expect(RegExp(r'\bSnackBar\(|showSnackBar\(').hasMatch(source), isFalse,
          reason: '$normalizedPath must use the top toast (showAppSnack).');
      expect(source.contains('ScaffoldMessenger.of('), isFalse,
          reason: '$normalizedPath must use showAppSnack instead.');
    }

    final feedback = File('lib/shared/widgets/dialogs.dart').readAsStringSync();
    expect(
        feedback, matches(r'\bshowRootStatus\(\s*message,\s*error:\s*error\b'));
  });
}
