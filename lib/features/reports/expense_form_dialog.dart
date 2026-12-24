import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/models.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import 'reports_calculator.dart';

/// Opens the Add / Edit Daily Expense dialog and returns the saved [ExpenseItem].
Future<ExpenseItem?> showExpenseFormDialog(
  BuildContext context, {
  ExpenseItem? existing,
  required UserAccount? actor,
  String currencySymbol = '₹',
  DateTime? initialDate,
}) {
  return showDialog<ExpenseItem>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ExpenseFormDialog(
      existing: existing,
      actor: actor,
      currencySymbol: currencySymbol,
      initialDate: initialDate,
    ),
  );
}

/// Modal form dialog for creating or editing a daily operating expense.
class ExpenseFormDialog extends StatefulWidget {
  const ExpenseFormDialog({
    super.key,
    this.existing,
    required this.actor,
    this.currencySymbol = '₹',
    this.initialDate,
  });

  final ExpenseItem? existing;
  final UserAccount? actor;
  final String currencySymbol;
  final DateTime? initialDate;

  @override
  State<ExpenseFormDialog> createState() => _ExpenseFormDialogState();
}

class _ExpenseFormDialogState extends State<ExpenseFormDialog> {
  static const Uuid _uuid = Uuid();

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleCtrl;
  late final TextEditingController _categoryCtrl;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _notesCtrl;

