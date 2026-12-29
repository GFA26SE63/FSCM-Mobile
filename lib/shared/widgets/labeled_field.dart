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
    if (!isHugeText(context)) return builder(label);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ExcludeSemantics(child: Text(label)),
        Semantics(label: label, child: builder(null)),
      ],
    );
  }
}
