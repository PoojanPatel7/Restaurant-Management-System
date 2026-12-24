import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import 'audit_log_classifier.dart';

/// Right-hand 32% event inspector panel (desktop) or modal drawer content
/// (tablet & mobile) displaying metadata, change diffs, tamper-evident hash
/// status, and anti-double-click protected `Copy Event Details`.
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
    final colors = Theme.of(context).colorScheme;
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    final current = event;

    final containerDecoration = isSheet
        ? null
        : BoxDecoration(
            color: colors.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.outlineVariant),
          );

    if (current == null) {
      return Container(
        decoration: containerDecoration,
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: const PgEmptyState(
          icon: LucideIcons.fileSearch,
          title: 'No Event Selected',
          message:
              'Select an audit ledger row to inspect actor metadata, change diffs, and hash verification.',
        ),
      );
    }

    final severityColor = switch (current.uiSeverity) {
      AuditUiSeverity.critical => colors.error,
      AuditUiSeverity.warning => colors.secondary,
      AuditUiSeverity.info => colors.tertiary,
      AuditUiSeverity.verified => colors.primary,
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
            letterSpacing: 0.9,
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.xs + 2),
        Text(
          current.headline,
          style: AppTextStyles.h2.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: colors.onSurface,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: severityColor.withValues(alpha: 0.14),
                borderRadius: AppRadius.pillBorder,
                border: Border.all(
                  color: severityColor.withValues(alpha: 0.45),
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
                color: colors.onSurfaceVariant,
                fontFeatures: AppTextStyles.tabular,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        _MetadataRow(
          label: 'Actor',
          value: current.actorDisplay,
        ),
        const SizedBox(height: AppSpacing.xs + 2),
        _MetadataRow(
          label: 'Source',
          value: current.sourceDisplay,
        ),
        if (current.referenceDisplay != null) ...[
          const SizedBox(height: AppSpacing.xs + 2),
          _MetadataRow(
            label: 'Reference',
            value: current.referenceDisplay!,
          ),
        ],
        const SizedBox(height: AppSpacing.xs + 2),
        _MetadataRow(
          label: 'Event ID',
          value: current.entry.id,
          monospace: true,
        ),
        const SizedBox(height: AppSpacing.lg),
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: colors.outlineVariant),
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
              const SizedBox(height: AppSpacing.sm),
              if (hasDiffs)
                for (var i = 0; i < current.diffLines.length; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Divider(
                        height: 1,
                        color: colors.outlineVariant.withValues(alpha: 0.65),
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
                        color: colors.outlineVariant.withValues(alpha: 0.65),
                      ),
                    ),
                  _PayloadFieldRow(field: current.payloadFields[i]),
                ],
            ],
          ),
        ),
      ],
    );

    final hashColor = isFlagged ? colors.error : colors.primary;
    final hashStrip = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm + 1,
      ),
      decoration: BoxDecoration(
        color: hashColor.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: hashColor.withValues(alpha: 0.42)),
      ),
      child: Row(
        children: [
          Icon(
            isFlagged ? LucideIcons.shieldAlert : LucideIcons.shieldCheck,
            size: 16,
            color: hashColor,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              isFlagged
                  ? 'Hash Mismatch Detected • ${current.shortHash}'
                  : 'Ledger Hash OK • ${current.shortHash}',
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
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          hashStrip,
          const SizedBox(height: AppSpacing.sm + 2),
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
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  AppSpacing.lg,
                ),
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
              padding: const EdgeInsets.all(AppSpacing.lg),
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
    final colors = Theme.of(context).colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 78,
          child: Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: SelectableText(
            value,
            style: (monospace ? AppTextStyles.monoSmall : AppTextStyles.caption)
                .copyWith(
                  color: colors.onSurface,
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
    final colors = Theme.of(context).colorScheme;
    final afterColor = switch (line.tone) {
      AuditPillTone.crimson => colors.error,
      AuditPillTone.brass => colors.secondary,
      AuditPillTone.teal => colors.primary,
      AuditPillTone.steelBlue => colors.tertiary,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          line.label,
          style: AppTextStyles.caption.copyWith(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Wrap(
          spacing: 6,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              line.beforeValue,
              style: AppTextStyles.monoSmall.copyWith(
                fontSize: 12,
                color: colors.onSurfaceVariant,
                fontFeatures: AppTextStyles.tabular,
              ),
            ),
            Icon(
              LucideIcons.arrowRight,
              size: 12,
              color: colors.onSurfaceVariant,
            ),
            Text(
              line.afterValue,
              style: AppTextStyles.monoSmall.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: afterColor,
                fontFeatures: AppTextStyles.tabular,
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
    final colors = Theme.of(context).colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 94,
          child: Text(
            field.label,
            style: AppTextStyles.caption.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: SelectableText(
            field.value,
            style: AppTextStyles.monoSmall.copyWith(
              fontSize: 11.5,
              color: colors.onSurface,
              fontFeatures: AppTextStyles.tabular,
            ),
          ),
        ),
      ],
    );
  }
}