  late PaymentMode _paymentMode;
  late DateTime _selectedDate;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _titleCtrl = TextEditingController(text: e?.title ?? '');
    _categoryCtrl = TextEditingController(text: e?.category ?? 'Ingredients');
    _amountCtrl = TextEditingController(
      text: e == null ? '' : e.amount.toStringAsFixed(2),
    );
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
    _paymentMode = (e?.paymentMode == PaymentMode.split || e == null)
        ? PaymentMode.cash
        : e.paymentMode;
    _selectedDate = (e?.date ?? widget.initialDate ?? DateTime.now()).toLocal();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _categoryCtrl.dispose();
    _amountCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final tokens = context.pgTokens;
    final now = (widget.initialDate ?? DateTime.now()).toLocal();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 1),
      builder: (context, child) {
        return Theme(
          data: tokens.isDark ? PlateGridTheme.dark() : PlateGridTheme.light(),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDate = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _selectedDate.hour,
          _selectedDate.minute,
        );
      });
    }
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final todayEnd = DateTime.now().add(const Duration(days: 1));
    if (_selectedDate.isAfter(todayEnd)) {
      PgToast.warning(
        context,
        'Expense date cannot be more than 1 day in the future.',
        dedupeKey: 'expense_future_date',
      );
      return;
    }
    final amount = double.tryParse(_amountCtrl.text.trim()) ?? 0;
    final existing = widget.existing;
    final item = ExpenseItem(
      id: existing?.id ?? 'exp-${_uuid.v4()}',
      title: _titleCtrl.text.trim(),
      category: _categoryCtrl.text.trim().isEmpty
          ? 'General'
          : _categoryCtrl.text.trim(),
      amount: PgFormatters.roundMoney(amount),
      paymentMode: _paymentMode,
      notes: _notesCtrl.text.trim(),
      date: _selectedDate.toUtc(),
      createdByUserId: existing?.createdByUserId ?? widget.actor?.id ?? 'system',
      createdByName:
          existing?.createdByName ?? widget.actor?.displayName ?? 'System',
      createdAt: existing?.createdAt ?? DateTime.now().toUtc(),
    );
    Navigator.of(context).pop(item);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final isEdit = widget.existing != null;
    final modes = <PaymentMode>[
      PaymentMode.cash,
      PaymentMode.upi,
      PaymentMode.card,
    ];

    return Dialog(
      backgroundColor: tokens.surfaceHigh,
      insetPadding: const EdgeInsets.all(AppSpacing.lg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Form(
            key: _formKey,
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
                        LucideIcons.wallet,
                        size: 18,
                        color: tokens.electricApricot,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Text(
                        isEdit ? 'Edit Daily Expense' : 'Add Daily Expense',
                        style: AppTextStyles.h2.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      constraints: const BoxConstraints(
                        minWidth: AppSpacing.minTouchTarget,
                        minHeight: AppSpacing.minTouchTarget,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(
                        LucideIcons.x,
                        size: 18,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xl),
                TextFormField(
                  controller: _titleCtrl,
                  style: AppTextStyles.body.copyWith(color: tokens.textPrimary),
                  decoration: const InputDecoration(
                    labelText: 'Expense Title',
                    hintText: 'e.g., Fresh Paneer & Milk Supply',
                  ),
                  validator: (v) {
                    final t = (v ?? '').trim();
                    if (t.length < 2) return 'Enter at least 2 characters';
                    return PgValidators.maxLength(t, 100, label: 'Title');
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: _categoryCtrl,
                  style: AppTextStyles.body.copyWith(color: tokens.textPrimary),
                  decoration: const InputDecoration(
                    labelText: 'Category',
                    hintText: 'Ingredients, Utilities, Staff Wages...',
                  ),
                  validator: (v) {
                    final c = (v ?? '').trim();
                    if (c.length < 2) return 'Enter at least 2 characters';
                    return PgValidators.maxLength(c, 50, label: 'Category');
                  },
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.xs + 2,
                  runSpacing: AppSpacing.xs + 2,
                  children: [
                    for (final cat in ReportsCalculator.defaultExpenseCategories)
                      _ExpenseChoicePill(
                        label: cat,
                        selected:
                            _categoryCtrl.text.trim().toLowerCase() ==
                            cat.toLowerCase(),
                        selectedBg: tokens.electricApricot.withValues(
                          alpha: 0.18,
                        ),
                        selectedFg: tokens.electricApricot,
                        selectedBorder: tokens.electricApricot,
                        onTap: () {
                          setState(() => _categoryCtrl.text = cat);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final amountField = TextFormField(
                      controller: _amountCtrl,
                      style: AppTextStyles.mono.copyWith(
                        color: tokens.textPrimary,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'^\d*\.?\d{0,2}'),
                        ),
                      ],
                      decoration: InputDecoration(
                        labelText: 'Amount (${widget.currencySymbol})',
                        prefixText: '${widget.currencySymbol} ',
                      ),
                      validator: (v) => PgValidators.moneyRange(
                        v,
                        label: 'Amount',
                        min: 0,
                        max: 10000000,
                        allowZero: false,
                      ),
                    );
                    final dateField = InkWell(
                      onTap: _pickDate,
                      borderRadius: AppRadius.controlBorder,
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: 'Date',
                          suffixIcon: Icon(
                            LucideIcons.calendar,
                            size: 16,
                            color: tokens.textSecondary,
                          ),
                        ),
                        child: Text(
                          PgFormatters.date(_selectedDate),
                          style: AppTextStyles.monoSmall.copyWith(
                            color: tokens.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    );
                    if (constraints.maxWidth < 380) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          amountField,
                          const SizedBox(height: AppSpacing.md),
                          dateField,
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: amountField),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(child: dateField),
                      ],
                    );
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Payment Mode',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs + 2),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final mode in modes)
                      _ExpenseChoicePill(
                        label: mode.label,
                        selected: _paymentMode == mode,
                        selectedBg: tokens.neonCyan.withValues(alpha: 0.16),
                        selectedFg: tokens.neonCyan,
                        selectedBorder: tokens.neonCyan,
                        onTap: () => setState(() => _paymentMode = mode),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: _notesCtrl,
                  maxLines: 2,
                  validator: (v) =>
                      PgValidators.notesOptional(v, max: 300),
                  style: AppTextStyles.body.copyWith(color: tokens.textPrimary),
                  decoration: const InputDecoration(
                    labelText: 'Notes (Optional)',
                    hintText: 'Vendor bill ref, cash drawer slip note...',
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final stackButtons = constraints.maxWidth < 300;
                    final cancelBtn = PgButton(
                      label: 'Cancel',
                      variant: PgButtonVariant.outline,
                      expand: stackButtons,
                      onPressed: () => Navigator.of(context).pop(),
                    );
                    final saveBtn = PgButton(
                      label: isEdit ? 'Save Changes' : 'Add Expense',
                      icon: isEdit ? LucideIcons.check : LucideIcons.plus,
                      expand: stackButtons,
                      onPressed: _save,
                    );
                    if (stackButtons) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          saveBtn,
                          const SizedBox(height: AppSpacing.sm),
                          cancelBtn,
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: cancelBtn),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(child: saveBtn),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ExpenseChoicePill extends StatelessWidget {
  const _ExpenseChoicePill({
    required this.label,
    required this.selected,
    required this.selectedBg,
    required this.selectedFg,
    required this.selectedBorder,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color selectedBg;
  final Color selectedFg;
  final Color selectedBorder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Material(
      color: selected ? selectedBg : tokens.surfaceDefault,
      borderRadius: AppRadius.pillBorder,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.pillBorder,
        child: Container(
          constraints: const BoxConstraints(
            minHeight: AppSpacing.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: selected ? selectedBorder : tokens.hairlineBorder,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: AppTextStyles.caption.copyWith(
                  color: selected ? selectedFg : tokens.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
