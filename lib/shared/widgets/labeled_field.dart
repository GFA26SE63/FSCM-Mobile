import 'package:flutter/material.dart';

import 'package:fscm_mobile/shared/widgets/kv_row.dart';

/// Keeps an input's label whole. Normally it floats inside the field; at very
/// large text, where it would be cut off, it sits above and may wrap.
class LabeledField extends StatelessWidget {
  const LabeledField(this.label, {super.key, required this.builder});

  final String label;

  /// Builds the input; pass the argument on as `InputDecoration.labelText`.
  final Widget Function(String? labelText) builder;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    // shortcut: length stands in for width (a LayoutBuilder would break
    // dialogs); measure the text if a label is ever cut at normal size.
    if (!isHugeText(context) && (scale <= 1 || label.length * scale <= 27)) {
      return builder(label);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ExcludeSemantics(child: Text(label)),
        Semantics(label: label, child: builder(null)),
      ],
    );
  }
}
