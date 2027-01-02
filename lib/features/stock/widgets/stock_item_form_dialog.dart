import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';

import '../../../core/models/models.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import 'stock_ui_kit.dart';

/// Apple-style modal dialog to Create or Edit a [StockItem] in inventory.
class StockItemFormDialog extends ConsumerStatefulWidget {
  const StockItemFormDialog({super.key, this.existing});

  final StockItem? existing;

  static Future<StockItem?> show(
    BuildContext context, {
    StockItem? existing,
  }) {
    return showPgModalDialog<StockItem>(
      context: context,
      barrierDismissible: false,
      builder: (_) => StockItemFormDialog(existing: existing),
    );
  }

  @override
  ConsumerState<StockItemFormDialog> createState() =>
      _StockItemFormDialogState();
}

class _StockItemFormDialogState extends ConsumerState<StockItemFormDialog> {
  static const Uuid _uuid = Uuid();
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameCtrl;
  late final TextEditingController _skuCtrl;
  late final TextEditingController _categoryCtrl;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _minCtrl;
  late final TextEditingController _parCtrl;
  late final TextEditingController _costCtrl;
  late final TextEditingController _supplierCtrl;
  late final TextEditingController _supplierPhoneCtrl;
  late final TextEditingController _locationCtrl;
  late final TextEditingController _notesCtrl;

