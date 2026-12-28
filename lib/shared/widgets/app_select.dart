/// Compact one-of-many control: a button showing the current choice that opens
/// a bottom sheet (design: docs/redesign/03, `AppSheet`).
library;

import 'package:flutter/material.dart';

import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';

class AppSelect<T> extends StatelessWidget {
  const AppSelect({
    super.key,
    required this.label,
    required this.icon,
    required this.value,
    required this.options,
    required this.onChanged,
    this.showLabel = false,
  });

  /// What is being chosen: the sheet title and the screen reader prefix.
  final String label;
  final IconData icon;
  final T value;

  /// Value to display text, in the order shown.
  final Map<T, String> options;

  /// Null disables the control.
  final ValueChanged<T>? onChanged;

  /// Filters say what they filter ("Trạng thái: Tất cả"); sorts do not.
  final bool showLabel;

  Future<void> _pick(BuildContext context) async {
    // Wrapped, so choosing a null option differs from dismissing the sheet.
    final picked = await showModalBottomSheet<(T,)>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.sm, 0, AppSpacing.sm, AppSpacing.lg),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
            child: Semantics(
                header: true, child: Text(label, style: AppText.sectionTitle)),
          ),
          for (final entry in options.entries)
            ListTile(
              selected: entry.key == value,
              selectedTileColor: AppColors.primarySoft,
              shape: const RoundedRectangleBorder(
                  borderRadius: AppRadius.controlAll),
              title: Text(entry.value),
              trailing: entry.key == value ? const Icon(AppIcons.check) : null,
              onTap: () => Navigator.pop(context, (entry.key,)),
            ),
        ],
      ),
    );
    if (picked != null) onChanged?.call(picked.$1);
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: '$label: ${options[value]}',
        enabled: onChanged != null,
        onTap: onChanged == null ? null : () => _pick(context),
        excludeSemantics: true,
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.text,
            side: const BorderSide(color: AppColors.border),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            minimumSize: const Size(0, AppSizes.touch),
          ),
          onPressed: onChanged == null ? null : () => _pick(context),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: AppIconSize.medium),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                  child: Text(showLabel
                      ? '$label: ${options[value] ?? ''}'
                      : options[value] ?? label)),
              const SizedBox(width: AppSpacing.sm),
              const Icon(AppIcons.expand,
                  size: AppIconSize.medium, color: AppColors.textMuted),
            ],
          ),
        ),
      );
}
