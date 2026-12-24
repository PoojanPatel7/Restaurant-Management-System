import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import 'menu_catalog_models.dart';

/// Right live details & quick-edit inspector (`330px` on wide desktop,
/// spring modal bottom sheet on tablet/mobile).
///
/// Binds 100% to real [MenuItem], [MenuCategory], and 7-day [MenuWeeklyStats]
/// computed from non-voided bills.
class MenuItemInspector extends StatefulWidget {
  const MenuItemInspector({
    super.key,
    required this.item,
    required this.category,
    required this.weeklyStats,
    required this.currencySymbol,
    required this.canEditMenu,
    required this.isModalSheet,
    required this.onToggleStock,
    required this.onToggleBestSeller,
    required this.onSaveInlineEdits,
    required this.onDuplicate,
    required this.onDelete,
    required this.onEditFullDetails,
    this.onCloseSheet,
  });

  final MenuItem? item;
  final MenuCategory? category;
  final MenuWeeklyStats weeklyStats;
  final String currencySymbol;
  final bool canEditMenu;
  final bool isModalSheet;
  final FutureOr<void> Function(bool nextValue) onToggleStock;
  final FutureOr<void> Function(bool nextValue) onToggleBestSeller;
  final Future<void> Function(MenuItem updatedItem) onSaveInlineEdits;
  final FutureOr<void> Function() onDuplicate;
  final FutureOr<void> Function() onDelete;
  final FutureOr<void> Function() onEditFullDetails;
  final VoidCallback? onCloseSheet;

  @override
  State<MenuItemInspector> createState() => _MenuItemInspectorState();
}

class _MenuItemInspectorState extends State<MenuItemInspector> {
  final TextEditingController _priceCtrl = TextEditingController();
  final TextEditingController _gstCtrl = TextEditingController();

