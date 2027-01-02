import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import 'stock_adjust_dialog.dart';
import 'stock_item_form_dialog.dart';
import 'stock_ui_kit.dart';

/// macOS-style Apple Inspector pane for a selected [StockItem].
///
/// Renders full item telemetry, direct `+` / `−` / `Wastage` actions, tactile
/// quick-step buttons, storage & supplier details, and item movement history.
class StockInspectorPanel extends ConsumerStatefulWidget {
  const StockInspectorPanel({
    super.key,
    required this.item,
    this.onOpenHistory,
    this.onDeleted,
    this.embeddedInSheet = false,
  });

  final StockItem item;
  final VoidCallback? onOpenHistory;
  final VoidCallback? onDeleted;
  final bool embeddedInSheet;

  @override
  ConsumerState<StockInspectorPanel> createState() =>
      _StockInspectorPanelState();
}

class _StockInspectorPanelState extends ConsumerState<StockInspectorPanel> {
  bool _stepping = false;

  Future<void> _quickStep(StockItem item, double delta) async {
    if (_stepping) return;
    if (item.currentQty + delta < -0.0005) {
      PgToast.warning(
        context,
        'Cannot deduct below 0 (${item.formattedQty} available)',
      );
      return;
    }
    setState(() => _stepping = true);
    try {
      await ref
          .read(appDataProvider.notifier)
          .adjustStockQuantity(
            stockItemId: item.id,
            delta: delta,
            type: delta > 0
                ? StockMovementType.stockIn
                : StockMovementType.stockOut,
            reason: delta > 0
                ? 'Quick Stock In (+${item.unit.formatQty(delta.abs())})'
                : 'Quick Stock Out (−${item.unit.formatQty(delta.abs())})',
          );
      if (mounted) {
        PgToast.success(
          context,
          '${item.name}: ${delta > 0 ? '+' : '−'}${item.unit.formatQty(delta.abs())}',
          dedupeKey: 'stock_quick_${item.id}',
        );
      }
    } catch (e) {
      if (mounted) PgToast.error(context, e.toString());
    } finally {
      if (mounted) setState(() => _stepping = false);
    }
  }

