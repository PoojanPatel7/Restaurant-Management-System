import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/widgets.dart';
import 'bill_calculator.dart';
import 'direct_bill_screen.dart';

/// Opens the Create / Edit Bill dialog and returns the saved [BillModel].
Future<BillModel?> showBillFormDialog(
  BuildContext context, {
  BillModel? existing,
}) {
  return showDialog<BillModel>(
    context: context,
    barrierDismissible: false,
    builder: (_) => BillFormDialog(existing: existing),
  );
}

/// Full CRUD modal dialog for creating or editing a [BillModel] with real-time
/// item editing, menu quick-add, GST/discount calculation, and payment validation.
class BillFormDialog extends ConsumerStatefulWidget {
  const BillFormDialog({super.key, this.existing});

  final BillModel? existing;

  @override
  ConsumerState<BillFormDialog> createState() => _BillFormDialogState();
}

class _BillFormDialogState extends ConsumerState<BillFormDialog> {
  static const Uuid _uuid = Uuid();

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _tableCodeCtrl = TextEditingController();
  final TextEditingController _customerNameCtrl = TextEditingController();
  final TextEditingController _customerPhoneCtrl = TextEditingController();
  final TextEditingController _notesCtrl = TextEditingController();
  final TextEditingController _discountCtrl = TextEditingController();
  final TextEditingController _cashTenderedCtrl = TextEditingController();
  final TextEditingController _splitCashCtrl = TextEditingController();
  final TextEditingController _splitUpiCtrl = TextEditingController();
  final TextEditingController _splitCardCtrl = TextEditingController();

  final TextEditingController _customItemNameCtrl = TextEditingController();
  final TextEditingController _customItemPriceCtrl = TextEditingController();
  final TextEditingController _customItemGstCtrl = TextEditingController(
    text: '5',
  );

  late OrderType _orderType;
  late bool _gstEnabled;
  late DiscountType _discountType;
  late double _discountValue;
  late PaymentMode _paymentMode;
  late double _cashTendered;
  late double _splitCash;
  late double _splitUpi;
  late double _splitCard;
  late List<OrderLineItem> _items;
  String? _selectedMenuItemId;
  String? _itemsError;
  bool _isSaving = false;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final b = widget.existing;
    final config = ref.read(restaurantConfigProvider);

