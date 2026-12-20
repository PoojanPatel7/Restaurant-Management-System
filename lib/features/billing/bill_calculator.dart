import 'dart:math' as math;

import '../../core/models/models.dart';
import '../../core/utils/formatters.dart';

/// Immutable result produced by [BillCalculator.compute].
class BillComputation {
  const BillComputation({
    required this.activeItems,
    required this.voidedItemCount,
    required this.itemCount,
    required this.subtotal,
    required this.discountType,
    required this.requestedDiscountValue,
    required this.effectiveDiscountValue,
    required this.discountAmount,
    required this.maxAllowedDiscountAmount,
    required this.maxAllowedDiscountPercent,
    required this.wasDiscountClamped,
    this.discountValidationMessage,
    required this.taxableAmount,
    required this.gstEnabled,
    required this.cgstAmount,
    required this.sgstAmount,
    required this.totalTax,
    required this.taxBreakdownByRate,
    required this.grandTotal,
    required this.paymentMode,
    required this.cashReceived,
    required this.changeDue,
    required this.cashShortfall,
    required this.paymentBreakdown,
    required this.splitSum,
    required this.splitDifference,
    required this.isSplitValid,
    required this.isPaymentValid,
    this.paymentValidationMessage,
  });

  /// Non-voided line items included in totals.
  final List<OrderLineItem> activeItems;

  /// Number of voided line items skipped from billing.
  final int voidedItemCount;

  /// Total unit quantity across [activeItems].
  final int itemCount;

  /// Pre-discount, pre-tax subtotal rounded to 2 decimals.
  final double subtotal;

  final DiscountType discountType;

  /// Raw discount value entered by the user before RBAC/bounds clamping.
  final double requestedDiscountValue;

  /// Effective discount value after clamping (`₹` for flat, `%` for percent).
  final double effectiveDiscountValue;

  /// Currency discount amount subtracted from [subtotal].
  final double discountAmount;

  /// Maximum flat discount allowed for the current subtotal & role cap.
  final double maxAllowedDiscountAmount;

  /// Effective max discount percentage (`0..100`) for the current user.
  final double maxAllowedDiscountPercent;

  /// `true` when the requested discount violated permission or range bounds.
  final bool wasDiscountClamped;

  /// Optional inline warning explaining discount clamping or denial.
  final String? discountValidationMessage;

  /// Post-discount taxable base (`subtotal - discountAmount`).
  final double taxableAmount;

  final bool gstEnabled;
  final double cgstAmount;
  final double sgstAmount;
  final double totalTax;

  /// Total tax per GST rate (e.g. `{5.0: 12.5, 18.0: 36.0}`).
  final Map<double, double> taxBreakdownByRate;

  /// Final payable total (`taxableAmount + totalTax`).
  final double grandTotal;

  final PaymentMode paymentMode;
  final double cashReceived;
  final double changeDue;
  final double cashShortfall;
  final Map<String, double> paymentBreakdown;
  final double splitSum;
  final double splitDifference;
  final bool isSplitValid;
  final bool isPaymentValid;
  final String? paymentValidationMessage;

  bool get canFinalize => activeItems.isNotEmpty && isPaymentValid;
}

/// Line item paired with its originating KOT metadata for settlement display.
class KotBillLineEntry {
  const KotBillLineEntry({
    required this.kotId,
    required this.kotNumber,
    required this.source,
    required this.status,
    required this.createdAt,
    required this.items,
  });

  final String kotId;
  final String kotNumber;
  final KotSource source;
  final KotStatus status;
  final DateTime createdAt;
  final List<OrderLineItem> items;

  double get activeSubtotal => PgFormatters.roundMoney(
    items
        .where((i) => !i.isVoided)
        .fold<double>(0, (s, i) => s + BillCalculator.safeItemSubtotal(i)),
  );
}

/// Pure, deterministic GST, discount, and payment calculator for PlateGrid Local.
abstract final class BillCalculator {
  /// Maximum rounding variance permitted between split tender sum and grand total.
  static const double splitTolerance = 0.05;

  /// Returns a non-negative, finite monetary value (0 on NaN/Infinity/negative).
  static double safeMoney(double value) =>
      value.isFinite && value > 0 ? value : 0.0;

  /// Computes a defensive, non-negative line subtotal for [item].
  static double safeItemSubtotal(OrderLineItem item) {
    if (item.isVoided || item.qty <= 0) return 0.0;
    final unit = safeMoney(item.unitPrice);
    final addOnsTotal = item.addOns.fold<double>(
      0.0,
      (sum, addOn) => sum + safeMoney(addOn.price),
    );
    return (unit + addOnsTotal) * item.qty;
  }

