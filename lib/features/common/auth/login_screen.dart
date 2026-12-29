import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:fscm_mobile/shared/widgets/labeled_field.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/features/common/auth/forgot_password_dialog.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/fscm_logo.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';

/// Phone + password or Google login.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final TextEditingController _identifier = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  bool _busy = false;
  bool _obscure = true;
  bool _passwordStep = false;
  String? _error;

  @override
  void dispose() {
    _identifier.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final identifier = _identifier.text.trim();
    var ok = true;
    try {
      if (!_passwordStep) {
        final firstLogin = await ref
            .read(authControllerProvider.notifier)
            .requiresActivation(identifier);
        if (!mounted) return;
        if (firstLogin) {
          await context.push(AppRoutes.retailerActivation, extra: identifier);
          return;
        }
        setState(() => _passwordStep = true);
        return;
      }
      ok = await ref
          .read(authControllerProvider.notifier)
          .login(identifier, _password.text.trim());
    } on ApiException catch (error) {
      if (error.code == 'retailer_activation_required' && mounted) {
        await context.push(AppRoutes.retailerActivation, extra: identifier);
        return;
      }
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          if (_passwordStep && _error == null && !ok) {
            _error = ref.read(authControllerProvider).error;
          }
        });
      }
    }
  }

  Future<void> _submitGoogle() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok =
        await ref.read(authControllerProvider.notifier).loginWithGoogle();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) _error = ref.read(authControllerProvider).error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final authError = _error ?? ref.watch(authControllerProvider).error;
    return AppScaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Center(
          // Scrolls above the keyboard and with large system font scales.
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xxl + AppSpacing.xs,
                vertical: AppSpacing.xxl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: FscmLogo(
                        size: 56,
                        borderRadius: AppRadius.sheet,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    Text(
                      'FSCM',
                      style: AppText.display.copyWith(
                        fontSize: 28,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.s6),
                    Text(
                      'Đặt hàng, giao nhận và theo dõi hàng tươi ngắn hạn - kể cả khi mất mạng.',
                      style: AppText.bodyLarge
                          .copyWith(color: AppColors.textMuted, height: 1.5),
                    ),
                    const SizedBox(height: AppSpacing.xxl),
                    LabeledField('Email hoặc Số điện thoại',
                        builder: (labelText) => TextFormField(
                              controller: _identifier,
                              keyboardType: TextInputType.emailAddress,
                              decoration: InputDecoration(labelText: labelText),
                              validator: (v) {
                                final value = v?.trim() ?? '';
                                final isEmail =
                                    RegExp(r'^\S+@\S+\.\S+$').hasMatch(value);
                                final isPhone = RegExp(r'^0\d{9}$')
                                    .hasMatch(value.replaceAll(' ', ''));
                                return isEmail || isPhone
                                    ? null
                                    : 'Nhập email hoặc số điện thoại hợp lệ';
                              },
                            )),
                    if (_passwordStep) ...[
                      const SizedBox(height: AppSpacing.md),
                      TextFormField(
                        controller: _password,
                        obscureText: _obscure,
                        decoration: InputDecoration(
                          labelText: 'Mật khẩu',
                          suffixIcon: IconButton(
                            tooltip: _obscure ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                            icon:
                                Icon(_obscure ? AppIcons.hide : AppIcons.show),
                          ),
                        ),
                        onFieldSubmitted: (_) => _submit(),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    if (authError != null)
                      InfoBanner(
                          text: authError,
                          tone: StatusTone.danger,
                          icon: AppIcons.error),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: Text(_busy
                          ? 'Đang xử lý...'
                          : (_passwordStep ? 'Đăng nhập' : 'Tiếp tục')),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _busy
                            ? null
                            : () => showForgotPasswordDialog(
                                context, _identifier.text.trim()),
                        child: const Text('Quên mật khẩu?'),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.card),
                    Row(
                      children: <Widget>[
                        const Expanded(child: Divider()),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.s10),
                          child: Text(
                            'hoặc',
                            style: AppText.bodySmall
                                .copyWith(color: AppColors.textMuted),
                          ),
                        ),
                        const Expanded(child: Divider()),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.card),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _submitGoogle,
                      icon: Image.asset(
                        'assets/images/google_g_logo.png',
                        width: 20,
                        height: 20,
                      ),
                      label: const Text('Đăng nhập bằng Google'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
