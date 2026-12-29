import 'package:flutter/material.dart';

import 'package:fscm_mobile/shared/widgets/dialogs.dart';

/// Asks before system Back drops unsent input. A programmatic pop (after a
/// successful submit) is not intercepted.
class UnsavedGuard extends StatelessWidget {
  const UnsavedGuard({
    super.key,
    required this.isDirty,
    required this.child,
    this.busy = false,
    this.watch = const <Listenable>[],
    this.message = 'Dữ liệu chưa gửi sẽ bị mất.',
  });

  final bool Function() isDirty;

  /// Back is ignored while a submit is running on dirty input.
  final bool busy;

  /// Text controllers that change [isDirty] without rebuilding the screen.
  final List<Listenable> watch;

  /// What leaving loses.
  final String message;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge(watch),
        child: child,
        builder: (context, child) => PopScope(
          canPop: !isDirty(),
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop || busy) return;
            final discard = await confirmDialog(
              context,
              title: 'Bỏ dữ liệu đang nhập?',
              message: message,
              confirmLabel: 'Bỏ',
              cancelLabel: 'Ở lại',
            );
            if (discard && context.mounted) Navigator.of(context).pop();
          },
          child: child!,
        ),
      );
}
