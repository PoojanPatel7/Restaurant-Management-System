import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/widgets.dart';
import 'login_pin_pad.dart';
import 'login_staff_selector.dart';

/// Dark/White theme-adaptive username and password authentication form with
/// smooth text-entry feedback, focus elevation, role quick-fill pills, and
/// animated state banners.
class LoginPasswordForm extends StatefulWidget {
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
    this.accounts = const [],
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
  final List<UserAccount> accounts;

  @override
  State<LoginPasswordForm> createState() => _LoginPasswordFormState();
}

class _LoginPasswordFormState extends State<LoginPasswordForm> {
  final FocusNode _usernameFocus = FocusNode(debugLabel: 'pwd_username_focus');
  final FocusNode _passwordFocus = FocusNode(debugLabel: 'pwd_password_focus');
  bool _usernameFocused = false;
  bool _passwordFocused = false;

  bool get _isLockedOut => widget.lockoutSecondsLeft > 0;

  @override
  void initState() {
    super.initState();
    _usernameFocus.addListener(_onFocusChange);
    _passwordFocus.addListener(_onFocusChange);
    widget.usernameController.addListener(_onTextChange);
    widget.passwordController.addListener(_onTextChange);
  }

  @override
  void didUpdateWidget(covariant LoginPasswordForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.usernameController != widget.usernameController) {
      oldWidget.usernameController.removeListener(_onTextChange);
      widget.usernameController.addListener(_onTextChange);
    }
    if (oldWidget.passwordController != widget.passwordController) {
      oldWidget.passwordController.removeListener(_onTextChange);
      widget.passwordController.addListener(_onTextChange);
    }
  }

  void _onFocusChange() {
    if (!mounted) return;
    setState(() {
      _usernameFocused = _usernameFocus.hasFocus;
      _passwordFocused = _passwordFocus.hasFocus;
    });
  }

  void _onTextChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.usernameController.removeListener(_onTextChange);
    widget.passwordController.removeListener(_onTextChange);
    _usernameFocus.removeListener(_onFocusChange);
    _passwordFocus.removeListener(_onFocusChange);
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reduced = PgMotion.reduced(context);
    final usernameText = widget.usernameController.text.trim();
    final isUsernameSyntaxValid =
        usernameText.isNotEmpty && PgValidators.username(usernameText) == null;
    final passwordLen = widget.passwordController.text.length;

    return Form(
      key: widget.formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                'STAFF CREDENTIALS',
                style: AppTextStyles.label.copyWith(
                  color: tokens.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.0,
                ),
              ),
              const Spacer(),
              Text(
                'Username & Password',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textMuted,
                  fontSize: 11,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (widget.accounts.isNotEmpty) ...[
            _QuickRoleChipGrid(
              accounts: widget.accounts,
              selectedUsername: usernameText,
              enabled: !_isLockedOut && !widget.isBusy,
              onSelect: (acc) {
                widget.usernameController.text = acc.username;
                widget.usernameController.selection =
                    TextSelection.collapsed(offset: acc.username.length);
                _passwordFocus.requestFocus();
              },
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          AnimatedContainer(
            duration: PgMotion.duration(context, PgMotion.fast),
            curve: PgMotion.standardEasing,
            decoration: BoxDecoration(
              borderRadius: AppRadius.controlBorder,
              boxShadow: _usernameFocused && !reduced
                  ? [
                      BoxShadow(
                        color: tokens.primary.withValues(
                          alpha: tokens.isDark ? 0.16 : 0.12,
                        ),
                        blurRadius: 12,
                        spreadRadius: 1,
                      ),
                    ]
                  : const [],
            ),
            child: TextFormField(
              key: const Key('login_username_field'),
              focusNode: _usernameFocus,
              controller: widget.usernameController,
              enabled: !_isLockedOut && !widget.isBusy,
              textInputAction: TextInputAction.next,
              onFieldSubmitted: (_) => _passwordFocus.requestFocus(),
              style: AppTextStyles.body.copyWith(color: tokens.textPrimary),
              decoration: InputDecoration(
                labelText: 'Username',
                hintText: 'e.g. admin, waiter, kitchen, cashier',
                filled: true,
                fillColor: _usernameFocused
                    ? tokens.surfaceCard
                    : tokens.surfaceLow,
                prefixIcon: AnimatedScale(
                  scale: _usernameFocused ? 1.08 : 1.0,
                  duration: PgMotion.duration(context, PgMotion.instant),
                  child: Icon(
                    LucideIcons.user,
                    size: 18,
                    color: _usernameFocused
                        ? tokens.primary
                        : tokens.textSecondary,
                  ),
                ),
                suffixIcon: AnimatedSwitcher(
                  duration: PgMotion.duration(context, PgMotion.fast),
                  transitionBuilder: (child, anim) => ScaleTransition(
                    scale: anim,
                    child: FadeTransition(opacity: anim, child: child),
                  ),
                  child: isUsernameSyntaxValid
                      ? Padding(
                          key: const ValueKey('valid_user'),
                          padding: const EdgeInsets.only(right: 12),
                          child: Icon(
                            LucideIcons.circleCheck,
                            size: 16,
                            color: tokens.success,
                          ),
                        )
                      : const SizedBox.shrink(key: ValueKey('empty_user')),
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
                  borderSide: BorderSide(color: tokens.primary, width: 1.5),
                ),
              ),
              validator: PgValidators.username,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          AnimatedContainer(
            duration: PgMotion.duration(context, PgMotion.fast),
            curve: PgMotion.standardEasing,
            decoration: BoxDecoration(
              borderRadius: AppRadius.controlBorder,
              boxShadow: _passwordFocused && !reduced
                  ? [
                      BoxShadow(
                        color: tokens.primary.withValues(
                          alpha: tokens.isDark ? 0.16 : 0.12,
                        ),
                        blurRadius: 12,
                        spreadRadius: 1,
                      ),
                    ]
                  : const [],
            ),
            child: TextFormField(
              key: const Key('login_password_field'),
              focusNode: _passwordFocus,
              controller: widget.passwordController,
              enabled: !_isLockedOut && !widget.isBusy,
              obscureText: widget.obscurePassword,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) {
                if (!_isLockedOut && !widget.isBusy) widget.onSubmit();
              },
              style: AppTextStyles.body.copyWith(color: tokens.textPrimary),
              decoration: InputDecoration(
                labelText: 'Password',
                hintText: 'Enter staff password',
                filled: true,
                fillColor: _passwordFocused
                    ? tokens.surfaceCard
                    : tokens.surfaceLow,
                prefixIcon: AnimatedScale(
                  scale: _passwordFocused ? 1.08 : 1.0,
                  duration: PgMotion.duration(context, PgMotion.instant),
                  child: Icon(
                    LucideIcons.lock,
                    size: 18,
                    color: _passwordFocused
                        ? tokens.primary
                        : tokens.textSecondary,
                  ),
                ),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedSwitcher(
                      duration: PgMotion.duration(context, PgMotion.fast),
                      child: passwordLen > 0
                          ? Container(
                              key: ValueKey('pwd_len_$passwordLen'),
                              margin: const EdgeInsets.only(right: 4),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.surfaceLowest,
                                borderRadius: AppRadius.pillBorder,
                              ),
                              child: Text(
                                '$passwordLen',
                                style: AppTextStyles.monoSmall.copyWith(
                                  color: tokens.textSecondary,
                                  fontSize: 10.5,
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                    IconButton(
                      onPressed: widget.onToggleObscure,
                      tooltip: widget.obscurePassword
                          ? 'Show password'
                          : 'Hide password',
                      icon: AnimatedSwitcher(
                        duration: PgMotion.duration(context, PgMotion.instant),
                        child: Icon(
                          widget.obscurePassword
                              ? LucideIcons.eye
                              : LucideIcons.eyeOff,
                          key: ValueKey(widget.obscurePassword),
                          size: 18,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                  ],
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
                  borderSide: BorderSide(color: tokens.primary, width: 1.5),
                ),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Password is required.';
                }
                return null;
              },
            ),
          ),
          AnimatedSwitcher(
            duration: PgMotion.duration(context, PgMotion.fast),
            switchInCurve: PgMotion.emphasizedDecelerate,
            switchOutCurve: PgMotion.emphasizedAccelerate,
            child: _isLockedOut
                ? Padding(
                    key: ValueKey('pwd_lockout_${widget.lockoutSecondsLeft}'),
                    padding: const EdgeInsets.only(top: AppSpacing.md),
                    child: LoginLockoutBanner(
                      secondsLeft: widget.lockoutSecondsLeft,
                    ),
                  )
                : (widget.errorMessage != null &&
                          widget.errorMessage!.trim().isNotEmpty
                      ? Padding(
                          key: ValueKey('pwd_err_${widget.errorMessage}'),
                          padding: const EdgeInsets.only(top: AppSpacing.md),
                          child: LoginErrorBanner(
                            message: widget.errorMessage!,
                          ),
                        )
                      : const SizedBox.shrink(key: ValueKey('pwd_no_err'))),
          ),
          const SizedBox(height: AppSpacing.lg),
          PgButton(
            key: const Key('login_password_submit_btn'),
            label: 'Sign In with Password',
            icon: LucideIcons.arrowRight,
            expand: true,
            isLoading: widget.isBusy,
            onPressed: (_isLockedOut || widget.isBusy)
                ? null
                : widget.onSubmit,
          ),
        ],
      ),
    );
  }
}

class _QuickRoleChipGrid extends StatelessWidget {
  const _QuickRoleChipGrid({
    required this.accounts,
    required this.selectedUsername,
    required this.enabled,
    required this.onSelect,
  });

  final List<UserAccount> accounts;
  final String selectedUsername;
  final bool enabled;
  final ValueChanged<UserAccount> onSelect;

  @override
  Widget build(BuildContext context) {
    const perRow = 3;
    final rows = <Widget>[];
    for (var i = 0; i < accounts.length; i += perRow) {
      final end = (i + perRow).clamp(0, accounts.length);
      final chunk = accounts.sublist(i, end);
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 6));
      rows.add(
        Row(
          children: [
            for (var c = 0; c < chunk.length; c++) ...[
              if (c > 0) const SizedBox(width: 6),
              Expanded(
                child: _QuickRoleUsernameChip(
                  account: chunk[c],
                  selected:
                      selectedUsername.toLowerCase() ==
                      chunk[c].username.toLowerCase(),
                  enabled: enabled,
                  onTap: () => onSelect(chunk[c]),
                ),
              ),
            ],
            for (var empty = chunk.length; empty < perRow; empty++) ...[
              const SizedBox(width: 6),
              const Expanded(child: SizedBox.shrink()),
            ],
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: rows,
    );
  }
}

class _QuickRoleUsernameChip extends StatelessWidget {
  const _QuickRoleUsernameChip({
    required this.account,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final UserAccount account;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final roleAccent = staffRoleColor(account.role, tokens);

    return PgPressable(
      enabled: enabled,
      onTap: onTap,
      pressedScale: 0.96,
      enableHoverTint: false,
      borderRadius: AppRadius.pillBorder,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? roleAccent.withValues(alpha: tokens.isDark ? 0.22 : 0.12)
              : tokens.surfaceLow,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected ? roleAccent : tokens.hairlineBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: roleAccent,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                '${shortRoleLabel(account.role)} · @${account.username}',
                style: AppTextStyles.caption.copyWith(
                  color: selected ? roleAccent : tokens.textSecondary,
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
