import 'dart:async';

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
import 'bill_generated_animation_dialog.dart';
import 'bill_printer_service.dart';

class _FocusSearchIntent extends Intent {
  const _FocusSearchIntent();
}

class _GenerateBillIntent extends Intent {
  const _GenerateBillIntent();
}

/// Instant Counter / Walk-In / Takeaway billing screen with live GST & tender engine.
class DirectBillScreen extends ConsumerStatefulWidget {
  const DirectBillScreen({super.key});

  @override
  ConsumerState<DirectBillScreen> createState() => _DirectBillScreenState();
}

class _DirectBillScreenState extends ConsumerState<DirectBillScreen> {
  static const Uuid _uuid = Uuid();

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final TextEditingController _customerNameController = TextEditingController();
  final TextEditingController _customerPhoneController = TextEditingController();
  final TextEditingController _discountController = TextEditingController();
  final TextEditingController _cashTenderedController = TextEditingController();
  final TextEditingController _splitCashController = TextEditingController();
  final TextEditingController _splitUpiController = TextEditingController();
  final TextEditingController _splitCardController = TextEditingController();

  String? _selectedCategoryId;
  DietaryType? _dietaryFilter;
  String _searchQuery = '';

  OrderType _orderType = OrderType.directCounter;
  bool _gstEnabled = true;
  bool _gstInitialized = false;
  DiscountType _discountType = DiscountType.none;
  double _discountValue = 0;
  PaymentMode _paymentMode = PaymentMode.cash;
  double _cashTendered = 0;
  double _splitCash = 0;
  double _splitUpi = 0;
  double _splitCard = 0;
  bool _sendTakeawayKot = false;
  bool _showCustomerFields = false;
  bool _isGenerating = false;
  String? _customerNameError;
  String? _customerPhoneError;

  final List<OrderLineItem> _cart = [];
  VoidCallback? _unregisterSearchShortcut;
  VoidCallback? _unregisterPrintShortcut;

  @override
  void initState() {
    super.initState();
    _unregisterSearchShortcut = PlateGridShortcutBus.registerSearch(() {
      if (mounted) _searchFocusNode.requestFocus();
    });
    _unregisterPrintShortcut = PlateGridShortcutBus.registerPrint(() {
      if (mounted) _generateAndPrintBill();
    });
  }

  @override
  void dispose() {
    _unregisterSearchShortcut?.call();
    _unregisterPrintShortcut?.call();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _customerNameController.dispose();
    _customerPhoneController.dispose();
    _discountController.dispose();
    _cashTenderedController.dispose();
    _splitCashController.dispose();
    _splitUpiController.dispose();
    _splitCardController.dispose();
    super.dispose();
  }

  void _ensureGstDefault(RestaurantConfig config) {
    if (!_gstInitialized) {
      _gstEnabled = config.gstEnabledByDefault;
      _gstInitialized = true;
    }
  }

  int _qtyInCartForMenuItem(String menuItemId) {
    return _cart
        .where((i) => i.menuItemId == menuItemId)
        .fold<int>(0, (sum, i) => sum + i.qty);
  }

  void _addOrIncrementLine(OrderLineItem line) {
    final key = BillCalculator.cartLineKey(
      menuItemId: line.menuItemId,
      variantName: line.variantName,
      addOns: line.addOns,
      notes: line.notes,
    );
    setState(() {
      final idx = _cart.indexWhere(
        (existing) =>
            BillCalculator.cartLineKey(
              menuItemId: existing.menuItemId,
              variantName: existing.variantName,
              addOns: existing.addOns,
              notes: existing.notes,
            ) ==
            key,
      );
      if (idx >= 0) {
        final cur = _cart[idx];
        _cart[idx] = cur.copyWith(qty: cur.qty + line.qty);
      } else {
        _cart.add(line);
      }
    });
  }

  void _updateCartQty(int index, int delta) {
    setState(() {
      final cur = _cart[index];
      final nextQty = cur.qty + delta;
      if (nextQty <= 0) {
        _cart.removeAt(index);
      } else {
        _cart[index] = cur.copyWith(qty: nextQty);
      }
    });
  }

  void _removeCartLine(int index) {
    setState(() => _cart.removeAt(index));
  }

  void _clearCartAndForm(RestaurantConfig config) {
    setState(() {
      _cart.clear();
      _customerNameController.clear();
      _customerPhoneController.clear();
      _discountController.clear();
      _cashTenderedController.clear();
      _splitCashController.clear();
      _splitUpiController.clear();
      _splitCardController.clear();
      _discountType = DiscountType.none;
      _discountValue = 0;
      _paymentMode = PaymentMode.cash;
      _cashTendered = 0;
      _splitCash = 0;
      _splitUpi = 0;
      _splitCard = 0;
      _sendTakeawayKot = false;
      _showCustomerFields = false;
      _gstEnabled = config.gstEnabledByDefault;
      _customerNameError = null;
      _customerPhoneError = null;
    });
  }

  Future<void> _onTapMenuItem(MenuItem item) async {
    if (!item.isAvailable) return;
    if (item.variants.isEmpty && item.addOns.isEmpty) {
      _addOrIncrementLine(
        OrderLineItem(
          menuItemId: item.id,
          name: item.name,
          qty: 1,
          unitPrice: item.price,
          gstPercent: item.gstPercent,
          dietaryType: item.dietaryType,
        ),
      );
      return;
    }

    final configured = await showMenuItemOptionsSheet(context, item: item);
    if (configured != null && mounted) {
      _addOrIncrementLine(configured);
    }
  }