    _orderType = b?.orderType ?? OrderType.directCounter;
    _tableCodeCtrl.text = b?.tableCode ?? '';
    _customerNameCtrl.text = b?.customerName ?? '';
    _customerPhoneCtrl.text = b?.customerPhone ?? '';
    _notesCtrl.text = b?.notes ?? '';
    _gstEnabled = b?.gstEnabled ?? config.gstEnabledByDefault;
    _discountType = b?.discountType ?? DiscountType.none;
    _discountValue = b?.discountValue ?? 0;
    if (_discountValue > 0) {
      _discountCtrl.text = _formatNum(_discountValue);
    }
    _paymentMode = b?.paymentMode ?? PaymentMode.cash;
    _cashTendered = b?.cashReceived ?? 0;
    if (_paymentMode == PaymentMode.cash && _cashTendered > 0) {
      _cashTenderedCtrl.text = _formatNum(_cashTendered);
    }
    _splitCash = b?.paymentBreakdown['cash'] ?? 0;
    _splitUpi = b?.paymentBreakdown['upi'] ?? 0;
    _splitCard = b?.paymentBreakdown['card'] ?? 0;
    if (_paymentMode == PaymentMode.split) {
      if (_splitCash > 0) _splitCashCtrl.text = _formatNum(_splitCash);
      if (_splitUpi > 0) _splitUpiCtrl.text = _formatNum(_splitUpi);
      if (_splitCard > 0) _splitCardCtrl.text = _formatNum(_splitCard);
    }
    _items = b != null
        ? b.items.where((i) => !i.isVoided).toList()
        : <OrderLineItem>[];
  }

  @override
  void dispose() {
    _tableCodeCtrl.dispose();
    _customerNameCtrl.dispose();
    _customerPhoneCtrl.dispose();
    _notesCtrl.dispose();
    _discountCtrl.dispose();
    _cashTenderedCtrl.dispose();
    _splitCashCtrl.dispose();
    _splitUpiCtrl.dispose();
    _splitCardCtrl.dispose();
    _customItemNameCtrl.dispose();
    _customItemPriceCtrl.dispose();
    _customItemGstCtrl.dispose();
    super.dispose();
  }

  String _formatNum(double v) =>
      (v - v.truncateToDouble()).abs() < 0.005
          ? v.toStringAsFixed(0)
          : v.toStringAsFixed(2);

  BillComputation _compute(UserAccount? user) {
    final canDiscount =
        user?.role == UserRole.admin ||
        (user?.permissions.canApplyDiscount ?? false);
    final maxPct = user?.role == UserRole.admin
        ? 100.0
        : (user?.permissions.maxDiscountPercent ?? 0.0);
    return BillCalculator.compute(
      items: _items,
      gstEnabled: _gstEnabled,
      discountType: _discountType,
      discountValue: _discountValue,
      canApplyDiscount: canDiscount,
      maxDiscountPercent: maxPct,
      paymentMode: _paymentMode,
      cashReceived: _cashTendered,
      splitCash: _splitCash,
      splitUpi: _splitUpi,
      splitCard: _splitCard,
    );
  }

  void _addMenuItem(List<MenuItem> menuItems) {
    final targetId = _selectedMenuItemId;
    if (targetId == null || targetId.isEmpty) return;
    final menuItem = menuItems.where((m) => m.id == targetId).firstOrNull;
    if (menuItem == null) return;
    setState(() {
      _itemsError = null;
      final existingIdx = _items.indexWhere(
        (i) => i.menuItemId == menuItem.id && i.variantName == null,
      );
      if (existingIdx >= 0) {
        final cur = _items[existingIdx];
        _items[existingIdx] = cur.copyWith(qty: (cur.qty + 1).clamp(1, 999));
      } else {
        _items.add(
          OrderLineItem(
            menuItemId: menuItem.id,
            name: menuItem.name,
            qty: 1,
            unitPrice: menuItem.price,
            gstPercent: menuItem.gstPercent,
            dietaryType: menuItem.dietaryType,
          ),
        );
      }
    });
  }

  void _addCustomItem() {
    final name = _customItemNameCtrl.text.trim();
    final priceErr = PgValidators.moneyRange(
      _customItemPriceCtrl.text,
      label: 'Price',
      min: 0,
      max: 1000000,
    );
    final gstErr = PgValidators.percent(_customItemGstCtrl.text, label: 'GST');
    if (name.isEmpty) {
      setState(() => _itemsError = 'Enter a name for the custom item.');
      return;
    }
    if (priceErr != null) {
      setState(() => _itemsError = priceErr);
      return;
    }
    if (gstErr != null) {
      setState(() => _itemsError = gstErr);
      return;
    }
    final price = double.parse(_customItemPriceCtrl.text.trim());
    final gst = double.parse(_customItemGstCtrl.text.trim());
    setState(() {
      _itemsError = null;
      _items.add(
        OrderLineItem(
          menuItemId: 'custom-${_uuid.v4().substring(0, 8)}',
          name: name,
          qty: 1,
          unitPrice: price,
          gstPercent: gst,
          dietaryType: DietaryType.veg,
        ),
      );
      _customItemNameCtrl.clear();
      _customItemPriceCtrl.clear();
    });
  }

  Future<void> _save() async {
    if (_isSaving) return;
    if (widget.existing?.isVoided == true) {
      setState(() {
        _itemsError =
            'Voided bills are immutable and cannot be edited or un-voided.';
      });
      return;
    }
    setState(() => _itemsError = null);

    if (!(_formKey.currentState?.validate() ?? false)) return;

    if (_items.where((i) => !i.isVoided && i.qty > 0).isEmpty) {
      setState(() => _itemsError = 'Add at least one billable item.');
      return;
    }

    final user = ref.read(currentUserProvider);
    if (user == null) return;
    final computation = _compute(user);
    if (!computation.canFinalize) {
      setState(
        () => _itemsError =
            computation.paymentValidationMessage ??
            'Verify payment details before saving.',
      );
      return;
    }

    final rawTable = _tableCodeCtrl.text.trim().toUpperCase();
    final matchedTable = rawTable.isEmpty
        ? null
        : ref
              .read(tablesProvider)
              .where((t) => t.code.toUpperCase() == rawTable)
              .firstOrNull;

    setState(() => _isSaving = true);
    try {
      final repo = ref.read(appDataProvider.notifier);
      final existing = widget.existing;
      if (existing != null) {
        final rebuilt = BillCalculator.buildBill(
          id: existing.id,
          billNumber: existing.billNumber,
          orderType: _orderType,
          computation: computation,
          createdByUserId: existing.createdByUserId,
          createdByName: existing.createdByName,
          createdAt: existing.createdAt,
          sessionId: existing.sessionId,
          tableId: matchedTable?.id ?? existing.tableId,
          tableCode: rawTable.isEmpty ? null : rawTable,
          customerName: _customerNameCtrl.text,
          customerPhone: _customerPhoneCtrl.text,
          notes: _notesCtrl.text,
        );
        final saved = await repo.updateBill(rebuilt);
        if (mounted) Navigator.of(context).pop(saved);
      } else {
        final number = repo.isCloudPaired
            ? ''
            : await repo.allocateNextBillNumber();
        final newBill = BillCalculator.buildBill(
          id: _uuid.v4(),
          billNumber: number,
          orderType: _orderType,
          computation: computation,
          createdByUserId: user.id,
          createdByName: user.displayName,
          createdAt: DateTime.now().toUtc(),
          tableId: matchedTable?.id,
          tableCode: rawTable.isEmpty ? null : rawTable,
          customerName: _customerNameCtrl.text,
          customerPhone: _customerPhoneCtrl.text,
          notes: _notesCtrl.text,
        );
        final saved = await repo.createBill(newBill);
        if (!repo.isCloudPaired) {
          await repo.logEvent(
            category: AuditCategory.billing,
            action: 'BILL_CREATED',
            message:
                'Manually created bill ${saved.billNumber} (${PgFormatters.inr(saved.grandTotal)}).',
            metadata: {
              'billId': saved.id,
              'billNumber': saved.billNumber,
              'grandTotal': saved.grandTotal,
            },
          );
        }
        if (mounted) Navigator.of(context).pop(saved);
      }
    } on SyncMutationException catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _itemsError = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _itemsError = 'Could not save bill: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final user = ref.watch(currentUserProvider);
    final menuItems = ref.watch(menuItemsProvider);
    final computation = _compute(user);
    final media = MediaQuery.sizeOf(context);
    final isWide = media.width >= 760;

    return Dialog(
      backgroundColor: tokens.surfaceHigh,
      insetPadding: EdgeInsets.symmetric(
        horizontal: isWide ? AppSpacing.xl : AppSpacing.sm,
        vertical: AppSpacing.lg,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 960,
          maxHeight: (media.height * 0.92).clamp(420.0, 860.0),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: tokens.primary.withValues(alpha: 0.16),
                      borderRadius: AppRadius.controlBorder,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      _isEditing ? LucideIcons.pencil : LucideIcons.filePlus2,
                      size: 18,
                      color: tokens.primary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isEditing
                              ? 'Edit ${widget.existing!.billNumber}'
                              : 'Create New Bill',
                          style: AppTextStyles.h2.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                        Text(
                          'All amounts, GST & payments are validated in real time',
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: _isSaving
                        ? null
                        : () => Navigator.of(context).pop(),
                    icon: const Icon(LucideIcons.x, size: 18),
                  ),
                ],
              ),
            ),
            const Divider(),
            // Body
            Expanded(
              child: Form(
                key: _formKey,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.existing?.isVoided == true) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: AppSpacing.md),
                          padding: const EdgeInsets.all(AppSpacing.md),
                          decoration: BoxDecoration(
                            color: tokens.danger.withValues(alpha: 0.14),
                            borderRadius: AppRadius.controlBorder,
                            border: Border.all(
                              color: tokens.danger.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                LucideIcons.lock,
                                size: 16,
                                color: tokens.danger,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  'This bill has been voided. Voided invoices are permanently locked for compliance and cannot be edited or un-voided.',
                                  style: AppTextStyles.caption.copyWith(
                                    color: tokens.danger,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (_itemsError != null) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: AppSpacing.md),
                          padding: const EdgeInsets.all(AppSpacing.md),
                          decoration: BoxDecoration(
                            color: tokens.danger.withValues(alpha: 0.14),
                            borderRadius: AppRadius.controlBorder,
                            border: Border.all(
                              color: tokens.danger.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            _itemsError!,
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.danger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                      // Meta row
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          for (final type in OrderType.values)
                            ChoiceChip(
                              label: Text(type.label),
                              selected: _orderType == type,
                              onSelected: (_) =>
                                  setState(() => _orderType = type),
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Wrap(
                        spacing: AppSpacing.md,
                        runSpacing: AppSpacing.md,
                        children: [
                          SizedBox(
                            width: isWide ? 160 : double.infinity,
                            child: TextFormField(
                              controller: _tableCodeCtrl,
                              textCapitalization: TextCapitalization.characters,
                              validator: (v) {
                                final t = (v ?? '').trim();
                                if (t.isEmpty) return null;
                                return PgValidators.tableCode(t);
                              },
                              decoration: const InputDecoration(
                                labelText: 'Table Code (opt)',
                                hintText: 'T01',
                                isDense: true,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: isWide ? 240 : double.infinity,
                            child: TextFormField(
                              key: const ValueKey('bill_form_customer_name'),
                              controller: _customerNameCtrl,
                              validator: PgValidators.personNameOptional,
                              decoration: const InputDecoration(
                                labelText: 'Customer Name (opt)',
                                isDense: true,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: isWide ? 220 : double.infinity,
                            child: TextFormField(
                              key: const ValueKey('bill_form_customer_phone'),
                              controller: _customerPhoneCtrl,
                              keyboardType: TextInputType.phone,
                              validator: PgValidators.phoneOptional,
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'[0-9+\-\s()]'),
                                ),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Customer Phone (opt)',
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextFormField(
                        controller: _notesCtrl,
                        validator: PgValidators.notesOptional,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Bill Notes (opt)',
                          hintText: 'Delivery note, event reference, etc.',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      // Split items editor + payment controls
                      if (isWide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 6,
                              child: _buildItemsSection(tokens, menuItems),
                            ),
                            const SizedBox(width: AppSpacing.lg),
                            Expanded(
                              flex: 5,
                              child: _buildPaymentSection(user, computation),
                            ),
                          ],
                        )
                      else ...[
                        _buildItemsSection(tokens, menuItems),
                        const SizedBox(height: AppSpacing.lg),
                        _buildPaymentSection(user, computation),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const Divider(),
            // Footer
            Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${computation.itemCount} item${computation.itemCount == 1 ? '' : 's'} • ${computation.gstEnabled ? 'With GST' : 'Non-GST'}',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                      Text(
                        PgFormatters.inr(computation.grandTotal),
                        style: AppTextStyles.monoLarge.copyWith(
                          color: tokens.primary,
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: AppSpacing.sm,
                    children: [
                      PgButton(
                        label: 'Cancel',
                        variant: PgButtonVariant.outline,
                        onPressed: _isSaving
                            ? null
                            : () => Navigator.of(context).pop(),
                      ),
                      PgButton(
                        key: const ValueKey('bill_form_save_btn'),
                        label: widget.existing?.isVoided == true
                            ? 'Voided (Locked)'
                            : (_isEditing ? 'Save Changes' : 'Create Bill'),
                        icon: widget.existing?.isVoided == true
                            ? LucideIcons.lock
                            : LucideIcons.check,
                        isLoading: _isSaving,
                        onPressed: widget.existing?.isVoided == true
                            ? null
                            : _save,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemsSection(PgDesignTokens tokens, List<MenuItem> menuItems) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tokens.surfaceDefault,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Bill Items (${_items.length})',
            style: AppTextStyles.h3.copyWith(color: tokens.textPrimary),
          ),
          const SizedBox(height: AppSpacing.sm),
          // Add from menu
          if (menuItems.isNotEmpty) ...[
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _selectedMenuItemId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Add from Menu',
                      isDense: true,
                    ),
                    items: menuItems
                        .map(
                          (m) => DropdownMenuItem(
                            value: m.id,
                            child: Text(
                              '${m.name} (${PgFormatters.inr(m.price, trimZeroDecimals: true)})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => _selectedMenuItemId = v),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                PgButton(
                  label: 'Add',
                  icon: LucideIcons.plus,
                  compact: true,
                  onPressed: () => _addMenuItem(menuItems),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          // Add custom item
          Wrap(
            spacing: AppSpacing.xs + 2,
            runSpacing: AppSpacing.xs + 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 170,
                child: TextField(
                  key: const ValueKey('bill_form_custom_name'),
                  controller: _customItemNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Custom Item',
                    isDense: true,
                  ),
                ),
              ),
              SizedBox(
                width: 90,
                child: TextField(
                  key: const ValueKey('bill_form_custom_price'),
                  controller: _customItemPriceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Price',
                    isDense: true,
                  ),
                ),
              ),
              SizedBox(
                width: 72,
                child: TextField(
                  controller: _customItemGstCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'GST %',
                    isDense: true,
                  ),
                ),
              ),
              PgButton(
                key: const ValueKey('bill_form_add_custom_btn'),
                label: 'Add Custom',
                variant: PgButtonVariant.outline,
                compact: true,
                onPressed: _addCustomItem,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          const Divider(),
          const SizedBox(height: AppSpacing.xs),
          if (_items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
              child: Text(
                'No items added yet. Pick a menu item or add a custom item above.',
                textAlign: TextAlign.center,
                style: AppTextStyles.caption.copyWith(color: tokens.textMuted),
              ),
            )
          else
            for (var i = 0; i < _items.length; i++) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _items[i].name,
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: tokens.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '${PgFormatters.inr(_items[i].effectiveUnitPrice)} • GST ${_items[i].gstPercent.toStringAsFixed(0)}%',
                            style: AppTextStyles.monoSmall.copyWith(
                              color: tokens.textMuted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Decrease qty',
                      icon: const Icon(LucideIcons.minus, size: 15),
                      onPressed: () => setState(() {
                        final cur = _items[i];
                        if (cur.qty <= 1) {
                          _items.removeAt(i);
                        } else {
                          _items[i] = cur.copyWith(qty: cur.qty - 1);
                        }
                      }),
                    ),
                    Text(
                      '${_items[i].qty}',
                      style: AppTextStyles.monoSmall.copyWith(
                        color: tokens.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Increase qty',
                      icon: const Icon(LucideIcons.plus, size: 15),
                      onPressed: () => setState(() {
                        final cur = _items[i];
                        _items[i] = cur.copyWith(
                          qty: (cur.qty + 1).clamp(1, 999),
                        );
                      }),
                    ),
                    SizedBox(
                      width: 78,
                      child: Text(
                        PgFormatters.inr(_items[i].lineSubtotal),
                        textAlign: TextAlign.right,
                        style: AppTextStyles.monoSmall.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove item',
                      icon: Icon(
                        LucideIcons.trash2,
                        size: 15,
                        color: tokens.danger,
                      ),
                      onPressed: () => setState(() => _items.removeAt(i)),
                    ),
                  ],
                ),
              ),
              if (i < _items.length - 1) const Divider(height: 1),
            ],
        ],
      ),
    );
  }

  Widget _buildPaymentSection(UserAccount? user, BillComputation computation) {
    return BillingOrderControls(
      computation: computation,
      canApplyDiscount:
          user?.role == UserRole.admin ||
          (user?.permissions.canApplyDiscount ?? false),
      maxDiscountPercent: user?.role == UserRole.admin
          ? 100
          : (user?.permissions.maxDiscountPercent ?? 0),
      gstEnabled: _gstEnabled,
      onGstChanged: (v) => setState(() => _gstEnabled = v),
      discountType: _discountType,
      discountController: _discountCtrl,
      onDiscountTypeChanged: (t) => setState(() {
        if (t != _discountType) {
          _discountType = t;
          _discountValue = 0;
          _discountCtrl.clear();
        }
      }),
      onDiscountValueChanged: (v) => setState(() => _discountValue = v),
      paymentMode: _paymentMode,
      onPaymentModeChanged: (mode) => setState(() {
        _paymentMode = mode;
        if (mode != PaymentMode.cash) {
          _cashTendered = 0;
          _cashTenderedCtrl.clear();
        }
      }),
      cashTenderedController: _cashTenderedCtrl,
      onCashTenderedChanged: (v) => setState(() => _cashTendered = v),
      splitCashController: _splitCashCtrl,
      splitUpiController: _splitUpiCtrl,
      splitCardController: _splitCardCtrl,
      onSplitChanged: ({cash, upi, card}) => setState(() {
        if (cash != null) _splitCash = cash;
        if (upi != null) _splitUpi = upi;
        if (card != null) _splitCard = card;
      }),
    );
  }
}
