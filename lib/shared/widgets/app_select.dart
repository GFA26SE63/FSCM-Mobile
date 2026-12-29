/// Compact one-of-many control: a button showing the current choice that opens
/// a bottom sheet (design: docs/redesign/03, `AppSheet`).
library;

import 'package:flutter/material.dart';

import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';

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
    final picked =
        await _showOptions<T>(context, label, options, value, const {});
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

/// The sheet both controls open. Wrapped result, so choosing a null option
/// differs from dismissing the sheet.
Future<(T,)?> _showOptions<T>(BuildContext context, String title,
        Map<T, String> options, T? value, Set<T> disabled) =>
    showModalBottomSheet<(T,)>(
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
                header: true, child: Text(title, style: AppText.sectionTitle)),
          ),
          for (final entry in options.entries)
            ListTile(
              enabled: !disabled.contains(entry.key),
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

/// The form version: looks like the other inputs, takes part in [Form]
/// validation and wraps a long choice instead of cutting it.
class AppSelectField<T> extends StatefulWidget {
  const AppSelectField({
    super.key,
    this.label,
    this.hint,
    this.helperText,
    required this.value,
    required this.options,
    required this.onChanged,
    this.validator,
    this.disabledValues = const {},
  }) : assert(label != null || hint != null);

  final String? label;
  final String? hint;
  final String? helperText;
  final T? value;
  final Map<T, String> options;

  /// Null disables the field.
  final ValueChanged<T>? onChanged;
  final String? Function(T?)? validator;
  final Set<T> disabledValues;

  @override
  State<AppSelectField<T>> createState() => _AppSelectFieldState<T>();
}

class _AppSelectFieldState<T> extends State<AppSelectField<T>> {
  // Kept here too, for callers that store the choice without rebuilding.
  late T? _value = widget.value;

  @override
  void didUpdateWidget(AppSelectField<T> old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _value = widget.value;
  }

  Future<void> _pick(FormFieldState<void> field) async {
    final picked = await _showOptions<T>(context, widget.label ?? widget.hint!,
        widget.options, _value, widget.disabledValues);
    if (picked == null || !mounted) return;
    setState(() => _value = picked.$1);
    widget.onChanged?.call(picked.$1);
    // Clear an error the choice has just fixed.
    if (field.hasError) field.validate();
  }

  @override
  Widget build(BuildContext context) => FormField<void>(
        validator:
            widget.validator == null ? null : (_) => widget.validator!(_value),
        builder: (field) {
          final enabled = widget.onChanged != null;
          // A null value means nothing chosen, even with a "none" row.
          final chosen = _value == null ? null : widget.options[_value];
          // Inside the field a long label is cut off at very large text.
          final above = widget.label != null &&
              (isHugeText(context) || widget.label!.length > 30);
          final input = InkWell(
            borderRadius: AppRadius.controlAll,
            onTap: enabled ? () => _pick(field) : null,
            child: InputDecorator(
              isEmpty: chosen == null,
              decoration: InputDecoration(
                enabled: enabled,
                labelText: above ? null : widget.label,
                // A hidden hint would still take its height.
                hintText: chosen == null ? widget.hint : null,
                helperText: widget.helperText,
                helperMaxLines: 3,
                errorText: field.errorText,
                errorMaxLines: 3,
                suffixIcon: const Icon(AppIcons.expand),
              ),
              child: chosen == null ? null : Text(chosen),
            ),
          );
          return Semantics(
            button: true,
            enabled: enabled,
            label: [
              widget.label ?? widget.hint!,
              chosen ?? 'chưa chọn',
              if (field.errorText != null) field.errorText!,
            ].join(', '),
            onTap: enabled ? () => _pick(field) : null,
            excludeSemantics: true,
            child: above
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[Text(widget.label!), input],
                  )
                : input,
          );
        },
      );
}
