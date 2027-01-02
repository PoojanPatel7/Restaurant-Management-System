import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/plategrid_theme.dart';
import 'pg_button.dart';
import 'pg_motion_widgets.dart';

/// Refined Apple-style confirmation popup for guarded & destructive actions
/// (Lock Terminal, Sign Out, Voids, Deletes, Restores).
class PgConfirmDialog extends StatefulWidget {
  const PgConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    this.confirmLabel = 'Confirm',
    this.cancelLabel = 'Cancel',
    this.isDestructive = false,
    this.icon,
    this.accentColor,
    this.onConfirmAsync,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final bool isDestructive;
  final IconData? icon;
  final Color? accentColor;
  final FutureOr<void> Function()? onConfirmAsync;

  /// Displays the dialog and returns `true` if confirmed.
  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Confirm',
    String cancelLabel = 'Cancel',
    bool isDestructive = false,
    IconData? icon,
    Color? accentColor,
    FutureOr<void> Function()? onConfirmAsync,
  }) async {
    final result = await showPgModalDialog<bool>(
      context: context,
      builder: (_) => PgConfirmDialog(
        title: title,
        message: message,
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
        isDestructive: isDestructive,
        icon: icon,
        accentColor: accentColor,
        onConfirmAsync: onConfirmAsync,
      ),
    );
    return result ?? false;
  }

  /// Displays an Apple-style confirmation popup before locking the terminal.
  static Future<bool> confirmLockTerminal(
    BuildContext context, {
    String? userName,
  }) {
    final who = (userName != null && userName.trim().isNotEmpty)
        ? "${userName.trim()}'s"
        : 'Your';
    return show(
      context,
      title: 'Lock Terminal?',
      message:
          '$who session will pause and require a staff PIN to resume. All open tables, KOTs, and carts stay safely preserved.',
      confirmLabel: 'Lock Terminal',
      cancelLabel: 'Stay Active',
      isDestructive: false,
      icon: LucideIcons.lock,
      accentColor: context.pgTokens.primary,
    );
  }

  /// Displays an Apple-style confirmation popup before signing out.
  static Future<bool> confirmLogout(
    BuildContext context, {
    String? userName,
  }) {
    final who = (userName != null && userName.trim().isNotEmpty)
        ? ' (${userName.trim()})'
        : '';
    return show(
      context,
      title: 'Sign Out of Dawatos?',
      message:
          'You will sign out$who and return to the Staff Sign In screen. Active outlet data remains saved.',
      confirmLabel: 'Sign Out',
      cancelLabel: 'Cancel',
      isDestructive: true,
      icon: LucideIcons.logOut,
    );
  }

  /// Displays a confirmation dialog requiring an audit reason string.
  static Future<String?> showWithReason(
    BuildContext context, {
    required String title,
    required String message,
    String hintText = 'Reason (required for audit log)',
    String confirmLabel = 'Confirm',
    String cancelLabel = 'Cancel',
    bool isDestructive = true,
    FutureOr<void> Function(String reason)? onConfirmAsync,
  }) {
    return showPgModalDialog<String>(
      context: context,
      builder: (_) => _PgReasonConfirmDialog(
        title: title,
        message: message,
        hintText: hintText,
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
        isDestructive: isDestructive,
        onConfirmAsync: onConfirmAsync,
      ),
    );
  }

  @override
  State<PgConfirmDialog> createState() => _PgConfirmDialogState();
}

class _PgConfirmDialogState extends State<PgConfirmDialog> {
  bool _isBusy = false;