  Future<void> _confirmDelete(StockItem item) async {
    final confirmed = await showPgModalDialog<bool>(
      context: context,
      builder: (ctx) {
        final tokens = ctx.pgTokens;
        return AlertDialog(
          backgroundColor: tokens.surfaceCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: tokens.hairlineBorder),
          ),
          title: const Text('Remove Stock Item?'),
          content: Text(
            'Remove "${item.name}" from active inventory? Historical movement records will be preserved in the ledger.',
            style: AppTextStyles.body.copyWith(color: tokens.textSecondary),
          ),
          actions: [
            PgButton(
              label: 'Cancel',
              variant: PgButtonVariant.outline,
              onPressed: () => Navigator.of(ctx).pop(false),
            ),
            PgButton(
              label: 'Remove Item',
              variant: PgButtonVariant.danger,
              onPressed: () => Navigator.of(ctx).pop(true),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(appDataProvider.notifier).deleteStockItem(item.id);
      if (mounted) {
        PgToast.success(context, 'Removed ${item.name} from inventory');
        widget.onDeleted?.call();
      }
    } catch (e) {
      if (mounted) PgToast.error(context, 'Delete failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final currency = state.config.currencySymbol;
    // Always bind to latest live item from state so quick-steps reflect instantly.
    final item =
        state.stockItems.where((s) => s.id == widget.item.id).firstOrNull ??
        widget.item;
    final statusColor = StockUiKit.statusColor(item.healthStatus, tokens);
    final catColor = StockUiKit.categoryAccent(item.category);
    final itemMovements = state.stockMovements
        .where((m) => m.stockItemId == item.id)
        .take(6)
        .toList(growable: false);

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Item Identity Header
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: catColor.withValues(alpha: tokens.isDark ? 0.22 : 0.12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: catColor.withValues(alpha: 0.28)),
              ),
              alignment: Alignment.center,
              child: Icon(
                StockUiKit.categoryIcon(item.category),
                size: 21,
                color: catColor,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    style: AppTextStyles.h3.copyWith(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: tokens.textPrimary,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(
                            alpha: tokens.isDark ? 0.20 : 0.12,
                          ),
                          borderRadius: AppRadius.pillBorder,
                          border: Border.all(
                            color: statusColor.withValues(alpha: 0.34),
                          ),
                        ),
                        child: Text(
                          item.healthStatus.label,
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: statusColor,
                          ),
                        ),
                      ),
                      Text(
                        item.sku.isNotEmpty
                            ? '${item.sku} · ${item.category}'
                            : item.category,
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 11.5,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Edit Item',
              onPressed: () =>
                  StockItemFormDialog.show(context, existing: item),
              icon: Icon(
                LucideIcons.pencil,
                size: 16,
                color: tokens.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Live Stock Level Card
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: tokens.surfaceLow,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.hairlineBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ON HAND',
                          style: AppTextStyles.label.copyWith(
                            fontSize: 10,
                            letterSpacing: 0.7,
                            color: tokens.textMuted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.formattedQty,
                          key: const Key('stock_inspector_qty_text'),
                          style: AppTextStyles.display.copyWith(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            color: statusColor,
                            fontFeatures: AppTextStyles.tabular,
                            letterSpacing: -0.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        'PAR TARGET',
                        style: AppTextStyles.label.copyWith(
                          fontSize: 10,
                          letterSpacing: 0.7,
                          color: tokens.textMuted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.formattedPar,
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontWeight: FontWeight.w700,
                          color: tokens.textPrimary,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              StockLevelBar(
                ratio: item.fillRatio,
                color: statusColor,
                height: 8,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _MiniStat(
                      label: 'Low Alert',
                      value: item.formattedMin,
                    ),
                  ),
                  Expanded(
                    child: _MiniStat(
                      label: 'Unit Cost',
                      value: PgFormatters.inr(
                        item.unitCost,
                        symbol: currency,
                        trimZeroDecimals: true,
                      ),
                    ),
                  ),
                  Expanded(
                    child: _MiniStat(
                      label: 'Valuation',
                      value: PgFormatters.inr(
                        item.totalValue,
                        symbol: currency,
                        trimZeroDecimals: true,
                      ),
                      alignEnd: true,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Primary Add (+) / Minus (−) Action Buttons
        Row(
          children: [
            Expanded(
              child: PgButton(
                key: const Key('stock_inspector_add_btn'),
                label: 'Stock In (+)',
                icon: LucideIcons.plus,
                onPressed: () => StockAdjustDialog.show(
                  context,
                  item: item,
                  initialAddition: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: PgButton(
                key: const Key('stock_inspector_minus_btn'),
                label: 'Stock Out (−)',
                icon: LucideIcons.minus,
                variant: PgButtonVariant.outline,
                onPressed: item.currentQty <= 0.0001
                    ? null
                    : () => StockAdjustDialog.show(
                        context,
                        item: item,
                        initialAddition: false,
                      ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Tactile Instant Stepper Strip
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: tokens.surfaceLow,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: tokens.hairlineBorder),
          ),
          child: Row(
            children: [
              Text(
                'Quick Adjust',
                style: AppTextStyles.caption.copyWith(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.textSecondary,
                ),
              ),
              const Spacer(),
              StockQuickStepButton(
                icon: LucideIcons.chevronsLeft,
                color: tokens.danger,
                tooltip: '−5 ${item.unit.shortLabel}',
                disabled: _stepping || item.currentQty < 5,
                onTap: () => _quickStep(item, -5),
              ),
              const SizedBox(width: 6),
              StockQuickStepButton(
                icon: LucideIcons.minus,
                color: const Color(0xFFD97706),
                tooltip: '−1 ${item.unit.shortLabel}',
                disabled: _stepping || item.currentQty < 1,
                onTap: () => _quickStep(item, -1),
              ),
              const SizedBox(width: 8),
              StockQuickStepButton(
                icon: LucideIcons.plus,
                color: tokens.success,
                tooltip: '+1 ${item.unit.shortLabel}',
                disabled: _stepping,
                onTap: () => _quickStep(item, 1),
              ),
              const SizedBox(width: 6),
              StockQuickStepButton(
                icon: LucideIcons.chevronsRight,
                color: tokens.primary,
                tooltip: '+5 ${item.unit.shortLabel}',
                disabled: _stepping,
                onTap: () => _quickStep(item, 5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        PgButton(
          label: 'Log Wastage / Spoilage',
          icon: LucideIcons.trash2,
          variant: PgButtonVariant.ghost,
          compact: true,
          onPressed: item.currentQty <= 0.0001
              ? null
              : () => StockAdjustDialog.show(
                  context,
                  item: item,
                  initialAddition: false,
                  initialWaste: true,
                ),
        ),
        const SizedBox(height: 14),
        Divider(height: 1, color: tokens.hairlineBorder),
        const SizedBox(height: 12),

        // Storage & Supplier Details
        _DetailRow(
          icon: LucideIcons.mapPin,
          label: 'Storage',
          value: item.storageLocation.isEmpty
              ? 'Dry Store Rack'
              : item.storageLocation,
        ),
        const SizedBox(height: 7),
        _DetailRow(
          icon: LucideIcons.truck,
          label: 'Supplier',
          value: item.supplierName.isEmpty ? 'Not assigned' : item.supplierName,
        ),
        if (item.supplierPhone.isNotEmpty) ...[
          const SizedBox(height: 7),
          _DetailRow(
            icon: LucideIcons.phone,
            label: 'Phone',
            value: item.supplierPhone,
          ),
        ],
        if (item.lastRestockedAt != null) ...[
          const SizedBox(height: 7),
          _DetailRow(
            icon: LucideIcons.clock,
            label: 'Restocked',
            value: StockUiKit.formatShortAgo(item.lastRestockedAt!),
          ),
        ],
        if (item.suggestedRestockQty > 0) ...[
          const SizedBox(height: 7),
          _DetailRow(
            icon: LucideIcons.sparkles,
            label: 'To Reach Par',
            value:
                '+${item.unit.formatQty(item.suggestedRestockQty)} (${PgFormatters.inr(item.estimatedRestockCost, symbol: currency, trimZeroDecimals: true)})',
            valueColor: tokens.primary,
          ),
        ],
        if (item.notes.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: tokens.surfaceLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tokens.hairlineBorder),
            ),
            child: Text(
              item.notes,
              style: AppTextStyles.caption.copyWith(
                color: tokens.textSecondary,
                height: 1.4,
              ),
            ),
          ),
        ],
        const SizedBox(height: 14),
        Divider(height: 1, color: tokens.hairlineBorder),
        const SizedBox(height: 12),

        // Item Movement History
        Row(
          children: [
            Text(
              'RECENT MOVEMENTS',
              style: AppTextStyles.label.copyWith(
                fontSize: 10.5,
                letterSpacing: 0.7,
                color: tokens.textMuted,
              ),
            ),
            const Spacer(),
            if (widget.onOpenHistory != null)
              GestureDetector(
                onTap: widget.onOpenHistory,
                child: Text(
                  'Full Ledger ›',
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.primary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (itemMovements.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              'No stock movements logged for this SKU yet.',
              style: AppTextStyles.caption.copyWith(color: tokens.textMuted),
            ),
          )
        else
          for (var i = 0; i < itemMovements.length; i++) ...[
            if (i > 0) Divider(height: 12, color: tokens.hairlineBorder),
            _InspectorMovementRow(movement: itemMovements[i]),
          ],
        const SizedBox(height: 14),
        Divider(height: 1, color: tokens.hairlineBorder),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: PgButton(
                label: 'Edit Details',
                icon: LucideIcons.pencil,
                variant: PgButtonVariant.outline,
                compact: true,
                onPressed: () =>
                    StockItemFormDialog.show(context, existing: item),
              ),
            ),
            const SizedBox(width: 8),
            PgButton(
              label: 'Remove',
              icon: LucideIcons.trash2,
              variant: PgButtonVariant.ghost,
              compact: true,
              onPressed: () => _confirmDelete(item),
            ),
          ],
        ),
      ],
    );

    if (widget.embeddedInSheet) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: content,
      );
    }

    return Container(
      key: const Key('stock_inspector_panel'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: content,
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.value,
    this.alignEnd = false,
  });

  final String label;
  final String value;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Column(
      crossAxisAlignment: alignEnd
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTextStyles.caption.copyWith(
            fontSize: 10.5,
            color: tokens.textMuted,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.caption.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: tokens.textPrimary,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Row(
      children: [
        Icon(icon, size: 14, color: tokens.textMuted),
        const SizedBox(width: 8),
        Text(
          label,
          style: AppTextStyles.caption.copyWith(
            fontSize: 12,
            color: tokens.textSecondary,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.caption.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: valueColor ?? tokens.textPrimary,
              fontFeatures: AppTextStyles.tabular,
            ),
          ),
        ),
      ],
    );
  }
}

class _InspectorMovementRow extends StatelessWidget {
  const _InspectorMovementRow({required this.movement});

  final StockMovement movement;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final col = StockUiKit.movementColor(
      movement.type,
      movement.quantityDelta,
      tokens,
    );
    return Row(
      children: [
        Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: col.withValues(alpha: tokens.isDark ? 0.20 : 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: Icon(
            StockUiKit.movementIcon(movement.type, movement.quantityDelta),
            size: 13,
            color: col,
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                movement.reason.isNotEmpty
                    ? movement.reason
                    : movement.type.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: tokens.textPrimary,
                ),
              ),
              Text(
                '${movement.performedByName} · ${StockUiKit.formatShortAgo(movement.createdAt)}',
                style: AppTextStyles.caption.copyWith(
                  fontSize: 10.5,
                  color: tokens.textMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          movement.formattedDelta,
          style: AppTextStyles.caption.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: col,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
      ],
    );
  }
}