  BillComputation _compute(UserAccount? user) {
    final canDiscount = user?.permissions.canApplyDiscount ?? false;
    final maxPct = user?.permissions.maxDiscountPercent ?? 0.0;
    return BillCalculator.compute(
      items: _cart,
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

  Future<void> _generateAndPrintBill({bool popSheetFirst = false}) async {
    final user = ref.read(currentUserProvider);
    final config = ref.read(restaurantConfigProvider);
    if (user == null || !user.permissions.canMakeDirectBill) return;
    if (_isGenerating) return;

    final computation = _compute(user);
    final nameErr = PgValidators.personNameOptional(
      _customerNameController.text,
    );
    final phoneErr = PgValidators.phoneOptional(_customerPhoneController.text);
    if (nameErr != null || phoneErr != null) {
      setState(() {
        _showCustomerFields = true;
        _customerNameError = nameErr;
        _customerPhoneError = phoneErr;
      });
      if (mounted) {
        PgToast.warning(
          context,
          nameErr ?? phoneErr!,
          dedupeKey: 'direct_bill_contact_validation',
        );
      }
      return;
    }
    if (!computation.canFinalize) {
      if (mounted) {
        PgToast.warning(
          context,
          computation.activeItems.isEmpty
              ? 'Add at least one item before generating a bill.'
              : (computation.paymentValidationMessage ??
                    'Check payment breakdown.'),
          dedupeKey: 'direct_bill_validation',
        );
      }
      return;
    }

    setState(() => _isGenerating = true);
    try {
      final notifier = ref.read(appDataProvider.notifier);
      final isClientMode = notifier.isClientMode;
      final billNumber =
          isClientMode ? '' : await notifier.allocateNextBillNumber();
      final now = DateTime.now().toUtc();

      final bill = BillCalculator.buildBill(
        id: _uuid.v4(),
        billNumber: billNumber,
        orderType: _orderType,
        computation: computation,
        createdByUserId: user.id,
        createdByName: user.displayName,
        createdAt: now,
        customerName: _customerNameController.text,
        customerPhone: _customerPhoneController.text,
      );

      final savedBill = await notifier.createBill(bill);
      String? kotNumber;
      String? kotWarning;
      if (_sendTakeawayKot) {
        try {
          final kot = await notifier.createKot(
            KotOrder(
              id: _uuid.v4(),
              kotNumber: '',
              source: KotSource.takeawayDirectBill,
              status: KotStatus.newOrder,
              items: List<OrderLineItem>.unmodifiable(computation.activeItems),
              createdByUserId: user.id,
              createdByName: user.displayName,
              createdAt: now,
              updatedAt: now,
              notes: _orderType == OrderType.takeaway
                  ? 'Takeaway for ${savedBill.billNumber}'
                  : 'Counter order for ${savedBill.billNumber}',
            ),
          );
          kotNumber = kot.kotNumber;
        } on LanMutationException catch (e) {
          kotWarning =
              'Bill ${savedBill.billNumber} saved, but Takeaway KOT failed: ${e.message}';
        }
      }

      if (!isClientMode) {
        await notifier.logEvent(
          category: AuditCategory.billing,
          action: 'BILL_CREATED',
          message:
              'Generated ${savedBill.orderType.label} bill ${savedBill.billNumber} '
              '(${PgFormatters.inr(savedBill.grandTotal)})'
              '${kotNumber != null ? ' + $kotNumber' : ''}.',
          metadata: {
            'billId': savedBill.id,
            'billNumber': savedBill.billNumber,
            'orderType': savedBill.orderType.wireValue,
            'gstEnabled': savedBill.gstEnabled,
            'grandTotal': savedBill.grandTotal,
            'kotNumber': ?kotNumber,
          },
        );
      }

      if (!mounted) return;
      setState(() => _isGenerating = false);
      _clearCartAndForm(config);

      if (popSheetFirst && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }

      if (!mounted) return;
      if (kotWarning != null) {
        PgToast.warning(context, kotWarning);
      }
      unawaited(
        showBillGeneratedAnimationDialog(
          context,
          bill: savedBill,
          config: config,
          kotNumber: kotNumber,
        ).then((_) async {
          if (!mounted) return;
          await showReceiptPreviewDialog(
            context,
            bill: savedBill,
            config: config,
          );
          if (!mounted) return;
          PgToast.success(
            context,
            'Bill ${savedBill.billNumber} settled',
            subtitle: PgFormatters.inr(
              savedBill.grandTotal,
              symbol: config.currencySymbol,
            ),
            actionLabel: 'Reprint Receipt',
            onAction: () {
              if (mounted) {
                unawaited(
                  showReceiptPreviewDialog(
                    context,
                    bill: savedBill,
                    config: config,
                  ),
                );
              }
            },
          );
        }),
      );
    } on LanMutationException catch (e) {
      if (mounted) {
        setState(() => _isGenerating = false);
        PgToast.error(context, e.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isGenerating = false);
        PgToast.error(
          context,
          'Could not generate bill. Please try again.',
        );
      }
    } finally {
      if (mounted && _isGenerating) setState(() => _isGenerating = false);
    }
  }

  void _openMobileBillSheet() {
    final tokens = context.pgTokens;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: tokens.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: tokens.border),
      ),
      builder: (sheetCtx) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom,
          ),
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.9,
            minChildSize: 0.55,
            maxChildSize: 0.96,
            builder: (_, scrollController) {
              return Consumer(
                builder: (_, sheetRef, _) {
                  final liveUser = sheetRef.watch(currentUserProvider);
                  final liveConfig = sheetRef.watch(restaurantConfigProvider);
                  return StatefulBuilder(
                    builder: (_, setModalState) {
                      void syncBoth(VoidCallback fn) {
                        setState(fn);
                        setModalState(() {});
                      }

                      if (liveUser == null ||
                          !liveUser.permissions.canMakeDirectBill) {
                        return const PgEmptyState(
                          icon: LucideIcons.shieldAlert,
                          title: 'Direct Billing Restricted',
                          message:
                              'Your account does not have permission to generate direct bills.',
                        );
                      }

                      return _buildBillPanel(
                        user: liveUser,
                        config: liveConfig,
                        computation: _compute(liveUser),
                        scrollController: scrollController,
                        mutate: syncBoth,
                        onGenerate: () =>
                            _generateAndPrintBill(popSheetFirst: true),
                        onCloseSheet: () => Navigator.of(sheetCtx).pop(),
                      );
                    },
                  );
                },
              );
            },
          ),
        );
      },
    );
  }

  List<MenuItem> _filterItems(List<MenuItem> all) {
    final q = _searchQuery.trim().toLowerCase();
    return all.where((item) {
      if (_selectedCategoryId != null &&
          item.categoryId != _selectedCategoryId) {
        return false;
      }
      if (_dietaryFilter != null && item.dietaryType != _dietaryFilter) {
        return false;
      }
      if (q.isNotEmpty) {
        final inName = item.name.toLowerCase().contains(q);
        final inDesc = item.description.toLowerCase().contains(q);
        final inSku = item.sku.toLowerCase().contains(q);
        if (!inName && !inDesc && !inSku) return false;
      }
      return true;
    }).toList()
      ..sort((a, b) {
        final orderCmp = a.sortOrder.compareTo(b.sortOrder);
        if (orderCmp != 0) return orderCmp;
        return a.name.compareTo(b.name);
      });
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final config = ref.watch(restaurantConfigProvider);
    final categories =
        ref
            .watch(menuCategoriesProvider)
            .where((c) => c.isActive)
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final allItems = ref.watch(menuItemsProvider);

    _ensureGstDefault(config);

    final tokens = context.pgTokens;

    if (user == null || !user.permissions.canMakeDirectBill) {
      return ColoredBox(
        color: tokens.canvas,
        child: const PgEmptyState(
          icon: LucideIcons.shieldAlert,
          title: 'Direct Billing Restricted',
          message:
              'Your account does not have permission to generate direct counter or takeaway bills. Ask an Admin or Manager to enable "Direct Billing".',
        ),
      );
    }

    final filteredItems = _filterItems(allItems);
    final computation = _compute(user);

    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.f4): _FocusSearchIntent(),
        SingleActivator(LogicalKeyboardKey.keyP, control: true):
            _GenerateBillIntent(),
        SingleActivator(LogicalKeyboardKey.keyP, meta: true):
            _GenerateBillIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _FocusSearchIntent: CallbackAction<_FocusSearchIntent>(
            onInvoke: (_) {
              _searchFocusNode.requestFocus();
              return null;
            },
          ),
          _GenerateBillIntent: CallbackAction<_GenerateBillIntent>(
            onInvoke: (_) {
              _generateAndPrintBill();
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          child: ColoredBox(
            color: tokens.canvas,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= PgBreakpoints.tabletMin;
                if (isWide) {
                  final tier = PgBreakpoints.tierOfWidth(constraints.maxWidth);
                  final panelWidth = switch (tier) {
                    PgScreenTier.wideDesktop ||
                    PgScreenTier.laptop =>
                      (constraints.maxWidth * 0.32).clamp(360.0, 440.0),
                    _ => (constraints.maxWidth * 0.38).clamp(340.0, 380.0),
                  };
                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1680),
                      child: Row(
                        children: [
                          Expanded(
                            child: _buildMenuBrowser(
                              categories: categories,
                              items: filteredItems,
                            ),
                          ),
                          Container(
                            width: panelWidth,
                            decoration: BoxDecoration(
                              color: tokens.surfaceCard,
                              border: Border(
                                left: BorderSide(color: tokens.border),
                              ),
                            ),
                            child: _buildBillPanel(
                              user: user,
                              config: config,
                              computation: computation,
                              mutate: (fn) => setState(fn),
                              onGenerate: _generateAndPrintBill,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                // Phone layout: full-width grid + sticky bottom summary bar.
                return Column(
                  children: [
                    Expanded(
                      child: _buildMenuBrowser(
                        categories: categories,
                        items: filteredItems,
                        compact: true,
                      ),
                    ),
                    _buildPhoneBottomBar(computation),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMenuBrowser({
    required List<MenuCategory> categories,
    required List<MenuItem> items,
    bool compact = false,
  }) {
    final tokens = context.pgTokens;
    final hPad = compact ? AppSpacing.md : AppSpacing.lg;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            hPad,
            compact ? AppSpacing.md : AppSpacing.lg,
            hPad,
            AppSpacing.sm + 2,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (!compact) ...[
                    Text(
                      'Direct Bill',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.45,
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.lg),
                  ],
                  Expanded(
                    child: PgSearchField(
                      controller: _searchController,
                      focusNode: _searchFocusNode,
                      hintText: 'Search dishes, SKU... (F4)',
                      onChanged: (v) => setState(() => _searchQuery = v),
                    ),
                  ),
                  if (!compact) ...[
                    const SizedBox(width: AppSpacing.sm + 2),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.isDark
                            ? tokens.surfaceElevated.withValues(alpha: 0.5)
                            : tokens.surfaceCard,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: tokens.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.keyboard,
                            size: 13,
                            color: tokens.textSecondary,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Ctrl+P',
                            style: AppTextStyles.monoSmall.copyWith(
                              fontSize: 11,
                              color: tokens.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: AppSpacing.sm + 4),
              // Row 1: Category pills (horizontal scroll, compact inline pills).
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _FilterChipPill(
                      label: 'All Categories',
                      selected: _selectedCategoryId == null,
                      onTap: () => setState(() => _selectedCategoryId = null),
                    ),
                    for (final cat in categories) ...[
                      const SizedBox(width: 6),
                      _FilterChipPill(
                        label: cat.name,
                        selected: _selectedCategoryId == cat.id,
                        onTap: () => setState(
                          () => _selectedCategoryId =
                              _selectedCategoryId == cat.id ? null : cat.id,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm + 2),
              // Row 2: Recessed Apple segmented dietary filter + dish count.
              Row(
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: _DietarySegmentedControl(
                        selected: _dietaryFilter,
                        onChanged: (d) => setState(() => _dietaryFilter = d),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    '${items.length} ${items.length == 1 ? 'dish' : 'dishes'}',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textSecondary,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Divider(height: 1, thickness: 1, color: tokens.border),
        Expanded(
          child: items.isEmpty
              ? PgEmptyState(
                  icon: LucideIcons.utensilsCrossed,
                  title: 'No matching menu items',
                  message: 'Try clearing the search or category filters.',
                  actionLabel: 'Reset Filters',
                  onAction: () => setState(() {
                    _searchController.clear();
                    _searchQuery = '';
                    _selectedCategoryId = null;
                    _dietaryFilter = null;
                  }),
                )
              : LayoutBuilder(
                  builder: (context, gridConstraints) {
                    final w = gridConstraints.maxWidth;
                    final horizontalPad = compact
                        ? AppSpacing.md
                        : AppSpacing.lg;
                    final gap = PgScreenMetrics.gridGapFor(w);
                    final innerWidth = (w - (horizontalPad * 2)).clamp(
                      120.0,
                      double.infinity,
                    );
                    final int crossAxisCount;
                    final double mainAxisExtent;
                    if (w < PgBreakpoints.compactPhoneMax) {
                      crossAxisCount = w < 330 ? 1 : 2;
                      mainAxisExtent = crossAxisCount == 1 ? 118 : 140;
                    } else if (w < PgBreakpoints.tabletMin) {
                      crossAxisCount = 2;
                      mainAxisExtent = 140;
                    } else {
                      crossAxisCount = PgScreenMetrics.columnsFor(
                        innerWidth,
                        minTileWidth: 186,
                        minCols: 2,
                        maxCols: 5,
                        spacing: gap,
                      );
                      mainAxisExtent = 136;
                    }
                    return GridView.builder(
                      padding: EdgeInsets.all(horizontalPad),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        crossAxisSpacing: gap,
                        mainAxisSpacing: gap,
                        mainAxisExtent: mainAxisExtent,
                      ),
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final item = items[index];
                        final qtyInCart = _qtyInCartForMenuItem(item.id);
                        return _MenuQuickTile(
                          item: item,
                          qtyInCart: qtyInCart,
                          onTap: () => _onTapMenuItem(item),
                        );
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildPhoneBottomBar(BillComputation computation) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm + 4,
        AppSpacing.lg,
        AppSpacing.sm + 4,
      ),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        border: Border(top: BorderSide(color: tokens.border)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${computation.itemCount} ${computation.itemCount == 1 ? 'item' : 'items'} • ${_orderType == OrderType.takeaway ? 'Takeaway' : 'Counter'}',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 1),
                  PgAnimatedNumber(
                    value: computation.grandTotal,
                    formatter: (v) => PgFormatters.inr(v),
                    style: AppTextStyles.monoMedium.copyWith(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            PgButton(
              label: 'View Bill',
              icon: LucideIcons.receipt,
              onPressed: _openMobileBillSheet,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBillPanel({
    required UserAccount? user,
    required RestaurantConfig config,
    required BillComputation computation,
    required void Function(VoidCallback fn) mutate,
    required VoidCallback onGenerate,
    ScrollController? scrollController,
    VoidCallback? onCloseSheet,
  }) {
    final tokens = context.pgTokens;
    final insetBg = tokens.isDark
        ? tokens.surfaceElevated.withValues(alpha: 0.42)
        : tokens.canvas;
    final hasCustomerText = _customerNameController.text.trim().isNotEmpty ||
        _customerPhoneController.text.trim().isNotEmpty;
    final customerExpanded = _showCustomerFields ||
        _customerNameError != null ||
        _customerPhoneError != null ||
        hasCustomerText;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            onCloseSheet != null ? AppSpacing.md : AppSpacing.lg - 2,
            AppSpacing.sm + 2,
            AppSpacing.sm + 4,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Current Bill',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.35,
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '${computation.itemCount} items selected',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              if (_cart.isNotEmpty)
                PgAsyncInkWell(
                  onTap: () => mutate(() => _clearCartAndForm(config)),
                  borderRadius: BorderRadius.circular(8),
                  showProgressBar: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.trash2,
                          size: 14,
                          color: tokens.danger,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Clear',
                          style: TextStyle(
                            color: tokens.danger,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (onCloseSheet != null)
                PgAsyncIconButton(
                  tooltip: 'Close',
                  showSuccessFeedback: false,
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  onPressed: onCloseSheet,
                  icon: Icon(LucideIcons.x, size: 18, color: tokens.textSecondary),
                ),
            ],
          ),
        ),
        Divider(height: 1, thickness: 1, color: tokens.border),
        Expanded(
          child: ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            children: [
              // Order type toggle: Counter vs Takeaway (Apple segmented control).
              _SegmentedTrack(
                children: [
                  Expanded(
                    child: _SegmentedChoice(
                      label: 'Counter',
                      icon: LucideIcons.store,
                      selected: _orderType == OrderType.directCounter,
                      onTap: () => mutate(
                        () => _orderType = OrderType.directCounter,
                      ),
                    ),
                  ),
                  Expanded(
                    child: _SegmentedChoice(
                      label: 'Takeaway',
                      icon: LucideIcons.shoppingBag,
                      selected: _orderType == OrderType.takeaway,
                      onTap: () => mutate(() => _orderType = OrderType.takeaway),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),

              // Cart items placed directly below Order Type for fast scanning.
              if (_cart.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: AppSpacing.xl - 2,
                    horizontal: AppSpacing.lg,
                  ),
                  decoration: BoxDecoration(
                    color: insetBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        LucideIcons.shoppingBag,
                        size: 22,
                        color: tokens.textMuted,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Tap any dish to add to bill',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                )
              else
                AnimatedSize(
                  duration: PgMotion.duration(context, PgMotion.fast),
                  curve: PgMotion.emphasizedDecelerate,
                  alignment: Alignment.topCenter,
                  child: Container(
                    decoration: BoxDecoration(
                      color: insetBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (var i = 0; i < _cart.length; i++) ...[
                          PgFadeSlideIn(
                            key: ValueKey(
                              'cart_${_cart[i].menuItemId}_${_cart[i].variantName ?? ''}_${_cart[i].notes}',
                            ),
                            beginOffset: const Offset(10, 0),
                            duration: PgMotion.fast,
                            child: _CartLineRow(
                              item: _cart[i],
                              gstEnabled: _gstEnabled,
                              onDecrement: () =>
                                  mutate(() => _updateCartQty(i, -1)),
                              onIncrement: () =>
                                  mutate(() => _updateCartQty(i, 1)),
                              onRemove: () => mutate(() => _removeCartLine(i)),
                            ),
                          ),
                          if (i < _cart.length - 1)
                            Divider(
                              height: 1,
                              thickness: 1,
                              indent: 12,
                              endIndent: 12,
                              color: tokens.border,
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: AppSpacing.sm + 2),

              // Compact collapsible Customer details row.
              AnimatedSize(
                duration: PgMotion.duration(context, PgMotion.fast),
                curve: PgMotion.emphasizedDecelerate,
                alignment: Alignment.topCenter,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PgAsyncInkWell(
                      borderRadius: BorderRadius.circular(10),
                      showProgressBar: false,
                      onTap: () => mutate(
                        () => _showCustomerFields = !customerExpanded,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              customerExpanded
                                  ? LucideIcons.chevronDown
                                  : LucideIcons.userPlus,
                              size: 14,
                              color: customerExpanded
                                  ? tokens.primary
                                  : tokens.textSecondary,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                customerExpanded
                                    ? 'Customer Details'
                                    : 'Add Customer (optional)',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: customerExpanded
                                      ? tokens.textPrimary
                                      : tokens.textSecondary,
                                ),
                              ),
                            ),
                            if (!customerExpanded && hasCustomerText)
                              Flexible(
                                child: Text(
                                  _customerNameController.text.trim().isNotEmpty
                                      ? _customerNameController.text.trim()
                                      : _customerPhoneController.text.trim(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.caption.copyWith(
                                    color: tokens.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (customerExpanded) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _customerNameController,
                              maxLength: 80,
                              onChanged: (v) => setState(
                                () => _customerNameError =
                                    PgValidators.personNameOptional(v),
                              ),
                              buildCounter: (
                                _, {
                                required currentLength,
                                required isFocused,
                                maxLength,
                              }) => null,
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.textPrimary,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Customer (opt)',
                                errorText: _customerNameError,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.md,
                                  vertical: 10,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: TextField(
                              controller: _customerPhoneController,
                              keyboardType: TextInputType.phone,
                              maxLength: 20,
                              onChanged: (v) => setState(
                                () => _customerPhoneError =
                                    PgValidators.phoneOptional(v),
                              ),
                              buildCounter: (
                                _, {
                                required currentLength,
                                required isFocused,
                                maxLength,
                              }) => null,
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'[0-9+\-\s()]'),
                                ),
                              ],
                              style: AppTextStyles.monoSmall.copyWith(
                                color: tokens.textPrimary,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Phone (opt)',
                                errorText: _customerPhoneError,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.md,
                                  vertical: 10,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              // Shared GST / Discount / Payment controls.
              BillingOrderControls(
                computation: computation,
                canApplyDiscount: user?.permissions.canApplyDiscount ?? false,
                maxDiscountPercent: user?.permissions.maxDiscountPercent ?? 0,
                gstEnabled: _gstEnabled,
                onGstChanged: (v) => mutate(() => _gstEnabled = v),
                discountType: _discountType,
                discountController: _discountController,
                onDiscountTypeChanged: (t) => mutate(() {
                  if (t != _discountType) {
                    _discountType = t;
                    _discountValue = 0;
                    _discountController.clear();
                  }
                }),
                onDiscountValueChanged: (v) => mutate(() => _discountValue = v),
                paymentMode: _paymentMode,
                onPaymentModeChanged: (mode) => mutate(() {
                  _paymentMode = mode;
                  if (mode != PaymentMode.cash) {
                    _cashTendered = 0;
                    _cashTenderedController.clear();
                  }
                }),
                cashTenderedController: _cashTenderedController,
                onCashTenderedChanged: (v) => mutate(() => _cashTendered = v),
                splitCashController: _splitCashController,
                splitUpiController: _splitUpiController,
                splitCardController: _splitCardController,
                onSplitChanged: ({cash, upi, card}) => mutate(() {
                  if (cash != null) _splitCash = cash;
                  if (upi != null) _splitUpi = upi;
                  if (card != null) _splitCard = card;
                }),
              ),
              const SizedBox(height: AppSpacing.md),

              // Optional Takeaway KOT toggle (clean borderless inset row).
              PgAsyncInkWell(
                borderRadius: BorderRadius.circular(12),
                showProgressBar: false,
                onTap: () => mutate(() => _sendTakeawayKot = !_sendTakeawayKot),
                child: AnimatedContainer(
                  duration: PgMotion.duration(context, PgMotion.fast),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm + 2,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: _sendTakeawayKot ? tokens.primaryTint : insetBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Checkbox(
                        value: _sendTakeawayKot,
                        activeColor: tokens.primary,
                        checkColor: tokens.onPrimary,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                        onChanged: (v) =>
                            mutate(() => _sendTakeawayKot = v ?? false),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Send Takeaway KOT to Kitchen',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: _sendTakeawayKot
                                ? tokens.primary
                                : tokens.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Icon(
                        LucideIcons.chefHat,
                        size: 16,
                        color: _sendTakeawayKot
                            ? tokens.primary
                            : tokens.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.lg - 2,
          ),
          decoration: BoxDecoration(
            color: tokens.surfaceCard,
            border: Border(top: BorderSide(color: tokens.border)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        'Grand Total',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          color: tokens.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: PgAnimatedNumber(
                          value: computation.grandTotal,
                          formatter: (v) => PgFormatters.inr(v),
                          style: AppTextStyles.monoLarge.copyWith(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                            color: tokens.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm + 4),
                PgButton(
                  label: 'Generate & Print Bill',
                  icon: LucideIcons.printer,
                  expand: true,
                  isLoading: _isGenerating,
                  onPressed: computation.canFinalize ? onGenerate : null,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Shared GST, discount (RBAC-capped), totals, and payment controls reused by
/// both [DirectBillScreen] and `TableSettlementSheet`.
class BillingOrderControls extends StatelessWidget {
  const BillingOrderControls({
    super.key,
    required this.computation,
    required this.canApplyDiscount,
    required this.maxDiscountPercent,
    required this.gstEnabled,
    required this.onGstChanged,
    required this.discountType,
    required this.discountController,
    required this.onDiscountTypeChanged,
    required this.onDiscountValueChanged,
    required this.paymentMode,
    required this.onPaymentModeChanged,
    required this.cashTenderedController,
    required this.onCashTenderedChanged,
    required this.splitCashController,
    required this.splitUpiController,
    required this.splitCardController,
    required this.onSplitChanged,
  });

  final BillComputation computation;
  final bool canApplyDiscount;
  final double maxDiscountPercent;
  final bool gstEnabled;
  final ValueChanged<bool> onGstChanged;
  final DiscountType discountType;
  final TextEditingController discountController;
  final ValueChanged<DiscountType> onDiscountTypeChanged;
  final ValueChanged<double> onDiscountValueChanged;
  final PaymentMode paymentMode;
  final ValueChanged<PaymentMode> onPaymentModeChanged;
  final TextEditingController cashTenderedController;
  final ValueChanged<double> onCashTenderedChanged;
  final TextEditingController splitCashController;
  final TextEditingController splitUpiController;
  final TextEditingController splitCardController;
  final void Function({double? cash, double? upi, double? card}) onSplitChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final insetBg = tokens.isDark
        ? tokens.surfaceElevated.withValues(alpha: 0.42)
        : tokens.canvas;
    final pctLabel = (maxDiscountPercent - maxDiscountPercent.truncateToDouble())
                .abs() <
            0.005
        ? maxDiscountPercent.toStringAsFixed(0)
        : maxDiscountPercent.toStringAsFixed(1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // With GST / Without GST Apple segmented control.
        _SegmentedTrack(
          children: [
            Expanded(
              child: _SegmentedChoice(
                label: 'With GST',
                icon: LucideIcons.fileCheck2,
                selected: gstEnabled,
                onTap: () => onGstChanged(true),
              ),
            ),
            Expanded(
              child: _SegmentedChoice(
                label: 'Without GST',
                icon: LucideIcons.fileMinus2,
                selected: !gstEnabled,
                onTap: () => onGstChanged(false),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        // Discount controls (borderless inset card + 3-segment control).
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: insetBg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      'Discount',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      canApplyDiscount
                          ? 'Max cap: $pctLabel%'
                          : 'Role locked (0%)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: AppTextStyles.caption.copyWith(
                        color: canApplyDiscount
                            ? tokens.textSecondary
                            : tokens.danger,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              _DiscountSegmentControl(
                selectedType: discountType,
                canApplyDiscount: canApplyDiscount,
                onChanged: onDiscountTypeChanged,
              ),
              if (discountType != DiscountType.none) ...[
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  key: const ValueKey('billing_discount_input'),
                  controller: discountController,
                  enabled: canApplyDiscount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                  ],
                  style: AppTextStyles.mono.copyWith(color: tokens.textPrimary),
                  onChanged: (raw) =>
                      onDiscountValueChanged(double.tryParse(raw.trim()) ?? 0),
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
                const SizedBox(height: AppSpacing.sm),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm + 2,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: (canApplyDiscount
                            ? tokens.secondary
                            : tokens.danger)
                        .withValues(alpha: tokens.isDark ? 0.16 : 0.10),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons.alertTriangle,
                        size: 13,
                        color: canApplyDiscount
                            ? tokens.secondary
                            : tokens.danger,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          computation.discountValidationMessage!,
                          style: AppTextStyles.caption.copyWith(
                            color: canApplyDiscount
                                ? tokens.secondary
                                : tokens.danger,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // Live Totals Card (borderless inset card).
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: insetBg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              _MoneyLine('Subtotal', computation.subtotal),
              if (computation.discountAmount > 0)
                _MoneyLine(
                  'Discount',
                  -computation.discountAmount,
                  color: tokens.success,
                ),
              if (gstEnabled) ...[
                if (computation.discountAmount > 0)
                  _MoneyLine('Taxable Value', computation.taxableAmount),
                _MoneyLine('CGST', computation.cgstAmount),
                _MoneyLine('SGST', computation.sgstAmount),
              ] else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'GST',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                      Text(
                        '₹0.00 (Exempt)',
                        style: AppTextStyles.monoSmall.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Divider(height: 1, thickness: 1, color: tokens.border),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      'Total Payable',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: PgAnimatedNumber(
                        value: computation.grandTotal,
                        formatter: (v) => PgFormatters.inr(v),
                        style: AppTextStyles.monoMedium.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // Payment mode selection (recessed 4-segment Apple control).
        Text(
          'Payment Mode',
          style: TextStyle(
            fontSize: 12.5,
            color: tokens.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 7),
        _SegmentedTrack(
          children: [
            for (final mode in PaymentMode.values)
              Expanded(
                child: _PaymentModeChip(
                  mode: mode,
                  selected: paymentMode == mode,
                  onTap: () => onPaymentModeChanged(mode),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm + 4),

        if (paymentMode == PaymentMode.cash) ...[
          TextField(
            key: const ValueKey('billing_cash_tendered_input'),
            controller: cashTenderedController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
            ],
            style: AppTextStyles.mono.copyWith(color: tokens.textPrimary),
            onChanged: (raw) =>
                onCashTenderedChanged(double.tryParse(raw.trim()) ?? 0),
            decoration: const InputDecoration(
              labelText: 'Cash Tendered (₹)',
              prefixText: '₹ ',
              hintText: 'Leave blank for exact',
              isDense: true,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _QuickTenderButton(
                label: 'Exact',
                onTap: () {
                  final val = computation.grandTotal;
                  cashTenderedController.text = val.toStringAsFixed(2);
                  onCashTenderedChanged(val);
                },
              ),
              for (final preset in const [100, 200, 500, 1000, 2000])
                _QuickTenderButton(
                  label: '₹$preset',
                  onTap: () {
                    cashTenderedController.text = '$preset';
                    onCashTenderedChanged(preset.toDouble());
                  },
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm + 2),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: 9,
            ),
            decoration: BoxDecoration(
              color: (computation.cashShortfall > 0
                      ? tokens.danger
                      : tokens.success)
                  .withValues(alpha: tokens.isDark ? 0.16 : 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  computation.cashShortfall > 0 ? 'Shortfall' : 'Change Due',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: computation.cashShortfall > 0
                        ? tokens.danger
                        : tokens.success,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  PgFormatters.inr(
                    computation.cashShortfall > 0
                        ? computation.cashShortfall
                        : computation.changeDue,
                  ),
                  style: AppTextStyles.monoMedium.copyWith(
                    color: computation.cashShortfall > 0
                        ? tokens.danger
                        : tokens.success,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ] else if (paymentMode == PaymentMode.split) ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: splitCashController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                  ],
                  style: AppTextStyles.monoSmall.copyWith(
                    color: tokens.textPrimary,
                  ),
                  onChanged: (raw) => onSplitChanged(
                    cash: double.tryParse(raw.trim()) ?? 0,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Cash',
                    prefixText: '₹',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  controller: splitUpiController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                  ],
                  style: AppTextStyles.monoSmall.copyWith(
                    color: tokens.textPrimary,
                  ),
                  onChanged: (raw) => onSplitChanged(
                    upi: double.tryParse(raw.trim()) ?? 0,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'UPI',
                    prefixText: '₹',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  controller: splitCardController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                  ],
                  style: AppTextStyles.monoSmall.copyWith(
                    color: tokens.textPrimary,
                  ),
                  onChanged: (raw) => onSplitChanged(
                    card: double.tryParse(raw.trim()) ?? 0,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Card',
                    prefixText: '₹',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: 8,
            ),
            decoration: BoxDecoration(
              color: (computation.isSplitValid
                      ? tokens.success
                      : tokens.secondary)
                  .withValues(alpha: tokens.isDark ? 0.16 : 0.10),
              borderRadius: BorderRadius.circular(10),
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
                          ? tokens.success
                          : tokens.secondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  PgFormatters.inr(computation.splitSum),
                  style: AppTextStyles.monoSmall.copyWith(
                    color: computation.isSplitValid
                        ? tokens.success
                        : tokens.secondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: tokens.primaryTint,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(
                  paymentMode == PaymentMode.upi
                      ? LucideIcons.smartphone
                      : LucideIcons.creditCard,
                  size: 16,
                  color: tokens.primary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Collect ${PgFormatters.inr(computation.grandTotal)} via ${paymentMode.label}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: tokens.primary,
                      fontWeight: FontWeight.w600,
                    ),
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

/// Modal picker for menu items containing size variants and/or add-on modifiers.
Future<OrderLineItem?> showMenuItemOptionsSheet(
  BuildContext context, {
  required MenuItem item,
}) {
  final tokens = context.pgTokens;
  return showModalBottomSheet<OrderLineItem>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 640),
    backgroundColor: tokens.surfaceCard,
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      side: BorderSide(color: tokens.border),
    ),
    builder: (_) => _MenuItemOptionsSheet(item: item),
  );
}

class _MenuItemOptionsSheet extends StatefulWidget {
  const _MenuItemOptionsSheet({required this.item});

  final MenuItem item;

  @override
  State<_MenuItemOptionsSheet> createState() => _MenuItemOptionsSheetState();
}

class _MenuItemOptionsSheetState extends State<_MenuItemOptionsSheet> {
  MenuVariant? _selectedVariant;
  final Set<String> _selectedAddOnNames = {};
  final TextEditingController _notesController = TextEditingController();
  int _qty = 1;

  @override
  void initState() {
    super.initState();
    if (widget.item.variants.isNotEmpty) {
      _selectedVariant = widget.item.variants.first;
    }
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  double get _unitPrice => _selectedVariant?.price ?? widget.item.price;

  List<OrderAddOn> get _selectedAddOns => widget.item.addOns
      .where((a) => _selectedAddOnNames.contains(a.name))
      .map((a) => OrderAddOn(name: a.name, price: a.price))
      .toList();

  double get _lineTotal {
    final addOnSum = _selectedAddOns.fold<double>(0, (s, a) => s + a.price);
    return PgFormatters.roundMoney((_unitPrice + addOnSum) * _qty);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final insetBg = tokens.isDark
        ? tokens.surfaceElevated.withValues(alpha: 0.42)
        : tokens.canvas;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm + 2,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: AppSpacing.md),
                decoration: BoxDecoration(
                  color: tokens.borderStrong,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                PgVegIndicator(dietaryType: widget.item.dietaryType, size: 14),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    widget.item.name,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.35,
                      color: tokens.textPrimary,
                    ),
                  ),
                ),
                PgAsyncIconButton(
                  tooltip: 'Close',
                  showSuccessFeedback: false,
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(LucideIcons.x, size: 18, color: tokens.textSecondary),
                ),
              ],
            ),
            if (widget.item.description.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                widget.item.description,
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
            ],
            if (widget.item.variants.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.lg),
              Text(
                'Choose Variant',
                style: TextStyle(
                  fontSize: 13,
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              for (final variant in widget.item.variants)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: PgAsyncInkWell(
                    borderRadius: BorderRadius.circular(10),
                    showProgressBar: false,
                    onTap: () => setState(() => _selectedVariant = variant),
                    child: AnimatedContainer(
                      duration: PgMotion.duration(context, PgMotion.fast),
                      constraints: const BoxConstraints(minHeight: 44),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: _selectedVariant?.name == variant.name
                            ? tokens.primaryTint
                            : insetBg,
                        borderRadius: BorderRadius.circular(10),
                        border: _selectedVariant?.name == variant.name
                            ? Border.all(color: tokens.primary)
                            : Border.all(color: Colors.transparent),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _selectedVariant?.name == variant.name
                                ? LucideIcons.circleDot
                                : LucideIcons.circle,
                            size: 16,
                            color: _selectedVariant?.name == variant.name
                                ? tokens.primary
                                : tokens.textMuted,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              variant.name,
                              style: AppTextStyles.body.copyWith(
                                color: tokens.textPrimary,
                                fontWeight:
                                    _selectedVariant?.name == variant.name
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                          ),
                          Text(
                            PgFormatters.inr(variant.price),
                            style: AppTextStyles.monoSmall.copyWith(
                              color: tokens.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
            if (widget.item.addOns.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md + 4),
              Text(
                'Add-ons',
                style: TextStyle(
                  fontSize: 13,
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Material(
                color: insetBg,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var i = 0; i < widget.item.addOns.length; i++) ...[
                      Builder(
                        builder: (context) {
                          final addOn = widget.item.addOns[i];
                          final checked =
                              _selectedAddOnNames.contains(addOn.name);
                          return CheckboxListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm + 2,
                              vertical: 0,
                            ),
                            dense: true,
                            activeColor: tokens.primary,
                            checkColor: tokens.onPrimary,
                            title: Text(
                              addOn.name,
                              style: AppTextStyles.body.copyWith(
                                color: tokens.textPrimary,
                                fontSize: 13.5,
                              ),
                            ),
                            secondary: Text(
                              '+${PgFormatters.inr(addOn.price, trimZeroDecimals: true)}',
                              style: AppTextStyles.monoSmall.copyWith(
                                color: tokens.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            value: checked,
                            onChanged: (next) => setState(() {
                              if (next == true) {
                                _selectedAddOnNames.add(addOn.name);
                              } else {
                                _selectedAddOnNames.remove(addOn.name);
                              }
                            }),
                          );
                        },
                      ),
                      if (i < widget.item.addOns.length - 1)
                        Divider(
                          height: 1,
                          thickness: 1,
                          indent: 14,
                          endIndent: 14,
                          color: tokens.border,
                        ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _notesController,
              style: AppTextStyles.body.copyWith(color: tokens.textPrimary),
              decoration: const InputDecoration(
                labelText: 'Special Note (optional)',
                hintText: 'e.g. Less spicy, no onion',
                isDense: true,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: insetBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PgAsyncIconButton(
                        showSuccessFeedback: false,
                        constraints: const BoxConstraints(
                          minWidth: 36,
                          minHeight: 36,
                        ),
                        onPressed: _qty > 1 ? () => setState(() => _qty--) : null,
                        icon: const Icon(LucideIcons.minus, size: 16),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          '$_qty',
                          style: AppTextStyles.monoMedium.copyWith(
                            color: tokens.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      PgAsyncIconButton(
                        showSuccessFeedback: false,
                        constraints: const BoxConstraints(
                          minWidth: 36,
                          minHeight: 36,
                        ),
                        onPressed: () => setState(() => _qty++),
                        icon: const Icon(LucideIcons.plus, size: 16),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: PgButton(
                    label: 'Add • ${PgFormatters.inr(_lineTotal)}',
                    expand: true,
                    onPressed: () {
                      Navigator.of(context).pop(
                        OrderLineItem(
                          menuItemId: widget.item.id,
                          name: widget.item.name,
                          variantName: _selectedVariant?.name,
                          addOns: _selectedAddOns,
                          qty: _qty,
                          unitPrice: _unitPrice,
                          gstPercent: widget.item.gstPercent,
                          notes: _notesController.text.trim(),
                          dietaryType: widget.item.dietaryType,
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuQuickTile extends StatelessWidget {
  const _MenuQuickTile({
    required this.item,
    required this.qtyInCart,
    required this.onTap,
  });

  final MenuItem item;
  final int qtyInCart;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final disabled = !item.isAvailable;
    final hasOptions = item.variants.isNotEmpty || item.addOns.isNotEmpty;
    final selected = qtyInCart > 0;

    return Opacity(
      opacity: disabled ? 0.52 : 1,
      child: PgAsyncInkWell(
        onTap: disabled ? null : onTap,
        borderRadius: BorderRadius.circular(14),
        showProgressBar: false,
        child: AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.fast),
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: tokens.surfaceCard,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? tokens.primary : tokens.border,
              width: selected ? 1.5 : 1,
            ),
            boxShadow: tokens.isDark
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.03),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  PgVegIndicator(dietaryType: item.dietaryType, size: 13),
                  const Spacer(),
                  if (selected)
                    AnimatedSwitcher(
                      duration: PgMotion.duration(context, PgMotion.fast),
                      transitionBuilder: (child, anim) => ScaleTransition(
                        scale: CurvedAnimation(
                          parent: anim,
                          curve: PgMotion.springFastCurve,
                        ),
                        child: child,
                      ),
                      child: Container(
                        key: ValueKey<int>(qtyInCart),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.primary,
                          borderRadius: AppRadius.pillBorder,
                        ),
                        child: Text(
                          '×$qtyInCart',
                          style: AppTextStyles.monoSmall.copyWith(
                            color: tokens.onPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    )
                  else if (disabled)
                    Text(
                      'Out',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.danger,
                      ),
                    )
                  else if (hasOptions)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.isDark
                            ? tokens.surfaceElevated
                            : tokens.canvas,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Options',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Text(
                  item.name,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.25,
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.15,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          PgFormatters.inr(item.price, trimZeroDecimals: true),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.monoMedium.copyWith(
                            fontSize: 14.5,
                            color: tokens.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'GST ${item.gstPercent.toStringAsFixed(item.gstPercent % 1 == 0 ? 0 : 1)}%',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.monoSmall.copyWith(
                            color: tokens.textMuted,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!disabled)
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: selected ? tokens.primary : tokens.primaryTint,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        LucideIcons.plus,
                        size: 14,
                        color: selected ? tokens.onPrimary : tokens.primary,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CartLineRow extends StatelessWidget {
  const _CartLineRow({
    required this.item,
    required this.gstEnabled,
    required this.onDecrement,
    required this.onIncrement,
    required this.onRemove,
  });

  final OrderLineItem item;
  final bool gstEnabled;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: PgVegIndicator(dietaryType: item.dietaryType, size: 11),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      style: TextStyle(
                        fontSize: 13,
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (item.variantName != null && item.variantName!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(
                          item.variantName!,
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    if (item.addOns.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(
                          item.addOns.map((a) => '+${a.name}').join(', '),
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                PgFormatters.inr(item.lineSubtotal),
                textAlign: TextAlign.right,
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(width: 2),
              PgAsyncInkWell(
                onTap: onRemove,
                borderRadius: BorderRadius.circular(6),
                showProgressBar: false,
                child: SizedBox(
                  width: 26,
                  height: 26,
                  child: Icon(
                    LucideIcons.x,
                    size: 14,
                    color: tokens.textMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 19),
            child: Row(
              children: [
                Container(
                  height: 28,
                  decoration: BoxDecoration(
                    color: tokens.surfaceCard,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: tokens.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PgAsyncInkWell(
                        onTap: onDecrement,
                        borderRadius: const BorderRadius.horizontal(
                          left: Radius.circular(7),
                        ),
                        showProgressBar: false,
                        child: SizedBox(
                          width: 28,
                          height: 28,
                          child: Icon(
                            LucideIcons.minus,
                            size: 13,
                            color: tokens.textPrimary,
                          ),
                        ),
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 24),
                        child: Text(
                          '${item.qty}',
                          textAlign: TextAlign.center,
                          style: AppTextStyles.monoSmall.copyWith(
                            color: tokens.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      PgAsyncInkWell(
                        onTap: onIncrement,
                        borderRadius: const BorderRadius.horizontal(
                          right: Radius.circular(7),
                        ),
                        showProgressBar: false,
                        child: SizedBox(
                          width: 28,
                          height: 28,
                          child: Icon(
                            LucideIcons.plus,
                            size: 13,
                            color: tokens.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (gstEnabled)
                  Text(
                    '${item.gstPercent.toStringAsFixed(item.gstPercent % 1 == 0 ? 0 : 1)}% GST',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.monoSmall.copyWith(
                      color: tokens.textMuted,
                      fontSize: 10.5,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Color _contrastInkFor(Color bg, PgDesignTokens tokens) {
  return bg.computeLuminance() > 0.179
      ? tokens.onPrimary
      : const Color(0xFFFFFFFF);
}

class _FilterChipPill extends StatelessWidget {
  const _FilterChipPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final active = tokens.primary;
    final selectedInk = _contrastInkFor(active, tokens);
    return PgAsyncInkWell(
      borderRadius: AppRadius.pillBorder,
      showProgressBar: false,
      onTap: onTap,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? active : tokens.surfaceCard,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected ? active : tokens.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            color: selected ? selectedInk : tokens.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _DietarySegmentedControl extends StatelessWidget {
  const _DietarySegmentedControl({
    required this.selected,
    required this.onChanged,
  });

  final DietaryType? selected;
  final ValueChanged<DietaryType?> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final trackColor = tokens.isDark
        ? tokens.surfaceElevated.withValues(alpha: 0.55)
        : tokens.surfaceLowest;

    Widget segment({
      required String label,
      required DietaryType? value,
      Color? dotColor,
    }) {
      final isSelected = selected == value;
      return PgAsyncInkWell(
        borderRadius: BorderRadius.circular(7),
        showProgressBar: false,
        onTap: () => onChanged(value),
        child: AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.fast),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            color: isSelected ? tokens.surfaceCard : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            boxShadow: isSelected && !tokens.isDark
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 3,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dotColor != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: isSelected ? tokens.textPrimary : tokens.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          segment(label: 'All', value: null),
          segment(
            label: 'Veg',
            value: DietaryType.veg,
            dotColor: tokens.success,
          ),
          segment(
            label: 'Non-Veg',
            value: DietaryType.nonVeg,
            dotColor: tokens.danger,
          ),
          segment(
            label: 'Egg',
            value: DietaryType.egg,
            dotColor: tokens.secondary,
          ),
        ],
      ),
    );
  }
}

class _SegmentedTrack extends StatelessWidget {
  const _SegmentedTrack({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.isDark
            ? tokens.surfaceElevated.withValues(alpha: 0.55)
            : tokens.surfaceLowest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(children: children),
    );
  }
}

class _SegmentedChoice extends StatelessWidget {
  const _SegmentedChoice({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PgAsyncInkWell(
      borderRadius: BorderRadius.circular(7),
      showProgressBar: false,
      onTap: onTap,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? tokens.surfaceCard : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          boxShadow: selected && !tokens.isDark
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? tokens.primary : tokens.textSecondary,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  color: selected ? tokens.textPrimary : tokens.textSecondary,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PaymentModeChip extends StatelessWidget {
  const _PaymentModeChip({
    required this.mode,
    required this.selected,
    required this.onTap,
  });

  final PaymentMode mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final icon = switch (mode) {
      PaymentMode.cash => LucideIcons.banknote,
      PaymentMode.upi => LucideIcons.smartphone,
      PaymentMode.card => LucideIcons.creditCard,
      PaymentMode.split => LucideIcons.split,
    };

    return PgAsyncInkWell(
      borderRadius: BorderRadius.circular(7),
      showProgressBar: false,
      onTap: onTap,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? tokens.surfaceCard : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          boxShadow: selected && !tokens.isDark
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? tokens.primary : tokens.textSecondary,
            ),
            const SizedBox(height: 2),
            Text(
              mode.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected ? tokens.textPrimary : tokens.textSecondary,
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DiscountSegmentControl extends StatelessWidget {
  const _DiscountSegmentControl({
    required this.selectedType,
    required this.canApplyDiscount,
    required this.onChanged,
  });

  final DiscountType selectedType;
  final bool canApplyDiscount;
  final ValueChanged<DiscountType> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.isDark
            ? tokens.surfaceCard.withValues(alpha: 0.55)
            : tokens.surfaceLowest,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        children: [
          for (final type in DiscountType.values)
            Expanded(
              child: _DiscountSegmentItem(
                label: type == DiscountType.none
                    ? 'None'
                    : type == DiscountType.flatInr
                    ? '₹ Flat'
                    : '% Percent',
                selected: selectedType == type,
                enabled: canApplyDiscount || type == DiscountType.none,
                onTap: () => onChanged(type),
              ),
            ),
        ],
      ),
    );
  }
}

class _DiscountSegmentItem extends StatelessWidget {
  const _DiscountSegmentItem({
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
    final tokens = context.pgTokens;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: PgAsyncInkWell(
        borderRadius: BorderRadius.circular(7),
        showProgressBar: false,
        onTap: enabled ? onTap : null,
        child: AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.fast),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? tokens.surfaceCard : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            boxShadow: selected && !tokens.isDark
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 3,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: selected ? tokens.textPrimary : tokens.textSecondary,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickTenderButton extends StatelessWidget {
  const _QuickTenderButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PgAsyncInkWell(
      borderRadius: AppRadius.pillBorder,
      showProgressBar: false,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: tokens.surfaceCard,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(color: tokens.border),
        ),
        child: Text(
          label,
          style: AppTextStyles.monoSmall.copyWith(
            color: tokens.textPrimary,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _MoneyLine extends StatelessWidget {
  const _MoneyLine(this.label, this.amount, {this.color});

  final String label;
  final double amount;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                color: color ?? tokens.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          PgAnimatedNumber(
            value: amount,
            formatter: (v) => PgFormatters.inr(v),
            style: AppTextStyles.monoSmall.copyWith(
              color: color ?? tokens.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
