import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/navigation/app_router.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import '../../settings/widgets/apple_settings_kit.dart';
import 'audit_log_classifier.dart';

/// Compact Apple-style header bar for the Audit & Security Logs screen.
///
/// Places the `< Settings` return pill inline with `Audit Logs`, live
/// integrity status pill, and anti-double-click `Verify Integrity` & `Export CSV`
/// buttons so maximum vertical space stays available for the ledger.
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
    final tokens = context.pgTokens;
    final width = MediaQuery.sizeOf(context).width;
    final isMobile = width < 740;

    final statusColor = switch (integrityStatus) {
      AuditIntegrityStatus.verified => tokens.success,
      AuditIntegrityStatus.pending => tokens.textSecondary,
      AuditIntegrityStatus.mismatch => tokens.danger,
    };

    final backPill = PgPressable(
      key: const Key('settings_back_btn'),
      onTap: () => GoRouter.maybeOf(context)?.go(AppRoutes.settings),
      borderRadius: AppRadius.pillBorder,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: tokens.surfaceLowest,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(color: tokens.hairlineBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.chevronLeft, size: 15, color: tokens.primary),
            const SizedBox(width: 2),
            Text(
              'Settings',
              style: AppTextStyles.caption.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: tokens.primary,
              ),
            ),
          ],
        ),
      ),
    );

    final verifyButton = PgButton(
      key: const Key('logs_verify_integrity_btn'),
      label: 'Verify Integrity',
      icon: LucideIcons.shieldCheck,
      iconColor: tokens.primary,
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

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            backPill,
            Text(
              'Audit Logs',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.display.copyWith(
                fontSize: isMobile ? 20 : 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: tokens.textPrimary,
              ),
            ),
            AppleStatusPill(
              label: integrityStatus.label,
              color: statusColor,
              showDot: true,
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          integritySummary != null && integritySummary!.isNotEmpty
              ? integritySummary!
              : 'Plain-English activity & security trail · $filteredCount events shown',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.caption.copyWith(
            fontSize: 12,
            color: integrityStatus == AuditIntegrityStatus.mismatch
                ? tokens.danger
                : tokens.textSecondary,
          ),
        ),
      ],
    );

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 14 : 16,
        vertical: isMobile ? 10 : 10,
      ),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: isMobile
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                titleBlock,
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: verifyButton),
                    const SizedBox(width: 8),
                    Expanded(child: exportButton),
                  ],
                ),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: titleBlock),
                const SizedBox(width: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [verifyButton, exportButton],
                ),
              ],
            ),
    );
  }
}
