import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';
import '../bill_calculator.dart';
import 'held_bills_sheet.dart';

/// Docked or modal checkout pane for Direct Bill.
///
/// Hosts the live item cart (`PgQtyStepper`), recessed totals card driven by
/// [BillCalculator], inline discount & GST editor, 3-pill payment selector
/// (`UPI / QR`, `Cash`, `Card` + optional `Split`), and anti-double-click
/// guarded bottom dock (`Hold Bill`, `Print KOT`, `PAY & PRINT BILL`).
class DirectBillCheckoutPane extends StatefulWidget {
  const DirectBillCheckoutPane({
    super.key,
    required this.channel,
    required this.cart,
    required this.computation,
    required this.currencySymbol,
    required this.canApplyDiscount,
    required this.maxDiscountPercent,
    required this.gstEnabled,
    required this.discountType,
    required this.discountController,
    required this.paymentMode,
    required this.cashTenderedController,
    required this.splitCashController,
    required this.splitUpiController,
    required this.splitCardController,
    required this.customerName,
    required this.customerPhone,
    required this.sendTakeawayKot,
    required this.actionGuard,
    required this.onUpdateQty,
    required this.onRemoveLine,
    required this.onClearCart,
    required this.onEditCustomer,
    required this.onGstChanged,
    required this.onDiscountTypeChanged,
    required this.onDiscountValueChanged,
    required this.onPaymentModeChanged,
    required this.onCashTenderedChanged,
    required this.onSplitChanged,
    required this.onSendTakeawayKotChanged,
    required this.onHoldBill,
    required this.onPrintKot,
    required this.onPayAndPrint,
    this.scrollController,
    this.onCloseSheet,
  });

  final DirectBillOrderChannel channel;
  final List<OrderLineItem> cart;
  final BillComputation computation;
  final String currencySymbol;
  final bool canApplyDiscount;
  final double maxDiscountPercent;
  final bool gstEnabled;
  final DiscountType discountType;
  final TextEditingController discountController;
  final PaymentMode paymentMode;
  final TextEditingController cashTenderedController;
  final TextEditingController splitCashController;
  final TextEditingController splitUpiController;
  final TextEditingController splitCardController;
  final String customerName;
  final String customerPhone;
  final bool sendTakeawayKot;
  final PgActionGuard actionGuard;
  final void Function(int index, int delta) onUpdateQty;
  final ValueChanged<int> onRemoveLine;
  final Future<void> Function() onClearCart;
  final VoidCallback onEditCustomer;
  final ValueChanged<bool> onGstChanged;
  final ValueChanged<DiscountType> onDiscountTypeChanged;
  final ValueChanged<double> onDiscountValueChanged;
  final ValueChanged<PaymentMode> onPaymentModeChanged;
  final ValueChanged<double> onCashTenderedChanged;
  final void Function({double? cash, double? upi, double? card}) onSplitChanged;
  final ValueChanged<bool> onSendTakeawayKotChanged;
  final Future<void> Function() onHoldBill;
  final Future<void> Function() onPrintKot;
  final Future<void> Function() onPayAndPrint;
  final ScrollController? scrollController;
  final VoidCallback? onCloseSheet;

  @override
  State<DirectBillCheckoutPane> createState() => _DirectBillCheckoutPaneState();
}

class _DirectBillCheckoutPaneState extends State<DirectBillCheckoutPane> {
  bool _showDiscountEditor = false;
  bool _showTaxSplit = false;

