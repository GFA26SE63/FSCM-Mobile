import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';

/// Asks for the account email; the server emails a link to the shared Web
/// reset-password page used by both Web Portal and Mobile users.
Future<void> showForgotPasswordDialog(
        BuildContext context, String identifier) =>
    showDialog<void>(
      context: context,
      builder: (_) => ForgotPasswordDialog(
          initialEmail: identifier.contains('@') ? identifier : ''),
    );

class ForgotPasswordDialog extends ConsumerStatefulWidget {
  const ForgotPasswordDialog({super.key, this.initialEmail = ''});

  final String initialEmail;

  @override
  ConsumerState<ForgotPasswordDialog> createState() =>
      _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends ConsumerState<ForgotPasswordDialog> {
  late final TextEditingController _email =
      TextEditingController(text: widget.initialEmail);
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  bool _busy = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(authControllerProvider.notifier)
          .requestPasswordReset(_email.text.trim());
      if (mounted) setState(() => _sent = true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      // With the keyboard open at large text the body must scroll, not overflow.
      scrollable: true,
      title: const Text('Quên mật khẩu'),
      content: _sent
          ? const Text(
              'Nếu email thuộc một tài khoản FSCM, liên kết đặt lại mật khẩu đã được gửi tới email này. '
              'Mở liên kết trong email để đặt mật khẩu mới, sau đó đăng nhập lại trên ứng dụng.')
          : Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Text(
                      'Nhập email tài khoản FSCM để nhận liên kết đặt lại mật khẩu.'),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _email,
                    enabled: !_busy,
                    autofocus: true,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'Email'),
                    validator: (v) =>
                        RegExp(r'^\S+@\S+\.\S+$').hasMatch(v?.trim() ?? '')
                            ? null
                            : 'Nhập email hợp lệ',
                    onFieldSubmitted: (_) => _submit(),
                  ),
                  if (_error != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(_error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                  ],
                ],
              ),
            ),
      actions: _sent
          ? <Widget>[
              FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Đóng')),
            ]
          : stackActions([
              TextButton(
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  child: const Text('Hủy')),
              FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: Text(_busy ? 'Đang gửi...' : 'Gửi liên kết')),
            ]),
    );
  }
}
