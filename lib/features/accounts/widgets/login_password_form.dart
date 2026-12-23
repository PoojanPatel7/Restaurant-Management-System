import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/widgets.dart';
import 'login_pin_pad.dart';

/// Dark/White theme-adaptive username and password authentication form.
class LoginPasswordForm extends StatelessWidget {
  const LoginPasswordForm({
    super.key,
    required this.formKey,
    required this.usernameController,
    required this.passwordController,
    required this.obscurePassword,
    required this.isBusy,
    required this.lockoutSecondsLeft,
    required this.errorMessage,
    required this.onToggleObscure,
    required this.onSubmit,
  });

  final GlobalKey<FormState> formKey;
  final TextEditingController usernameController;
  final TextEditingController passwordController;
  final bool obscurePassword;
  final bool isBusy;
  final int lockoutSecondsLeft;
  final String? errorMessage;
  final VoidCallback onToggleObscure;
  final VoidCallback onSubmit;

  bool get _isLockedOut => lockoutSecondsLeft > 0;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    return Form(
      key: formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'STAFF CREDENTIALS',
            style: AppTextStyles.label.copyWith(
              color: tokens.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextFormField(
            key: const Key('login_username_field'),
            controller: usernameController,
            enabled: !_isLockedOut && !isBusy,
            textInputAction: TextInputAction.next,
            style: AppTextStyles.body.copyWith(color: tokens.textPrimary),
            decoration: InputDecoration(
              labelText: 'Username',
              hintText: 'e.g. admin, waiter1, cashier1',
              filled: true,
              fillColor: tokens.surfaceLow,
              prefixIcon: Icon(
                LucideIcons.user,
                size: 18,
                color: tokens.textSecondary,
              ),
              border: OutlineInputBorder(
                borderRadius: AppRadius.controlBorder,
                borderSide: BorderSide(color: tokens.hairlineBorder),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: AppRadius.controlBorder,
                borderSide: BorderSide(color: tokens.hairlineBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: AppRadius.controlBorder,
                borderSide: BorderSide(
                  color: tokens.electricApricot,
                  width: 1.5,
                ),
              ),
            ),
            validator: PgValidators.username,
          ),
          const SizedBox(height: AppSpacing.md),
          TextFormField(
            key: const Key('login_password_field'),
            controller: passwordController,
            enabled: !_isLockedOut && !isBusy,
            obscureText: obscurePassword,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) {
              if (!_isLockedOut && !isBusy) onSubmit();
            },
            style: AppTextStyles.body.copyWith(color: tokens.textPrimary),
            decoration: InputDecoration(
              labelText: 'Password',
              hintText: 'Enter staff password',
              filled: true,
              fillColor: tokens.surfaceLow,
              prefixIcon: Icon(
                LucideIcons.lock,
                size: 18,
                color: tokens.textSecondary,
              ),
              suffixIcon: IconButton(
                onPressed: onToggleObscure,
                tooltip: obscurePassword ? 'Show password' : 'Hide password',
                icon: Icon(
                  obscurePassword ? LucideIcons.eye : LucideIcons.eyeOff,
                  size: 18,
                  color: tokens.textSecondary,
                ),
              ),
              border: OutlineInputBorder(
                borderRadius: AppRadius.controlBorder,
                borderSide: BorderSide(color: tokens.hairlineBorder),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: AppRadius.controlBorder,
                borderSide: BorderSide(color: tokens.hairlineBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: AppRadius.controlBorder,
                borderSide: BorderSide(
                  color: tokens.electricApricot,
                  width: 1.5,
                ),
              ),
            ),
            validator: (value) {
              if (value == null || value.isEmpty) {
                return 'Password is required.';
              }
              return null;
            },
          ),

          if (_isLockedOut) ...[
            const SizedBox(height: AppSpacing.md),
            LoginLockoutBanner(secondsLeft: lockoutSecondsLeft),
          ] else if (errorMessage != null && errorMessage!.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            LoginErrorBanner(message: errorMessage!),
          ],

          const SizedBox(height: AppSpacing.lg),
          PgButton(
            key: const Key('login_password_submit_btn'),
            label: 'Sign In with Password',
            icon: LucideIcons.arrowRight,
            expand: true,
            isLoading: isBusy,
            onPressed: (_isLockedOut || isBusy) ? null : onSubmit,
          ),
        ],
      ),
    );
  }
}
