import 'dart:io';

import 'package:flutter/services.dart';

/// Layout tests measure with the app font; the default test font is far wider.
Future<void> loadAppFont() async {
  final loader = FontLoader('BeVietnamPro');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    final bytes =
        File('assets/fonts/BeVietnamPro-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}
