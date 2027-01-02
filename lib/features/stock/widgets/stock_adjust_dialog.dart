import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import 'stock_ui_kit.dart';

enum _AdjustMode {
  add('Stock In (+)', StockMovementType.stockIn),
  minus('Stock Out (−)', StockMovementType.stockOut),
  waste('Wastage (−)', StockMovementType.waste),
  setExact('Set Exact', StockMovementType.auditAdjust);

  const _AdjustMode(this.label, this.movementType);
  final String label;
  final StockMovementType movementType;
}

/// Dedicated Apple-style Stock Add (`+`) / Minus (`−`) / Waste / Exact Count modal.
class StockAdjustDialog extends ConsumerStatefulWidget {
  const StockAdjustDialog({
    super.key,
    required this.item,
    this.initialAddition = true,
    this.initialWaste = false,
  });

  final StockItem item;
  final bool initialAddition;
  final bool initialWaste;

  static Future<StockMovement?> show(
    BuildContext context, {
    required StockItem item,
    bool initialAddition = true,
    bool initialWaste = false,
  }) {
    return showPgModalDialog<StockMovement>(
      context: context,
      barrierDismissible: false,
      builder: (_) => StockAdjustDialog(
        item: item,
        initialAddition: initialAddition,
        initialWaste: initialWaste,
      ),
    );
  }

  @override
  ConsumerState<StockAdjustDialog> createState() => _StockAdjustDialogState();
}

