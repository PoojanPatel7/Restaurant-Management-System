import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/plategrid_theme.dart';
import 'pg_button.dart';
import 'pg_motion_widgets.dart';

/// Confirmation dialog for destructive or guarded actions (voids, deletes, restores).
class PgConfirmDialog extends StatefulWidget {
  const PgConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    this.confirmLabel = 'Confirm',
    this.cancelLabel = 'Cancel',
    this.isDestructive = false,
    this.onConfirmAsync,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final bool isDestructive;
  final FutureOr<void> Function()? onConfirmAsync;

  /// Displays the dialog and returns `true` if confirmed.
  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Confirm',
    String cancelLabel = 'Cancel',
    bool isDestructive = false,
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
        onConfirmAsync: onConfirmAsync,
      ),
    );
    return result ?? false;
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
      ),
    );
  }

  @override
  State<PgConfirmDialog> createState() => _PgConfirmDialogState();
}

class _PgConfirmDialogState extends State<PgConfirmDialog> {
  bool _isBusy = false;

  Future<void> _handleConfirm() async {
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = widget.isDestructive
        ? AppColors.crimson
        : AppColors.burntSaffron;

    return AlertDialog(
      title: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: AppRadius.controlBorder,
              border: Border.all(color: accent.withValues(alpha: 0.25)),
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
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              widget.title,
              style: AppTextStyles.h2.copyWith(
                color: isDark
                    ? AppColors.textDarkPrimary
                    : AppColors.textLightPrimary,
              ),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Text(
          widget.message,
          style: AppTextStyles.body.copyWith(
            color: isDark
                ? AppColors.textDarkSecondary
                : AppColors.textLightSecondary,
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        0,
        AppSpacing.xl,
        AppSpacing.lg,
      ),
      actions: [
        PgButton(
          label: widget.cancelLabel,
          variant: PgButtonVariant.outline,
          onPressed: _isBusy ? null : () => Navigator.of(context).pop(false),
        ),
        PgButton(
          label: widget.confirmLabel,
          variant: widget.isDestructive
              ? PgButtonVariant.danger
              : PgButtonVariant.primary,
          isLoading: _isBusy,
          onPressed: _handleConfirm,
        ),
      ],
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
  });

  final String title;
  final String message;
  final String hintText;
  final String confirmLabel;
  final String cancelLabel;
  final bool isDestructive;

  @override
  State<_PgReasonConfirmDialog> createState() => _PgReasonConfirmDialogState();
}

class _PgReasonConfirmDialogState extends State<_PgReasonConfirmDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) {
      setState(() => _error = 'Please enter a reason');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = widget.isDestructive
        ? AppColors.crimson
        : AppColors.burntSaffron;

    return AlertDialog(
      title: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: AppRadius.controlBorder,
              border: Border.all(color: accent.withValues(alpha: 0.25)),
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
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              widget.title,
              style: AppTextStyles.h2.copyWith(
                color: isDark
                    ? AppColors.textDarkPrimary
                    : AppColors.textLightPrimary,
              ),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.message,
              style: AppTextStyles.body.copyWith(
                color: isDark
                    ? AppColors.textDarkSecondary
                    : AppColors.textLightSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            TextField(
              controller: _controller,
              autofocus: true,
              maxLines: 2,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: InputDecoration(
                hintText: widget.hintText,
                errorText: _error,
              ),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        0,
        AppSpacing.xl,
        AppSpacing.lg,
      ),
      actions: [
        PgButton(
          label: widget.cancelLabel,
          variant: PgButtonVariant.outline,
          onPressed: () => Navigator.of(context).pop(null),
        ),
        PgButton(
          label: widget.confirmLabel,
          variant: widget.isDestructive
              ? PgButtonVariant.danger
              : PgButtonVariant.primary,
          onPressed: _submit,
        ),
      ],
    );
  }
}