  /// Computes complete bill totals with proportional GST discount allocation.
  static BillComputation compute({
    required List<OrderLineItem> items,
    bool gstEnabled = true,
    DiscountType discountType = DiscountType.none,
    double discountValue = 0,
    bool canApplyDiscount = true,
    double maxDiscountPercent = 100,
    PaymentMode paymentMode = PaymentMode.cash,
    double cashReceived = 0,
    double splitCash = 0,
    double splitUpi = 0,
    double splitCard = 0,
  }) {
    final activeItems = items
        .where((item) => !item.isVoided && item.qty > 0)
        .toList(growable: false);
    final voidedItemCount = items.where((item) => item.isVoided).length;
    final itemCount = activeItems.fold<int>(0, (s, i) => s + i.qty);

    final subtotal = PgFormatters.roundMoney(
      math.max(
        0.0,
        activeItems.fold<double>(0, (sum, item) => sum + safeItemSubtotal(item)),
      ),
    );

    final finiteMaxPct = maxDiscountPercent.isFinite ? maxDiscountPercent : 0.0;
    final safeMaxPct = canApplyDiscount
        ? finiteMaxPct.clamp(0.0, 100.0).toDouble()
        : 0.0;
    final maxAllowedFlat = PgFormatters.roundMoney(
      subtotal * (safeMaxPct / 100.0),
    );

    final isDiscountFinite = discountValue.isFinite;
    final safeRequested = isDiscountFinite ? discountValue : 0.0;
    var effectiveDiscountValue = 0.0;
    var discountAmount = 0.0;
    var wasDiscountClamped = false;
    String? discountMessage;

    if (!isDiscountFinite && discountType != DiscountType.none) {
      wasDiscountClamped = true;
      discountMessage = 'Invalid discount value. Clamped to 0.';
    } else if (discountType != DiscountType.none && subtotal > 0) {
      if (!canApplyDiscount) {
        if (safeRequested > 0) {
          wasDiscountClamped = true;
        }
        discountMessage = 'Your role does not have permission to apply discounts.';
      } else if (discountType == DiscountType.flatInr) {
        if (safeRequested < 0) {
          effectiveDiscountValue = 0;
          wasDiscountClamped = true;
          discountMessage = 'Discount cannot be negative. Clamped to Rs. 0.00.';
        } else if (safeRequested > maxAllowedFlat + 0.0001) {
          effectiveDiscountValue = maxAllowedFlat;
          wasDiscountClamped = true;
          discountMessage = safeMaxPct < 100
              ? 'Capped at ${PgFormatters.inr(maxAllowedFlat)} (${_formatPct(safeMaxPct)}% max for your role).'
              : 'Discount cannot exceed subtotal (${PgFormatters.inr(subtotal)}).';
        } else {
          effectiveDiscountValue = PgFormatters.roundMoney(safeRequested);
        }
        discountAmount = effectiveDiscountValue.clamp(0.0, subtotal).toDouble();
      } else if (discountType == DiscountType.percent) {
        if (safeRequested < 0) {
          effectiveDiscountValue = 0;
          wasDiscountClamped = true;
          discountMessage = 'Discount % cannot be negative. Clamped to 0%.';
        } else if (safeRequested > safeMaxPct + 0.0001) {
          effectiveDiscountValue = safeMaxPct;
          wasDiscountClamped = true;
          discountMessage =
              'Capped at ${_formatPct(safeMaxPct)}% max for your role.';
        } else {
          effectiveDiscountValue = PgFormatters.roundMoney(safeRequested);
        }
        discountAmount = PgFormatters.roundMoney(
          subtotal * (effectiveDiscountValue / 100.0),
        );
        if (discountAmount > subtotal) {
          discountAmount = subtotal;
        }
      }
    } else if (discountType != DiscountType.none && !canApplyDiscount) {
      discountMessage = 'Your role does not have permission to apply discounts.';
    }

    final taxableAmount = PgFormatters.roundMoney(
      math.max(0.0, subtotal - discountAmount),
    );

    var cgstAmount = 0.0;
    var sgstAmount = 0.0;
    var totalTax = 0.0;
    final taxBreakdownByRate = <double, double>{};

    if (gstEnabled && taxableAmount > 0 && subtotal > 0) {
      final discountRatio = taxableAmount / subtotal;
      final rawBuckets = <double, double>{};
      var rawTotalTax = 0.0;

      for (final item in activeItems) {
        final rate = item.gstPercent.isFinite
            ? item.gstPercent.clamp(0.0, 100.0).toDouble()
            : 0.0;
        final itemTaxable = safeItemSubtotal(item) * discountRatio;
        final itemTax = itemTaxable * (rate / 100.0);
        rawTotalTax += itemTax;
        if (rate > 0) {
          rawBuckets[rate] = (rawBuckets[rate] ?? 0.0) + itemTax;
        }
      }

      final roundedTaxTotal = PgFormatters.roundMoney(math.max(0.0, rawTotalTax));
      cgstAmount = PgFormatters.roundMoney(roundedTaxTotal / 2.0);
      sgstAmount = PgFormatters.roundMoney(roundedTaxTotal - cgstAmount);
      totalTax = PgFormatters.roundMoney(cgstAmount + sgstAmount);

      final sortedRates = rawBuckets.keys.toList()..sort();
      for (final rate in sortedRates) {
        taxBreakdownByRate[rate] = PgFormatters.roundMoney(rawBuckets[rate]!);
      }
    }

    final grandTotal = PgFormatters.roundMoney(
      math.max(0.0, taxableAmount + totalTax),
    );

    // Payment validation & breakdown.
    final isCashNegativeOrInvalid = !cashReceived.isFinite || cashReceived < 0;
    final safeCashReceived = !isCashNegativeOrInvalid && cashReceived > 0
        ? PgFormatters.roundMoney(cashReceived)
        : 0.0;
    var changeDue = 0.0;
    var cashShortfall = 0.0;
    var splitSum = 0.0;
    var splitDifference = 0.0;
    var isSplitValid = true;
    var isPaymentValid = true;
    String? paymentMessage;
    Map<String, double> paymentBreakdown;

    switch (paymentMode) {
      case PaymentMode.cash:
        paymentBreakdown = {'cash': grandTotal};
        if (isCashNegativeOrInvalid) {
          cashShortfall = grandTotal;
          isPaymentValid = false;
          paymentMessage = 'Cash received cannot be negative.';
        } else if (safeCashReceived > 0) {
          if (safeCashReceived >= grandTotal) {
            changeDue = PgFormatters.roundMoney(safeCashReceived - grandTotal);
          } else {
            cashShortfall = PgFormatters.roundMoney(
              grandTotal - safeCashReceived,
            );
            isPaymentValid = false;
            paymentMessage =
                'Cash received is short by ${PgFormatters.inr(cashShortfall)}.';
          }
        }
      case PaymentMode.upi:
        paymentBreakdown = {'upi': grandTotal};
      case PaymentMode.card:
        paymentBreakdown = {'card': grandTotal};
      case PaymentMode.split:
        final hasInvalidSplit = !splitCash.isFinite ||
            !splitUpi.isFinite ||
            !splitCard.isFinite ||
            splitCash < 0 ||
            splitUpi < 0 ||
            splitCard < 0;
        final c = splitCash.isFinite && splitCash > 0
            ? PgFormatters.roundMoney(splitCash)
            : 0.0;
        final u = splitUpi.isFinite && splitUpi > 0
            ? PgFormatters.roundMoney(splitUpi)
            : 0.0;
        final k = splitCard.isFinite && splitCard > 0
            ? PgFormatters.roundMoney(splitCard)
            : 0.0;
        splitSum = PgFormatters.roundMoney(c + u + k);
        splitDifference = PgFormatters.roundMoney(grandTotal - splitSum);
        paymentBreakdown = {'cash': c, 'upi': u, 'card': k};
        if (hasInvalidSplit) {
          isSplitValid = false;
          isPaymentValid = false;
          paymentMessage = 'Split payment amounts cannot be negative.';
        } else {
          isSplitValid = splitDifference.abs() <= splitTolerance;
          if (!isSplitValid) {
            isPaymentValid = false;
            if (splitDifference > 0) {
              paymentMessage =
                  'Split is short by ${PgFormatters.inr(splitDifference)}.';
            } else {
              paymentMessage =
                  'Split exceeds total by ${PgFormatters.inr(splitDifference.abs())}.';
            }
          }
        }
    }

    return BillComputation(
      activeItems: activeItems,
      voidedItemCount: voidedItemCount,
      itemCount: itemCount,
      subtotal: subtotal,
      discountType: discountType,
      requestedDiscountValue: safeRequested,
      effectiveDiscountValue: effectiveDiscountValue,
      discountAmount: discountAmount,
      maxAllowedDiscountAmount: maxAllowedFlat,
      maxAllowedDiscountPercent: safeMaxPct,
      wasDiscountClamped: wasDiscountClamped,
      discountValidationMessage: discountMessage,
      taxableAmount: taxableAmount,
      gstEnabled: gstEnabled,
      cgstAmount: cgstAmount,
      sgstAmount: sgstAmount,
      totalTax: totalTax,
      taxBreakdownByRate: taxBreakdownByRate,
      grandTotal: grandTotal,
      paymentMode: paymentMode,
      cashReceived: safeCashReceived,
      changeDue: changeDue,
      cashShortfall: cashShortfall,
      paymentBreakdown: paymentBreakdown,
      splitSum: splitSum,
      splitDifference: splitDifference,
      isSplitValid: isSplitValid,
      isPaymentValid: isPaymentValid,
      paymentValidationMessage: paymentMessage,
    );
  }

