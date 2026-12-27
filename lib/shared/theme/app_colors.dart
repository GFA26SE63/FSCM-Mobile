import 'package:flutter/material.dart';

import 'package:fscm_mobile/core/utils/status_tone.dart';

/// Foreground / background pair of a status chip.
class ToneColors {
  const ToneColors(this.foreground, this.background);
  final Color foreground;
  final Color background;
}

/// Colour tokens of the FSCM Mobile design system v2.0 (single source).
///
/// Values follow the FSCM Portal (`FSCM-Frontend`); see
/// `docs/redesign/03_MOBILE_DESIGN_SYSTEM.md`. Where the Portal value fails
/// contrast on a phone ([border], [disabled]) the document's value is used.
class AppColors {
  AppColors._();

  // ---------------------------------------------------------------- brand
  /// Actions, links and the selected item only, never a business status.
  static const Color primary = Color(0xFF235BD8);
  static const Color primaryDark = Color(0xFF1949B7);
  static const Color primarySoft = Color(0xFFEAF1FF);
  static const Color onPrimary = Color(0xFFFFFFFF);

  // ------------------------------------------------------------- surfaces
  static const Color background = Color(0xFFF4F7FB);
  static const Color backgroundOuter = Color(0xFFE8EEF7);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceAlt = Color(0xFFF6F8FC);

  /// Head of a grouped list.
  static const Color tableHead = Color(0xFFF5F8FC);
  static const Color rowDivider = Color(0xFFE9EEF5);

  // ----------------------------------------------------------------- text
  static const Color text = Color(0xFF14233D);
  static const Color textSecondary = Color(0xFF34445D);
  static const Color textMuted = Color(0xFF586983);

  /// Form label.
  static const Color textLabel = Color(0xFF425470);

  // ---------------------------------------------------- borders / disabled
  /// Input and outlined-control border.
  static const Color border = Color(0xFF7C8AA8);

  /// Card border and hairline divider.
  static const Color divider = Color(0xFFDFE6F0);

  /// Disabled fill and the text drawn on it.
  static const Color disabled = Color(0xFFDFE6F0);
  static const Color disabledForeground = Color(0xFF52647F);

  /// Count badge.
  static const Color badge = Color(0xFFF5A524);
  static const Color onBadge = text;

  // ------------------------------------------------------ semantic status
  static const Color danger = Color(0xFFB42318);
  static const Color dangerSoft = Color(0xFFFDECEA);

  /// Border of a danger outlined button (`.btn-danger`).
  static const Color dangerBorder = Color(0xFFE7B4AE);
  static const Color warning = Color(0xFF8A3B09);
  static const Color warningSoft = Color(0xFFFEF3E2);
  static const Color success = Color(0xFF087B5C);
  static const Color successSoft = Color(0xFFE3F7F0);
  static const Color info = Color(0xFF1D4ED8);
  static const Color infoSoft = Color(0xFFE8EEFD);

  // -------------------------------------------------------------- overlay
  /// Modal barrier, `rgba(15,30,56,.42)`.
  static const Color scrim = Color(0x6B0F1E38);

  /// Status chip / banner pair for a business tone.
  static ToneColors tone(StatusTone tone) {
    switch (tone) {
      case StatusTone.neutral:
        return const ToneColors(textLabel, Color(0xFFEDF1F7));
      case StatusTone.info:
        return const ToneColors(info, infoSoft);
      case StatusTone.success:
        return const ToneColors(success, successSoft);
      case StatusTone.purple:
        return const ToneColors(Color(0xFF6D28D9), Color(0xFFF1EAFE));
      case StatusTone.warning:
        return const ToneColors(warning, warningSoft);
      case StatusTone.danger:
        return const ToneColors(danger, dangerSoft);
      case StatusTone.dark:
        return const ToneColors(onPrimary, text);
    }
  }
}
