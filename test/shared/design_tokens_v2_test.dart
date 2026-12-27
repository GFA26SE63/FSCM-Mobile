import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

void main() {
  test('brand, surface and text colours follow the Portal', () {
    expect(AppColors.primary, const Color(0xFF235BD8));
    expect(AppColors.primaryDark, const Color(0xFF1949B7));
    expect(AppColors.primarySoft, const Color(0xFFEAF1FF));
    expect(AppColors.background, const Color(0xFFF4F7FB));
    expect(AppColors.text, const Color(0xFF14233D));
    expect(AppColors.textMuted, const Color(0xFF586983));
    expect(AppColors.textLabel, const Color(0xFF425470));
    expect(AppColors.divider, const Color(0xFFDFE6F0));
    expect(AppColors.border, const Color(0xFF7C8AA8));
  });

  test('text pairs reach 4.5:1 and control borders 3:1', () {
    final pairs = <String, (Color, Color)>{
      'text/background': (AppColors.text, AppColors.background),
      'muted/background': (AppColors.textMuted, AppColors.background),
      'muted/surface': (AppColors.textMuted, AppColors.surface),
      'label/surface': (AppColors.textLabel, AppColors.surface),
      'onPrimary/primary': (AppColors.onPrimary, AppColors.primary),
      'primary/surface': (AppColors.primary, AppColors.surface),
      'primaryDark/primarySoft': (AppColors.primaryDark, AppColors.primarySoft),
      'disabled': (AppColors.disabledForeground, AppColors.disabled),
      'badge': (AppColors.onBadge, AppColors.badge),
    };
    pairs.forEach((name, p) =>
        expect(_contrast(p.$1, p.$2), greaterThanOrEqualTo(4.5), reason: name));
    for (final ground in [AppColors.surface, AppColors.background]) {
      expect(_contrast(AppColors.border, ground), greaterThanOrEqualTo(3));
    }
  });

  test('radius and touch sizes', () {
    expect(AppRadius.control, 8);
    expect(AppRadius.small, 8);
    expect(AppRadius.card, 12);
    expect(AppRadius.dialog, 14);
    expect(AppRadius.sheet, 16);
    expect(AppSizes.control, 48);
    expect(AppSizes.touch, 48);
    expect(AppSizes.iconButton, 48);
  });

  test('type scale uses Be Vietnam Pro and nothing under 12', () {
    final scale = <TextStyle>[
      AppText.display,
      AppText.pageTitle,
      AppText.sectionTitle,
      AppText.cardTitle,
      AppText.bodyLarge,
      AppText.bodyMedium,
      AppText.bodySmall,
      AppText.label,
      AppText.caption,
      AppText.navLabel,
    ];
    for (final style in scale) {
      expect(style.fontFamily, 'BeVietnamPro');
      expect(style.fontSize, greaterThanOrEqualTo(12));
    }
    expect(AppText.display.fontSize, 22);
    expect(AppText.pageTitle.letterSpacing, -0.2);
    expect(AppText.bodyMedium.height, 1.45);
    expect(AppText.strong.fontFeatures,
        contains(const FontFeature.tabularFigures()));
  });
}
