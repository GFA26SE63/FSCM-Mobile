import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/data/remote/auth_api.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/shared/widgets/password_requirements.dart';

class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() =>
      _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _current = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _verified = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final current = _current.text.trim();
    final password = _password.text.trim();
    final confirm = _confirm.text.trim();
    if (!_verified && current.isEmpty) {
      setState(() => _error = 'Nhập mật khẩu hiện tại.');
      return;
    }
    if (_verified && !PasswordPolicy.isValid(password)) {
      setState(() => _error = 'Mật khẩu mới chưa đáp ứng các yêu cầu.');
      return;
    }
    if (_verified && password != confirm) {
      setState(() => _error = 'Mật khẩu xác nhận không khớp.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = ref.read(authApiProvider);
    final auth = ref.read(authControllerProvider.notifier);
    try {
      if (_verified) {
        final changed = await auth.changePassword(
          currentPassword: current,
          newPassword: password,
          confirmPassword: confirm,
        );
        if (!mounted || !changed) return;
        _current.clear();
        _password.clear();
        _confirm.clear();
        final logout = await confirmDialog(
          context,
          title: 'Đã đổi mật khẩu',
          message: 'Bạn muốn đăng xuất hay tiếp tục sử dụng phiên hiện tại?',
          confirmLabel: 'Đăng xuất',
          cancelLabel: 'Tiếp tục sử dụng',
        );
        if (!mounted) return;
        if (logout) {
          await auth.logout();
        } else {
          setState(() {
            _verified = false;
            _busy = false;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) Navigator.of(context).maybePop();
          });
        }
      } else {
        await api.verifyCurrentPassword(current);
        if (mounted) setState(() => _verified = true);
      }
    } catch (error) {
      if (mounted) setState(() => _error = ApiException.describe(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: AppScaffold(
        appBar: AppHeader(title: const Text('Đổi mật khẩu')),
        body: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            if (_verified)
              NewPasswordFields(
                password: _password,
                confirm: _confirm,
                enabled: !_busy,
              )
            else
              PasswordField(
                controller: _current,
                label: 'Mật khẩu hiện tại',
                enabled: !_busy,
                autofillHint: AutofillHints.password,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
              ),
            if (_error case final error?) ...[
              const SizedBox(height: AppSpacing.md),
              Text(error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: Text(_busy
                  ? 'Đang xử lý...'
                  : _verified
                      ? 'Xác nhận'
                      : 'Tiếp tục'),
            ),
            if (_verified)
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                          _verified = false;
                          _error = null;
                        }),
                child: const Text('Quay lại'),
              ),
          ],
        ),
      ),
    );
  }
}