  @override
  void didUpdateWidget(covariant DirectBillCheckoutPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.discountType != DiscountType.none && !_showDiscountEditor) {
      _showDiscountEditor = true;
    }
  }

  String _gstRateSummary() {
    if (!widget.gstEnabled) return 'Exempt';
    final rates = widget.computation.taxBreakdownByRate.keys.toList()..sort();
    if (rates.isEmpty) return '5%';
    if (rates.length == 1) {
      final r = rates.first;
      return '${r.toStringAsFixed(r % 1 == 0 ? 0 : 1)}%';
    }
    return rates
        .map((r) => '${r.toStringAsFixed(r % 1 == 0 ? 0 : 1)}%')
        .join('/');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;
    final reducedMotion = PgMotion.reduced(context);

    return ListenableBuilder(
      listenable: widget.actionGuard,
      builder: (context, _) {
        final guard = widget.actionGuard;
        final isAnyLocked = guard.isLocked;
        final activeKey = guard.activeKey;
        final isBusy = guard.isProcessing;
        final hasCustomer =
            widget.customerName.trim().isNotEmpty ||
            widget.customerPhone.trim().isNotEmpty;

        bool siblingLocked(Object key) => isAnyLocked && activeKey != key;

        final formattedTotal = PgFormatters.inr(
          widget.computation.grandTotal,
          symbol: widget.currencySymbol,
        );

        final panel = Container(
          decoration: BoxDecoration(
            color: colors.surfaceContainer,
            borderRadius: widget.onCloseSheet != null
                ? const BorderRadius.vertical(top: Radius.circular(20))
                : BorderRadius.circular(16),
            border: Border.all(color: colors.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Header
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.md,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.xs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Current Bill',
                                style: AppTextStyles.h3.copyWith(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                  color: colors.onSurface,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.sm + 2,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.secondaryContainer,
                                  borderRadius: AppRadius.pillBorder,
                                  border: Border.all(
                                    color: colors.secondary.withValues(
                                      alpha: 0.45,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  widget.channel.label,
                                  style: AppTextStyles.label.copyWith(
                                    fontSize: 10.5,
                                    color: colors.secondary,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${widget.computation.itemCount} items selected',
                            style: AppTextStyles.monoSmall.copyWith(
                              color: colors.onSurfaceVariant,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                    PgPressable(
                      enabled: !isAnyLocked,
                      pressedScale: 0.96,
                      borderRadius: AppRadius.controlBorder,
                      onTap: isAnyLocked ? null : widget.onEditCustomer,
                      child: Container(
                        constraints: const BoxConstraints(
                          minHeight: AppSpacing.minTouchTarget,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm + 2,
                        ),
                        decoration: BoxDecoration(
                          color: hasCustomer
                              ? colors.primaryContainer
                              : colors.surfaceContainerLowest,
                          borderRadius: AppRadius.controlBorder,
                          border: Border.all(
                            color: hasCustomer
                                ? colors.primary
                                : colors.outlineVariant,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.userPlus,
                              size: 14,
                              color: hasCustomer
                                  ? colors.primary
                                  : colors.onSurfaceVariant,
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Text(
                              hasCustomer
                                  ? widget.customerName.trim().isNotEmpty
                                      ? widget.customerName.trim()
                                      : widget.customerPhone.trim()
                                  : '+ Customer',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption.copyWith(
                                fontWeight: FontWeight.w600,
                                color: hasCustomer
                                    ? colors.primary
                                    : colors.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    PgAsyncIconButton(
                      key: const ValueKey('direct_bill_clear_cart_btn'),
                      tooltip: 'Clear Cart',
                      guard: guard,
                      actionKey: 'direct_clear_cart',
                      showSuccessFeedback: false,
                      color: colors.error,
                      onPressedAsync:
                          (widget.cart.isEmpty ||
                              siblingLocked('direct_clear_cart'))
                          ? null
                          : widget.onClearCart,
                      icon: Icon(
                        LucideIcons.trash2,
                        size: 18,
                        color: widget.cart.isEmpty
                            ? colors.onSurfaceVariant.withValues(alpha: 0.4)
                            : colors.error,
                      ),
                    ),
                    if (widget.onCloseSheet != null)
                      PgAsyncIconButton(
                        tooltip: 'Close',
                        showSuccessFeedback: false,
                        onPressed: isBusy ? null : widget.onCloseSheet,
                        icon: Icon(
                          LucideIcons.x,
                          size: 20,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.outlineVariant),

              // 2. Scrollable Cart + Totals + Payment Modes
              Expanded(
                child: ListView(
                  controller: widget.scrollController,
                  padding: const EdgeInsets.all(AppSpacing.md),
                  children: [
                    if (widget.cart.isEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.xl,
                          horizontal: AppSpacing.lg,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerLowest,
                          borderRadius: AppRadius.cardBorder,
                          border: Border.all(color: colors.outlineVariant),
                        ),
                        child: Column(
                          children: [
                            Icon(
                              LucideIcons.shoppingBag,
                              size: 26,
                              color: colors.onSurfaceVariant,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              'Tap any dish to start a quick bill',
                              textAlign: TextAlign.center,
                              style: AppTextStyles.bodyMedium.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Column(
                        children: [
                          for (var i = 0; i < widget.cart.length; i++) ...[
                            _BillCartRow(
                              item: widget.cart[i],
                              currencySymbol: widget.currencySymbol,
                              locked: isAnyLocked,
                              onDecrement: () => widget.onUpdateQty(i, -1),
                              onIncrement: () => widget.onUpdateQty(i, 1),
                              onRemove: () => widget.onRemoveLine(i),
                            ),
                            if (i < widget.cart.length - 1)
                              const SizedBox(height: AppSpacing.sm),
                          ],
                        ],
                      ),
                    const SizedBox(height: AppSpacing.md),

                    // 3. Recessed Totals Box
                    _RecessedTotalsBox(
                      computation: widget.computation,
                      currencySymbol: widget.currencySymbol,
                      gstEnabled: widget.gstEnabled,
                      gstRateSummary: _gstRateSummary(),
                      showDiscountEditor: _showDiscountEditor,
                      showTaxSplit: _showTaxSplit,
                      canApplyDiscount: widget.canApplyDiscount,
                      maxDiscountPercent: widget.maxDiscountPercent,
                      discountType: widget.discountType,
                      discountController: widget.discountController,
                      locked: isAnyLocked,
                      onToggleDiscountEditor: () => setState(
                        () => _showDiscountEditor = !_showDiscountEditor,
                      ),
                      onToggleTaxSplit: () =>
                          setState(() => _showTaxSplit = !_showTaxSplit),
                      onGstChanged: widget.onGstChanged,
                      onDiscountTypeChanged: widget.onDiscountTypeChanged,
                      onDiscountValueChanged: widget.onDiscountValueChanged,
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // 4. Payment Mode Selector
                    _PaymentModeSection(
                      paymentMode: widget.paymentMode,
                      computation: widget.computation,
                      currencySymbol: widget.currencySymbol,
                      cashTenderedController: widget.cashTenderedController,
                      splitCashController: widget.splitCashController,
                      splitUpiController: widget.splitUpiController,
                      splitCardController: widget.splitCardController,
                      locked: isAnyLocked,
                      onPaymentModeChanged: widget.onPaymentModeChanged,
                      onCashTenderedChanged: widget.onCashTenderedChanged,
                      onSplitChanged: widget.onSplitChanged,
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // Takeaway KOT auto-dispatch switch
                    PgPressable(
                      enabled: !isAnyLocked,
                      pressedScale: 0.99,
                      borderRadius: AppRadius.controlBorder,
                      onTap: isAnyLocked
                          ? null
                          : () => widget.onSendTakeawayKotChanged(
                              !widget.sendTakeawayKot,
                            ),
                      child: Container(
                        constraints: const BoxConstraints(
                          minHeight: AppSpacing.minTouchTarget,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.xs,
                        ),
                        decoration: BoxDecoration(
                          color: widget.sendTakeawayKot
                              ? colors.primaryContainer.withValues(alpha: 0.55)
                              : colors.surfaceContainerLowest,
                          borderRadius: AppRadius.controlBorder,
                          border: Border.all(
                            color: widget.sendTakeawayKot
                                ? colors.primary
                                : colors.outlineVariant,
                          ),
                        ),
                        child: Row(
                          children: [
                            Checkbox(
                              value: widget.sendTakeawayKot,
                              activeColor: colors.primary,
                              checkColor: colors.onPrimary,
                              onChanged: isAnyLocked
                                  ? null
                                  : (v) => widget.onSendTakeawayKotChanged(
                                      v ?? false,
                                    ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Expanded(
                              child: Text(
                                'Send Takeaway KOT to Kitchen',
                                style: AppTextStyles.caption.copyWith(
                                  color: colors.onSurface,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Icon(
                              LucideIcons.chefHat,
                              size: 16,
                              color: colors.primary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // 5. Pinned Bottom Action Dock (All Anti-Double-Click Protected)
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  border: Border(top: BorderSide(color: colors.outlineVariant)),
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: PgButton(
                              key: const ValueKey('direct_bill_hold_btn'),
                              label: 'Hold Bill',
                              icon: LucideIcons.pauseCircle,
                              variant: PgButtonVariant.outline,
                              compact: true,
                              guard: guard,
                              actionKey: 'direct_hold',
                              showSuccessFeedback: false,
                              onPressedAsync:
                                  (widget.cart.isEmpty ||
                                      siblingLocked('direct_hold'))
                                  ? null
                                  : widget.onHoldBill,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: PgButton(
                              key: const ValueKey('direct_bill_kot_btn'),
                              label: 'Print KOT',
                              icon: LucideIcons.chefHat,
                              variant: PgButtonVariant.outline,
                              compact: true,
                              guard: guard,
                              actionKey: 'direct_kot',
                              onPressedAsync:
                                  (widget.cart.isEmpty ||
                                      siblingLocked('direct_kot'))
                                  ? null
                                  : widget.onPrintKot,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: AppRadius.controlBorder,
                          boxShadow:
                              widget.computation.canFinalize && !isAnyLocked
                                  ? tokens.subtleGlow(
                                      colors.primary,
                                      intensity: 0.45,
                                      reducedMotion: reducedMotion,
                                    )
                                  : const [],
                        ),
                        child: PgButton(
                          key: const ValueKey('direct_bill_pay_button'),
                          label: 'PAY & PRINT BILL • $formattedTotal',
                          loadingLabel: 'Settling Bill...',
                          icon: LucideIcons.printer,
                          expand: true,
                          guard: guard,
                          actionKey: 'direct_bill_pay',
                          onPressedAsync:
                              (!widget.computation.canFinalize ||
                                  siblingLocked('direct_bill_pay'))
                              ? null
                              : widget.onPayAndPrint,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );

        return PgAsyncModalGuard(
          isBusy: isBusy,
          showProcessingBar: true,
          absorbPointers: false,
          child: panel,
        );
      },
    );
  }
}

class _BillCartRow extends StatelessWidget {
  const _BillCartRow({
    required this.item,
    required this.currencySymbol,
    required this.locked,
    required this.onDecrement,
    required this.onIncrement,
    required this.onRemove,
  });

  final OrderLineItem item;
  final String currencySymbol;
  final bool locked;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final unitStr = PgFormatters.inr(
      item.effectiveUnitPrice,
      symbol: currencySymbol,
      trimZeroDecimals: true,
    );
    final lineStr = PgFormatters.inr(
      item.lineSubtotal,
      symbol: currencySymbol,
    );

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm + 2,
      ),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    PgVegIndicator(dietaryType: item.dietaryType, size: 12),
                    const SizedBox(width: AppSpacing.xs + 2),
                    Expanded(
                      child: Text(
                        item.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
                if (item.variantName != null && item.variantName!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 18, top: 2),
                    child: Text(
                      item.variantName!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                if (item.addOns.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 18, top: 1),
                    child: Text(
                      item.addOns.map((a) => '+${a.name}').join(', '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.xs + 2),
                PgQtyStepper(
                  value: item.qty,
                  compact: true,
                  onDecrement: locked ? null : onDecrement,
                  onIncrement: locked ? null : onIncrement,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                lineStr,
                style: AppTextStyles.monoSmall.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${item.qty}x $unitStr',
                style: AppTextStyles.monoSmall.copyWith(
                  fontSize: 11,
                  color: colors.onSurfaceVariant,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
              const SizedBox(height: 2),
              InkWell(
                onTap: locked ? null : onRemove,
                borderRadius: AppRadius.pillBorder,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  child: Text(
                    'Remove',
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 10.5,
                      color: colors.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RecessedTotalsBox extends StatelessWidget {
  const _RecessedTotalsBox({
    required this.computation,
    required this.currencySymbol,
    required this.gstEnabled,
    required this.gstRateSummary,
    required this.showDiscountEditor,
    required this.showTaxSplit,
    required this.canApplyDiscount,
    required this.maxDiscountPercent,
    required this.discountType,
    required this.discountController,
    required this.locked,
    required this.onToggleDiscountEditor,
    required this.onToggleTaxSplit,
    required this.onGstChanged,
    required this.onDiscountTypeChanged,
    required this.onDiscountValueChanged,
  });

  final BillComputation computation;
  final String currencySymbol;
  final bool gstEnabled;
  final String gstRateSummary;
  final bool showDiscountEditor;
  final bool showTaxSplit;
  final bool canApplyDiscount;
  final double maxDiscountPercent;
  final DiscountType discountType;
  final TextEditingController discountController;
  final bool locked;
  final VoidCallback onToggleDiscountEditor;
  final VoidCallback onToggleTaxSplit;
  final ValueChanged<bool> onGstChanged;
  final ValueChanged<DiscountType> onDiscountTypeChanged;
  final ValueChanged<double> onDiscountValueChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final pctLabel =
        (maxDiscountPercent - maxDiscountPercent.truncateToDouble()).abs() <
            0.005
        ? maxDiscountPercent.toStringAsFixed(0)
        : maxDiscountPercent.toStringAsFixed(1);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Subtotal
          _TotalsLine(
            label: 'Subtotal',
            value: PgFormatters.inr(
              computation.subtotal,
              symbol: currencySymbol,
            ),
          ),
          const SizedBox(height: AppSpacing.xs + 2),

          // Discount clickable row
          InkWell(
            key: const ValueKey('direct_bill_discount_row'),
            onTap: locked ? null : onToggleDiscountEditor,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.percent,
                    size: 13,
                    color: computation.discountAmount > 0
                        ? colors.secondary
                        : colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: AppSpacing.xs + 2),
                  Expanded(
                    child: Text(
                      'Discount',
                      style: AppTextStyles.caption.copyWith(
                        color: computation.discountAmount > 0
                            ? colors.secondary
                            : colors.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    computation.discountAmount > 0
                        ? '-${PgFormatters.inr(computation.discountAmount, symbol: currencySymbol)}'
                        : (canApplyDiscount ? '+ Add' : 'Locked'),
                    style: AppTextStyles.monoSmall.copyWith(
                      color: computation.discountAmount > 0
                          ? colors.secondary
                          : (canApplyDiscount
                                ? colors.primary
                                : colors.onSurfaceVariant),
                      fontWeight: FontWeight.w700,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Inline Discount Editor
          if (showDiscountEditor) ...[
            const SizedBox(height: AppSpacing.xs + 2),
            Container(
              padding: const EdgeInsets.all(AppSpacing.sm + 2),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Discount Type',
                        style: AppTextStyles.caption.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        canApplyDiscount
                            ? 'Max cap: $pctLabel%'
                            : 'Role locked (0%)',
                        style: AppTextStyles.monoSmall.copyWith(
                          fontSize: 11,
                          color: canApplyDiscount
                              ? colors.onSurfaceVariant
                              : colors.error,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs + 2),
                  Row(
                    children: [
                      for (var i = 0; i < DiscountType.values.length; i++) ...[
                        if (i > 0) const SizedBox(width: AppSpacing.xs + 2),
                        Expanded(
                          child: _MiniChoiceChip(
                            label: switch (DiscountType.values[i]) {
                              DiscountType.none => 'None',
                              DiscountType.flatInr => '₹ Flat',
                              DiscountType.percent => '% Percent',
                            },
                            selected: discountType == DiscountType.values[i],
                            enabled:
                                !locked &&
                                (canApplyDiscount ||
                                    DiscountType.values[i] ==
                                        DiscountType.none),
                            onTap: () =>
                                onDiscountTypeChanged(DiscountType.values[i]),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (discountType != DiscountType.none) ...[
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      key: const ValueKey('billing_discount_input'),
                      controller: discountController,
                      enabled: !locked && canApplyDiscount,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'^\d*\.?\d{0,2}'),
                        ),
                      ],
                      style: AppTextStyles.mono.copyWith(
                        color: colors.onSurface,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                      onChanged: (raw) => onDiscountValueChanged(
                        double.tryParse(raw.trim()) ?? 0,
                      ),
                      decoration: InputDecoration(
                        labelText: discountType == DiscountType.percent
                            ? 'Discount (%)'
                            : 'Discount (₹)',
                        prefixText: discountType == DiscountType.flatInr
                            ? '₹ '
                            : null,
                        suffixText: discountType == DiscountType.percent
                            ? '%'
                            : null,
                        isDense: true,
                      ),
                    ),
                  ],
                  if (computation.discountValidationMessage != null) ...[
                    const SizedBox(height: AppSpacing.xs + 2),
                    Text(
                      computation.discountValidationMessage!,
                      style: AppTextStyles.caption.copyWith(
                        color: canApplyDiscount
                            ? colors.secondary
                            : colors.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xs + 2),
          ],

          // GST row + With GST / Without GST pill toggle
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: onToggleTaxSplit,
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  gstEnabled
                                      ? 'GST ($gstRateSummary)'
                                      : 'GST (Exempt)',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.caption.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              if (gstEnabled) ...[
                                const SizedBox(width: 4),
                                Icon(
                                  showTaxSplit
                                      ? LucideIcons.chevronUp
                                      : LucideIcons.chevronDown,
                                  size: 13,
                                  color: colors.onSurfaceVariant,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      PgFormatters.inr(
                        computation.totalTax,
                        symbol: currencySymbol,
                      ),
                      style: AppTextStyles.monoSmall.copyWith(
                        color: colors.onSurface,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _MiniChoiceChip(
                      label: 'With GST',
                      selected: gstEnabled,
                      enabled: !locked,
                      onTap: () => onGstChanged(true),
                    ),
                    _MiniChoiceChip(
                      label: 'Without GST',
                      selected: !gstEnabled,
                      enabled: !locked,
                      onTap: () => onGstChanged(false),
                    ),
                  ],
                ),
              ],
            ),
          ),

          if (gstEnabled && showTaxSplit) ...[
            const SizedBox(height: 2),
            _TotalsLine(
              label: '  CGST',
              value: PgFormatters.inr(
                computation.cgstAmount,
                symbol: currencySymbol,
              ),
            ),
            _TotalsLine(
              label: '  SGST',
              value: PgFormatters.inr(
                computation.sgstAmount,
                symbol: currencySymbol,
              ),
            ),
          ],

          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Divider(height: 1),
          ),

          // Total Payable
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total Payable',
                style: AppTextStyles.h3.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                ),
              ),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: PgAnimatedNumber(
                    value: computation.grandTotal,
                    formatter: (v) =>
                        PgFormatters.inr(v, symbol: currencySymbol),
                    style: AppTextStyles.monoLarge.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TotalsLine extends StatelessWidget {
  const _TotalsLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: AppTextStyles.caption.copyWith(color: colors.onSurfaceVariant),
        ),
        Text(
          value,
          style: AppTextStyles.monoSmall.copyWith(
            color: colors.onSurface,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
      ],
    );
  }
}

class _MiniChoiceChip extends StatelessWidget {
  const _MiniChoiceChip({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: AppRadius.pillBorder,
        child: Container(
          constraints: const BoxConstraints(minHeight: 32),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: selected ? colors.primaryContainer : colors.surfaceContainer,
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: selected ? colors.primary : colors.outlineVariant,
            ),
          ),
          child: Center(
            widthFactor: 1.0,
            heightFactor: 1.0,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.label.copyWith(
                fontSize: 10.5,
                letterSpacing: 0.1,
                color: selected ? colors.primary : colors.onSurfaceVariant,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PaymentModeSection extends StatelessWidget {
  const _PaymentModeSection({
    required this.paymentMode,
    required this.computation,
    required this.currencySymbol,
    required this.cashTenderedController,
    required this.splitCashController,
    required this.splitUpiController,
    required this.splitCardController,
    required this.locked,
    required this.onPaymentModeChanged,
    required this.onCashTenderedChanged,
    required this.onSplitChanged,
  });

  final PaymentMode paymentMode;
  final BillComputation computation;
  final String currencySymbol;
  final TextEditingController cashTenderedController;
  final TextEditingController splitCashController;
  final TextEditingController splitUpiController;
  final TextEditingController splitCardController;
  final bool locked;
  final ValueChanged<PaymentMode> onPaymentModeChanged;
  final ValueChanged<double> onCashTenderedChanged;
  final void Function({double? cash, double? upi, double? card}) onSplitChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    const primaryModes = <(PaymentMode mode, String label, IconData icon)>[
      (PaymentMode.upi, 'UPI / QR', LucideIcons.smartphone),
      (PaymentMode.cash, 'Cash', LucideIcons.banknote),
      (PaymentMode.card, 'Card', LucideIcons.creditCard),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Payment Mode',
              style: AppTextStyles.caption.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
            _MiniChoiceChip(
              label: 'Split',
              selected: paymentMode == PaymentMode.split,
              enabled: !locked,
              onTap: () => onPaymentModeChanged(PaymentMode.split),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            for (var i = 0; i < primaryModes.length; i++) ...[
              Expanded(
                child: _PaymentPill(
                  label: primaryModes[i].$2,
                  icon: primaryModes[i].$3,
                  selected: paymentMode == primaryModes[i].$1,
                  enabled: !locked,
                  onTap: () => onPaymentModeChanged(primaryModes[i].$1),
                ),
              ),
              if (i < primaryModes.length - 1)
                const SizedBox(width: AppSpacing.sm),
            ],
          ],
        ),
        if (paymentMode == PaymentMode.cash) ...[
          const SizedBox(height: AppSpacing.sm + 2),
          TextField(
            key: const ValueKey('billing_cash_tendered_input'),
            controller: cashTenderedController,
            enabled: !locked,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
            ],
            style: AppTextStyles.mono.copyWith(
              color: colors.onSurface,
              fontFeatures: AppTextStyles.tabular,
            ),
            onChanged: (raw) =>
                onCashTenderedChanged(double.tryParse(raw.trim()) ?? 0),
            decoration: const InputDecoration(
              labelText: 'Cash Tendered (₹)',
              prefixText: '₹ ',
              hintText: 'Leave blank for exact',
              isDense: true,
            ),
          ),
          const SizedBox(height: AppSpacing.xs + 2),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _TenderChip(
                  label: 'Exact',
                  enabled: !locked,
                  onTap: () {
                    final val = computation.grandTotal;
                    cashTenderedController.text = val.toStringAsFixed(2);
                    onCashTenderedChanged(val);
                  },
                ),
                for (final preset in const [100, 200, 500, 1000, 2000]) ...[
                  const SizedBox(width: AppSpacing.xs),
                  _TenderChip(
                    label: '₹$preset',
                    enabled: !locked,
                    onTap: () {
                      cashTenderedController.text = '$preset';
                      onCashTenderedChanged(preset.toDouble());
                    },
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xs + 2),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: (computation.cashShortfall > 0
                      ? colors.errorContainer
                      : colors.primaryContainer)
                  .withValues(alpha: 0.65),
              borderRadius: AppRadius.controlBorder,
              border: Border.all(
                color: (computation.cashShortfall > 0
                        ? colors.error
                        : colors.primary)
                    .withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  computation.cashShortfall > 0 ? 'Shortfall' : 'Change Due',
                  style: AppTextStyles.caption.copyWith(
                    color: computation.cashShortfall > 0
                        ? colors.error
                        : colors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  PgFormatters.inr(
                    computation.cashShortfall > 0
                        ? computation.cashShortfall
                        : computation.changeDue,
                    symbol: currencySymbol,
                  ),
                  style: AppTextStyles.monoMedium.copyWith(
                    color: computation.cashShortfall > 0
                        ? colors.error
                        : colors.primary,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
              ],
            ),
          ),
        ] else if (paymentMode == PaymentMode.split) ...[
          const SizedBox(height: AppSpacing.sm + 2),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: splitCashController,
                  enabled: !locked,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(r'^\d*\.?\d{0,2}'),
                    ),
                  ],
                  style: AppTextStyles.monoSmall.copyWith(
                    color: colors.onSurface,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                  onChanged: (raw) => onSplitChanged(
                    cash: double.tryParse(raw.trim()) ?? 0,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Cash',
                    prefixText: '₹',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: TextField(
                  controller: splitUpiController,
                  enabled: !locked,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(r'^\d*\.?\d{0,2}'),
                    ),
                  ],
                  style: AppTextStyles.monoSmall.copyWith(
                    color: colors.onSurface,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                  onChanged: (raw) => onSplitChanged(
                    upi: double.tryParse(raw.trim()) ?? 0,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'UPI',
                    prefixText: '₹',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: TextField(
                  controller: splitCardController,
                  enabled: !locked,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(r'^\d*\.?\d{0,2}'),
                    ),
                  ],
                  style: AppTextStyles.monoSmall.copyWith(
                    color: colors.onSurface,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                  onChanged: (raw) => onSplitChanged(
                    card: double.tryParse(raw.trim()) ?? 0,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Card',
                    prefixText: '₹',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs + 2),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: (computation.isSplitValid
                      ? colors.primaryContainer
                      : colors.secondaryContainer)
                  .withValues(alpha: 0.65),
              borderRadius: AppRadius.controlBorder,
              border: Border.all(
                color: (computation.isSplitValid
                        ? colors.primary
                        : colors.secondary)
                    .withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    computation.isSplitValid
                        ? 'Split Balanced (within ₹0.05)'
                        : (computation.paymentValidationMessage ??
                              'Adjust split amounts'),
                    style: AppTextStyles.caption.copyWith(
                      color: computation.isSplitValid
                          ? colors.primary
                          : colors.secondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  PgFormatters.inr(
                    computation.splitSum,
                    symbol: currencySymbol,
                  ),
                  style: AppTextStyles.monoSmall.copyWith(
                    color: computation.isSplitValid
                        ? colors.primary
                        : colors.secondary,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _PaymentPill extends StatelessWidget {
  const _PaymentPill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final duration = PgMotion.duration(context, PgMotion.fast);

    return PgPressable(
      enabled: enabled,
      pressedScale: 0.96,
      borderRadius: AppRadius.controlBorder,
      onTap: enabled ? onTap : null,
      child: AnimatedContainer(
        duration: duration,
        curve: PgMotion.standardEasing,
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs + 2,
        ),
        decoration: BoxDecoration(
          color: selected
              ? Color.alphaBlend(
                  colors.primary.withValues(alpha: 0.12),
                  colors.surfaceContainerLowest,
                )
              : colors.surfaceContainerLowest,
          borderRadius: AppRadius.controlBorder,
          border: Border.all(
            color: selected ? colors.primary : colors.outlineVariant,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              selected ? LucideIcons.check : icon,
              size: 14,
              color: selected ? colors.primary : colors.onSurfaceVariant,
            ),
            const SizedBox(width: AppSpacing.xs),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? colors.primary : colors.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TenderChip extends StatelessWidget {
  const _TenderChip({
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    return PgPressable(
      enabled: enabled,
      pressedScale: 0.95,
      borderRadius: AppRadius.pillBorder,
      onTap: enabled ? onTap : null,
      child: Container(
        constraints: const BoxConstraints(
          minHeight: AppSpacing.minTouchTarget,
          minWidth: AppSpacing.minTouchTarget,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs + 2,
        ),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.surfaceContainer,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(color: colors.outlineVariant),
        ),
        child: Text(
          label,
          style: AppTextStyles.monoSmall.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: colors.onSurface,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
      ),
    );
  }
}
