import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import 'audit_log_classifier.dart';

/// Top header bar for the Audit Logs & Security Ledger screen.
///
/// Displays the screen title, live integrity verification status subtitle,
/// anti-double-click protected `Verify Integrity` and `Export CSV` buttons, and
/// [PgThemeToggleButton] wired to `PgThemeRevealScope`.
class AuditLogsHeader extends StatelessWidget {
  const AuditLogsHeader({
    super.key,
    required this.integrityStatus,
    required this.integritySummary,
    required this.filteredCount,
    required this.onVerifyIntegrity,
    required this.onExportCsv,
  });

  final AuditIntegrityStatus integrityStatus;
  final String? integritySummary;
  final int filteredCount;
  final FutureOr<void> Function() onVerifyIntegrity;
  final FutureOr<void> Function() onExportCsv;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    final width = MediaQuery.sizeOf(context).width;
    final isMobile = width < 740;

    final statusColor = switch (integrityStatus) {
      AuditIntegrityStatus.verified => colors.primary,
      AuditIntegrityStatus.pending => colors.onSurfaceVariant,
      AuditIntegrityStatus.mismatch => colors.error,
    };

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Audit Logs',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.h1.copyWith(
            fontSize: isMobile ? 20 : 22,
            fontWeight: FontWeight.w700,
            color: colors.onSurface,
          ),
        ),
        const SizedBox(height: 2),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: 'Immutable Activity & Security Ledger • ',
                style: AppTextStyles.caption.copyWith(
                  fontSize: 12,
                  color: colors.onSurfaceVariant,
                ),
              ),
              TextSpan(
                text: integrityStatus.label,
                style: AppTextStyles.caption.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: statusColor,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
            ],
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        if (integritySummary != null && integritySummary!.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            integritySummary!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.monoSmall.copyWith(
              fontSize: 11,
              color: integrityStatus == AuditIntegrityStatus.mismatch
                  ? colors.error
                  : tokens.textMuted,
              fontFeatures: AppTextStyles.tabular,
            ),
          ),
        ],
      ],
    );

    final verifyButton = PgButton(
      key: const Key('logs_verify_integrity_btn'),
      label: 'Verify Integrity',
      icon: LucideIcons.shieldCheck,
      iconColor: colors.primary,
      variant: PgButtonVariant.outline,
      compact: true,
      actionKey: 'audit_verify_integrity',
      onPressedAsync: onVerifyIntegrity,
    );

    final exportButton = PgButton(
      key: const Key('logs_export_csv_btn'),
      label: 'Export CSV',
      icon: LucideIcons.download,
      variant: PgButtonVariant.primary,
      compact: true,
      actionKey: 'audit_export_csv',
      onPressedAsync: onExportCsv,
    );

    if (isMobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: titleBlock),
              const SizedBox(width: AppSpacing.sm),
              const PgThemeToggleButton(),
            ],
          ),
          const SizedBox(height: AppSpacing.sm + 2),
          Row(
            children: [
              Expanded(child: verifyButton),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: exportButton),
            ],
          ),
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: titleBlock),
        const SizedBox(width: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            verifyButton,
            exportButton,
            const PgThemeToggleButton(),
          ],
        ),
      ],
    );
  }
}