  String? _syncedItemId;
  bool _editingPricing = false;
  late double _draftPrice;
  late double _draftGst;
  late int _draftPrepMinutes;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    _syncFromWidget(force: true);
  }

  @override
  void didUpdateWidget(covariant MenuItemInspector oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextId = widget.item?.id;
    final itemChanged = nextId != _syncedItemId;
    final modelUpdated =
        widget.item != null &&
        oldWidget.item != null &&
        widget.item!.id == oldWidget.item!.id &&
        (widget.item!.price != oldWidget.item!.price ||
            widget.item!.gstPercent != oldWidget.item!.gstPercent ||
            widget.item!.prepTimeMinutes != oldWidget.item!.prepTimeMinutes);
    if (itemChanged || (modelUpdated && !_hasDirtyEdits)) {
      _syncFromWidget(force: true);
    }
  }

  @override
  void dispose() {
    _priceCtrl.dispose();
    _gstCtrl.dispose();
    super.dispose();
  }

  void _syncFromWidget({bool force = false}) {
    final item = widget.item;
    if (item == null) {
      _syncedItemId = null;
      _editingPricing = false;
      _draftPrice = 0;
      _draftGst = 5;
      _draftPrepMinutes = 12;
      _validationError = null;
      return;
    }
    if (!force && _syncedItemId == item.id) return;
    _syncedItemId = item.id;
    _editingPricing = false;
    _draftPrice = item.price;
    _draftGst = item.gstPercent;
    _draftPrepMinutes = item.prepTimeMinutes;
    _priceCtrl.text = _formatEditableNum(item.price);
    _gstCtrl.text = _formatEditableNum(item.gstPercent);
    _validationError = null;
  }

  String _formatEditableNum(double value) {
    if ((value - value.truncateToDouble()).abs() < 0.005) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(2);
  }

  bool get _hasDirtyEdits {
    final item = widget.item;
    if (item == null) return false;
    return (_draftPrice - item.price).abs() > 0.005 ||
        (_draftGst - item.gstPercent).abs() > 0.005 ||
        _draftPrepMinutes != item.prepTimeMinutes;
  }

  Future<void> _saveInline() async {
    final item = widget.item;
    if (item == null || !widget.canEditMenu) return;

    final parsedPrice = double.tryParse(_priceCtrl.text.trim());
    final parsedGst = double.tryParse(_gstCtrl.text.trim());
    if (parsedPrice == null || !parsedPrice.isFinite || parsedPrice < 0) {
      setState(() => _validationError = 'Enter a valid non-negative price.');
      return;
    }
    if (parsedGst == null ||
        !parsedGst.isFinite ||
        parsedGst < 0 ||
        parsedGst > 100) {
      setState(() => _validationError = 'GST % must be between 0 and 100.');
      return;
    }

    setState(() => _validationError = null);
    final updated = item.copyWith(
      price: PgFormatters.roundMoney(parsedPrice),
      gstPercent: PgFormatters.roundMoney(parsedGst),
      prepTimeMinutes: _draftPrepMinutes.clamp(1, 180),
    );
    await widget.onSaveInlineEdits(updated);
    if (mounted) {
      setState(() => _editingPricing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final item = widget.item;

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: widget.isModalSheet
            ? const BorderRadius.vertical(top: Radius.circular(20))
            : BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: item == null
          ? _buildEmptyState(context)
          : _buildInspectorBody(context, item),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.primary.withValues(alpha: 0.32)),
            ),
            alignment: Alignment.center,
            child: Icon(
              LucideIcons.utensilsCrossed,
              size: 22,
              color: colors.primary,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Select a Dish',
            style: AppTextStyles.h2.copyWith(color: colors.onSurface),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Tap any menu card to inspect GST breakdown, modifiers, 7-day sales, and live QR/POS availability.',
            style: AppTextStyles.caption.copyWith(
              color: colors.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildInspectorBody(BuildContext context, MenuItem item) {
    final colors = Theme.of(context).colorScheme;
    final tokens = Theme.of(context).extension<PgDesignTokens>()!;
    final categoryName = widget.category?.name ?? 'Uncategorized';
    final categoryActive = widget.category?.isActive ?? true;
    final breakdown = computeMenuItemBreakdown(
      item,
      overrideBasePrice: _draftPrice,
      overrideGstPercent: _draftGst,
    );
    final gstText = breakdown.gstPercent % 1 == 0
        ? breakdown.gstPercent.toInt().toString()
        : breakdown.gstPercent.toStringAsFixed(1);
    final isInStock = item.isAvailable;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Scrollable body
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Header Block
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'ITEM DETAILS',
                        style: AppTextStyles.label.copyWith(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.9,
                          color: colors.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    PgVegIndicator(dietaryType: item.dietaryType, size: 15),
                    if (widget.isModalSheet && widget.onCloseSheet != null) ...[
                      const SizedBox(width: AppSpacing.sm),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: widget.onCloseSheet,
                        icon: const Icon(LucideIcons.x, size: 18),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  item.name,
                  style: AppTextStyles.h2.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Code: ${item.sku.isNotEmpty ? item.sku : '—'} • $categoryName',
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: Alignment.centerLeft,
                  child: PgBadge(
                    label: isInStock
                        ? 'Active • Synced to KDS & QR'
                        : 'Out of Stock',
                    tone: isInStock ? PgBadgeTone.success : PgBadgeTone.danger,
                    showDot: true,
                    pulseDot: isInStock,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                // Real 7-day sales performance strip
                if (widget.weeklyStats.hasOrders)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.secondary.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: colors.secondary.withValues(alpha: 0.40),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          LucideIcons.star,
                          size: 14,
                          color: colors.secondary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${widget.weeklyStats.orderCount} Orders This Week • ${PgFormatters.inr(widget.weeklyStats.revenue, symbol: widget.currencySymbol, trimZeroDecimals: true)} Revenue',
                            style: AppTextStyles.caption.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.secondary,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          LucideIcons.barChart2,
                          size: 14,
                          color: tokens.textMuted,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'No orders in last 7 days',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),

                // 2. Price & Tax Breakdown Card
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
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'PRICE & TAX BREAKDOWN',
                              style: AppTextStyles.label.copyWith(
                                fontSize: 10.5,
                                color: colors.onSurfaceVariant,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (widget.canEditMenu) ...[
                            const SizedBox(width: AppSpacing.sm),
                            InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () {
                                setState(() {
                                  _editingPricing = !_editingPricing;
                                  _validationError = null;
                                });
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 3,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _editingPricing
                                          ? LucideIcons.x
                                          : LucideIcons.pencil,
                                      size: 12,
                                      color: colors.primary,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      _editingPricing ? 'Done' : 'Quick Edit',
                                      style: AppTextStyles.caption.copyWith(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: colors.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (_editingPricing) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextField(
                                controller: _priceCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                style: AppTextStyles.monoSmall.copyWith(
                                  fontFeatures: AppTextStyles.tabular,
                                ),
                                decoration: InputDecoration(
                                  labelText: 'Base (${widget.currencySymbol})',
                                  isDense: true,
                                ),
                                onChanged: (val) {
                                  final p = double.tryParse(val.trim());
                                  setState(() {
                                    _validationError = null;
                                    if (p != null && p.isFinite && p >= 0) {
                                      _draftPrice = p;
                                    }
                                  });
                                },
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: _gstCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                style: AppTextStyles.monoSmall.copyWith(
                                  fontFeatures: AppTextStyles.tabular,
                                ),
                                decoration: const InputDecoration(
                                  labelText: 'GST %',
                                  isDense: true,
                                ),
                                onChanged: (val) {
                                  final g = double.tryParse(val.trim());
                                  setState(() {
                                    _validationError = null;
                                    if (g != null &&
                                        g.isFinite &&
                                        g >= 0 &&
                                        g <= 100) {
                                      _draftGst = g;
                                    }
                                  });
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: AppSpacing.sm),
                      _BreakdownRow(
                        label: 'Base Price',
                        value: PgFormatters.inr(
                          breakdown.basePrice,
                          symbol: widget.currencySymbol,
                        ),
                        valueColor: colors.onSurface,
                      ),
                      const SizedBox(height: 6),
                      _BreakdownRow(
                        label: 'GST ($gstText%)',
                        value: PgFormatters.inr(
                          breakdown.gstAmount,
                          symbol: widget.currencySymbol,
                        ),
                        valueColor: colors.onSurfaceVariant,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Divider(height: 1, color: colors.outlineVariant),
                      const SizedBox(height: AppSpacing.sm),
                      _BreakdownRow(
                        label: 'Total Final Price',
                        value: PgFormatters.inr(
                          breakdown.finalPrice,
                          symbol: widget.currencySymbol,
                        ),
                        valueColor: colors.primary,
                        isBold: true,
                      ),
                      if (_validationError != null) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          _validationError!,
                          style: AppTextStyles.caption.copyWith(
                            color: colors.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // 3. Variants & Add-ons Section (when present)
                if (item.variants.isNotEmpty || item.addOns.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'VARIANTS & ADD-ONS',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 10.5,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final v in item.variants)
                        _ModifierChip(
                          label: v.name,
                          priceText: PgFormatters.inr(
                            v.price,
                            symbol: widget.currencySymbol,
                            trimZeroDecimals: true,
                          ),
                          isVariant: true,
                        ),
                      for (final a in item.addOns)
                        _ModifierChip(
                          label: a.name,
                          priceText:
                              '+${PgFormatters.inr(a.price, symbol: widget.currencySymbol, trimZeroDecimals: true)}',
                          isVariant: false,
                        ),
                    ],
                  ),
                ],

                const SizedBox(height: AppSpacing.md),

                // 4. Live Kitchen & QR Controls
                Text(
                  'KITCHEN & QR CONTROLS',
                  style: AppTextStyles.label.copyWith(
                    fontSize: 10.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.outlineVariant),
                  ),
                  child: Column(
                    children: [
                      // Prep Time row
                      Row(
                        children: [
                          Icon(
                            LucideIcons.clock,
                            size: 15,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              'Prep Time',
                              style: AppTextStyles.caption.copyWith(
                                color: colors.onSurface,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (widget.canEditMenu) ...[
                            _StepperIconBtn(
                              icon: LucideIcons.minus,
                              tooltip: 'Decrease prep time',
                              onTap: _draftPrepMinutes > 1
                                  ? () => setState(() => _draftPrepMinutes--)
                                  : null,
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Text(
                                '${_draftPrepMinutes}m',
                                style: AppTextStyles.monoSmall.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: colors.onSurface,
                                  fontFeatures: AppTextStyles.tabular,
                                ),
                              ),
                            ),
                            _StepperIconBtn(
                              icon: LucideIcons.plus,
                              tooltip: 'Increase prep time',
                              onTap: _draftPrepMinutes < 180
                                  ? () => setState(() => _draftPrepMinutes++)
                                  : null,
                            ),
                          ] else
                            Text(
                              '$_draftPrepMinutes min',
                              style: AppTextStyles.monoSmall.copyWith(
                                color: colors.onSurfaceVariant,
                                fontFeatures: AppTextStyles.tabular,
                              ),
                            ),
                        ],
                      ),
                      Divider(height: AppSpacing.md, color: colors.outlineVariant),
                      // QR & POS Availability switch
                      Row(
                        children: [
                          Icon(
                            LucideIcons.qrCode,
                            size: 15,
                            color: isInStock ? colors.primary : colors.error,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isInStock
                                      ? 'Available on POS & QR'
                                      : 'Hidden / Out of Stock',
                                  style: AppTextStyles.caption.copyWith(
                                    color: colors.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  categoryActive
                                      ? '$categoryName is active on QR'
                                      : '$categoryName category is hidden',
                                  style: AppTextStyles.label.copyWith(
                                    fontSize: 10,
                                    letterSpacing: 0.1,
                                    color: categoryActive
                                        ? colors.onSurfaceVariant
                                        : colors.secondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          PgAsyncSwitch(
                            value: isInStock,
                            onChanged: widget.canEditMenu
                                ? widget.onToggleStock
                                : null,
                          ),
                        ],
                      ),
                      Divider(height: AppSpacing.md, color: colors.outlineVariant),
                      // Best Seller switch
                      Row(
                        children: [
                          Icon(
                            LucideIcons.sparkles,
                            size: 15,
                            color: item.isBestSeller
                                ? colors.secondary
                                : colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              'Best Seller Highlight',
                              style: AppTextStyles.caption.copyWith(
                                color: colors.onSurface,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          PgAsyncSwitch(
                            value: item.isBestSeller,
                            activeColor: colors.secondary,
                            onChanged: widget.canEditMenu
                                ? widget.onToggleBestSeller
                                : null,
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

        // 5. Pinned Footer Actions
        if (widget.canEditMenu) ...[
          Divider(height: 1, color: colors.outlineVariant),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: PgButton(
                        label: 'Duplicate',
                        icon: LucideIcons.copy,
                        variant: PgButtonVariant.outline,
                        compact: true,
                        onPressed: widget.onDuplicate,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: PgButton(
                        label: 'Delete Item',
                        icon: LucideIcons.trash2,
                        variant: PgButtonVariant.danger,
                        compact: true,
                        showSuccessFeedback: false,
                        onPressed: widget.onDelete,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                PgButton(
                  label: _hasDirtyEdits ? 'Save Changes' : 'Edit Full Details',
                  icon: _hasDirtyEdits
                      ? LucideIcons.check
                      : LucideIcons.slidersHorizontal,
                  expand: true,
                  showSuccessFeedback: _hasDirtyEdits,
                  onPressed: _hasDirtyEdits
                      ? _saveInline
                      : widget.onEditFullDetails,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _BreakdownRow extends StatelessWidget {
  const _BreakdownRow({
    required this.label,
    required this.value,
    required this.valueColor,
    this.isBold = false,
  });

  final String label;
  final String value;
  final Color valueColor;
  final bool isBold;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: AppTextStyles.caption.copyWith(
              fontSize: isBold ? 13 : 12,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
              color: isBold ? colors.onSurface : colors.onSurfaceVariant,
            ),
          ),
        ),
        Text(
          value,
          style: (isBold ? AppTextStyles.mono : AppTextStyles.monoSmall)
              .copyWith(
                fontWeight: isBold ? FontWeight.w700 : FontWeight.w600,
                color: valueColor,
                fontFeatures: AppTextStyles.tabular,
              ),
        ),
      ],
    );
  }
}

class _ModifierChip extends StatelessWidget {
  const _ModifierChip({
    required this.label,
    required this.priceText,
    required this.isVariant,
  });

  final String label;
  final String priceText;
  final bool isVariant;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: AppTextStyles.caption.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: colors.onSurface,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            priceText,
            style: AppTextStyles.monoSmall.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: isVariant ? colors.primary : colors.secondary,
              fontFeatures: AppTextStyles.tabular,
            ),
          ),
        ],
      ),
    );
  }
}

class _StepperIconBtn extends StatelessWidget {
  const _StepperIconBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: colors.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: colors.outlineVariant),
          ),
          alignment: Alignment.center,
          child: Icon(
            icon,
            size: 13,
            color: onTap == null
                ? colors.onSurfaceVariant.withValues(alpha: 0.4)
                : colors.onSurface,
          ),
        ),
      ),
    );
  }
}