  late StockUnit _unit;
  late Set<String> _linkedMenuIds;
  bool _saving = false;
  String? _error;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final currentCount = ref.read(stockItemsProvider).length;
    final initCategory = e?.category ?? StockPresets.categories.first;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _skuCtrl = TextEditingController(
      text: e?.sku ?? StockUiKit.suggestSku(initCategory, currentCount),
    );
    _categoryCtrl = TextEditingController(text: initCategory);
    _qtyCtrl = TextEditingController(
      text: _formatInputNum(e?.currentQty ?? 10),
    );
    _minCtrl = TextEditingController(
      text: _formatInputNum(e?.minThreshold ?? 5),
    );
    _parCtrl = TextEditingController(
      text: _formatInputNum(e?.parLevel ?? 20),
    );
    _costCtrl = TextEditingController(
      text: _formatInputNum(e?.unitCost ?? 0),
    );
    _supplierCtrl = TextEditingController(text: e?.supplierName ?? '');
    _supplierPhoneCtrl = TextEditingController(text: e?.supplierPhone ?? '');
    _locationCtrl = TextEditingController(
      text: e?.storageLocation ?? StockPresets.storageLocations.first,
    );
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
    _unit = e?.unit ?? StockUnit.kg;
    _linkedMenuIds = {...(e?.linkedMenuItemIds ?? const <String>[])};
  }

  String _formatInputNum(double v) {
    if ((v - v.roundToDouble()).abs() < 0.001) return v.round().toString();
    return v.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _skuCtrl.dispose();
    _categoryCtrl.dispose();
    _qtyCtrl.dispose();
    _minCtrl.dispose();
    _parCtrl.dispose();
    _costCtrl.dispose();
    _supplierCtrl.dispose();
    _supplierPhoneCtrl.dispose();
    _locationCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  double _parseNum(String raw, {double fallback = 0}) =>
      double.tryParse(raw.trim()) ?? fallback;

  Future<void> _submit() async {
    if (_saving) return;
    setState(() => _error = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final qty = _parseNum(_qtyCtrl.text, fallback: -1);
    final minT = _parseNum(_minCtrl.text, fallback: -1);
    final par = _parseNum(_parCtrl.text, fallback: -1);
    final cost = _parseNum(_costCtrl.text, fallback: -1);
    if (qty < 0 || minT < 0 || par < 0 || cost < 0) {
      setState(() => _error = 'Quantities and unit cost must be 0 or higher.');
      return;
    }

    setState(() => _saving = true);
    try {
      final now = DateTime.now().toUtc();
      final existing = widget.existing;
      final item = StockItem(
        id: existing?.id ?? _uuid.v4(),
        name: _nameCtrl.text.trim(),
        sku: _skuCtrl.text.trim(),
        category: _categoryCtrl.text.trim().isEmpty
            ? 'General'
            : _categoryCtrl.text.trim(),
        unit: _unit,
        currentQty: qty,
        minThreshold: minT,
        parLevel: par,
        unitCost: cost,
        supplierName: _supplierCtrl.text.trim(),
        supplierPhone: _supplierPhoneCtrl.text.trim(),
        storageLocation: _locationCtrl.text.trim().isEmpty
            ? 'Dry Store Rack'
            : _locationCtrl.text.trim(),
        linkedMenuItemIds: _linkedMenuIds.toList(growable: false),
        notes: _notesCtrl.text.trim(),
        isActive: existing?.isActive ?? true,
        lastRestockedAt: existing?.lastRestockedAt,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
      );
      final saved = await ref
          .read(appDataProvider.notifier)
          .upsertStockItem(item);
      if (mounted) Navigator.of(context).pop(saved);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final currency = state.config.currencySymbol;
    final screenW = MediaQuery.sizeOf(context).width;
    final isCompact = screenW < 640;
    final dialogW = screenW < 720 ? screenW - 24 : 680.0;

    final previewQty = _parseNum(_qtyCtrl.text);
    final previewCost = _parseNum(_costCtrl.text);
    final previewVal = previewQty * previewCost;
    final accent = StockUiKit.categoryAccent(_categoryCtrl.text);

    final numFormatter = FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'));

    return PopScope(
      canPop: !_saving,
      child: Dialog(
        key: const Key('stock_item_form_dialog'),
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
                  padding: const EdgeInsets.fromLTRB(22, 18, 14, 16),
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
                          _isEdit ? LucideIcons.packageCheck : LucideIcons.packagePlus,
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
                              _isEdit ? 'Edit Stock Item' : 'Add New Stock Item',
                              style: AppTextStyles.h2.copyWith(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: tokens.textPrimary,
                              ),
                            ),
                            Text(
                              _isEdit
                                  ? 'Update thresholds, valuation, supplier & storage info'
                                  : 'Register ingredient, beverage, or packaging SKU in inventory',
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: _saving ? null : () => Navigator.of(context).pop(),
                        icon: Icon(LucideIcons.x, size: 18, color: tokens.textSecondary),
                      ),
                    ],
                  ),
                ),

                // Form Body
                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(isCompact ? 16 : 22),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_error != null) ...[
                            Container(
                              padding: const EdgeInsets.all(12),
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
                            const SizedBox(height: 14),
                          ],

                          // Name + SKU
                          if (isCompact) ...[
                            TextFormField(
                              key: const Key('stock_form_name_field'),
                              controller: _nameCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Item Name *',
                                hintText: 'e.g. Fresh Malai Paneer',
                                prefixIcon: Icon(LucideIcons.package, size: 16),
                              ),
                              validator: (v) =>
                                  PgValidators.required(v, label: 'Item name'),
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              key: const Key('stock_form_sku_field'),
                              controller: _skuCtrl,
                              decoration: const InputDecoration(
                                labelText: 'SKU / Code',
                                hintText: 'STK-DRY-001',
                                prefixIcon: Icon(LucideIcons.barcode, size: 16),
                              ),
                            ),
                          ] else
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 65,
                                  child: TextFormField(
                                    key: const Key('stock_form_name_field'),
                                    controller: _nameCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Item Name *',
                                      hintText: 'e.g. Fresh Malai Paneer',
                                      prefixIcon: Icon(LucideIcons.package, size: 16),
                                    ),
                                    validator: (v) => PgValidators.required(
                                      v,
                                      label: 'Item name',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  flex: 35,
                                  child: TextFormField(
                                    key: const Key('stock_form_sku_field'),
                                    controller: _skuCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'SKU / Code',
                                      hintText: 'STK-DRY-001',
                                      prefixIcon: Icon(LucideIcons.barcode, size: 16),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          const SizedBox(height: 16),

                          // Category Preset Chips + Input
                          Text(
                            'CATEGORY',
                            style: AppTextStyles.label.copyWith(
                              fontSize: 11,
                              letterSpacing: 0.7,
                              color: tokens.textMuted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final cat in StockPresets.categories)
                                ChoiceChip(
                                  label: Text(cat),
                                  selected: _categoryCtrl.text.trim() == cat,
                                  onSelected: (_) {
                                    setState(() {
                                      _categoryCtrl.text = cat;
                                      if (!_isEdit) {
                                        _skuCtrl.text = StockUiKit.suggestSku(
                                          cat,
                                          state.stockItems.length,
                                        );
                                      }
                                    });
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: _categoryCtrl,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Category Name',
                              hintText: 'Pick above or type custom category',
                              prefixIcon: Icon(LucideIcons.tag, size: 16),
                            ),
                          ),
                          const SizedBox(height: 16),

                          // Unit Pills
                          Text(
                            'MEASUREMENT UNIT',
                            style: AppTextStyles.label.copyWith(
                              fontSize: 11,
                              letterSpacing: 0.7,
                              color: tokens.textMuted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final u in StockUnit.values)
                                ChoiceChip(
                                  label: Text('${u.shortLabel} (${u.label})'),
                                  selected: _unit == u,
                                  onSelected: (_) => setState(() => _unit = u),
                                ),
                            ],
                          ),
                          const SizedBox(height: 16),

                          // Quantities & Valuation Grid
                          Text(
                            'STOCK QUANTITIES & COST',
                            style: AppTextStyles.label.copyWith(
                              fontSize: 11,
                              letterSpacing: 0.7,
                              color: tokens.textMuted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          LayoutBuilder(
                            builder: (ctx, c) {
                              final cols = c.maxWidth >= 520 ? 4 : 2;
                              final fieldW = (c.maxWidth - (10 * (cols - 1))) / cols;
                              return Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                children: [
                                  SizedBox(
                                    width: fieldW,
                                    child: TextFormField(
                                      key: const Key('stock_form_qty_field'),
                                      controller: _qtyCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                      inputFormatters: [numFormatter],
                                      onChanged: (_) => setState(() {}),
                                      decoration: InputDecoration(
                                        labelText: _isEdit ? 'On Hand' : 'Opening Qty',
                                        suffixText: _unit.shortLabel,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: fieldW,
                                    child: TextFormField(
                                      key: const Key('stock_form_min_field'),
                                      controller: _minCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                      inputFormatters: [numFormatter],
                                      decoration: InputDecoration(
                                        labelText: 'Low Alert',
                                        suffixText: _unit.shortLabel,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: fieldW,
                                    child: TextFormField(
                                      key: const Key('stock_form_par_field'),
                                      controller: _parCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                      inputFormatters: [numFormatter],
                                      decoration: InputDecoration(
                                        labelText: 'Par / Target',
                                        suffixText: _unit.shortLabel,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: fieldW,
                                    child: TextFormField(
                                      key: const Key('stock_form_cost_field'),
                                      controller: _costCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                      inputFormatters: [numFormatter],
                                      onChanged: (_) => setState(() {}),
                                      decoration: InputDecoration(
                                        labelText: 'Cost / ${_unit.shortLabel}',
                                        prefixText: '$currency ',
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 12),

                          // Live Valuation Preview Strip
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.surfaceLow,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: tokens.hairlineBorder),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  LucideIcons.indianRupee,
                                  size: 16,
                                  color: tokens.primary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Current Stock Valuation (${_unit.formatQty(previewQty)})',
                                    style: AppTextStyles.caption.copyWith(
                                      color: tokens.textSecondary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(
                                  PgFormatters.inr(
                                    previewVal,
                                    symbol: currency,
                                  ),
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    color: tokens.textPrimary,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: AppTextStyles.tabular,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),

                          // Storage & Supplier
                          Text(
                            'STORAGE & SUPPLIER',
                            style: AppTextStyles.label.copyWith(
                              fontSize: 11,
                              letterSpacing: 0.7,
                              color: tokens.textMuted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final loc in StockPresets.storageLocations)
                                ChoiceChip(
                                  label: Text(loc),
                                  selected: _locationCtrl.text.trim() == loc,
                                  onSelected: (_) =>
                                      setState(() => _locationCtrl.text = loc),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (isCompact) ...[
                            TextFormField(
                              controller: _supplierCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Supplier / Vendor Name',
                                hintText: 'e.g. Amul Dairy Distributors',
                                prefixIcon: Icon(LucideIcons.truck, size: 16),
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextFormField(
                              controller: _supplierPhoneCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Supplier Phone',
                                hintText: '+91 98201 11220',
                                prefixIcon: Icon(LucideIcons.phone, size: 16),
                              ),
                            ),
                          ] else
                            Row(
                              children: [
                                Expanded(
                                  flex: 58,
                                  child: TextFormField(
                                    controller: _supplierCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Supplier / Vendor Name',
                                      hintText: 'e.g. Amul Dairy Distributors',
                                      prefixIcon: Icon(LucideIcons.truck, size: 16),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  flex: 42,
                                  child: TextFormField(
                                    controller: _supplierPhoneCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Supplier Phone',
                                      hintText: '+91 98201 11220',
                                      prefixIcon: Icon(LucideIcons.phone, size: 16),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _notesCtrl,
                            maxLines: 2,
                            decoration: const InputDecoration(
                              labelText: 'Storage / Handling Notes',
                              hintText: 'Shelf life, temperature, delivery schedule...',
                              prefixIcon: Icon(LucideIcons.stickyNote, size: 16),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Footer Actions
                Container(
                  padding: const EdgeInsets.fromLTRB(22, 14, 22, 16),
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
                        onPressed: _saving ? null : () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 10),
                      PgButton(
                        key: const Key('stock_form_submit_btn'),
                        label: _isEdit ? 'Save Changes' : 'Add to Inventory',
                        icon: _isEdit ? LucideIcons.check : LucideIcons.plus,
                        isLoading: _saving,
                        onPressed: _submit,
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
