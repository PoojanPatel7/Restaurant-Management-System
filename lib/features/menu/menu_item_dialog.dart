import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';

class _EditableOptionRow {
  _EditableOptionRow({String name = '', String price = ''})
    : nameCtrl = TextEditingController(text: name),
      priceCtrl = TextEditingController(text: price);

  final TextEditingController nameCtrl;
  final TextEditingController priceCtrl;

  void dispose() {
    nameCtrl.dispose();
    priceCtrl.dispose();
  }
}

/// Modal dialog for creating or editing a [MenuItem] including variants and add-ons.
class MenuItemDialog extends ConsumerStatefulWidget {
  const MenuItemDialog({
    super.key,
    this.existing,
    this.initialCategoryId,
  });

  final MenuItem? existing;
  final String? initialCategoryId;

  /// Opens the create/edit dialog and returns the saved [MenuItem] if persisted.
  static Future<MenuItem?> show(
    BuildContext context, {
    MenuItem? existing,
    String? initialCategoryId,
  }) {
    return showPgModalDialog<MenuItem>(
      context: context,
      barrierDismissible: false,
      builder: (_) => MenuItemDialog(
        existing: existing,
        initialCategoryId: initialCategoryId,
      ),
    );
  }

  @override
  ConsumerState<MenuItemDialog> createState() => _MenuItemDialogState();
}

class _MenuItemDialogState extends ConsumerState<MenuItemDialog> {
  static const Uuid _uuid = Uuid();
  static const List<double> _gstPresets = <double>[0, 5, 12, 18];

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _gstCtrl;
  late final TextEditingController _prepCtrl;
  late final TextEditingController _skuCtrl;

  late String _categoryId;
  late DietaryType _dietaryType;
  late bool _isAvailable;
  late bool _isBestSeller;

  final List<_EditableOptionRow> _variants = <_EditableOptionRow>[];
  final List<_EditableOptionRow> _addOns = <_EditableOptionRow>[];

  String? _optionsError;
  bool _isSaving = false;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final item = widget.existing;
    final defaultGst = ref.read(restaurantConfigProvider).defaultGstPercent;
    final categories = _sortedCategories(ref.read(menuCategoriesProvider));

    _nameCtrl = TextEditingController(text: item?.name ?? '');
    _descCtrl = TextEditingController(text: item?.description ?? '');
    _priceCtrl = TextEditingController(
      text: item != null ? _numText(item.price) : '',
    );
    _gstCtrl = TextEditingController(
      text: _numText(item?.gstPercent ?? defaultGst),
    );
    _prepCtrl = TextEditingController(
      text: (item?.prepTimeMinutes ?? 12).toString(),
    );
    _skuCtrl = TextEditingController(text: item?.sku ?? '');

    final fallbackCat = categories.isNotEmpty ? categories.first.id : '';
    final preferredCat = item?.categoryId ?? widget.initialCategoryId ?? fallbackCat;
    _categoryId = categories.any((c) => c.id == preferredCat)
        ? preferredCat
        : fallbackCat;

    _dietaryType = item?.dietaryType ?? DietaryType.veg;
    _isAvailable = item?.isAvailable ?? true;
    _isBestSeller = item?.isBestSeller ?? false;

    for (final v in item?.variants ?? const <MenuVariant>[]) {
      _variants.add(
        _EditableOptionRow(name: v.name, price: _numText(v.price)),
      );
    }
    for (final a in item?.addOns ?? const <MenuAddOn>[]) {
      _addOns.add(
        _EditableOptionRow(name: a.name, price: _numText(a.price)),
      );
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _priceCtrl.dispose();
    _gstCtrl.dispose();
    _prepCtrl.dispose();
    _skuCtrl.dispose();
    for (final row in _variants) {
      row.dispose();
    }
    for (final row in _addOns) {
      row.dispose();
    }
    super.dispose();
  }

  String _numText(double value) {
    if ((value - value.truncateToDouble()).abs() < 0.001) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(2);
  }