  Future<void> _handleConfirm() async {
    if (_isBusy) return;
    final asyncCb = widget.onConfirmAsync;
    if (asyncCb == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() => _isBusy = true);
    try {
      await asyncCb();
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) setState(() => _isBusy = false);
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final accent =
        widget.accentColor ??
        (widget.isDestructive ? tokens.danger : tokens.primary);

    return PopScope(
      canPop: !_isBusy,
      child: Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 368),
          child: Container(
            key: const Key('pg_apple_confirm_dialog'),
            padding: const EdgeInsets.fromLTRB(24, 26, 24, 22),
            decoration: BoxDecoration(
              color: tokens.surfaceCard,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: tokens.hairlineBorder),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: tokens.isDark ? 0.56 : 0.16,
                  ),
                  blurRadius: 36,
                  offset: const Offset(0, 18),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: accent.withValues(
                        alpha: tokens.isDark ? 0.20 : 0.11,
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      widget.icon ??
                          (widget.isDestructive
                              ? LucideIcons.alertTriangle
                              : LucideIcons.shieldCheck),
                      size: 24,
                      color: accent,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.h2.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.35,
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  widget.message,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.body.copyWith(
                    fontSize: 13.5,
                    height: 1.45,
                    color: tokens.textSecondary,
                  ),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: PgButton(
                        label: widget.cancelLabel,
                        variant: PgButtonVariant.outline,
                        onPressed: _isBusy
                            ? null
                            : () => Navigator.of(context).pop(false),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: PgButton(
                        label: widget.confirmLabel,
                        variant: widget.isDestructive
                            ? PgButtonVariant.danger
                            : PgButtonVariant.primary,
                        isLoading: _isBusy,
                        onPressed: _handleConfirm,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PgReasonConfirmDialog extends StatefulWidget {
  const _PgReasonConfirmDialog({
    required this.title,
    required this.message,
    required this.hintText,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.isDestructive,
    this.onConfirmAsync,
  });

  final String title;
  final String message;
  final String hintText;
  final String confirmLabel;
  final String cancelLabel;
  final bool isDestructive;
  final FutureOr<void> Function(String reason)? onConfirmAsync;

  @override
  State<_PgReasonConfirmDialog> createState() => _PgReasonConfirmDialogState();
}

class _PgReasonConfirmDialogState extends State<_PgReasonConfirmDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;
  bool _isBusy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isBusy) return;
    final trimmed = _controller.text.trim();
    if (trimmed.length < 3) {
      setState(() => _error = 'Please enter at least 3 characters.');
      return;
    }
    if (trimmed.length > 300) {
      setState(() => _error = 'Reason must be at most 300 characters.');
      return;
    }
    final asyncCb = widget.onConfirmAsync;
    if (asyncCb == null) {
      Navigator.of(context).pop(trimmed);
      return;
    }
    setState(() {
      _isBusy = true;
      _error = null;
    });
    try {
      await asyncCb(trimmed);
      if (mounted) Navigator.of(context).pop(trimmed);
    } catch (_) {
      if (mounted) setState(() => _isBusy = false);
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final accent = widget.isDestructive ? tokens.danger : tokens.primary;

    return PopScope(
      canPop: !_isBusy,
      child: Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Container(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
            decoration: BoxDecoration(
              color: tokens.surfaceCard,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: tokens.hairlineBorder),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: tokens.isDark ? 0.56 : 0.16,
                  ),
                  blurRadius: 36,
                  offset: const Offset(0, 18),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: accent.withValues(
                          alpha: tokens.isDark ? 0.20 : 0.11,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        widget.isDestructive
                            ? LucideIcons.alertTriangle
                            : LucideIcons.shieldCheck,
                        size: 18,
                        color: accent,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.title,
                        style: AppTextStyles.h2.copyWith(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  widget.message,
                  style: AppTextStyles.body.copyWith(
                    fontSize: 13.5,
                    height: 1.45,
                    color: tokens.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _controller,
                  autofocus: true,
                  enabled: !_isBusy,
                  maxLines: 2,
                  minLines: 1,
                  maxLength: 300,
                  style: AppTextStyles.body.copyWith(color: tokens.textPrimary),
                  decoration: InputDecoration(
                    hintText: widget.hintText,
                    errorText: _error,
                    counterText: '',
                  ),
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: PgButton(
                        label: widget.cancelLabel,
                        variant: PgButtonVariant.outline,
                        onPressed: _isBusy
                            ? null
                            : () => Navigator.of(context).pop(null),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: PgButton(
                        label: widget.confirmLabel,
                        variant: widget.isDestructive
                            ? PgButtonVariant.danger
                            : PgButtonVariant.primary,
                        isLoading: _isBusy,
                        onPressed: _submit,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
