import 'package:flutter/material.dart';

import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';

/// Above this text scale, side-by-side label/value layouts stack.
bool isLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 13;

/// Above this, rows of number cards and crowded headers no longer fit.
bool isHugeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 16;

/// Label / value row (prototype `.kv`): muted label, right-aligned value.
class KvRow extends StatelessWidget {
  const KvRow(this.label, this.value,
      {super.key, this.bold = false, this.valueColor});

  final String label;
  final String value;
  final bool bold;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final labelText = Text(label,
        style: AppText.bodyMedium.copyWith(color: AppColors.textMuted));
    final valueText = Text(
      value,
      textAlign: TextAlign.right,
      style: AppText.bodyMedium.copyWith(
        fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
        color: valueColor ?? AppColors.text,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: isLargeText(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[labelText, valueText],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(flex: 4, child: labelText),
                const SizedBox(width: AppSpacing.sm),
                Expanded(flex: 6, child: valueText),
              ],
            ),
    );
  }
}
