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
import 'widgets/direct_bill_catalog_pane.dart';
import 'widgets/direct_bill_checkout_pane.dart';
import 'widgets/direct_bill_header.dart';
import 'widgets/held_bills_sheet.dart';

export 'widgets/held_bills_sheet.dart'
    show
        DirectBillOrderChannel,
        HeldDirectBill,
        HeldDirectBillsNotifier,
        heldDirectBillsProvider;

class _FocusSearchIntent extends Intent {
  const _FocusSearchIntent();
}

class _GenerateBillIntent extends Intent {
  const _GenerateBillIntent();
}

/// Instant Counter / Takeaway / Delivery Direct Bill workspace with live GST,
/// RBAC-capped discounts, held bills, KOT dispatch, and anti-double-click
/// checkout dock.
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

  final PgActionGuard _actionGuard = PgActionGuard();

  String? _selectedCategoryId;
  bool _vegOnly = false;
  String _searchQuery = '';

  DirectBillOrderChannel _channel = DirectBillOrderChannel.counter;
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
  bool _isMobileSheetOpen = false;

  final List<OrderLineItem> _cart = [];
  VoidCallback? _unregisterSearchShortcut;
  VoidCallback? _unregisterPrintShortcut;
  VoidCallback? _modalSyncCallback;

  @override
  void initState() {
    super.initState();
    _unregisterSearchShortcut = PlateGridShortcutBus.registerSearch(() {
      if (mounted) _searchFocusNode.requestFocus();
    });
    _unregisterPrintShortcut = PlateGridShortcutBus.registerPrint(() {
      if (mounted) _triggerPayShortcut();
    });
  }

  @override
  void dispose() {
    _unregisterSearchShortcut?.call();
    _unregisterPrintShortcut?.call();
    _actionGuard.dispose();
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

  void _mutateBoth(VoidCallback fn) {
    setState(fn);
    _modalSyncCallback?.call();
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
    _mutateBoth(() {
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

  void _decrementSimpleMenuItem(MenuItem item) {
    final idx = _cart.lastIndexWhere(
      (e) =>
          e.menuItemId == item.id &&
          e.variantName == null &&
          e.addOns.isEmpty &&
          e.notes.isEmpty,
    );
    if (idx >= 0) {
      _updateCartQty(idx, -1);
    }
  }

  void _updateCartQty(int index, int delta) {
    _mutateBoth(() {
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
    _mutateBoth(() => _cart.removeAt(index));
  }

  void _clearCartAndForm(RestaurantConfig config) {
    _mutateBoth(() {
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
      _gstEnabled = config.gstEnabledByDefault;
    });
  }

  Future<void> _handleClearCartWithConfirm(RestaurantConfig config) async {
    if (_cart.isEmpty) return;
    if (_cart.length >= 2) {
      final confirmed = await PgConfirmDialog.show(
        context,
        title: 'Clear Current Bill?',
        message:
            'Remove all ${_cart.length} line items from this counter bill?',
        confirmLabel: 'Clear Cart',
        isDestructive: true,
      );
      if (!confirmed || !mounted) return;
    }
    _clearCartAndForm(config);
    if (mounted) {
      PgToast.info(
        context,
        'Bill cart cleared',
        dedupeKey: 'direct_bill_cleared',
      );
    }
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

  Future<void> _openCustomerPopover() async {
    final nameDraft = TextEditingController(text: _customerNameController.text);
    final phoneDraft = TextEditingController(
      text: _customerPhoneController.text,
    );
    String? nameErr;
    String? phoneErr;
    final saved = await showPgModalDialog<bool>(
      context: context,
      builder: (ctx) {
        final colors = ctx.pgColors;
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            backgroundColor: colors.surfaceContainer,
            shape: RoundedRectangleBorder(
              borderRadius: AppRadius.cardBorder,
              side: BorderSide(color: colors.outlineVariant),
            ),
            title: Text(
              'Customer Details (Optional)',
              style: AppTextStyles.h3.copyWith(color: colors.onSurface),
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameDraft,
                    autofocus: true,
                    maxLength: 80,
                    onChanged: (v) => setDialogState(
                      () => nameErr = PgValidators.personNameOptional(v),
                    ),
                    decoration: InputDecoration(
                      labelText: 'Customer Name',
                      hintText: 'Walk-in guest name',
                      errorText: nameErr,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: phoneDraft,
                    keyboardType: TextInputType.phone,
                    maxLength: 20,
                    onChanged: (v) => setDialogState(
                      () => phoneErr = PgValidators.phoneOptional(v),
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9+\-\s()]')),
                    ],
                    style: AppTextStyles.mono.copyWith(
                      color: colors.onSurface,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Phone Number',
                      hintText: '+91 98765 43210',
                      errorText: phoneErr,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              PgButton(
                label: 'Cancel',
                variant: PgButtonVariant.outline,
                compact: true,
                onPressed: () => Navigator.of(ctx).pop(false),
              ),
              PgButton(
                label: 'Save',
                compact: true,
                onPressed: () {
                  final nextNameErr = PgValidators.personNameOptional(
                    nameDraft.text,
                  );
                  final nextPhoneErr = PgValidators.phoneOptional(
                    phoneDraft.text,
                  );
                  if (nextNameErr != null || nextPhoneErr != null) {
                    setDialogState(() {
                      nameErr = nextNameErr;
                      phoneErr = nextPhoneErr;
                    });
                    return;
                  }
                  Navigator.of(ctx).pop(true);
                },
              ),
            ],
          ),
        );
      },
    );
    if (saved == true && mounted) {
      _mutateBoth(() {
        _customerNameController.text = nameDraft.text.trim();
        _customerPhoneController.text = phoneDraft.text.trim();
      });
    }
    nameDraft.dispose();
    phoneDraft.dispose();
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

  Future<void> _holdCurrentBill() async {
    if (_cart.isEmpty) return;
    final config = ref.read(restaurantConfigProvider);
    final held = HeldDirectBill(
      id: _uuid.v4(),
      createdAt: DateTime.now().toUtc(),
      channel: _channel,
      items: List<OrderLineItem>.unmodifiable(_cart),
      customerName: _customerNameController.text.trim(),
      customerPhone: _customerPhoneController.text.trim(),
      discountType: _discountType,
      discountValue: _discountValue,
      gstEnabled: _gstEnabled,
    );
    ref.read(heldDirectBillsProvider.notifier).holdBill(held);
    _clearCartAndForm(config);
    if (_isMobileSheetOpen && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    if (mounted) {
      final count = ref.read(heldDirectBillsProvider).length;
      PgToast.info(
        context,
        'Bill parked in Held ($count)',
        subtitle: '${held.channel.label} • ${held.itemCount} items',
        dedupeKey: 'direct_bill_held',
      );
    }
  }

  void _resumeHeldBill(HeldDirectBill held) {
    _mutateBoth(() {
      _cart
        ..clear()
        ..addAll(held.items);
      _channel = held.channel;
      _customerNameController.text = held.customerName;
      _customerPhoneController.text = held.customerPhone;
      _discountType = held.discountType;
      _discountValue = held.discountValue;
      _discountController.text = held.discountValue > 0
          ? held.discountValue.toStringAsFixed(
              held.discountValue % 1 == 0 ? 0 : 2,
            )
          : '';
      _gstEnabled = held.gstEnabled;
    });
    PgToast.info(
      context,
      'Resumed ${held.channel.label} bill',
      subtitle: '${held.itemCount} items restored',
      dedupeKey: 'direct_bill_resumed',
    );
  }

  Future<void> _printStandaloneKot() async {
    final user = ref.read(currentUserProvider);
    final config = ref.read(restaurantConfigProvider);
    if (user == null || !user.permissions.canMakeDirectBill) return;
    if (_cart.isEmpty) return;

    final activeItems = _cart
        .where((i) => !i.isVoided && i.qty > 0)
        .toList(growable: false);
    if (activeItems.isEmpty) return;

    try {
      final notifier = ref.read(appDataProvider.notifier);
      final now = DateTime.now().toUtc();
      final kot = await notifier.createKot(
        KotOrder(
          id: _uuid.v4(),
          kotNumber: '',
          source: KotSource.takeawayDirectBill,
          status: KotStatus.newOrder,
          items: List<OrderLineItem>.unmodifiable(activeItems),
          createdByUserId: user.id,
          createdByName: user.displayName,
          createdAt: now,
          updatedAt: now,
          notes: '${_channel.label} Direct Order',
        ),
      );
      if (!notifier.isCloudPaired) {
        await notifier.logEvent(
          category: AuditCategory.ordersKot,
          action: 'DIRECT_KOT_PRINTED',
          message:
              'Fired ${kot.kotNumber} for ${_channel.label} (${activeItems.length} lines).',
          metadata: {
            'kotId': kot.id,
            'kotNumber': kot.kotNumber,
            'channel': _channel.label,
          },
        );
      }
      if (!PgMotion.isTestEnvironment) {
        try {
          await BillPrinterService.printKotTickets(
            kots: [kot],
            table: TableModel(
              id: 'direct-${_channel.name}',
              code: _channel.label.toUpperCase(),
              name: _channel.label,
              zone: 'Counter',
              updatedAt: now,
            ),
            config: config,
          );
        } catch (_) {
          // Ignore unavailable OS spooler after dispatching KOT to KDS.
        }
      }
      if (mounted) {
        PgToast.success(
          context,
          'KOT ${kot.kotNumber} sent to kitchen',
          subtitle: '${_channel.label} • ${activeItems.length} items',
          dedupeKey: 'direct_kot_${kot.id}',
        );
      }
    } on SyncMutationException catch (e) {
      if (mounted) PgToast.error(context, e.message);
    } catch (_) {
      if (mounted) {
        PgToast.error(context, 'Could not print KOT. Please try again.');
      }
    }
  }

  void _triggerPayShortcut() {
    if (!mounted) return;
    final modalRoute = ModalRoute.of(context);
    if (modalRoute != null && !modalRoute.isCurrent && !_isMobileSheetOpen) {
      return;
    }
    if (_cart.isEmpty || _actionGuard.isLocked) return;
    final pending = _actionGuard.run<void>(
      () => _generateAndPrintBill(popSheetFirst: _isMobileSheetOpen),
      key: 'direct_bill_pay',
    );
    if (pending is Future<void>) {
      unawaited(pending);
    }
  }

  Future<void> _generateAndPrintBill({bool popSheetFirst = false}) async {
    final user = ref.read(currentUserProvider);
    final config = ref.read(restaurantConfigProvider);
    if (user == null || !user.permissions.canMakeDirectBill) return;

    final computation = _compute(user);
    final nameErr = PgValidators.personNameOptional(
      _customerNameController.text,
    );
    final phoneErr = PgValidators.phoneOptional(_customerPhoneController.text);
    if (nameErr != null || phoneErr != null) {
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

    try {
      final notifier = ref.read(appDataProvider.notifier);
      final isCloudPaired = notifier.isCloudPaired;
      final billNumber =
          isCloudPaired ? '' : await notifier.allocateNextBillNumber();
      final now = DateTime.now().toUtc();

      final bill = BillCalculator.buildBill(
        id: _uuid.v4(),
        billNumber: billNumber,
        orderType: _channel.billOrderType,
        computation: computation,
        createdByUserId: user.id,
        createdByName: user.displayName,
        createdAt: now,
        customerName: _customerNameController.text,
        customerPhone: _customerPhoneController.text,
        notes: _channel == DirectBillOrderChannel.delivery
            ? 'Delivery Order'
            : '',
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
              notes: '${_channel.label} for ${savedBill.billNumber}',
            ),
          );
          kotNumber = kot.kotNumber;
        } on SyncMutationException catch (e) {
          kotWarning =
              'Bill ${savedBill.billNumber} saved, but Takeaway KOT failed: ${e.message}';
        }
      }

      if (!isCloudPaired) {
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
            'channel': _channel.label,
            'gstEnabled': savedBill.gstEnabled,
            'grandTotal': savedBill.grandTotal,
            'kotNumber': ?kotNumber,
          },
        );
      }

      if (!mounted) return;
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
    } on SyncMutationException catch (e) {
      if (mounted) {
        PgToast.error(context, e.message);
      }
    } catch (_) {
      if (mounted) {
        PgToast.error(
          context,
          'Could not generate bill. Please try again.',
        );
      }
    }
  }

  Future<void> _openMobileBillSheet() async {
    final colors = context.pgColors;
    _isMobileSheetOpen = true;
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: colors.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          side: BorderSide(color: colors.outlineVariant),
        ),
        builder: (sheetCtx) {
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom,
            ),
            child: DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.92,
              minChildSize: 0.55,
              maxChildSize: 0.97,
              builder: (_, scrollController) {
                return Consumer(
                  builder: (_, sheetRef, _) {
                    final liveUser = sheetRef.watch(currentUserProvider);
                    final liveConfig = sheetRef.watch(restaurantConfigProvider);
                    return StatefulBuilder(
                      builder: (_, setModalState) {
                        _modalSyncCallback = () {
                          if (sheetCtx.mounted) setModalState(() {});
                        };
                        if (liveUser == null ||
                            !liveUser.permissions.canMakeDirectBill) {
                          return const PgEmptyState(
                            icon: LucideIcons.shieldAlert,
                            title: 'Direct Billing Restricted',
                            message:
                                'Your account does not have permission to generate direct bills.',
                          );
                        }

                        return _buildCheckoutPane(
                          user: liveUser,
                          config: liveConfig,
                          computation: _compute(liveUser),
                          scrollController: scrollController,
                          popOnPay: true,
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
    } finally {
      _isMobileSheetOpen = false;
      _modalSyncCallback = null;
    }
  }

  List<MenuItem> _filterItems(List<MenuItem> all) {
    final q = _searchQuery.trim().toLowerCase();
    return all.where((item) {
      if (_selectedCategoryId != null &&
          item.categoryId != _selectedCategoryId) {
        return false;
      }
      if (_vegOnly && item.dietaryType != DietaryType.veg) {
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

  Widget _buildCheckoutPane({
    required UserAccount? user,
    required RestaurantConfig config,
    required BillComputation computation,
    ScrollController? scrollController,
    bool popOnPay = false,
    VoidCallback? onCloseSheet,
  }) {
    return DirectBillCheckoutPane(
      channel: _channel,
      cart: _cart,
      computation: computation,
      currencySymbol: config.currencySymbol,
      canApplyDiscount: user?.permissions.canApplyDiscount ?? false,
      maxDiscountPercent: user?.permissions.maxDiscountPercent ?? 0,
      gstEnabled: _gstEnabled,
      discountType: _discountType,
      discountController: _discountController,
      paymentMode: _paymentMode,
      cashTenderedController: _cashTenderedController,
      splitCashController: _splitCashController,
      splitUpiController: _splitUpiController,
      splitCardController: _splitCardController,
      customerName: _customerNameController.text,
      customerPhone: _customerPhoneController.text,
      sendTakeawayKot: _sendTakeawayKot,
      actionGuard: _actionGuard,
      onUpdateQty: _updateCartQty,
      onRemoveLine: _removeCartLine,
      onClearCart: () => _handleClearCartWithConfirm(config),
      onEditCustomer: _openCustomerPopover,
      onGstChanged: (v) => _mutateBoth(() => _gstEnabled = v),
      onDiscountTypeChanged: (t) => _mutateBoth(() {
        if (t != _discountType) {
          _discountType = t;
          _discountValue = 0;
          _discountController.clear();
        }
      }),
      onDiscountValueChanged: (v) => _mutateBoth(() => _discountValue = v),
      onPaymentModeChanged: (mode) => _mutateBoth(() {
        _paymentMode = mode;
        if (mode != PaymentMode.cash) {
          _cashTendered = 0;
          _cashTenderedController.clear();
        }
      }),
      onCashTenderedChanged: (v) => _mutateBoth(() => _cashTendered = v),
      onSplitChanged: ({cash, upi, card}) => _mutateBoth(() {
        if (cash != null) _splitCash = cash;
        if (upi != null) _splitUpi = upi;
        if (card != null) _splitCard = card;
      }),
      onSendTakeawayKotChanged: (v) => _mutateBoth(() => _sendTakeawayKot = v),
      onHoldBill: _holdCurrentBill,
      onPrintKot: _printStandaloneKot,
      onPayAndPrint: () => _generateAndPrintBill(popSheetFirst: popOnPay),
      scrollController: scrollController,
      onCloseSheet: onCloseSheet,
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final config = ref.watch(restaurantConfigProvider);
    final heldBills = ref.watch(heldDirectBillsProvider);
    final categories =
        ref
            .watch(menuCategoriesProvider)
            .where((c) => c.isActive)
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final allItems = ref.watch(menuItemsProvider);

    _ensureGstDefault(config);

    final colors = context.pgColors;

    if (user == null || !user.permissions.canMakeDirectBill) {
      return ColoredBox(
        color: colors.surface,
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
    final nextBillNumber = PgFormatters.billNumber(config.nextBillSeq);

    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.f4): _FocusSearchIntent(),
        SingleActivator(LogicalKeyboardKey.slash): _FocusSearchIntent(),
        SingleActivator(LogicalKeyboardKey.enter, control: true):
            _GenerateBillIntent(),
        SingleActivator(LogicalKeyboardKey.enter, meta: true):
            _GenerateBillIntent(),
        SingleActivator(LogicalKeyboardKey.keyP, control: true):
            _GenerateBillIntent(),
        SingleActivator(LogicalKeyboardKey.keyP, meta: true):
            _GenerateBillIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _FocusSearchIntent: CallbackAction<_FocusSearchIntent>(
            onInvoke: (_) {
              final focusedWidget =
                  FocusManager.instance.primaryFocus?.context?.widget;
              if (focusedWidget is! EditableText) {
                _searchFocusNode.requestFocus();
              }
              return null;
            },
          ),
          _GenerateBillIntent: CallbackAction<_GenerateBillIntent>(
            onInvoke: (_) {
              _triggerPayShortcut();
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          child: ColoredBox(
            color: colors.surface,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListenableBuilder(
                  listenable: _actionGuard,
                  builder: (context, _) => DirectBillHeader(
                    nextBillNumber: nextBillNumber,
                    channel: _channel,
                    heldCount: heldBills.length,
                    isBusy: _actionGuard.isLocked,
                    onChannelChanged: (c) => _mutateBoth(() => _channel = c),
                    onOpenHeldBills: () {
                      showHeldBillsSheet(
                        context,
                        currencySymbol: config.currencySymbol,
                        onResume: _resumeHeldBill,
                      );
                    },
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final w = constraints.maxWidth;
                      final catalog = DirectBillCatalogPane(
                        searchController: _searchController,
                        searchFocusNode: _searchFocusNode,
                        vegOnly: _vegOnly,
                        categories: categories,
                        selectedCategoryId: _selectedCategoryId,
                        items: filteredItems,
                        currencySymbol: config.currencySymbol,
                        qtyForItem: _qtyInCartForMenuItem,
                        onSearchChanged: (v) => setState(() => _searchQuery = v),
                        onVegOnlyChanged: (v) => setState(() => _vegOnly = v),
                        onSelectCategory: (id) =>
                            setState(() => _selectedCategoryId = id),
                        onTapItem: _onTapMenuItem,
                        onLongPressItem: _decrementSimpleMenuItem,
                        onResetFilters: () => setState(() {
                          _searchController.clear();
                          _searchQuery = '';
                          _selectedCategoryId = null;
                          _vegOnly = false;
                        }),
                      );

                      if (w >= 760) {
                        final isDesktop = w >= 1060;
                        final catalogFlex = isDesktop ? 62 : 56;
                        final checkoutFlex = isDesktop ? 38 : 44;

                        return Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1680),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(flex: catalogFlex, child: catalog),
                                Expanded(
                                  flex: checkoutFlex,
                                  child: Padding(
                                    padding: EdgeInsets.fromLTRB(
                                      0,
                                      AppSpacing.md,
                                      isDesktop
                                          ? AppSpacing.lg
                                          : AppSpacing.md,
                                      AppSpacing.md,
                                    ),
                                    child: _buildCheckoutPane(
                                      user: user,
                                      config: config,
                                      computation: computation,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }

                      // Phone (< 760px): full-width 2-col catalog + thumb-zone PgFloatingCartBar
                      return Stack(
                        children: [
                          Positioned.fill(child: catalog),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: ListenableBuilder(
                              listenable: _actionGuard,
                              builder: (context, _) => PgFloatingCartBar(
                                key: const ValueKey(
                                  'direct_bill_floating_cart_bar',
                                ),
                                totalItems: computation.itemCount,
                                totalAmount: computation.grandTotal,
                                currencySymbol: config.currencySymbol,
                                actionLabel: 'REVIEW & PAY →',
                                isBusy: _actionGuard.isLocked,
                                onSummaryTap: _openMobileBillSheet,
                                onActionTap: _openMobileBillSheet,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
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

/// Shared GST, discount (RBAC-capped), totals, and payment controls reused by
/// `TableSettlementSheet`.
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
                  style: AppTextStyles.mono.copyWith(
                    color: tokens.textPrimary,
                    fontFeatures: AppTextStyles.tabular,
                  ),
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
                          fontFeatures: AppTextStyles.tabular,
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
            style: AppTextStyles.mono.copyWith(
              color: tokens.textPrimary,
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
                    fontFeatures: AppTextStyles.tabular,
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
                    fontFeatures: AppTextStyles.tabular,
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
                    fontFeatures: AppTextStyles.tabular,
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
                      fontFeatures: AppTextStyles.tabular,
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
