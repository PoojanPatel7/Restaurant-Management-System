import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import 'audit_log_classifier.dart';

/// Clean Apple-style Event Inspector panel (desktop right rail) or bottom sheet
/// (tablet & mobile) showing plain-English event summary, actor metadata,
/// Before -> After change diff badges, tamper-evident hash verification, and
/// anti-double-click `Copy Event Details`.
class AuditEventInspector extends StatelessWidget {
  const AuditEventInspector({
    super.key,
    required this.event,
    required this.isFlagged,
    required this.onCopyDetails,
    this.isSheet = false,
  });

  final AuditClassifiedEvent? event;
  final bool isFlagged;
  final FutureOr<void> Function(AuditClassifiedEvent event) onCopyDetails;
  final bool isSheet;

  static final DateFormat _inspectorDateTime = DateFormat(
    'MMM dd, yyyy • hh:mm:ss a',
  );

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final current = event;

    final containerDecoration = isSheet
        ? null
        : BoxDecoration(
            color: tokens.surfaceCard,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: tokens.hairlineBorder),
          );

    if (current == null) {
      return Container(
        decoration: containerDecoration,
        padding: const EdgeInsets.all(24),
        child: const PgEmptyState(
          icon: LucideIcons.fileSearch,
          title: 'No Event Selected',
          message:
              'Tap any row in the ledger to inspect who performed it, exact before/after changes, and its verification hash.',
        ),
      );
    }

    final severityColor = switch (current.uiSeverity) {
      AuditUiSeverity.critical => tokens.danger,
      AuditUiSeverity.warning => const Color(0xFFD97706),
      AuditUiSeverity.info => const Color(0xFF007AFF),
      AuditUiSeverity.verified => tokens.success,
    };

    final hasDiffs = current.diffLines.isNotEmpty;

    final detailBody = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'EVENT INSPECTOR',
          style: AppTextStyles.label.copyWith(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.85,
            color: tokens.textMuted,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          current.headline,
          style: AppTextStyles.h2.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: tokens.textPrimary,
          ),
        ),
        if (current.entry.message.trim().isNotEmpty &&
            current.entry.message.trim() != current.headline.trim()) ...[
          const SizedBox(height: 4),
          Text(
            current.entry.message,
            style: AppTextStyles.body.copyWith(
              fontSize: 13,
              color: tokens.textSecondary,
              height: 1.4,
            ),
          ),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: severityColor.withValues(
                  alpha: tokens.isDark ? 0.22 : 0.12,
                ),
                borderRadius: AppRadius.pillBorder,
                border: Border.all(
                  color: severityColor.withValues(alpha: 0.4),
                ),
              ),
              child: Text(
                current.uiSeverity.label,
                style: AppTextStyles.label.copyWith(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: severityColor,
                ),
              ),
            ),
            Text(
              _inspectorDateTime.format(current.entry.timestamp.toLocal()),
              style: AppTextStyles.monoSmall.copyWith(
                fontSize: 11.5,
                color: tokens.textSecondary,
                fontFeatures: AppTextStyles.tabular,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Structured Metadata Inset Box
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: tokens.surfaceLowest,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.hairlineBorder),
          ),
          child: Column(
            children: [
              _MetadataRow(label: 'Staff', value: current.actorDisplay),
              Divider(height: 16, color: tokens.hairlineBorder),
              _MetadataRow(label: 'Device', value: current.sourceDisplay),
              if (current.referenceDisplay != null) ...[
                Divider(height: 16, color: tokens.hairlineBorder),
                _MetadataRow(
                  label: 'Reference',
                  value: current.referenceDisplay!,
                ),
              ],
              Divider(height: 16, color: tokens.hairlineBorder),
              _MetadataRow(
                label: 'Event ID',
                value: current.entry.id,
                monospace: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Change Diff / Payload Inset Box
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: tokens.surfaceLowest,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.hairlineBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                hasDiffs ? 'CHANGE DIFF' : 'EVENT PAYLOAD',
                style: AppTextStyles.label.copyWith(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.85,
                  color: tokens.textMuted,
                ),
              ),
              const SizedBox(height: 10),
              if (hasDiffs)
                for (var i = 0; i < current.diffLines.length; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Divider(
                        height: 1,
                        color: tokens.hairlineBorder,
                      ),
                    ),
                  _DiffLineRow(line: current.diffLines[i]),
                ]
              else
                for (var i = 0; i < current.payloadFields.length; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Divider(
                        height: 1,
                        color: tokens.hairlineBorder,
                      ),
                    ),
                  _PayloadFieldRow(field: current.payloadFields[i]),
                ],
            ],
          ),
        ),
      ],
    );

    final hashColor = isFlagged ? tokens.danger : tokens.success;
    final hashStrip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: hashColor.withValues(alpha: tokens.isDark ? 0.16 : 0.09),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: hashColor.withValues(alpha: 0.38)),
      ),
      child: Row(
        children: [
          Icon(
            isFlagged ? LucideIcons.shieldAlert : LucideIcons.shieldCheck,
            size: 16,
            color: hashColor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isFlagged
                  ? 'Hash Mismatch Detected · ${current.shortHash}'
                  : 'Ledger Hash OK · ${current.shortHash}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.monoSmall.copyWith(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: hashColor,
                fontFeatures: AppTextStyles.tabular,
              ),
            ),
          ),
        ],
      ),
    );

    final copyButton = PgButton(
      key: const Key('logs_copy_event_btn'),
      label: 'Copy Event Details',
      icon: LucideIcons.copy,
      variant: PgButtonVariant.outline,
      expand: true,
      actionKey: 'audit_copy_${current.entry.id}',
      onPressedAsync: () => onCopyDetails(current),
    );

    final pinnedFooter = Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: tokens.hairlineBorder)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          hashStrip,
          const SizedBox(height: 10),
          copyButton,
        ],
      ),
    );

    if (isSheet) {
      return SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
                child: detailBody,
              ),
            ),
            pinnedFooter,
          ],
        ),
      );
    }

    return Container(
      key: const Key('logs_event_inspector'),
      decoration: containerDecoration,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: detailBody,
            ),
          ),
          pinnedFooter,
        ],
      ),
    );
  }
}

