import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import 'qr_studio_models.dart';

/// Right customization panel with CARD STYLE, QR SECURITY, and pinned export dock.
class QrCustomizationPanel extends StatelessWidget {
  const QrCustomizationPanel({
    super.key,
    required this.activeTable,
    required this.selectedCount,
    required this.designConfig,
    required this.requireWaiterApproval,
    required this.wifiSsidController,
    required this.onSurfaceChanged,
    required this.onAccentChanged,
    required this.onToggleShowWifi,
    required this.onWifiSsidChanged,
    required this.onToggleTableBadge,
    required this.onToggleWaiterGate,
    required this.onRotateTableToken,
    required this.onDownloadPng,
    required this.onPrintSingle,
    required this.onExportBatchPdf,
  });

  final TableModel activeTable;
  final int selectedCount;
  final QrCardDesignConfig designConfig;
  final bool requireWaiterApproval;
  final TextEditingController wifiSsidController;
  final ValueChanged<QrCardSurface> onSurfaceChanged;
  final ValueChanged<QrAccentPreset> onAccentChanged;
  final FutureOr<void> Function(bool) onToggleShowWifi;
  final ValueChanged<String> onWifiSsidChanged;
  final FutureOr<void> Function(bool) onToggleTableBadge;
  final FutureOr<void> Function(bool) onToggleWaiterGate;
  final FutureOr<void> Function() onRotateTableToken;
  final FutureOr<void> Function() onDownloadPng;
  final FutureOr<void> Function() onPrintSingle;
  final FutureOr<void> Function() onExportBatchPdf;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Section 1: CARD STYLE
                  Text(
                    'CARD STYLE',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),

                  // Theme Pills
                  Row(
                    children: [
                      for (final surface in QrCardSurface.values) ...[
                        Expanded(
                          child: _SurfacePill(
                            label: surface.label,
                            isSelected: designConfig.surface == surface,
                            onTap: () => onSurfaceChanged(surface),
                          ),
                        ),
                        if (surface == QrCardSurface.printWhite)
                          const SizedBox(width: AppSpacing.sm),
                      ],
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),

                  // Accent Swatches
                  Text(
                    'Accent Color',
                    style: AppTextStyles.caption.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    children: [
                      for (final preset in QrAccentPreset.values) ...[
                        _AccentSwatchCircle(
                          preset: preset,
                          isSelected: designConfig.accent == preset,
                          onTap: () => onAccentChanged(preset),
                        ),
                        const SizedBox(width: AppSpacing.md),
                      ],
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),

                  // Display Toggles
                  _ToggleRow(
                    label: 'Show Guest Wi-Fi',
                    value: designConfig.showGuestWifi,
                    actionKey: 'qr_toggle_wifi',
                    onChanged: onToggleShowWifi,
                  ),
                  if (designConfig.showGuestWifi) ...[
                    const SizedBox(height: 6),
                    TextField(
                      controller: wifiSsidController,
                      onChanged: onWifiSsidChanged,
                      style: AppTextStyles.body.copyWith(
                        fontSize: 13,
                        color: colors.onSurface,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Wi-Fi Network Name',
                        hintText: 'PlateGrid_Guest',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  const SizedBox(height: 4),
                  _ToggleRow(
                    label: 'Show Table Badge',
                    value: designConfig.showTableBadge,
                    actionKey: 'qr_toggle_badge',
                    onChanged: onToggleTableBadge,
                  ),

                  const SizedBox(height: AppSpacing.md),
                  Divider(height: 1, color: tokens.border),
                  const SizedBox(height: AppSpacing.md),

                  // Section 2: QR SECURITY
                  Text(
                    'QR SECURITY',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),

                  _ToggleRow(
                    label: 'Waiter Approval Gate',
                    subtitle: requireWaiterApproval
                        ? 'Verifies table orders before KDS'
                        : 'Guest scans send straight to KDS',
                    subtitleColor: requireWaiterApproval
                        ? colors.onSurfaceVariant
                        : colors.secondary,
                    value: requireWaiterApproval,
                    actionKey: 'qr_waiter_gate',
                    onChanged: onToggleWaiterGate,
                  ),
                  const SizedBox(height: AppSpacing.md),

                  OutlinedButton.icon(
                    onPressed: () {
                      onRotateTableToken();
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: colors.secondary,
                      side: BorderSide(color: colors.secondary),
                      minimumSize: const Size.fromHeight(44),
                      shape: RoundedRectangleBorder(
                        borderRadius: AppRadius.controlBorder,
                      ),
                    ),
                    icon: const Icon(LucideIcons.rotateCcw, size: 16),
                    label: const Text('Rotate Table Token'),
                  ),
                ],
              ),
            ),
          ),

          // Pinned Bottom Export Dock
          Divider(height: 1, color: tokens.border),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: PgButton(
                        label: 'Download PNG',
                        icon: LucideIcons.download,
                        variant: PgButtonVariant.outline,
                        compact: true,
                        actionKey: 'qr_png_${activeTable.id}',
                        showSuccessFeedback: false,
                        onPressedAsync: onDownloadPng,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: PgButton(
                        label: 'Print Single',
                        icon: LucideIcons.printer,
                        variant: PgButtonVariant.outline,
                        compact: true,
                        actionKey: 'qr_print_single',
                        showSuccessFeedback: false,
                        onPressedAsync: onPrintSingle,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                SizedBox(
                  height: 48,
                  child: PgButton(
                    label: selectedCount == 0
                        ? 'SELECT TABLES TO EXPORT'
                        : 'EXPORT PRINT PDF • $selectedCount TABLES',
                    icon: LucideIcons.fileDown,
                    expand: true,
                    actionKey: 'qr_export_batch_pdf',
                    showSuccessFeedback: false,
                    onPressedAsync: selectedCount == 0 ? null : onExportBatchPdf,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SurfacePill extends StatelessWidget {
  const _SurfacePill({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected
              ? colors.primary.withValues(alpha: 0.12)
              : colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? colors.primary : tokens.border,
            width: isSelected ? 1.4 : 1,
          ),
        ),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? colors.onSurface : colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _AccentSwatchCircle extends StatelessWidget {
  const _AccentSwatchCircle({
    required this.preset,
    required this.isSelected,
    required this.onTap,
  });

  final QrAccentPreset preset;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    return Tooltip(
      message: preset.label,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.pillBorder,
        child: Container(
          width: 34,
          height: 34,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: isSelected ? colors.primary : Colors.transparent,
              width: 2,
            ),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: preset.color,
              shape: BoxShape.circle,
              border: Border.all(
                color: colors.outlineVariant.withValues(alpha: 0.4),
                width: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.label,
    required this.value,
    required this.actionKey,
    required this.onChanged,
    this.subtitle,
    this.subtitleColor,
  });

  final String label;
  final String? subtitle;
  final Color? subtitleColor;
  final bool value;
  final Object actionKey;
  final FutureOr<void> Function(bool) onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: AppTextStyles.bodyMedium.copyWith(
                  fontSize: 13.5,
                  color: colors.onSurface,
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 11.5,
                    color: subtitleColor ?? colors.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        PgAsyncSwitch(
          value: value,
          guardKey: actionKey,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
