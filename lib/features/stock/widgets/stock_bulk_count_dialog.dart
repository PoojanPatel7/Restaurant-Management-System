import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import 'stock_ui_kit.dart';

/// Rapid multi-item Stock In (`+`) / Stock Out (`−`) & Physical Audit Sheet.
class StockBulkCountDialog extends ConsumerStatefulWidget {
  const StockBulkCountDialog({super.key});

  static Future<int?> show(BuildContext context) {
    return showPgModalDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const StockBulkCountDialog(),
    );
  }

  @override
  ConsumerState<StockBulkCountDialog> createState() =>
      _StockBulkCountDialogState();
}

class _StockBulkCountDialogState extends ConsumerState<StockBulkCountDialog> {
  final Map<String, double> _deltas = <String, double>{};
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _reasonCtrl = TextEditingController(
    text: 'Shift Stock Adjustment',
  );
  bool _recordExpense = false;
  bool _busy = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  void _step(StockItem item, double by) {
    final currentDelta = _deltas[item.id] ?? 0.0;
    final nextDelta = double.parse((currentDelta + by).toStringAsFixed(2));
    if (item.currentQty + nextDelta < -0.0005) return;
    setState(() {
      if (nextDelta.abs() < 0.0005) {
        _deltas.remove(item.id);
      } else {
        _deltas[item.id] = nextDelta;
      }
    });
  }

