import 'package:flutter/material.dart';

import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';

/// One rule of the account password policy.
class PasswordRequirement {
  const PasswordRequirement(this.label, this.isMet);

  final String label;
  final bool Function(String password) isMet;
}

/// Mirrors the backend `IdentityService.ValidatePassword`: at least 12 characters with an
/// uppercase letter, a lowercase letter, a digit and a special character. Letters and digits
/// are Unicode-aware (`char.IsUpper` / `IsLower` / `IsDigit` / `IsLetterOrDigit` in .NET), so
/// e.g. "Ă" counts as an uppercase letter and not as a special character.
class PasswordPolicy {
  PasswordPolicy._();

  static const int minLength = 12;

  static final RegExp _upper = RegExp(r'\p{Lu}', unicode: true);
  static final RegExp _lower = RegExp(r'\p{Ll}', unicode: true);
  static final RegExp _digit = RegExp(r'\p{Nd}', unicode: true);
  static final RegExp _special = RegExp(r'[^\p{L}\p{Nd}]', unicode: true);

  static final List<PasswordRequirement> requirements = <PasswordRequirement>[
    PasswordRequirement(
        'Tối thiểu $minLength ký tự', (p) => p.length >= minLength),
    PasswordRequirement('Ít nhất 1 chữ hoa (A-Z)', _upper.hasMatch),
    PasswordRequirement('Ít nhất 1 chữ thường (a-z)', _lower.hasMatch),
    PasswordRequirement('Ít nhất 1 chữ số (0-9)', _digit.hasMatch),
    PasswordRequirement(
        'Ít nhất 1 ký tự đặc biệt (! @ # \$ % ...)', _special.hasMatch),
  ];

  static bool isValid(String password) =>
      requirements.every((rule) => rule.isMet(password));
}

class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    required this.enabled,
    required this.autofillHint,
    this.textInputAction,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final bool enabled;
  final String autofillHint;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    // Inside the field a long label is cut off at very large text.
    final huge = isHugeText(context);
    final field = TextField(
      controller: widget.controller,
      enabled: widget.enabled,
      obscureText: _obscure,
      autofillHints: [widget.autofillHint],
      textInputAction: widget.textInputAction,
      onSubmitted: widget.onSubmitted,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: huge ? null : widget.label,
        suffixIcon: IconButton(
          tooltip: _obscure ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
          onPressed: widget.enabled
              ? () => setState(() => _obscure = !_obscure)
              : null,
          icon: Icon(_obscure ? AppIcons.hide : AppIcons.show),
        ),
      ),
    );
    if (!huge) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ExcludeSemantics(child: Text(widget.label)),
        Semantics(label: widget.label, child: field),
      ],
    );
  }
}

class NewPasswordFields extends StatelessWidget {
  const NewPasswordFields({
    super.key,
    required this.password,
    required this.confirm,
    required this.enabled,
  });

  final TextEditingController password;
  final TextEditingController confirm;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        PasswordField(
          controller: password,
          label: 'Mật khẩu mới',
          enabled: enabled,
          autofillHint: AutofillHints.newPassword,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: AppSpacing.sm),
        PasswordField(
          controller: confirm,
          label: 'Xác nhận mật khẩu',
          enabled: enabled,
          autofillHint: AutofillHints.newPassword,
        ),
        const SizedBox(height: AppSpacing.md),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: password,
          builder: (context, value, _) =>
              PasswordRequirementsChecklist(password: value.text.trim()),
        ),
      ],
    );
  }
}

/// Live checklist for the new password: each policy rule turns into a green tick as
/// soon as the typed password satisfies it.
class PasswordRequirementsChecklist extends StatelessWidget {
  const PasswordRequirementsChecklist({super.key, required this.password});

  final String password;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('password_requirements'),
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: AppRadius.controlAll,
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Yêu cầu mật khẩu',
            style: AppText.label
                .copyWith(fontWeight: FontWeight.w700, color: AppColors.text),
          ),
          const SizedBox(height: AppSpacing.s6),
          for (final rule in PasswordPolicy.requirements)
            _RequirementRow(label: rule.label, met: rule.isMet(password)),
        ],
      ),
    );
  }
}

class _RequirementRow extends StatelessWidget {
  const _RequirementRow({required this.label, required this.met});

  final String label;
  final bool met;

  @override
  Widget build(BuildContext context) {
    final color = met ? AppColors.success : AppColors.textMuted;
    return Semantics(
      label: '$label: ${met ? 'đã đạt' : 'chưa đạt'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: <Widget>[
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 150),
              child: Icon(
                met ? AppIcons.success : AppIcons.radioOff,
                key: ValueKey<bool>(met),
                size: AppIconSize.medium,
                color: met ? AppColors.success : AppColors.border,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                label,
                style: AppText.bodySmall.copyWith(
                  fontSize: 13,
                  color: color,
                  fontWeight: met ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