  /// Creates a [BillModel] from a finalized [BillComputation].
  static BillModel buildBill({
    required String id,
    required String billNumber,
    required OrderType orderType,
    required BillComputation computation,
    required String createdByUserId,
    required String createdByName,
    DateTime? createdAt,
    String? sessionId,
    String? tableId,
    String? tableCode,
    String customerName = '',
    String customerPhone = '',
    String notes = '',
  }) {
    final effectiveCash = computation.paymentMode == PaymentMode.cash
        ? (computation.cashReceived > 0
              ? computation.cashReceived
              : computation.grandTotal)
        : (computation.paymentBreakdown['cash'] ?? 0.0);

    return BillModel(
      id: id,
      billNumber: billNumber,
      orderType: orderType,
      sessionId: sessionId,
      tableId: tableId,
      tableCode: tableCode,
      items: List<OrderLineItem>.unmodifiable(computation.activeItems),
      subtotal: computation.subtotal,
      gstEnabled: computation.gstEnabled,
      cgstAmount: computation.cgstAmount,
      sgstAmount: computation.sgstAmount,
      totalTax: computation.totalTax,
      discountType: computation.discountAmount > 0
          ? computation.discountType
          : DiscountType.none,
      discountValue: computation.discountAmount > 0
          ? computation.effectiveDiscountValue
          : 0,
      discountAmount: computation.discountAmount,
      grandTotal: computation.grandTotal,
      paymentMode: computation.paymentMode,
      paymentBreakdown: Map<String, double>.unmodifiable(
        computation.paymentBreakdown,
      ),
      cashReceived: effectiveCash,
      changeDue: computation.changeDue,
      createdByUserId: createdByUserId,
      createdByName: createdByName,
      createdAt: (createdAt ?? DateTime.now()).toUtc(),
      customerName: customerName.trim(),
      customerPhone: customerPhone.trim(),
      notes: notes.trim(),
    );
  }