  List<MenuCategory> _sortedCategories(List<MenuCategory> raw) {
    final copy = List<MenuCategory>.from(raw);
    copy.sort((a, b) {
      final order = a.sortOrder.compareTo(b.sortOrder);
      return order != 0
          ? order
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return copy;
  }

  void _addVariantRow() {
    setState(() {
      _optionsError = null;
      _variants.add(_EditableOptionRow());
    });
  }

  void _removeVariantRow(int index) {
    final removed = _variants.removeAt(index);
    removed.dispose();
    setState(() => _optionsError = null);
  }

  void _addAddOnRow() {
    setState(() {
      _optionsError = null;
      _addOns.add(_EditableOptionRow());
    });
  }

  void _removeAddOnRow(int index) {
    final removed = _addOns.removeAt(index);
    removed.dispose();
    setState(() => _optionsError = null);
  }

  bool _canEditMenu(UserAccount? user) {
    return user != null &&
        user.isActive &&
        (user.role == UserRole.admin || user.permissions.canEditMenu);
  }

  Future<void> _save() async {
    if (!_canEditMenu(ref.read(currentUserProvider))) {
      setState(
        () => _optionsError =
            'Menu edit permission is required to save items.',
      );
      return;
    }
    setState(() => _optionsError = null);
    if (!(_formKey.currentState?.validate() ?? false)) {
      setState(
        () => _optionsError =
            'Please fix the highlighted fields above before saving.',
      );
      return;
    }

    if (_categoryId.isEmpty) {
      setState(() => _optionsError = 'Create a menu category before adding items.');
      return;
    }

    final parsedVariants = <MenuVariant>[];
    final seenVariantNames = <String>{};
    for (var i = 0; i < _variants.length; i++) {
      final name = _variants[i].nameCtrl.text.trim();
      final priceRaw = _variants[i].priceCtrl.text.trim();
      final price = double.tryParse(priceRaw);
      if (name.isEmpty ||
          price == null ||
          !price.isFinite ||
          price < 0 ||
          price > 1000000) {
        setState(
          () => _optionsError =
              'Variant #${i + 1} needs a name and valid price (0–10,00,000).',
        );
        return;
      }
      if (!seenVariantNames.add(name.toLowerCase())) {
        setState(
          () => _optionsError =
              'Duplicate variant "$name". Each variant must have a unique name.',
        );
        return;
      }
      parsedVariants.add(MenuVariant(name: name, price: price));
    }

    final parsedAddOns = <MenuAddOn>[];
    final seenAddOnNames = <String>{};
    for (var i = 0; i < _addOns.length; i++) {
      final name = _addOns[i].nameCtrl.text.trim();
      final priceRaw = _addOns[i].priceCtrl.text.trim();
      final price = double.tryParse(priceRaw);
      if (name.isEmpty ||
          price == null ||
          !price.isFinite ||
          price < 0 ||
          price > 1000000) {
        setState(
          () => _optionsError =
              'Add-on #${i + 1} needs a name and valid price (0–10,00,000).',
        );
        return;
      }
      if (!seenAddOnNames.add(name.toLowerCase())) {
        setState(
          () => _optionsError =
              'Duplicate add-on "$name". Each add-on must have a unique name.',
        );
        return;
      }
      parsedAddOns.add(MenuAddOn(name: name, price: price));
    }

    final existing = widget.existing;
    final items = ref.read(menuItemsProvider);
    final normalizedName = _nameCtrl.text.trim().toLowerCase();
    final duplicateName = items.any(
      (i) =>
          i.id != existing?.id &&
          i.categoryId == _categoryId &&
          i.name.trim().toLowerCase() == normalizedName,
    );
    if (duplicateName) {
      setState(
        () => _optionsError =
            'An item named "${_nameCtrl.text.trim()}" already exists in this category.',
      );
      return;
    }
    final normalizedSku = _skuCtrl.text.trim().toUpperCase();
    if (normalizedSku.isNotEmpty) {
      final duplicateSku = items.any(
        (i) =>
            i.id != existing?.id &&
            i.sku.trim().toUpperCase() == normalizedSku,
      );
      if (duplicateSku) {
        setState(
          () => _optionsError = 'SKU "$normalizedSku" is already used by another dish.',
        );
        return;
      }
    }
    final currencySymbol = ref.read(restaurantConfigProvider).currencySymbol;
    final nextSort =
        existing?.sortOrder ??
        (items.where((i) => i.categoryId == _categoryId).fold<int>(
              0,
              (max, i) => i.sortOrder > max ? i.sortOrder : max,
            ) +
            1);

    final parsedPrep = (int.tryParse(_prepCtrl.text.trim()) ?? 12).clamp(1, 180);

    final saved = MenuItem(
      id: existing?.id ?? _uuid.v4(),
      categoryId: _categoryId,
      name: _nameCtrl.text.trim(),
      description: _descCtrl.text.trim(),
      price: double.parse(_priceCtrl.text.trim()),
      gstPercent: double.parse(_gstCtrl.text.trim()),
      dietaryType: _dietaryType,
      variants: parsedVariants,
      addOns: parsedAddOns,
      isAvailable: _isAvailable,
      sku: _skuCtrl.text.trim().toUpperCase(),
      prepTimeMinutes: parsedPrep,
      sortOrder: nextSort,
      isBestSeller: _isBestSeller,
    );

    setState(() => _isSaving = true);
    try {
      final repo = ref.read(appDataProvider.notifier);
      await repo.upsertMenuItem(saved);
      if (!repo.isCloudPaired) {
        await repo.logEvent(
          category: AuditCategory.menu,
          action: _isEditing ? 'MENU_ITEM_UPDATED' : 'MENU_ITEM_CREATED',
          message:
              '${_isEditing ? "Updated" : "Added"} menu item "${saved.name}" (${PgFormatters.inr(saved.price, symbol: currencySymbol, trimZeroDecimals: true)}).',
          metadata: {
            'itemId': saved.id,
            'categoryId': saved.categoryId,
            'variants': saved.variants.length,
            'addOns': saved.addOns.length,
          },
        );
      }
      if (mounted) {
        PgToast.success(
          context,
          _isEditing
              ? 'Updated "${saved.name}".'
              : 'Added "${saved.name}" to catalog.',
          dedupeKey: 'menu_item_saved_${saved.id}',
        );
        Navigator.of(context).pop(saved);
      }
    } on SyncMutationException catch (e) {
      if (mounted) setState(() => _optionsError = e.message);
    } catch (e) {
      if (mounted) {
        setState(() => _optionsError = e.toString());
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _deleteItem() async {
    if (!_canEditMenu(ref.read(currentUserProvider))) return;
    final existing = widget.existing;
    if (existing == null) return;
    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Delete Menu Item?',
      message:
          'Remove "${existing.name}" from the menu? Existing bills and KOTs stay intact.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _isSaving = true);
    try {
      final repo = ref.read(appDataProvider.notifier);
      await repo.deleteMenuItem(existing.id);
      if (!repo.isCloudPaired) {
        await repo.logEvent(
          category: AuditCategory.menu,
          severity: AuditSeverity.warning,
          action: 'MENU_ITEM_DELETED',
          message: 'Deleted menu item "${existing.name}".',
          metadata: {'itemId': existing.id},
        );
      }
      if (mounted) {
        PgToast.warning(
          context,
          'Deleted "${existing.name}".',
          dedupeKey: 'menu_item_deleted_${existing.id}',
        );
        Navigator.of(context).pop(null);
      }
    } on SyncMutationException catch (e) {
      if (mounted) setState(() => _optionsError = e.message);
    } catch (e) {
      if (mounted) {
        setState(() => _optionsError = e.toString());
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final categories = _sortedCategories(ref.watch(menuCategoriesProvider));
    if (_categoryId.isEmpty && categories.isNotEmpty) {
      _categoryId = categories.first.id;
    }
    final currencySymbol = ref.watch(restaurantConfigProvider).currencySymbol;
    final media = MediaQuery.sizeOf(context);
    final isPhone = PgBreakpoints.ofWidth(media.width) == PgBreakpoint.phone;
    final maxWidth = (media.width - 32).clamp(280.0, 680.0);
    final maxHeight = (media.height * 0.9).clamp(360.0, 820.0);
    final currentGst = double.tryParse(_gstCtrl.text.trim());

    return Dialog(
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
      insetPadding: const EdgeInsets.all(AppSpacing.lg),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
        child: ClipRRect(
          borderRadius: AppRadius.cardBorder,
          child: PgAsyncModalGuard(
            isBusy: _isSaving,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xl,
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.md,
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: tokens.primaryTint,
                      borderRadius: AppRadius.controlBorder,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      _isEditing ? LucideIcons.pencil : LucideIcons.utensilsCrossed,
                      size: 18,
                      color: tokens.primary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      _isEditing ? 'Edit Menu Item' : 'Add Menu Item',
                      style: AppTextStyles.h2.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                  PgAsyncIconButton(
                    tooltip: 'Close',
                    showSuccessFeedback: false,
                    onPressed: _isSaving
                        ? null
                        : () => Navigator.of(context).pop(null),
                    icon: const Icon(LucideIcons.x, size: 18),
                    constraints: const BoxConstraints(
                      minWidth: AppSpacing.minTouchTarget,
                      minHeight: AppSpacing.minTouchTarget,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(),

            // Scrollable form body
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(isPhone ? AppSpacing.lg : AppSpacing.xl),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (isPhone) ...[
                        _buildNameField(),
                        const SizedBox(height: AppSpacing.md),
                        _buildCategoryField(categories),
                      ] else
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 3, child: _buildNameField()),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              flex: 2,
                              child: _buildCategoryField(categories),
                            ),
                          ],
                        ),
                      const SizedBox(height: AppSpacing.md),
                      TextFormField(
                        controller: _descCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Description',
                          hintText: 'Short appetizing note shown on POS & QR menu',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),

                      // Pricing & prep row
                      if (isPhone) ...[
                        _buildPriceField(currencySymbol),
                        const SizedBox(height: AppSpacing.md),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: _buildPrepField()),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(child: _buildSkuField()),
                          ],
                        ),
                      ] else
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: _buildPriceField(currencySymbol)),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(child: _buildPrepField()),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(child: _buildSkuField()),
                          ],
                        ),
                      const SizedBox(height: AppSpacing.lg),

                      // GST % quick chips + custom field
                      Text(
                        'GST Rate (%)',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final rate in _gstPresets)
                            _ChoicePill(
                              label: '${rate.toInt()}%',
                              selected:
                                  currentGst != null &&
                                  (currentGst - rate).abs() < 0.01,
                              monospace: true,
                              onTap: () {
                                setState(
                                  () => _gstCtrl.text = rate.toInt().toString(),
                                );
                              },
                            ),
                          SizedBox(
                            width: 112,
                            child: TextFormField(
                              controller: _gstCtrl,
                              keyboardType: const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              style: AppTextStyles.mono,
                              onChanged: (_) => setState(() {}),
                              validator: (v) =>
                                  PgValidators.percent(v, label: 'GST %'),
                              decoration: const InputDecoration(
                                labelText: 'Custom',
                                suffixText: '%',
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.lg),

                      // Dietary Type
                      Text(
                        'Dietary Type',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: DietaryType.values.map((type) {
                          final selected = _dietaryType == type;
                          return PgAsyncInkWell(
                            borderRadius: AppRadius.pillBorder,
                            showProgressBar: false,
                            onTap: () => setState(() => _dietaryType = type),
                            child: Container(
                              constraints: const BoxConstraints(
                                minHeight: AppSpacing.minTouchTarget,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.lg,
                                vertical: AppSpacing.sm,
                              ),
                              decoration: BoxDecoration(
                                color: selected
                                    ? tokens.primaryTint
                                    : tokens.surfaceDefault,
                                borderRadius: AppRadius.pillBorder,
                                border: Border.all(
                                  color: selected
                                      ? tokens.primary
                                      : tokens.hairlineBorder,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  PgVegIndicator(dietaryType: type, size: 15),
                                  const SizedBox(width: AppSpacing.sm),
                                  Text(
                                    type.label,
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      color: selected
                                          ? tokens.primary
                                          : tokens.textPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: AppSpacing.lg),

                      // Toggles
                      Material(
                        color: tokens.surfaceDefault,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppRadius.controlBorder,
                          side: BorderSide(color: tokens.hairlineBorder),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.xs,
                          ),
                          child: Column(
                            children: [
                              SwitchListTile.adaptive(
                                contentPadding: EdgeInsets.zero,
                                activeThumbColor: tokens.primary,
                                title: Text(
                                  'Available (In Stock)',
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                                subtitle: Text(
                                  'Syncs immediately to Waiter POS and Customer QR menu.',
                                  style: AppTextStyles.caption.copyWith(
                                    color: tokens.textMuted,
                                  ),
                                ),
                                value: _isAvailable,
                                onChanged: (v) =>
                                    setState(() => _isAvailable = v),
                              ),
                              const Divider(),
                              SwitchListTile.adaptive(
                                contentPadding: EdgeInsets.zero,
                                activeThumbColor: tokens.secondary,
                                title: Text(
                                  'Mark as Best Seller',
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                                subtitle: Text(
                                  'Highlights dish badge on customer QR menu cards.',
                                  style: AppTextStyles.caption.copyWith(
                                    color: tokens.textMuted,
                                  ),
                                ),
                                value: _isBestSeller,
                                onChanged: (v) =>
                                    setState(() => _isBestSeller = v),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xl),

                      // Dynamic Variants
                      _buildDynamicSection(
                        title: 'Variants (Full Price)',
                        subtitle:
                            'Optional sizes or portions (e.g., Half ${currencySymbol}180, Full ${currencySymbol}280). Selected variant price replaces base price.',
                        buttonLabel: 'Add Variant',
                        rows: _variants,
                        nameHint: 'e.g., Half (4 pcs)',
                        priceLabel: 'Price ($currencySymbol)',
                        currencySymbol: currencySymbol,
                        isPhone: isPhone,
                        onAdd: _addVariantRow,
                        onRemove: _removeVariantRow,
                      ),
                      const SizedBox(height: AppSpacing.lg),

                      // Dynamic Add-Ons
                      _buildDynamicSection(
                        title: 'Add-Ons / Extras',
                        subtitle:
                            'Optional extras added on top of base or variant price (e.g., Extra Cheese +${currencySymbol}40).',
                        buttonLabel: 'Add Add-On',
                        rows: _addOns,
                        nameHint: 'e.g., Extra Cheese',
                        priceLabel: 'Extra ($currencySymbol)',
                        currencySymbol: currencySymbol,
                        isPhone: isPhone,
                        onAdd: _addAddOnRow,
                        onRemove: _removeAddOnRow,
                      ),
                    ],
                  ),
                ),
              ),
            ),

            if (_optionsError != null)
              Container(
                margin: const EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  0,
                  AppSpacing.xl,
                  AppSpacing.md,
                ),
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: tokens.danger.withValues(alpha: 0.14),
                  borderRadius: AppRadius.controlBorder,
                  border: Border.all(
                    color: tokens.danger.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.alertCircle,
                      size: 16,
                      color: tokens.danger,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        _optionsError!,
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            const Divider(),
            // Footer actions
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xl,
                vertical: AppSpacing.md,
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  if (_isEditing)
                    PgButton(
                      label: 'Delete Item',
                      icon: LucideIcons.trash2,
                      variant: PgButtonVariant.danger,
                      onPressed: _isSaving ? null : _deleteItem,
                    )
                  else
                    const SizedBox.shrink(),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    alignment: WrapAlignment.end,
                    children: [
                      PgButton(
                        label: 'Cancel',
                        variant: PgButtonVariant.outline,
                        onPressed: _isSaving
                            ? null
                            : () => Navigator.of(context).pop(null),
                      ),
                      PgButton(
                        label: _isEditing ? 'Save Changes' : 'Create Item',
                        icon: LucideIcons.check,
                        isLoading: _isSaving,
                        onPressed: _save,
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
      ),
    );
  }

  Widget _buildNameField() => TextFormField(
    controller: _nameCtrl,
    textCapitalization: TextCapitalization.words,
    validator: (v) => PgValidators.required(v, label: 'Item name'),
    decoration: const InputDecoration(
      labelText: 'Item Name *',
      hintText: 'e.g., Charcoal Paneer Tikka',
    ),
  );

  Widget _buildCategoryField(List<MenuCategory> categories) {
    if (categories.isEmpty) {
      return InputDecorator(
        decoration: const InputDecoration(
          labelText: 'Category *',
          errorText: 'Create a menu category first (Manage Categories).',
        ),
        child: Text(
          'No categories available',
          style: AppTextStyles.body.copyWith(
            color: context.pgTokens.textMuted,
          ),
        ),
      );
    }
    return DropdownButtonFormField<String>(
      initialValue: categories.any((c) => c.id == _categoryId)
          ? _categoryId
          : categories.first.id,
      decoration: const InputDecoration(labelText: 'Category *'),
      items: categories
          .map(
            (c) => DropdownMenuItem<String>(
              value: c.id,
              child: Text(c.name, overflow: TextOverflow.ellipsis),
            ),
          )
          .toList(),
      validator: (v) => (v == null || v.isEmpty) ? 'Select a category' : null,
      onChanged: (value) {
        if (value != null) setState(() => _categoryId = value);
      },
    );
  }

  Widget _buildPriceField(String currencySymbol) => TextFormField(
    controller: _priceCtrl,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    style: AppTextStyles.mono,
    validator: (v) => PgValidators.moneyRange(
      v,
      label: 'Base price',
      min: 0,
      max: 1000000,
    ),
    decoration: InputDecoration(
      labelText: 'Base Price ($currencySymbol) *',
      prefixText: '$currencySymbol ',
      hintText: '280',
    ),
  );

  Widget _buildPrepField() => TextFormField(
    controller: _prepCtrl,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    style: AppTextStyles.mono,
    validator: PgValidators.prepMinutes,
    decoration: const InputDecoration(
      labelText: 'Prep Time',
      suffixText: 'min',
      hintText: '12',
    ),
  );

  Widget _buildSkuField() => TextFormField(
    controller: _skuCtrl,
    textCapitalization: TextCapitalization.characters,
    style: AppTextStyles.mono,
    decoration: const InputDecoration(
      labelText: 'SKU (Optional)',
      hintText: 'STR-001',
    ),
  );

  Widget _buildDynamicSection({
    required String title,
    required String subtitle,
    required String buttonLabel,
    required List<_EditableOptionRow> rows,
    required String nameHint,
    required String priceLabel,
    required String currencySymbol,
    required bool isPhone,
    required VoidCallback onAdd,
    required ValueChanged<int> onRemove,
  }) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: tokens.surfaceDefault,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTextStyles.h3.copyWith(
                      color: tokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 400),
                    child: Text(
                      subtitle,
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
              PgButton(
                label: buttonLabel,
                icon: LucideIcons.plus,
                variant: PgButtonVariant.outline,
                compact: true,
                onPressed: onAdd,
              ),
            ],
          ),
          if (rows.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            for (var i = 0; i < rows.length; i++) ...[
              if (isPhone)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: rows[i].nameCtrl,
                      decoration: InputDecoration(
                        labelText: 'Name',
                        hintText: nameHint,
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: rows[i].priceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            style: AppTextStyles.mono,
                            decoration: InputDecoration(
                              labelText: priceLabel,
                              prefixText: '$currencySymbol ',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        PgAsyncIconButton(
                          tooltip: 'Remove row',
                          showSuccessFeedback: false,
                          onPressed: () => onRemove(i),
                          icon: Icon(
                            LucideIcons.trash2,
                            size: 16,
                            color: tokens.danger,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: AppSpacing.minTouchTarget,
                            minHeight: AppSpacing.minTouchTarget,
                          ),
                        ),
                      ],
                    ),
                  ],
                )
              else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: rows[i].nameCtrl,
                        decoration: InputDecoration(
                          labelText: 'Name',
                          hintText: nameHint,
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: rows[i].priceCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        style: AppTextStyles.mono,
                        decoration: InputDecoration(
                          labelText: priceLabel,
                          prefixText: '$currencySymbol ',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    PgAsyncIconButton(
                      tooltip: 'Remove row',
                      showSuccessFeedback: false,
                      onPressed: () => onRemove(i),
                      icon: Icon(
                        LucideIcons.trash2,
                        size: 16,
                        color: tokens.danger,
                      ),
                      constraints: const BoxConstraints(
                        minWidth: AppSpacing.minTouchTarget,
                        minHeight: AppSpacing.minTouchTarget,
                      ),
                    ),
                  ],
                ),
              if (i < rows.length - 1) const SizedBox(height: AppSpacing.sm),
            ],
          ],
        ],
      ),
    );
  }
}

class _ChoicePill extends StatelessWidget {
  const _ChoicePill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.monospace = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PgAsyncInkWell(
      borderRadius: AppRadius.pillBorder,
      showProgressBar: false,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? tokens.primary : tokens.surfaceDefault,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected ? tokens.primary : tokens.hairlineBorder,
          ),
        ),
        child: Text(
          label,
          style: (monospace ? AppTextStyles.mono : AppTextStyles.bodyMedium)
              .copyWith(
                color: selected ? tokens.onPrimary : tokens.textPrimary,
                fontWeight: FontWeight.w700,
              ),
        ),
      ),
    );
  }
}
