import 'package:flutter/material.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/app/app.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';

/// Shows a short toast-like message at the top.
void showAppSnack(BuildContext context, String message,
    {bool error = false, Duration? latestDuration}) {
  showRootStatus(message, error: error, latestDuration: latestDuration);
}

void showAppUndoSnack(String message, {required VoidCallback onUndo}) {
  showRootUndoStatus(message, onUndo: onUndo);
}

void hideAppUndoSnack() => hideRootUndoStatus();

/// Yes/no confirmation; returns false when dismissed. [danger] marks an
/// answer that destroys something.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Xác nhận',
  String cancelLabel = 'Hủy',
  bool danger = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actionsPadding: const EdgeInsets.fromLTRB(
          AppSpacing.xxl, 0, AppSpacing.xxl, AppSpacing.xl),
      actions: <Widget>[
        SizedBox(
          width: double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              FilledButton(
                style: danger
                    ? FilledButton.styleFrom(backgroundColor: AppColors.danger)
                    : null,
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(confirmLabel),
              ),
              const SizedBox(height: AppSpacing.s10),
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(cancelLabel),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Dialog actions given in the usual order (main one last), stacked full width
/// with the main one on top. The theme's wide FilledButton makes AlertDialog
/// stack them anyway, but uneven and touching.
List<Widget> stackActions(List<Widget> actions) => <Widget>[
      SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.s10,
          children: actions.reversed.toList(),
        ),
      ),
    ];
