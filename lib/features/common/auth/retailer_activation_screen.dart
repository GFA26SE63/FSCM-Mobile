import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:fscm_mobile/shared/widgets/labeled_field.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/models/otp_request_result.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/password_requirements.dart';

class RetailerActivationScreen extends ConsumerStatefulWidget {
  const RetailerActivationScreen({super.key, this.identifier});
  final String? identifier;

  @override
  ConsumerState<RetailerActivationScreen> createState() =>
      _RetailerActivationScreenState();
}

class _RetailerActivationScreenState
    extends ConsumerState<RetailerActivationScreen> {
  final _phone = TextEditingController();
  final _otp = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  OtpRequestResult? _challenge;
  int _step = 0;
  int _resendSeconds = 0;
  bool _busy = false;
  String? _setupToken;
  String? _error;
  String? _otpUnavailableMessage;
  Timer? _timer;

  bool get _canResend => !_busy && _resendSeconds == 0;

  @override
  void initState() {
    super.initState();
    if (widget.identifier != null) {
      _phone.text = widget.identifier!;
      WidgetsBinding.instance.addPostFrameCallback((_) => _requestOtp());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _phone.dispose();
    _otp.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _startCooldown(DateTime availableAt) {
    _timer?.cancel();
    void refresh() {
      if (!mounted) return;
      final remaining =
          (availableAt.difference(DateTime.now()).inMilliseconds / 1000).ceil();
      setState(() => _resendSeconds = remaining > 0 ? remaining : 0);
    }

    refresh();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      refresh();
      if (_resendSeconds == 0) timer.cancel();
    });
  }

  Future<void> _requestOtp() async {
    if (!mounted || _busy || (_step == 1 && !_canResend)) return;
    if (_phone.text.trim().isEmpty) {
      setState(() => _error = 'Nhập Email hoặc số điện thoại hợp lệ.');
      return;
    }
    await _run(() async {
      final challenge = await ref
          .read(authControllerProvider.notifier)
          .requestActivationOtp(_phone.text.replaceAll(' ', ''));
      if (mounted) {
        setState(() {
          _step = 1;
          _challenge = challenge;
          _otpUnavailableMessage = null;
          _otp.clear();
        });
        _startCooldown(challenge.resendAvailableAt);
      }
    });
  }

  Future<void> _verifyOtp() async {
    if (_busy || _otpUnavailableMessage != null) return;
    final length = _challenge?.codeLength;
    if (length == null) return;
    if (_otp.text.length != length) {
      setState(() => _error = 'OTP phải gồm đúng $length chữ số.');
      return;
    }
    FocusScope.of(context).unfocus();
    await _run(() async {
      final token = await ref
          .read(authControllerProvider.notifier)
          .verifyActivationOtp(_phone.text.replaceAll(' ', ''), _otp.text);
      if (mounted) {
        setState(() {
          _setupToken = token;
          _step = 2;
        });
      }
    }, verifyingOtp: true);
  }

  Future<void> _setPassword() async {
    final password = _password.text.trim();
    if (!PasswordPolicy.isValid(password)) {
      setState(() =>
          _error = 'Mật khẩu chưa đạt đủ các yêu cầu bên dưới ô mật khẩu.');
      return;
    }
    if (password != _confirm.text.trim()) {
      setState(() => _error = 'Mật khẩu xác nhận không khớp.');
      return;
    }
    await _run(() async {
      final ok = await ref
          .read(authControllerProvider.notifier)
          .completeActivation(_setupToken!, password);
      if (mounted && !ok) {
        setState(() => _error = ref.read(authControllerProvider).error ??
            'Không thể hoàn tất kích hoạt. Vui lòng thử lại.');
      }
    });
  }

  Future<void> _run(Future<void> Function() action,
      {bool verifyingOtp = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        if (verifyingOtp && error is ApiException) {
          switch (error.code) {
            case 'otp_attempts_exceeded':
              _otpUnavailableMessage =
                  'Bạn đã nhập sai OTP quá số lần cho phép. Hãy yêu cầu mã mới.';
              // A consumed challenge no longer has a resend cooldown.
              _timer?.cancel();
              _resendSeconds = 0;
              return;
            case 'otp_expired':
              _otpUnavailableMessage = error.message;
              return;
          }
        }
        _error = ApiException.describe(error);
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _goBack() {
    FocusScope.of(context).unfocus();
    setState(() {
      if (_step == 2) {
        _setupToken = null;
        _password.clear();
        _confirm.clear();
        _otpUnavailableMessage =
            'Mã OTP đã được xác minh. Hãy yêu cầu mã mới để tiếp tục.';
      } else {
        _otpUnavailableMessage = null;
      }
      _step--;
      _error = null;
    });
  }

  void _returnToLogin() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.login);
    }
  }

  static const List<String> _titles = <String>[
    'Xác nhận tài khoản',
    'Nhập mã OTP',
    'Tạo mật khẩu',
  ];

  @override
  Widget build(BuildContext context) {
    final needsNewOtp = _step == 1 && _otpUnavailableMessage != null;
    final errors = [
      if (_step == 1 && _otpUnavailableMessage != null) _otpUnavailableMessage!,
      if (_error != null) _error!,
    ];
    final resendLabel = _resendSeconds > 0
        ? 'Gửi lại sau $_resendSeconds giây'
        : 'Gửi mã OTP mới';
    return AppScaffold(
      backgroundColor: AppColors.surface,
      appBar: AppHeader(
        automaticallyImplyLeading: false,
        leading: IconButton(
          icon: const BackButtonIcon(),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: _busy ? null : (_step == 0 ? _returnToLogin : _goBack),
        ),
        title: const Text('Kích hoạt tài khoản'),
      ),
      body: SafeArea(
          child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _StepProgress(step: _step, total: _titles.length),
                    const SizedBox(height: AppSpacing.lg),
                    Text(_titles[_step],
                        style: AppText.display.copyWith(color: AppColors.text)),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      _step == 0
                          ? 'Nhập email hoặc số điện thoại liên kết với tài khoản điểm bán.'
                          : _step == 1
                              ? 'Mã đã gửi qua ${_challenge?.channel == 'Sms' ? 'SMS' : 'email'} tới ${_challenge?.maskedDestination ?? ''}. OTP có hiệu lực ${_challenge?.lifetimeMinutes ?? 0} phút, tối đa ${_challenge?.maxFailedAttempts ?? 0} lần nhập sai.'
                              : 'Tạo mật khẩu để hoàn tất kích hoạt.',
                      style: AppText.bodyMedium
                          .copyWith(color: AppColors.textMuted, height: 1.5),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    if (_step == 0)
                      LabeledField('Email hoặc số điện thoại',
                          builder: (labelText) => TextField(
                              controller: _phone,
                              enabled: !_busy,
                              keyboardType: TextInputType.emailAddress,
                              decoration:
                                  InputDecoration(labelText: labelText))),
                    if (_step == 1) ...[
                      TextField(
                          controller: _otp,
                          enabled: !_busy && !needsNewOtp,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          autofillHints: const [AutofillHints.oneTimeCode],
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _verifyOtp(),
                          onChanged: (_) {
                            if (_error != null) setState(() => _error = null);
                          },
                          maxLength: _challenge?.codeLength,
                          textAlign: TextAlign.center,
                          style: AppText.display.copyWith(
                              letterSpacing: 8, color: AppColors.text),
                          decoration:
                              const InputDecoration(labelText: 'Mã OTP')),
                    ],
                    if (_step == 2)
                      NewPasswordFields(
                        password: _password,
                        confirm: _confirm,
                        enabled: !_busy,
                      ),
                    if (errors.isNotEmpty)
                      Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.sm),
                          child: Semantics(
                              liveRegion: true,
                              child: InfoBanner(
                                  text: errors.join('\n'),
                                  tone: StatusTone.danger,
                                  icon: AppIcons.error))),
                    const SizedBox(height: AppSpacing.lg),
                    FilledButton(
                      onPressed: switch (_step) {
                        _ when _busy => null,
                        0 => _requestOtp,
                        1 when needsNewOtp => _canResend ? _requestOtp : null,
                        1 => _verifyOtp,
                        _ => _setPassword,
                      },
                      child: Text(switch (_step) {
                        _ when _busy => 'Đang xử lý...',
                        0 => 'Gửi OTP',
                        1 when needsNewOtp => resendLabel,
                        1 => 'Xác minh OTP',
                        _ => 'Tạo mật khẩu',
                      }),
                    ),
                    if (_step == 1)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.sm),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          runSpacing: AppSpacing.sm,
                          children: [
                            if (!needsNewOtp)
                              TextButton(
                                onPressed: _canResend ? _requestOtp : null,
                                child: Text(resendLabel),
                              ),
                            if (_challenge?.channel == 'Email')
                              TextButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => launchUrl(Uri(scheme: 'mailto')),
                                icon: const Icon(AppIcons.mail),
                                label: const Text('Mở email'),
                              ),
                          ],
                        ),
                      ),
                    TextButton(
                        onPressed: _busy ? null : _returnToLogin,
                        child: const Text('Về đăng nhập')),
                  ]))),
    );
  }
}

/// 3-segment progress bar and "Bước n/3" label (prototype step indicator).
class _StepProgress extends StatelessWidget {
  const _StepProgress({required this.step, required this.total});

  final int step;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            for (var i = 0; i < total; i++) ...<Widget>[
              if (i > 0) const SizedBox(width: AppSpacing.s6),
              Expanded(
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: i <= step ? AppColors.primary : AppColors.divider,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text('Bước ${step + 1}/$total',
            style: AppText.bodySmall.copyWith(
                color: AppColors.textMuted, fontWeight: FontWeight.w600)),
      ],
    );
  }
}
