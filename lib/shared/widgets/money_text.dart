import 'package:flutter/material.dart';

import 'package:fscm_mobile/core/utils/money.dart';

/// An amount on one line: it shrinks to fit, because digits broken over two
/// lines ("12.345.67 / 8 VND") read as a different number.
class MoneyText extends StatelessWidget {
  const MoneyText(this.amount, {super.key, this.style});

  final num amount;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(Money.format(amount), style: style),
      );
}