class _StockAdjustDialogState extends ConsumerState<StockAdjustDialog> {
  late _AdjustMode _mode;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _reasonCtrl;
  late final TextEditingController _refCtrl;
  late final TextEditingController _unitCostCtrl;
  bool _recordAsExpense = false;
  PaymentMode _expensePaymentMode = PaymentMode.cash;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialWaste
        ? _AdjustMode.waste
        : (widget.initialAddition ? _AdjustMode.add : _AdjustMode.minus);
    final defaultAmt = _mode == _AdjustMode.add
        ? (widget.item.suggestedRestockQty > 0
              ? widget.item.suggestedRestockQty
              : 5.0)
        : (_mode == _AdjustMode.setExact
              ? widget.item.currentQty
              : (widget.item.currentQty >= 1 ? 1.0 : widget.item.currentQty));
    _qtyCtrl = TextEditingController(text: _fmtNum(defaultAmt));
    _reasonCtrl = TextEditingController(text: _defaultReasonFor(_mode));
    _refCtrl = TextEditingController();
    _unitCostCtrl = TextEditingController(
      text: _fmtNum(widget.item.unitCost),
    );
  }

  String _fmtNum(double v) {
    if ((v - v.roundToDouble()).abs() < 0.001) return v.round().toString();
    return v
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  String _defaultReasonFor(_AdjustMode mode) {
    return switch (mode) {
      _AdjustMode.add => StockPresets.stockInReasons.first,
      _AdjustMode.minus => StockPresets.stockOutReasons.first,
      _AdjustMode.waste => StockPresets.wasteReasons.first,
      _AdjustMode.setExact => 'Physical Stock Audit Count',
    };
  }

  List<String> _reasonPresetsFor(_AdjustMode mode) {
    return switch (mode) {
      _AdjustMode.add => StockPresets.stockInReasons,
      _AdjustMode.minus => StockPresets.stockOutReasons,
      _AdjustMode.waste => StockPresets.wasteReasons,
      _AdjustMode.setExact => const [
        'Physical Stock Audit Count',
        'End-of-Day Reconciliation',
        'Opening Shift Count',
      ],
    };
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _reasonCtrl.dispose();
    _refCtrl.dispose();
    _unitCostCtrl.dispose();
    super.dispose();
  }

  double get _inputValue => double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;

  double get _computedDelta {
    final v = _inputValue;
    return switch (_mode) {
      _AdjustMode.add => v.abs(),
      _AdjustMode.minus || _AdjustMode.waste => -v.abs(),
      _AdjustMode.setExact => v - widget.item.currentQty,
    };
  }

  double get _afterQty =>
      double.parse((widget.item.currentQty + _computedDelta).toStringAsFixed(3));

  bool get _isInsufficient => _afterQty < -0.0005;

  StockHealthStatus get _afterStatus {
    if (_afterQty <= 0.0001) return StockHealthStatus.outOfStock;
    if (_afterQty <= widget.item.minThreshold) return StockHealthStatus.lowStock;
    return StockHealthStatus.inStock;
  }

  void _switchMode(_AdjustMode next) {
    setState(() {
      _mode = next;
      _error = null;
      _reasonCtrl.text = _defaultReasonFor(next);
      if (next == _AdjustMode.setExact) {
        _qtyCtrl.text = _fmtNum(widget.item.currentQty);
      } else if (next == _AdjustMode.add && widget.item.suggestedRestockQty > 0) {
        _qtyCtrl.text = _fmtNum(widget.item.suggestedRestockQty);
      } else if (_inputValue <= 0) {
        _qtyCtrl.text = '1';
      }
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
    final delta = _computedDelta;
    if (delta.abs() < 0.0005) {
      setState(() => _error = 'Enter a non-zero stock quantity to update.');
      return;
    }
    if (_isInsufficient) {
      setState(
        () => _error =
            'Cannot deduct more than available (${widget.item.formattedQty}).',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final parsedCost = double.tryParse(_unitCostCtrl.text.trim());
      final movement = await ref
          .read(appDataProvider.notifier)
          .adjustStockQuantity(
            stockItemId: widget.item.id,
            delta: delta,
            type: _mode.movementType,
            reason: _reasonCtrl.text.trim(),
            referenceNote: _refCtrl.text.trim(),
            unitCostOverride:
                _mode == _AdjustMode.add && parsedCost != null && parsedCost >= 0
                ? parsedCost
                : null,
            recordAsExpense: _mode == _AdjustMode.add && _recordAsExpense,
            expensePaymentMode: _expensePaymentMode,
          );
      if (mounted) Navigator.of(context).pop(movement);
    } on SyncMutationException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final item = widget.item;
    final currency = ref.watch(restaurantConfigProvider).currencySymbol;
    final screenW = MediaQuery.sizeOf(context).width;
    final isCompact = screenW < 580;
    final dialogW = screenW < 620 ? screenW - 24 : 540.0;

    final delta = _computedDelta;
    final accent = switch (_mode) {
      _AdjustMode.add => tokens.success,
      _AdjustMode.minus =>
        tokens.isDark ? const Color(0xFFFF9F0A) : const Color(0xFFD97706),
      _AdjustMode.waste => tokens.danger,
      _AdjustMode.setExact => tokens.primary,
    };
    final unitCost =
        double.tryParse(_unitCostCtrl.text.trim()) ?? item.unitCost;
    final impactCost = delta.abs() * unitCost;
    final afterClamped = _afterQty < 0 ? 0.0 : _afterQty;
    final afterColor = StockUiKit.statusColor(_afterStatus, tokens);
    final afterRatio = item.parLevel > 0
        ? (afterClamped / item.parLevel).clamp(0.0, 1.0)
        : (afterClamped > 0 ? 1.0 : 0.0);

    final quickChips = _mode == _AdjustMode.add
        ? <double>[1, 5, 10, 25]
        : <double>[0.5, 1, 2, 5, 10];

    return PopScope(
      canPop: !_busy,
      child: Dialog(
        key: const Key('stock_adjust_dialog'),
        insetPadding: EdgeInsets.symmetric(
          horizontal: isCompact ? 12 : 24,
          vertical: 20,
        ),
        backgroundColor: tokens.surfaceCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: tokens.hairlineBorder),
        ),
        child: SizedBox(
          width: dialogW,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.90,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 16, 12, 14),
                  decoration: BoxDecoration(
                    color: tokens.surfaceLow,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(24),
                    ),
                    border: Border(
                      bottom: BorderSide(color: tokens.hairlineBorder),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: accent.withValues(
                            alpha: tokens.isDark ? 0.24 : 0.14,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          _mode == _AdjustMode.add
                              ? LucideIcons.plusCircle
                              : (_mode == _AdjustMode.waste
                                    ? LucideIcons.trash2
                                    : (_mode == _AdjustMode.setExact
                                          ? LucideIcons.slidersHorizontal
                                          : LucideIcons.minusCircle)),
                          size: 20,
                          color: accent,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.h3.copyWith(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: tokens.textPrimary,
                              ),
                            ),
                            Text(
                              '${item.category} · Current: ${item.formattedQty} · Par: ${item.formattedPar}',
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.textSecondary,
                                fontFeatures: AppTextStyles.tabular,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: _busy ? null : () => Navigator.of(context).pop(),
                        icon: Icon(LucideIcons.x, size: 18, color: tokens.textSecondary),
                      ),
                    ],
                  ),
                ),

                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Apple Segmented Mode Control
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: tokens.surfaceLowest,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: tokens.hairlineBorder),
                          ),
                          child: Row(
                            children: [
                              for (final m in _AdjustMode.values)
                                Expanded(
                                  child: GestureDetector(
                                    key: Key('stock_adjust_mode_${m.name}'),
                                    onTap: () => _switchMode(m),
                                    child: AnimatedContainer(
                                      duration: PgMotion.duration(
                                        context,
                                        const Duration(milliseconds: 160),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                        horizontal: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _mode == m
                                            ? tokens.surfaceCard
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(10),
                                        boxShadow: _mode == m
                                            ? [
                                                BoxShadow(
                                                  color: Colors.black.withValues(
                                                    alpha: tokens.isDark ? 0.28 : 0.06,
                                                  ),
                                                  blurRadius: 6,
                                                  offset: const Offset(0, 2),
                                                ),
                                              ]
                                            : const [],
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        m.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyles.caption.copyWith(
                                          fontSize: 11.5,
                                          fontWeight: _mode == m
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: _mode == m
                                              ? tokens.textPrimary
                                              : tokens.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        if (_error != null) ...[
                          Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: tokens.danger.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: tokens.danger.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Text(
                              _error!,
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.danger,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],

                        // Quantity Input + Quick Presets
                        TextField(
                          key: const Key('stock_adjust_qty_field'),
                          controller: _qtyCtrl,
                          autofocus: true,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                          ],
                          onChanged: (_) => setState(() => _error = null),
                          style: AppTextStyles.h2.copyWith(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: tokens.textPrimary,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                          decoration: InputDecoration(
                            labelText: _mode == _AdjustMode.setExact
                                ? 'New Exact Stock Quantity'
                                : (_mode == _AdjustMode.add
                                      ? 'Quantity to Add (+)'
                                      : 'Quantity to Subtract (−)'),
                            suffixText: item.unit.shortLabel,
                            prefixIcon: Icon(
                              _mode == _AdjustMode.add
                                  ? LucideIcons.plus
                                  : (_mode == _AdjustMode.setExact
                                        ? LucideIcons.hash
                                        : LucideIcons.minus),
                              size: 18,
                              color: accent,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final q in quickChips)
                              ActionChip(
                                label: Text(
                                  _mode == _AdjustMode.setExact
                                      ? item.unit.formatQty(q)
                                      : '${_mode == _AdjustMode.add ? '+' : '−'}${item.unit.formatQty(q)}',
                                ),
                                onPressed: () => setState(() {
                                  _qtyCtrl.text = _fmtNum(q);
                                  _error = null;
                                }),
                              ),
                            if (_mode == _AdjustMode.add &&
                                item.suggestedRestockQty > 0)
                              ActionChip(
                                avatar: Icon(
                                  LucideIcons.sparkles,
                                  size: 14,
                                  color: tokens.success,
                                ),
                                label: Text(
                                  'Fill to Par (+${item.unit.formatQty(item.suggestedRestockQty)})',
                                ),
                                onPressed: () => setState(() {
                                  _qtyCtrl.text = _fmtNum(
                                    item.suggestedRestockQty,
                                  );
                                  _error = null;
                                }),
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Live Before -> After Preview Card
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: (_isInsufficient ? tokens.danger : accent)
                                .withValues(
                                  alpha: tokens.isDark ? 0.14 : 0.07,
                                ),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: (_isInsufficient ? tokens.danger : accent)
                                  .withValues(alpha: 0.30),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'BEFORE',
                                          style: AppTextStyles.label.copyWith(
                                            fontSize: 10,
                                            color: tokens.textMuted,
                                          ),
                                        ),
                                        Text(
                                          item.formattedQty,
                                          style: AppTextStyles.bodyMedium
                                              .copyWith(
                                                fontWeight: FontWeight.w700,
                                                color: tokens.textSecondary,
                                                fontFeatures:
                                                    AppTextStyles.tabular,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    LucideIcons.arrowRight,
                                    size: 18,
                                    color: _isInsufficient
                                        ? tokens.danger
                                        : accent,
                                  ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          'AFTER UPDATE',
                                          style: AppTextStyles.label.copyWith(
                                            fontSize: 10,
                                            color: tokens.textMuted,
                                          ),
                                        ),
                                        Text(
                                          _isInsufficient
                                              ? 'Insufficient'
                                              : item.unit.formatQty(
                                                  afterClamped,
                                                ),
                                          style: AppTextStyles.h3.copyWith(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                            color: _isInsufficient
                                                ? tokens.danger
                                                : afterColor,
                                            fontFeatures: AppTextStyles.tabular,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              StockLevelBar(
                                ratio: afterRatio,
                                color: _isInsufficient
                                    ? tokens.danger
                                    : afterColor,
                                height: 7,
                              ),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Status: ${_afterStatus.label}',
                                    style: AppTextStyles.caption.copyWith(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: afterColor,
                                    ),
                                  ),
                                  Text(
                                    'Cost Impact: ${PgFormatters.inr(impactCost, symbol: currency)}',
                                    style: AppTextStyles.caption.copyWith(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.textSecondary,
                                      fontFeatures: AppTextStyles.tabular,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Reason Chips + Input
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final r in _reasonPresetsFor(_mode))
                              ChoiceChip(
                                label: Text(r),
                                selected: _reasonCtrl.text.trim() == r,
                                onSelected: (_) =>
                                    setState(() => _reasonCtrl.text = r),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _reasonCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Reason / Audit Note',
                            prefixIcon: Icon(LucideIcons.messageSquare, size: 16),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _refCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Bill / Challan Ref (Optional)',
                                  hintText: 'e.g. INV-4021',
                                  prefixIcon: Icon(LucideIcons.fileText, size: 16),
                                ),
                              ),
                            ),
                            if (_mode == _AdjustMode.add) ...[
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 130,
                                child: TextField(
                                  controller: _unitCostCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  inputFormatters: [
                                    FilteringTextInputFormatter.allow(
                                      RegExp(r'[0-9.]'),
                                    ),
                                  ],
                                  onChanged: (_) => setState(() {}),
                                  decoration: InputDecoration(
                                    labelText: 'Unit Cost',
                                    prefixText: '$currency ',
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (_mode == _AdjustMode.add && impactCost > 0) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.surfaceLow,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: tokens.hairlineBorder),
                            ),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      LucideIcons.wallet,
                                      size: 16,
                                      color: tokens.primary,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Also log purchase as Expense',
                                            style: AppTextStyles.caption
                                                .copyWith(
                                                  fontWeight: FontWeight.w700,
                                                  color: tokens.textPrimary,
                                                ),
                                          ),
                                          Text(
                                            'Adds ${PgFormatters.inr(impactCost, symbol: currency)} to Ingredients expenses',
                                            style: AppTextStyles.caption
                                                .copyWith(
                                                  fontSize: 11,
                                                  color: tokens.textSecondary,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Switch.adaptive(
                                      value: _recordAsExpense,
                                      activeTrackColor: tokens.primary,
                                      onChanged: (v) =>
                                          setState(() => _recordAsExpense = v),
                                    ),
                                  ],
                                ),
                                if (_recordAsExpense) ...[
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      for (final pm in const [
                                        PaymentMode.cash,
                                        PaymentMode.upi,
                                        PaymentMode.card,
                                      ]) ...[
                                        ChoiceChip(
                                          label: Text(pm.label),
                                          selected: _expensePaymentMode == pm,
                                          onSelected: (_) => setState(
                                            () => _expensePaymentMode = pm,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                      ],
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                // Footer
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  decoration: BoxDecoration(
                    color: tokens.surfaceLow,
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(24),
                    ),
                    border: Border(
                      top: BorderSide(color: tokens.hairlineBorder),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      PgButton(
                        label: 'Cancel',
                        variant: PgButtonVariant.outline,
                        onPressed: _busy ? null : () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 10),
                      PgButton(
                        key: const Key('stock_adjust_confirm_btn'),
                        label: _mode == _AdjustMode.add
                            ? 'Add Stock (+)'
                            : (_mode == _AdjustMode.minus
                                  ? 'Deduct Stock (−)'
                                  : (_mode == _AdjustMode.waste
                                        ? 'Record Wastage'
                                        : 'Update Count')),
                        icon: _mode == _AdjustMode.add
                            ? LucideIcons.plus
                            : (_mode == _AdjustMode.setExact
                                  ? LucideIcons.check
                                  : LucideIcons.minus),
                        isLoading: _busy,
                        onPressed: _isInsufficient ? null : _submit,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