  /// Extracts all non-voided line items across all non-voided [kots].
  static List<OrderLineItem> mergeKots(Iterable<KotOrder> kots) {
    final merged = <OrderLineItem>[];
    for (final kot in kots) {
      if (kot.status == KotStatus.voided) continue;
      for (final item in kot.items) {
        if (!item.isVoided && item.qty > 0) {
          merged.add(item);
        }
      }
    }
    return merged;
  }

  /// Groups non-voided KOTs chronologically for itemized table settlement display.
  static List<KotBillLineEntry> buildKotEntries(Iterable<KotOrder> kots) {
    final list = kots
        .where((k) => k.status != KotStatus.voided)
        .toList(growable: false)
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    return [
      for (final kot in list)
        KotBillLineEntry(
          kotId: kot.id,
          kotNumber: kot.kotNumber,
          source: kot.source,
          status: kot.status,
          createdAt: kot.createdAt,
          items: kot.items.toList(growable: false),
        ),
    ];
  }

  /// Computes a canonical cart-line identity key combining item, variant, add-ons, and note.
  static String cartLineKey({
    required String menuItemId,
    String? variantName,
    List<OrderAddOn> addOns = const [],
    String notes = '',
  }) {
    final sortedAddOns = addOns.map((a) => '${a.name}:${a.price}').toList()
      ..sort();
    return '$menuItemId|${variantName ?? ''}|${sortedAddOns.join(',')}|${notes.trim()}';
  }

  static String _formatPct(double value) {
    if ((value - value.truncateToDouble()).abs() < 0.005) {
      return value.toStringAsFixed(0);
    }
    return value.toStringAsFixed(1);
  }
}