  Future<void> _commit() async {
    if (_busy || _deltas.isEmpty) return;
    setState(() => _busy = true);
    try {
      final reason = _reasonCtrl.text.trim().isEmpty
          ? 'Bulk Stock Adjustment'
          : _reasonCtrl.text.trim();
      final inputs = <StockAdjustmentInput>[
        for (final entry in _deltas.entries)
          StockAdjustmentInput(
            stockItemId: entry.key,
            delta: entry.value,
            type: entry.value > 0
                ? StockMovementType.stockIn
                : StockMovementType.stockOut,
            reason: reason,
          ),
      ];
      final res = await ref
          .read(appDataProvider.notifier)
          .bulkAdjustStock(inputs, recordAsExpense: _recordExpense);
      if (mounted) Navigator.of(context).pop(res.length);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        PgToast.error(context, 'Bulk update failed: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final currency = state.config.currencySymbol;
    final q = _searchCtrl.text.trim().toLowerCase();
    final items = state.stockItems
        .where(
          (i) =>
              i.isActive &&
              (q.isEmpty ||
                  i.name.toLowerCase().contains(q) ||
                  i.category.toLowerCase().contains(q) ||
                  i.sku.toLowerCase().contains(q)),
        )
        .toList();

    double restockCost = 0;
    for (final e in _deltas.entries) {
      if (e.value > 0) {
        final item = state.stockItems.where((s) => s.id == e.key).firstOrNull;
        if (item != null) restockCost += e.value * item.unitCost;
      }
    }

    final screenW = MediaQuery.sizeOf(context).width;
    final dialogW = screenW < 780 ? screenW - 24 : 740.0;

    return PopScope(
      canPop: !_busy,
      child: Dialog(
        key: const Key('stock_bulk_dialog'),
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
        backgroundColor: tokens.surfaceCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: tokens.hairlineBorder),
        ),
        child: SizedBox(
          width: dialogW,
          height: MediaQuery.sizeOf(context).height * 0.84,
          child: Column(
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
                        color: tokens.primaryTint,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        LucideIcons.layers,
                        size: 20,
                        color: tokens.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Quick Bulk Stock In / Out',
                            style: AppTextStyles.h2.copyWith(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: tokens.textPrimary,
                            ),
                          ),
                          Text(
                            'Tap − / + across multiple items and apply all movements at once',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.textSecondary,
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

              // Search & Reason Strip
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
                child: Row(
                  children: [
                    Expanded(
                      flex: 55,
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: 'Filter stock items...',
                          prefixIcon: Icon(LucideIcons.search, size: 15),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 45,
                      child: TextField(
                        controller: _reasonCtrl,
                        decoration: const InputDecoration(
                          isDense: true,
                          labelText: 'Batch Note',
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // List
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 6,
                  ),
                  itemCount: items.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: tokens.hairlineBorder),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final delta = _deltas[item.id] ?? 0.0;
                    final nextQty = item.currentQty + delta;
                    final deltaColor = delta > 0
                        ? tokens.success
                        : (delta < 0 ? tokens.danger : tokens.textMuted);

                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                                Text(
                                  '${item.category} · Now ${item.formattedQty}${delta != 0 ? ' → ${item.unit.formatQty(nextQty)}' : ''}',
                                  style: AppTextStyles.caption.copyWith(
                                    color: delta != 0
                                        ? deltaColor
                                        : tokens.textSecondary,
                                    fontWeight: delta != 0
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    fontFeatures: AppTextStyles.tabular,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          StockQuickStepButton(
                            icon: LucideIcons.chevronsLeft,
                            color: tokens.danger,
                            tooltip: '−5 ${item.unit.shortLabel}',
                            disabled: item.currentQty + delta < 5,
                            onTap: () => _step(item, -5),
                          ),
                          const SizedBox(width: 6),
                          StockQuickStepButton(
                            icon: LucideIcons.minus,
                            color: const Color(0xFFD97706),
                            tooltip: '−1 ${item.unit.shortLabel}',
                            disabled: item.currentQty + delta < 1,
                            onTap: () => _step(item, -1),
                          ),
                          SizedBox(
                            width: 66,
                            child: Text(
                              delta == 0
                                  ? '0'
                                  : '${delta > 0 ? '+' : '−'}${delta.abs().toStringAsFixed(delta % 1 == 0 ? 0 : 1)}',
                              textAlign: TextAlign.center,
                              style: AppTextStyles.monoSmall.copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: deltaColor,
                              ),
                            ),
                          ),
                          StockQuickStepButton(
                            icon: LucideIcons.plus,
                            color: tokens.success,
                            tooltip: '+1 ${item.unit.shortLabel}',
                            onTap: () => _step(item, 1),
                          ),
                          const SizedBox(width: 6),
                          StockQuickStepButton(
                            icon: LucideIcons.chevronsRight,
                            color: tokens.primary,
                            tooltip: '+5 ${item.unit.shortLabel}',
                            onTap: () => _step(item, 5),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),

              // Footer
              Container(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                decoration: BoxDecoration(
                  color: tokens.surfaceLow,
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(24),
                  ),
                  border: Border(top: BorderSide(color: tokens.hairlineBorder)),
                ),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (restockCost > 0) ...[
                          Checkbox(
                            value: _recordExpense,
                            onChanged: (v) =>
                                setState(() => _recordExpense = v ?? false),
                          ),
                          Text(
                            'Log ${PgFormatters.inr(restockCost, symbol: currency)} as Expense',
                            style: AppTextStyles.caption.copyWith(
                              fontWeight: FontWeight.w600,
                              color: tokens.textPrimary,
                            ),
                          ),
                        ] else
                          Text(
                            '${_deltas.length} item${_deltas.length == 1 ? '' : 's'} staged',
                            style: AppTextStyles.caption.copyWith(
                              fontWeight: FontWeight.w600,
                              color: tokens.textSecondary,
                            ),
                          ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PgButton(
                          label: 'Cancel',
                          variant: PgButtonVariant.outline,
                          onPressed: _busy
                              ? null
                              : () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: 10),
                        PgButton(
                          key: const Key('stock_bulk_commit_btn'),
                          label: 'Apply ${_deltas.length} Change${_deltas.length == 1 ? '' : 's'}',
                          icon: LucideIcons.check,
                          isLoading: _busy,
                          onPressed: _deltas.isEmpty ? null : _commit,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
