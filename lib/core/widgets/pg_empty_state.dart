import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/plategrid_theme.dart';
import 'pg_button.dart';
import 'pg_motion_widgets.dart';

/// Friendly zero-data placeholder for lists, queues, and tables.
class PgEmptyState extends StatelessWidget {
  const PgEmptyState({
    super.key,
    required this.title,
    this.message,
    this.icon = LucideIcons.inbox,
    this.actionLabel,
    this.onAction,
    this.animate = true,
  });

  final String title;
  final String? message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Center(
      child: PgFadeSlideIn(
        animate: animate,
        beginOffset: const Offset(0, 12),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: tokens.isDark
                      ? tokens.surfaceElevated
                      : tokens.surfaceLowest,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  icon,
                  size: 26,
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                title,
                textAlign: TextAlign.center,
                style: AppTextStyles.h3.copyWith(color: tokens.textPrimary),
              ),
              if (message != null && message!.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: Text(
                    message!,
                    textAlign: TextAlign.center,
                    style: AppTextStyles.body.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
              ],
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: AppSpacing.xl),
                PgButton(
                  label: actionLabel!,
                  onPressed: onAction,
                  icon: LucideIcons.plus,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
