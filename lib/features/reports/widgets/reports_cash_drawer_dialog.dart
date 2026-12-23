import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../reports_calculator.dart';

/// Result returned from [showCashDrawerDialog].
class CashDrawerUpdateResult {
  const CashDrawerUpdateResult({
    required this.openingFloat,
    this.countedCash,
  });

  final double openingFloat;
  final double? countedCash;
}

/// Opens the interactive Cash Drawer Reconciliation & Float editor dialog.
Future<CashDrawerUpdateResult?> showCashDrawerDialog(
  BuildContext context, {
  required ReportSummary summary,
  required String currencySymbol,
  required double openingFloat,
  double? countedCash,
}) {
  return showPgModalDialog<CashDrawerUpdateResult>(
    context: context,
    builder: (_) => _CashDrawerDialog(
      summary: summary,
      currencySymbol: currencySymbol,
      initialOpeningFloat: openingFloat,
      initialCountedCash: countedCash,
    ),
  );
}

class _CashDrawerDialog extends StatefulWidget {
  const _CashDrawerDialog({
    required this.summary,
    required this.currencySymbol,
    required this.initialOpeningFloat,
    this.initialCountedCash,
  });

  final ReportSummary summary;
  final String currencySymbol;
  final double initialOpeningFloat;
  final double? initialCountedCash;

  @override
  State<_CashDrawerDialog> createState() => _CashDrawerDialogState();
}

class _CashDrawerDialogState extends State<_CashDrawerDialog> {
  late final TextEditingController _floatCtrl;
  late final TextEditingController _countedCtrl;

  @override
  void initState() {
    super.initState();
    _floatCtrl = TextEditingController(
      text: widget.initialOpeningFloat == 0
          ? '0'
          : widget.initialOpeningFloat.toStringAsFixed(2),
    );
    _countedCtrl = TextEditingController(
      text: widget.initialCountedCash == null
          ? ''
          : widget.initialCountedCash!.toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _floatCtrl.dispose();
    _countedCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final p = widget.summary.paymentBreakdown;
    final currency = widget.currencySymbol;
    final opening = double.tryParse(_floatCtrl.text.trim()) ?? 0.0;
    final counted = _countedCtrl.text.trim().isEmpty
        ? null
        : double.tryParse(_countedCtrl.text.trim());
    final expected = PgFormatters.roundMoney(
      opening + p.cash - p.cashExpenses,
    );
    final variance = counted == null
        ? null
        : PgFormatters.roundMoney(counted - expected);

    return Dialog(
      backgroundColor: tokens.surfaceHigh,
      insetPadding: const EdgeInsets.all(AppSpacing.lg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.xl),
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
                      color: tokens.electricApricot.withValues(alpha: 0.16),
                      borderRadius: AppRadius.controlBorder,
                      border: Border.all(
                        color: tokens.electricApricot.withValues(alpha: 0.45),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      LucideIcons.calculator,
                      size: 18,
                      color: tokens.electricApricot,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      'Cash Drawer Reconciliation',
                      style: AppTextStyles.h2.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      LucideIcons.x,
                      size: 18,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              TextField(
                controller: _floatCtrl,
                style: AppTextStyles.mono.copyWith(
                  color: tokens.textPrimary,
                  fontFeatures: AppTextStyles.tabular,
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                ],
                decoration: InputDecoration(
                  labelText: 'Opening Drawer Float ($currency)',
                  prefixText: '$currency ',
                  helperText: 'Starting cash counted at shift open',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _countedCtrl,
                style: AppTextStyles.mono.copyWith(
                  color: tokens.textPrimary,
                  fontFeatures: AppTextStyles.tabular,
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                ],
                decoration: InputDecoration(
                  labelText: 'Physical Cash Counted (Optional)',
                  prefixText: '$currency ',
                  hintText: 'Enter physical till count to verify variance',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: AppSpacing.lg),
              _DrawerLine(
                label: 'Cash Sales (incl. split cash)',
                value: PgFormatters.inr(p.cash, symbol: currency),
                color: tokens.neonCyan,
              ),
              const SizedBox(height: AppSpacing.sm),
              _DrawerLine(
                label: 'UPI Collections',
                value: PgFormatters.inr(p.upi, symbol: currency),
                color: tokens.textSecondary,
              ),
              const SizedBox(height: AppSpacing.sm),
              _DrawerLine(
                label: 'Card Collections',
                value: PgFormatters.inr(p.card, symbol: currency),
                color: tokens.textSecondary,
              ),
              const SizedBox(height: AppSpacing.sm),
              _DrawerLine(
                label: 'Cash Expenses Out',
                value: '-${PgFormatters.inr(p.cashExpenses, symbol: currency)}',
                color: tokens.dangerRed,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                child: Divider(color: tokens.hairlineBorder),
              ),
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: tokens.surfaceLow,
                  borderRadius: AppRadius.controlBorder,
                  border: Border.all(
                    color: tokens.neonCyan.withValues(alpha: 0.42),
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Expected Cash in Drawer',
                                style: AppTextStyles.bodyMedium.copyWith(
                                  color: tokens.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'Opening + Cash Sales − Cash Expenses',
                                style: AppTextStyles.caption.copyWith(
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          PgFormatters.inr(expected, symbol: currency),
                          style: AppTextStyles.monoMedium.copyWith(
                            color: tokens.neonCyan,
                            fontWeight: FontWeight.w700,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                        ),
                      ],
                    ),
                    if (variance != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Divider(color: tokens.hairlineBorder),
                      const SizedBox(height: AppSpacing.sm),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              variance.abs() < 0.01
                                  ? 'Drawer Balanced'
                                  : (variance > 0
                                        ? 'Excess Cash Variance'
                                        : 'Short Cash Variance'),
                              style: AppTextStyles.caption.copyWith(
                                color: variance.abs() < 0.01
                                    ? tokens.neonCyan
                                    : (variance > 0
                                          ? tokens.amberWarn
                                          : tokens.dangerRed),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            '${variance > 0 ? '+' : ''}${PgFormatters.inr(variance, symbol: currency)}',
                            style: AppTextStyles.mono.copyWith(
                              color: variance.abs() < 0.01
                                  ? tokens.neonCyan
                                  : (variance > 0
                                        ? tokens.amberWarn
                                        : tokens.dangerRed),
                              fontWeight: FontWeight.w700,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              Row(
                children: [
                  Expanded(
                    child: PgButton(
                      label: 'Cancel',
                      variant: PgButtonVariant.outline,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: PgButton(
                      label: 'Apply Float',
                      icon: LucideIcons.check,
                      onPressed: () {
                        Navigator.of(context).pop(
                          CashDrawerUpdateResult(
                            openingFloat: PgFormatters.roundMoney(opening),
                            countedCash: counted == null
                                ? null
                                : PgFormatters.roundMoney(counted),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DrawerLine extends StatelessWidget {
  const _DrawerLine({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: AppTextStyles.body.copyWith(color: tokens.textSecondary),
          ),
        ),
        Text(
          value,
          style: AppTextStyles.mono.copyWith(
            color: color,
            fontWeight: FontWeight.w600,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
      ],
    );
  }
}
