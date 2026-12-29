import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';

/// − [value] + control; [step] cartons per tap, clamped to 0..[max].
class QuantityStepper extends StatefulWidget {
  static const double editableWidth = 152;
  const QuantityStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.step = 1,
    this.min = 0,
    this.max = 9999,
    this.editable = false,
    this.enabled = true,
    this.onValidationChanged,
    this.unit = 'thùng',
    this.label = '',
  });

  final int value;
  final int step;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;
  final bool editable;
  final bool enabled;
  final ValueChanged<bool>? onValidationChanged;
  final String unit;

  /// What is being counted; read out with "Giảm", "Tăng" and the number.
  final String label;

  @override
  State<QuantityStepper> createState() => _QuantityStepperState();
}

class _QuantityStepperState extends State<QuantityStepper> {
  late final TextEditingController _controller;
  final FocusNode _focus = FocusNode();
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.value}');
    // Returning to a filtered-out row restores its last committed quantity.
    // Clear any parent validation flag left by the previous, disposed editor.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.editable) {
        widget.onValidationChanged?.call(widget.value >= widget.min &&
            widget.value <= widget.max &&
            widget.value % widget.step == 0);
      }
    });
  }

  @override
  void didUpdateWidget(covariant QuantityStepper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value &&
        int.tryParse(_controller.text) != widget.value) {
      _controller.text = '${widget.value}';
      _error = null;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _input(String text) {
    final value = int.tryParse(text);
    final error = value == null
        ? 'Nhập số nguyên'
        : value < widget.min || value > widget.max
            ? '${widget.min}–${widget.max} ${widget.unit}'
            : value % widget.step != 0
                ? 'Bội ${widget.step} ${widget.unit}'
                : null;
    setState(() => _error = error);
    widget.onValidationChanged?.call(error == null);
    if (error == null) {
      widget.onChanged(value!);
    }
  }

  void _change(int value) {
    _controller.text = '$value';
    setState(() => _error = null);
    widget.onValidationChanged?.call(true);
    widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.value;
    final step = widget.step;
    if (widget.editable) {
      final errorColor = Theme.of(context).colorScheme.error;
      return SizedBox(
        width: QuantityStepper.editableWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: AppRadius.controlAll,
                border: Border.all(
                    color: _error == null ? AppColors.border : errorColor),
              ),
              padding: const EdgeInsets.all(2),
              child: Row(children: [
                _flatBtn(
                    AppIcons.remove,
                    widget.enabled && value - step >= widget.min
                        ? () => _change(value - step)
                        : null),
                Expanded(
                    child: Semantics(
                        label: 'Số lượng ${widget.label}'.trim(),
                        child: TextField(
                          controller: _controller,
                          focusNode: _focus,
                          enabled: widget.enabled,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.done,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: _error == null ? null : errorColor),
                          decoration: const InputDecoration(
                            isDense: true,
                            filled: false,
                            contentPadding: EdgeInsets.symmetric(
                                horizontal: 2, vertical: 13),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            disabledBorder: InputBorder.none,
                          ),
                          onTap: () => _controller.selection = TextSelection(
                              baseOffset: 0,
                              extentOffset: _controller.text.length),
                          onChanged: _input,
                          onSubmitted: (_) => _focus.unfocus(),
                          onTapOutside: (_) => _focus.unfocus(),
                        ))),
                _flatBtn(
                    AppIcons.add,
                    widget.enabled && value + step <= widget.max
                        ? () => _change(value + step)
                        : null),
              ]),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(_error!,
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontSize: 12)),
              ),
          ],
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _btn(
            AppIcons.remove,
            widget.enabled && value - step >= widget.min
                ? () => _change(value - step)
                : null),
        SizedBox(
          width: 48,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ),
        _btn(
            AppIcons.add,
            widget.enabled && value + step <= widget.max
                ? () => _change(value + step)
                : null),
      ],
    );
  }

  String _tooltip(IconData icon) =>
      '${icon == AppIcons.add ? 'Tăng' : 'Giảm'} ${widget.label}'.trim();

  // Flat soft-tinted button, used inside the editable group.
  // Drawn at 36, touchable at 48.
  Widget _flatBtn(IconData icon, VoidCallback? onTap) => IconButton(
        tooltip: _tooltip(icon),
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          minimumSize: const Size.square(36),
          fixedSize: const Size.square(36),
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.smallAll),
          backgroundColor: AppColors.primarySoft,
          foregroundColor: AppColors.primaryDark,
          disabledBackgroundColor: AppColors.background,
          disabledForegroundColor: AppColors.disabledForeground,
        ),
        onPressed: onTap,
        icon: Icon(icon, size: AppIconSize.medium),
      );

  // Compact circular outlined − / + buttons, as in the cart reference.
  Widget _btn(IconData icon, VoidCallback? onTap) => IconButton.outlined(
        tooltip: _tooltip(icon),
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          minimumSize: const Size.square(36),
          fixedSize: const Size.square(36),
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: const CircleBorder(),
          foregroundColor: AppColors.text,
          side: BorderSide(
              color: onTap == null ? AppColors.divider : AppColors.textMuted),
        ),
        onPressed: onTap,
        icon: Icon(icon, size: AppIconSize.small),
      );
}
