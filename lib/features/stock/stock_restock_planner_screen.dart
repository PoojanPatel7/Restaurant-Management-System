import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/navigation/app_router.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import '../settings/widgets/apple_settings_kit.dart';
import 'widgets/stock_ui_kit.dart';

/// Dedicated Apple-style Restock Planner & 1-Click Bulk Stock-In (`/stock/restock`).
class StockRestockPlannerScreen extends ConsumerStatefulWidget {
  const StockRestockPlannerScreen({super.key});

  @override
  ConsumerState<StockRestockPlannerScreen> createState() =>
      _StockRestockPlannerScreenState();
}

class _StockRestockPlannerScreenState
    extends ConsumerState<StockRestockPlannerScreen> {
  final Set<String> _selectedIds = <String>{};
  final Map<String, double> _orderQty = <String, double>{};
  final TextEditingController _refCtrl = TextEditingController();
  bool _showAllSkus = false;
  bool _recordAsExpense = true;
  PaymentMode _paymentMode = PaymentMode.cash;
  bool _busy = false;
  bool _initialized = false;

  @override
  void dispose() {
    _refCtrl.dispose();
    super.dispose();
  }

  void _ensureInitialSelection(List<StockItem> items) {
    if (_initialized) return;
    _initialized = true;
    for (final item in items) {
      if (item.isActive && item.needsAttention) {
        _selectedIds.add(item.id);
        _orderQty[item.id] =
            item.suggestedRestockQty > 0 ? item.suggestedRestockQty : 10.0;
      }
    }
  }

  double _qtyFor(StockItem item) {
    return _orderQty[item.id] ??
        (item.suggestedRestockQty > 0 ? item.suggestedRestockQty : 5.0);
  }

  void _stepQty(StockItem item, double delta) {
    final next = double.parse((_qtyFor(item) + delta).toStringAsFixed(2));
    if (next <= 0) return;
    setState(() {
      _orderQty[item.id] = next;
      _selectedIds.add(item.id);
    });
  }

  Future<void> _receiveSelected(List<StockItem> allItems) async {
    if (_busy || _selectedIds.isEmpty) return;
    final inputs = <StockAdjustmentInput>[];
    for (final id in _selectedIds) {
      final item = allItems.where((i) => i.id == id).firstOrNull;
      if (item == null) continue;
      final qty = _qtyFor(item);
      if (qty <= 0) continue;
      inputs.add(
        StockAdjustmentInput(
          stockItemId: item.id,
          delta: qty,
          type: StockMovementType.stockIn,
          reason: 'Restock Planner Delivery',
          referenceNote: _refCtrl.text.trim(),
          supplierName: item.supplierName,
        ),
      );
    }
    if (inputs.isEmpty) return;

    setState(() => _busy = true);
    try {
      final applied = await ref
          .read(appDataProvider.notifier)
          .bulkAdjustStock(
            inputs,
            recordAsExpense: _recordAsExpense,
            expensePaymentMode: _paymentMode,
          );
      if (!mounted) return;
      setState(() {
        _selectedIds.clear();
        _orderQty.clear();
        _busy = false;
      });
      PgToast.success(
        context,
        'Restocked ${applied.length} item${applied.length == 1 ? '' : 's'} to Par level!',
      );
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        PgToast.error(context, 'Restock failed: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final currency = state.config.currencySymbol;
    final activeItems = state.stockItems.where((i) => i.isActive).toList();
    _ensureInitialSelection(activeItems);

    final visible = activeItems
        .where((i) => _showAllSkus || i.needsAttention)
        .toList()
      ..sort((a, b) {
        final s = a.healthStatus.index.compareTo(b.healthStatus.index);
        if (s != 0) return s;
        return a.fillRatio.compareTo(b.fillRatio);
      });

    var selectedTotalCost = 0.0;
    var selectedValidCount = 0;
    for (final id in _selectedIds) {
      final item = activeItems.where((i) => i.id == id).firstOrNull;
      if (item == null) continue;
      final q = _qtyFor(item);
      if (q > 0) {
        selectedValidCount++;
        selectedTotalCost += q * item.unitCost;
      }
    }

    return ColoredBox(
      key: const Key('stock_restock_planner_screen'),
      color: tokens.canvas,
      child: SingleChildScrollView(
        child: PgContentContainer(
          maxWidth: 1260,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppleSettingsBackBar(
                backLabel: 'Stock & Inventory',
                backRoute: AppRoutes.stock,
                currentTitle: 'Restock Planner',
              ),
              const SizedBox(height: 14),
              AppleSettingsHeroCard(
                icon: LucideIcons.truck,
                accentColor: tokens.success,
                title: 'Smart Restock Planner',
                subtitle:
                    'Auto-calculated reorder quantities to top up Out-of-Stock and Low-Stock SKUs back to Par level in one click.',
                actions: [
                  PgButton(
                    label: _showAllSkus
                        ? 'Showing All SKUs'
                        : 'Show All SKUs (${activeItems.length})',
                    variant: PgButtonVariant.outline,
                    onPressed: () =>
                        setState(() => _showAllSkus = !_showAllSkus),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Reorder List
              Container(
                decoration: BoxDecoration(
                  color: tokens.surfaceCard,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: tokens.hairlineBorder),
                ),
                child: visible.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 44,
                        ),
                        child: Column(
                          children: [
                            Icon(
                              LucideIcons.packageCheck,
                              size: 36,
                              color: tokens.success,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'All Stock Levels Are Healthy',
                              style: AppTextStyles.h3.copyWith(
                                fontWeight: FontWeight.w700,
                                color: tokens.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'No items are below their alert threshold right now.',
                              style: AppTextStyles.body.copyWith(
                                color: tokens.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 14),
                            PgButton(
                              label: 'Show All SKUs to Top Up',
                              variant: PgButtonVariant.outline,
                              onPressed: () =>
                                  setState(() => _showAllSkus = true),
                            ),
                          ],
                        ),
                      )
                    : Column(
                        children: [
                          for (var i = 0; i < visible.length; i++) ...[
                            if (i > 0)
                              Divider(height: 1, color: tokens.hairlineBorder),
                            () {
                              final item = visible[i];
                              final selected = _selectedIds.contains(item.id);
                              final qty = _qtyFor(item);
                              final lineCost = qty * item.unitCost;
                              final statusCol = StockUiKit.statusColor(
                                item.healthStatus,
                                tokens,
                              );
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  child: LayoutBuilder(
                                    builder: (ctx, c) {
                                      final compact = c.maxWidth < 600;
                                      final identity = Row(
                                        children: [
                                          Checkbox(
                                            value: selected,
                                            onChanged: (v) {
                                              setState(() {
                                                if (v == true) {
                                                  _selectedIds.add(item.id);
                                                } else {
                                                  _selectedIds.remove(item.id);
                                                }
                                              });
                                            },
                                          ),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  item.name,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: AppTextStyles.bodyMedium
                                                      .copyWith(
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color:
                                                            tokens.textPrimary,
                                                      ),
                                                ),
                                                Text(
                                                  'Now ${item.formattedQty} · Par ${item.formattedPar}${item.supplierName.isNotEmpty ? ' · ${item.supplierName}' : ''}',
                                                  maxLines: 2,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: AppTextStyles.caption
                                                      .copyWith(
                                                        color: statusCol,
                                                        fontFeatures:
                                                            AppTextStyles
                                                                .tabular,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      );
                                      final controls = Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          StockQuickStepButton(
                                            icon: LucideIcons.minus,
                                            color: const Color(0xFFD97706),
                                            tooltip: 'Decrease reorder qty',
                                            disabled: qty <= 1,
                                            onTap: () => _stepQty(item, -1),
                                          ),
                                          SizedBox(
                                            width: 78,
                                            child: Text(
                                              '+${item.unit.formatQty(qty)}',
                                              textAlign: TextAlign.center,
                                              style: AppTextStyles.bodyMedium
                                                  .copyWith(
                                                    fontWeight: FontWeight.w700,
                                                    color: tokens.success,
                                                    fontFeatures:
                                                        AppTextStyles.tabular,
                                                  ),
                                            ),
                                          ),
                                          StockQuickStepButton(
                                            icon: LucideIcons.plus,
                                            color: tokens.success,
                                            tooltip: 'Increase reorder qty',
                                            onTap: () => _stepQty(item, 1),
                                          ),
                                          const SizedBox(width: 12),
                                          SizedBox(
                                            width: 84,
                                            child: Text(
                                              PgFormatters.inr(
                                                lineCost,
                                                symbol: currency,
                                                trimZeroDecimals: true,
                                              ),
                                              textAlign: TextAlign.end,
                                              style: AppTextStyles.bodyMedium
                                                  .copyWith(
                                                    fontWeight: FontWeight.w700,
                                                    color: tokens.textPrimary,
                                                    fontFeatures:
                                                        AppTextStyles.tabular,
                                                  ),
                                            ),
                                          ),
                                        ],
                                      );
                                      if (compact) {
                                        return Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            identity,
                                            const SizedBox(height: 8),
                                            Align(
                                              alignment: Alignment.centerRight,
                                              child: controls,
                                            ),
                                          ],
                                        );
                                      }
                                      return Row(
                                        children: [
                                          Expanded(child: identity),
                                          const SizedBox(width: 12),
                                          controls,
                                        ],
                                      );
                                    },
                                  ),
                                );
                            }(),
                          ],
                        ],
                      ),
              ),
              const SizedBox(height: 16),

              // Summary & Commit Bar
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: tokens.surfaceCard,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: tokens.hairlineBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 14,
                      runSpacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        SizedBox(
                          width: 260,
                          child: TextField(
                            controller: _refCtrl,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Supplier Invoice / PO Ref (Optional)',
                              hintText: 'e.g. PO-2027-014',
                              prefixIcon: Icon(LucideIcons.fileText, size: 15),
                            ),
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Switch.adaptive(
                              value: _recordAsExpense,
                              activeTrackColor: tokens.primary,
                              onChanged: (v) =>
                                  setState(() => _recordAsExpense = v),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Record as Ingredients Expense',
                                style: AppTextStyles.caption.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: tokens.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_recordAsExpense)
                          Wrap(
                            spacing: 6,
                            children: [
                              for (final pm in const [
                                PaymentMode.cash,
                                PaymentMode.upi,
                                PaymentMode.card,
                              ])
                                ChoiceChip(
                                  label: Text(pm.label),
                                  selected: _paymentMode == pm,
                                  onSelected: (_) =>
                                      setState(() => _paymentMode = pm),
                                ),
                            ],
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Divider(height: 1, color: tokens.hairlineBorder),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 14,
                      runSpacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$selectedValidCount SKU${selectedValidCount == 1 ? '' : 's'} Selected for Restock',
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              'Estimated Purchase Total: ${PgFormatters.inr(selectedTotalCost, symbol: currency, trimZeroDecimals: true)}',
                              style: AppTextStyles.h3.copyWith(
                                fontWeight: FontWeight.w700,
                                color: tokens.textPrimary,
                                fontFeatures: AppTextStyles.tabular,
                              ),
                            ),
                          ],
                        ),
                        PgButton(
                          key: const Key('stock_restock_receive_btn'),
                          label: 'Receive Selected Stock (+)',
                          icon: LucideIcons.packagePlus,
                          isLoading: _busy,
                          onPressed: selectedValidCount == 0
                              ? null
                              : () => _receiveSelected(activeItems),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
