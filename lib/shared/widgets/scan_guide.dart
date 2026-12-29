import 'package:flutter/material.dart';

import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';

/// Scanning instructions under the camera: one line until the user opens it,
/// so the viewfinder stays in the upper half (design: 05, R04 and W15).
class ScanGuide extends StatelessWidget {
  const ScanGuide(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => ExpansionTile(
        leading: const Icon(AppIcons.info, color: AppColors.primary),
        title: const Text('Hướng dẫn quét'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: <Widget>[Text(text)],
      );
}