class _MetadataRow extends StatelessWidget {
  const _MetadataRow({
    required this.label,
    required this.value,
    this.monospace = false,
  });

  final String label;
  final String value;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 78,
          child: Text(
            label,
            style: AppTextStyles.caption.copyWith(
              fontSize: 12,
              color: tokens.textMuted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SelectableText(
            value,
            style: (monospace ? AppTextStyles.monoSmall : AppTextStyles.caption)
                .copyWith(
                  fontSize: 12,
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontFeatures: monospace ? AppTextStyles.tabular : null,
                ),
          ),
        ),
      ],
    );
  }
}

class _DiffLineRow extends StatelessWidget {
  const _DiffLineRow({required this.line});

  final AuditDiffLine line;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final afterColor = switch (line.tone) {
      AuditPillTone.crimson => tokens.danger,
      AuditPillTone.brass => const Color(0xFFD97706),
      AuditPillTone.teal => tokens.primary,
      AuditPillTone.steelBlue => const Color(0xFF007AFF),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          line.label,
          style: AppTextStyles.caption.copyWith(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: tokens.textSecondary,
          ),
        ),
        const SizedBox(height: 5),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: tokens.surfaceCard,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: tokens.hairlineBorder),
              ),
              child: Text(
                line.beforeValue,
                style: AppTextStyles.monoSmall.copyWith(
                  fontSize: 11.5,
                  color: tokens.textSecondary,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
            ),
            Icon(
              LucideIcons.arrowRight,
              size: 13,
              color: tokens.textMuted,
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: afterColor.withValues(alpha: tokens.isDark ? 0.20 : 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: afterColor.withValues(alpha: 0.35)),
              ),
              child: Text(
                line.afterValue,
                style: AppTextStyles.monoSmall.copyWith(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: afterColor,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PayloadFieldRow extends StatelessWidget {
  const _PayloadFieldRow({required this.field});

  final AuditPayloadField field;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 96,
          child: Text(
            field.label,
            style: AppTextStyles.caption.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: tokens.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SelectableText(
            field.value,
            style: AppTextStyles.monoSmall.copyWith(
              fontSize: 11.5,
              color: tokens.textPrimary,
              fontFeatures: AppTextStyles.tabular,
            ),
          ),
        ),
      ],
    );
  }
}
