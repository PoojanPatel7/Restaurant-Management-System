import 'package:flutter/material.dart' show DateTimeRange;

import '../../core/models/models.dart';
import '../../core/utils/utils.dart';

/// Supported offline reporting date presets.
enum ReportDatePreset {
  today('Today'),
  yesterday('Yesterday'),
  last7Days('7 Days'),
  thisMonth('Month'),
  custom('Custom');

  const ReportDatePreset(this.label);
  final String label;
}

/// Inclusive local calendar date range used by [ReportsCalculator].
class ReportDateRange {
  const ReportDateRange({required this.start, required this.end});

  /// Inclusive start (`00:00:00.000` local time).
  final DateTime start;

  /// Inclusive end (`23:59:59.999` local time).
  final DateTime end;

  bool contains(DateTime timestamp) {
    final local = timestamp.toLocal();
    return !local.isBefore(start) && !local.isAfter(end);
  }

  String get displayLabel {
    final s = PgFormatters.date(start);
    final e = PgFormatters.date(end);
    return s == e ? s : '$s – $e';
  }

  static ReportDateRange resolve(
    ReportDatePreset preset, {
    DateTime? now,
    DateTimeRange? customRange,
  }) {
    final ref = (now ?? DateTime.now()).toLocal();
    DateTime dayStart(DateTime d) => DateTime(d.year, d.month, d.day);
    DateTime dayEnd(DateTime d) =>
        DateTime(d.year, d.month, d.day, 23, 59, 59, 999);

    return switch (preset) {
      ReportDatePreset.today => ReportDateRange(
        start: dayStart(ref),
        end: dayEnd(ref),
      ),
      ReportDatePreset.yesterday => ReportDateRange(
        start: dayStart(ref.subtract(const Duration(days: 1))),
        end: dayEnd(ref.subtract(const Duration(days: 1))),
      ),
      ReportDatePreset.last7Days => ReportDateRange(
        start: dayStart(ref.subtract(const Duration(days: 6))),
        end: dayEnd(ref),
      ),
      ReportDatePreset.thisMonth => ReportDateRange(
        start: DateTime(ref.year, ref.month, 1),
        end: dayEnd(ref),
      ),
      ReportDatePreset.custom => customRange == null
          ? ReportDateRange(start: dayStart(ref), end: dayEnd(ref))
          : ReportDateRange(
              start: dayStart(customRange.start.toLocal()),
              end: dayEnd(customRange.end.toLocal()),
            ),
    };
  }
}

/// Aggregated dish ranking item for Top 10 Dishes analytics.
class DishPerformance {
  const DishPerformance({
    required this.menuItemId,
    required this.name,
    required this.qty,
    required this.revenue,
    required this.sharePercent,
  });

  final String menuItemId;
  final String name;
  final int qty;
  final double revenue;
  final double sharePercent;
}

/// Channel sales breakdown across Dine-In Table, Direct Counter, and Takeaway.
class ChannelBreakdown {
  const ChannelBreakdown({
    this.tableCount = 0,
    this.tableTotal = 0,
    this.directCounterCount = 0,
    this.directCounterTotal = 0,
    this.takeawayCount = 0,
    this.takeawayTotal = 0,
  });

  final int tableCount;
  final double tableTotal;
  final int directCounterCount;
  final double directCounterTotal;
  final int takeawayCount;
  final double takeawayTotal;

  int get directAndTakeawayCount => directCounterCount + takeawayCount;
  double get directAndTakeawayTotal =>
      PgFormatters.roundMoney(directCounterTotal + takeawayTotal);
  double get grandTotal =>
      PgFormatters.roundMoney(tableTotal + directCounterTotal + takeawayTotal);
}

/// Payment tender reconciliation & expected cash drawer calculation.
class PaymentBreakdown {
  const PaymentBreakdown({
    this.cash = 0,
    this.upi = 0,
    this.card = 0,
    this.cashBillCount = 0,
    this.upiBillCount = 0,
    this.cardBillCount = 0,
    this.splitBillCount = 0,
    this.cashExpenses = 0,
    this.upiExpenses = 0,
    this.cardExpenses = 0,
    this.openingFloat = 0,
  });

  final double cash;
  final double upi;
  final double card;
  final int cashBillCount;
  final int upiBillCount;
  final int cardBillCount;
  final int splitBillCount;
  final double cashExpenses;
  final double upiExpenses;
  final double cardExpenses;
  final double openingFloat;

  double get totalCollected => PgFormatters.roundMoney(cash + upi + card);
  double get expectedCashInDrawer =>
      PgFormatters.roundMoney(openingFloat + cash - cashExpenses);
}

/// Separate GST vs Non-GST totals for Indian CA filing & exports.
class GstSplitSummary {
  const GstSplitSummary({
    this.gstBillCount = 0,
    this.gstSubtotal = 0,
    this.gstDiscount = 0,
    this.gstCgst = 0,
    this.gstSgst = 0,
    this.gstTotalTax = 0,
    this.gstGrandTotal = 0,
    this.nonGstBillCount = 0,
    this.nonGstSubtotal = 0,
    this.nonGstDiscount = 0,
    this.nonGstGrandTotal = 0,
  });

  final int gstBillCount;
  final double gstSubtotal;
  final double gstDiscount;
  final double gstCgst;
  final double gstSgst;
  final double gstTotalTax;
  final double gstGrandTotal;
  final int nonGstBillCount;
  final double nonGstSubtotal;
  final double nonGstDiscount;
  final double nonGstGrandTotal;
}

/// Complete offline financial & operational report snapshot.
class ReportSummary {
  const ReportSummary({
    required this.preset,
    required this.range,
    required this.grossSales,
    required this.netSales,
    required this.activeSubtotal,
    required this.voidedBillCount,
    required this.voidedAmount,
    required this.activeBillCount,
    required this.aov,
    required this.totalDiscounts,
    required this.totalCgst,
    required this.totalSgst,
    required this.totalTax,
    required this.channels,
    required this.gstSplit,
    required this.topDishes,
    required this.paymentBreakdown,
    required this.totalExpenses,
    required this.expenseCount,
    required this.expensesByCategory,
    required this.netProfit,
    required this.kotCount,
    required this.voidedKotCount,
    required this.auditEventCount,
    required this.billsInRange,
    required this.expensesInRange,
  });

  final ReportDatePreset preset;
  final ReportDateRange range;

  /// Sum of `grandTotal` across ALL bills in range (including voided bills).
  final double grossSales;

  /// Sum of `grandTotal` across non-voided bills in range.
  final double netSales;

  /// Sum of `subtotal` (before discounts/tax) across non-voided bills.
  final double activeSubtotal;

  final int voidedBillCount;
  final double voidedAmount;
  final int activeBillCount;

  /// Average order value (`netSales / activeBillCount`).
  final double aov;

  final double totalDiscounts;
  final double totalCgst;
  final double totalSgst;
  final double totalTax;
  final ChannelBreakdown channels;
  final GstSplitSummary gstSplit;
  final List<DishPerformance> topDishes;
  final PaymentBreakdown paymentBreakdown;
  final double totalExpenses;
  final int expenseCount;
  final Map<String, double> expensesByCategory;

  /// Operating Profit & Loss (`netSales - totalExpenses`).
  final double netProfit;

  final int kotCount;
  final int voidedKotCount;
  final int auditEventCount;
  final List<BillModel> billsInRange;
  final List<ExpenseItem> expensesInRange;

  int get totalBillCount => activeBillCount + voidedBillCount;
}

/// Pure, 100% offline financial & analytics calculator for PlateGrid Local.
abstract final class ReportsCalculator {
  static const List<String> defaultExpenseCategories = <String>[
    'Ingredients',
    'Dairy & Produce',
    'Staff Wages',
    'Utilities',
    'Packaging',
    'Maintenance',
    'Delivery',
    'General',
  ];

  static ReportSummary calculate({
    required List<BillModel> bills,
    List<KotOrder> kots = const [],
    List<ExpenseItem> expenses = const [],
    List<AuditLog> logs = const [],
    ReportDatePreset preset = ReportDatePreset.today,
    DateTimeRange? customRange,
    DateTime? now,
    double openingCashFloat = 0,
  }) {
    final range = ReportDateRange.resolve(
      preset,
      now: now,
      customRange: customRange,
    );

    final billsInRange = bills
        .where((b) => range.contains(b.createdAt))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final expensesInRange = expenses
        .where((e) => range.contains(e.date))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    final kotsInRange = kots.where((k) => range.contains(k.createdAt)).toList();
    final logsInRange = logs.where((l) => range.contains(l.timestamp)).toList();

    double grossSales = 0;
    double netSales = 0;
    double activeSubtotal = 0;
    double voidedAmount = 0;
    int voidedBillCount = 0;
    int activeBillCount = 0;
    double totalDiscounts = 0;
    double totalCgst = 0;
    double totalSgst = 0;
    double totalTax = 0;

    int tableCount = 0;
    double tableTotal = 0;
    int directCounterCount = 0;
    double directCounterTotal = 0;
    int takeawayCount = 0;
    double takeawayTotal = 0;

    int gstBillCount = 0;
    double gstSubtotal = 0;
    double gstDiscount = 0;
    double gstCgst = 0;
    double gstSgst = 0;
    double gstTotalTax = 0;
    double gstGrandTotal = 0;

    int nonGstBillCount = 0;
    double nonGstSubtotal = 0;
    double nonGstDiscount = 0;
    double nonGstGrandTotal = 0;

    double cashSales = 0;
    double upiSales = 0;
    double cardSales = 0;
    int cashBillCount = 0;
    int upiBillCount = 0;
    int cardBillCount = 0;
    int splitBillCount = 0;

    final dishAccum = <String, _DishAccum>{};

    for (final bill in billsInRange) {
      grossSales += bill.grandTotal;
      if (bill.isVoided) {
        voidedBillCount += 1;
        voidedAmount += bill.grandTotal;
        continue;
      }

      activeBillCount += 1;
      netSales += bill.grandTotal;
      activeSubtotal += bill.subtotal;
      totalDiscounts += bill.discountAmount;
      totalCgst += bill.cgstAmount;
      totalSgst += bill.sgstAmount;
      totalTax += bill.totalTax;

      switch (bill.orderType) {
        case OrderType.table:
          tableCount += 1;
          tableTotal += bill.grandTotal;
        case OrderType.directCounter:
          directCounterCount += 1;
          directCounterTotal += bill.grandTotal;
        case OrderType.takeaway:
          takeawayCount += 1;
          takeawayTotal += bill.grandTotal;
      }

      if (bill.gstEnabled) {
        gstBillCount += 1;
        gstSubtotal += bill.subtotal;
        gstDiscount += bill.discountAmount;
        gstCgst += bill.cgstAmount;
        gstSgst += bill.sgstAmount;
        gstTotalTax += bill.totalTax;
        gstGrandTotal += bill.grandTotal;
      } else {
        nonGstBillCount += 1;
        nonGstSubtotal += bill.subtotal;
        nonGstDiscount += bill.discountAmount;
        nonGstGrandTotal += bill.grandTotal;
      }

      switch (bill.paymentMode) {
        case PaymentMode.cash:
          cashBillCount += 1;
          cashSales += bill.grandTotal;
        case PaymentMode.upi:
          upiBillCount += 1;
          upiSales += bill.grandTotal;
        case PaymentMode.card:
          cardBillCount += 1;
          cardSales += bill.grandTotal;
        case PaymentMode.split:
          splitBillCount += 1;
          double splitCash = 0;
          double splitUpi = 0;
          double splitCard = 0;
          for (final entry in bill.paymentBreakdown.entries) {
            final key = entry.key.trim().toLowerCase();
            final val = entry.value;
            if (val <= 0) continue;
            if (key == 'cash') {
              splitCash += val;
            } else if (key == 'upi') {
              splitUpi += val;
            } else if (key == 'card') {
              splitCard += val;
            }
          }
          final decomposedSum = splitCash + splitUpi + splitCard;
          if (decomposedSum > 0) {
            cashSales += splitCash;
            upiSales += splitUpi;
            cardSales += splitCard;
          } else {
            // Fallback if an imported split bill omitted its tender breakdown.
            cashSales += bill.grandTotal;
          }
      }

      for (final item in bill.items) {
        if (item.isVoided || item.qty <= 0) continue;
        final key = item.menuItemId.trim().isNotEmpty
            ? item.menuItemId.trim()
            : item.name.trim().toLowerCase();
        final entry = dishAccum.putIfAbsent(
          key,
          () => _DishAccum(
            menuItemId: item.menuItemId.trim().isNotEmpty
                ? item.menuItemId.trim()
                : key,
            name: item.name.trim().isEmpty ? 'Unnamed Item' : item.name.trim(),
          ),
        );
        entry.qty += item.qty;
        entry.revenue += item.lineSubtotal;
      }
    }

    final totalDishRevenue = dishAccum.values.fold<double>(
      0,
      (sum, d) => sum + d.revenue,
    );
    final sortedDishes = dishAccum.values.toList()
      ..sort((a, b) {
        final byRev = b.revenue.compareTo(a.revenue);
        if (byRev != 0) return byRev;
        final byQty = b.qty.compareTo(a.qty);
        if (byQty != 0) return byQty;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final topDishes = sortedDishes
        .take(10)
        .map(
          (d) => DishPerformance(
            menuItemId: d.menuItemId,
            name: d.name,
            qty: d.qty,
            revenue: PgFormatters.roundMoney(d.revenue),
            sharePercent: totalDishRevenue <= 0
                ? 0
                : PgFormatters.roundMoney((d.revenue / totalDishRevenue) * 100),
          ),
        )
        .toList();

    double totalExpenses = 0;
    double cashExpenses = 0;
    double upiExpenses = 0;
    double cardExpenses = 0;
    final categoryTotals = <String, double>{};

    for (final exp in expensesInRange) {
      totalExpenses += exp.amount;
      switch (exp.paymentMode) {
        case PaymentMode.cash:
          cashExpenses += exp.amount;
        case PaymentMode.upi:
          upiExpenses += exp.amount;
        case PaymentMode.card:
          cardExpenses += exp.amount;
        case PaymentMode.split:
          cashExpenses += exp.amount;
      }
      final cat = exp.category.trim().isEmpty ? 'General' : exp.category.trim();
      categoryTotals[cat] = PgFormatters.roundMoney(
        (categoryTotals[cat] ?? 0) + exp.amount,
      );
    }

    final sortedCategories = categoryTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final expensesByCategory = <String, double>{
      for (final e in sortedCategories) e.key: e.value,
    };

    final roundedGross = PgFormatters.roundMoney(grossSales);
    final roundedNet = PgFormatters.roundMoney(netSales);
    final roundedExpenses = PgFormatters.roundMoney(totalExpenses);
    final aov = activeBillCount == 0
        ? 0.0
        : PgFormatters.roundMoney(roundedNet / activeBillCount);

    return ReportSummary(
      preset: preset,
      range: range,
      grossSales: roundedGross,
      netSales: roundedNet,
      activeSubtotal: PgFormatters.roundMoney(activeSubtotal),
      voidedBillCount: voidedBillCount,
      voidedAmount: PgFormatters.roundMoney(voidedAmount),
      activeBillCount: activeBillCount,
      aov: aov,
      totalDiscounts: PgFormatters.roundMoney(totalDiscounts),
      totalCgst: PgFormatters.roundMoney(totalCgst),
      totalSgst: PgFormatters.roundMoney(totalSgst),
      totalTax: PgFormatters.roundMoney(totalTax),
      channels: ChannelBreakdown(
        tableCount: tableCount,
        tableTotal: PgFormatters.roundMoney(tableTotal),
        directCounterCount: directCounterCount,
        directCounterTotal: PgFormatters.roundMoney(directCounterTotal),
        takeawayCount: takeawayCount,
        takeawayTotal: PgFormatters.roundMoney(takeawayTotal),
      ),
      gstSplit: GstSplitSummary(
        gstBillCount: gstBillCount,
        gstSubtotal: PgFormatters.roundMoney(gstSubtotal),
        gstDiscount: PgFormatters.roundMoney(gstDiscount),
        gstCgst: PgFormatters.roundMoney(gstCgst),
        gstSgst: PgFormatters.roundMoney(gstSgst),
        gstTotalTax: PgFormatters.roundMoney(gstTotalTax),
        gstGrandTotal: PgFormatters.roundMoney(gstGrandTotal),
        nonGstBillCount: nonGstBillCount,
        nonGstSubtotal: PgFormatters.roundMoney(nonGstSubtotal),
        nonGstDiscount: PgFormatters.roundMoney(nonGstDiscount),
        nonGstGrandTotal: PgFormatters.roundMoney(nonGstGrandTotal),
      ),
      topDishes: topDishes,
      paymentBreakdown: PaymentBreakdown(
        cash: PgFormatters.roundMoney(cashSales),
        upi: PgFormatters.roundMoney(upiSales),
        card: PgFormatters.roundMoney(cardSales),
        cashBillCount: cashBillCount,
        upiBillCount: upiBillCount,
        cardBillCount: cardBillCount,
        splitBillCount: splitBillCount,
        cashExpenses: PgFormatters.roundMoney(cashExpenses),
        upiExpenses: PgFormatters.roundMoney(upiExpenses),
        cardExpenses: PgFormatters.roundMoney(cardExpenses),
        openingFloat: PgFormatters.roundMoney(openingCashFloat),
      ),
      totalExpenses: roundedExpenses,
      expenseCount: expensesInRange.length,
      expensesByCategory: expensesByCategory,
      netProfit: PgFormatters.roundMoney(roundedNet - roundedExpenses),
      kotCount: kotsInRange.length,
      voidedKotCount: kotsInRange
          .where((k) => k.status == KotStatus.voided)
          .length,
      auditEventCount: logsInRange.length,
      billsInRange: billsInRange,
      expensesInRange: expensesInRange,
    );
  }

  /// Generates an itemized GST & Non-GST CSV suitable for Indian CA filing.
  static String buildGstCaCsv(
    ReportSummary summary, {
    required RestaurantConfig config,
    List<BillModel>? bills,
  }) {
    final sourceBills = bills ?? summary.billsInRange;
    const headers = <String>[
      'Bill Number',
      'Date',
      'Time',
      'Order Type',
      'Table',
      'GST Type',
      'GSTIN',
      'Customer Name',
      'Customer Phone',
      'Subtotal',
      'Discount Type',
      'Discount Amount',
      'Taxable Value',
      'CGST',
      'SGST',
      'Total Tax',
      'Grand Total',
      'Payment Mode',
      'Cash Tender',
      'UPI Tender',
      'Card Tender',
      'Status',
      'Void Reason',
      'Cashier',
    ];

    final rows = sourceBills.map((b) {
      final (cash, upi, card) = _tenderBucketsForBill(b);
      final taxable = PgFormatters.roundMoney(
        (b.subtotal - b.discountAmount).clamp(0, double.infinity).toDouble(),
      );
      return <Object?>[
        b.billNumber,
        PgFormatters.isoDateOnly(b.createdAt),
        PgFormatters.time24(b.createdAt),
        b.orderType.label,
        b.tableCode ?? '',
        b.gstEnabled ? 'GST' : 'NON-GST',
        b.gstEnabled ? config.gstin : '',
        b.customerName,
        b.customerPhone,
        b.subtotal.toStringAsFixed(2),
        b.discountType.wireValue,
        b.discountAmount.toStringAsFixed(2),
        taxable.toStringAsFixed(2),
        b.cgstAmount.toStringAsFixed(2),
        b.sgstAmount.toStringAsFixed(2),
        b.totalTax.toStringAsFixed(2),
        b.grandTotal.toStringAsFixed(2),
        b.paymentMode.label,
        cash.toStringAsFixed(2),
        upi.toStringAsFixed(2),
        card.toStringAsFixed(2),
        b.isVoided ? 'VOIDED' : 'ACTIVE',
        b.voidReason,
        b.createdByName,
      ];
    }).toList();

    return CsvJsonUtils.toCsv(headers, rows);
  }

  /// Generates a structured CA filing JSON payload containing summary + GST/Non-GST bills.
  static String buildGstCaJson(
    ReportSummary summary, {
    required RestaurantConfig config,
    List<BillModel>? bills,
  }) {
    final sourceBills = bills ?? summary.billsInRange;
    final gstBills = sourceBills.where((b) => b.gstEnabled).toList();
    final nonGstBills = sourceBills.where((b) => !b.gstEnabled).toList();

    final payload = <String, dynamic>{
      'reportType': 'PLATEGRID_CA_GST_EXPORT',
      'generatedAt': DateTime.now().toUtc().toIso8601String(),
      'restaurant': {
        'name': config.name,
        'address': config.address,
        'phone': config.phone,
        'gstin': config.gstin,
        'currency': config.currencySymbol,
      },
      'period': {
        'preset': summary.preset.name,
        'start': summary.range.start.toIso8601String(),
        'end': summary.range.end.toIso8601String(),
        'label': summary.range.displayLabel,
      },
      'summary': {
        'grossSales': summary.grossSales,
        'netSales': summary.netSales,
        'activeSubtotal': summary.activeSubtotal,
        'voidedBillCount': summary.voidedBillCount,
        'voidedAmount': summary.voidedAmount,
        'activeBillCount': summary.activeBillCount,
        'aov': summary.aov,
        'totalDiscounts': summary.totalDiscounts,
        'totalCgst': summary.totalCgst,
        'totalSgst': summary.totalSgst,
        'totalTax': summary.totalTax,
        'totalExpenses': summary.totalExpenses,
        'netProfit': summary.netProfit,
      },
      'gstSplit': {
        'gst': {
          'billCount': summary.gstSplit.gstBillCount,
          'subtotal': summary.gstSplit.gstSubtotal,
          'discount': summary.gstSplit.gstDiscount,
          'cgst': summary.gstSplit.gstCgst,
          'sgst': summary.gstSplit.gstSgst,
          'totalTax': summary.gstSplit.gstTotalTax,
          'grandTotal': summary.gstSplit.gstGrandTotal,
        },
        'nonGst': {
          'billCount': summary.gstSplit.nonGstBillCount,
          'subtotal': summary.gstSplit.nonGstSubtotal,
          'discount': summary.gstSplit.nonGstDiscount,
          'grandTotal': summary.gstSplit.nonGstGrandTotal,
        },
      },
      'channels': {
        'table': {
          'count': summary.channels.tableCount,
          'total': summary.channels.tableTotal,
        },
        'directCounter': {
          'count': summary.channels.directCounterCount,
          'total': summary.channels.directCounterTotal,
        },
        'takeaway': {
          'count': summary.channels.takeawayCount,
          'total': summary.channels.takeawayTotal,
        },
      },
      'paymentReconciliation': {
        'openingFloat': summary.paymentBreakdown.openingFloat,
        'cashSales': summary.paymentBreakdown.cash,
        'upiSales': summary.paymentBreakdown.upi,
        'cardSales': summary.paymentBreakdown.card,
        'cashExpenses': summary.paymentBreakdown.cashExpenses,
        'expectedCashInDrawer': summary.paymentBreakdown.expectedCashInDrawer,
      },
      'gstBills': gstBills.map((b) => b.toJson()).toList(),
      'nonGstBills': nonGstBills.map((b) => b.toJson()).toList(),
      'expenses': summary.expensesInRange.map((e) => e.toJson()).toList(),
    };

    return CsvJsonUtils.prettyJson(payload);
  }

  /// Generates a concise P&L and sales summary CSV for owners/accountants.
  static String buildSalesSummaryCsv(
    ReportSummary summary, {
    required RestaurantConfig config,
  }) {
    const headers = <String>['Section', 'Metric', 'Count', 'Amount'];
    final rows = <List<Object?>>[
      ['Header', config.name, '', summary.range.displayLabel],
      ['Header', 'GSTIN', '', config.gstin],
      [
        'Sales',
        'Gross Sales (incl. Voided)',
        summary.totalBillCount,
        summary.grossSales.toStringAsFixed(2),
      ],
      [
        'Sales',
        'Voided Bills',
        summary.voidedBillCount,
        summary.voidedAmount.toStringAsFixed(2),
      ],
      [
        'Sales',
        'Net Sales',
        summary.activeBillCount,
        summary.netSales.toStringAsFixed(2),
      ],
      [
        'Sales',
        'Average Order Value (AOV)',
        summary.activeBillCount,
        summary.aov.toStringAsFixed(2),
      ],
      [
        'Sales',
        'Total Discounts',
        '',
        summary.totalDiscounts.toStringAsFixed(2),
      ],
      ['Tax', 'CGST Collected', '', summary.totalCgst.toStringAsFixed(2)],
      ['Tax', 'SGST Collected', '', summary.totalSgst.toStringAsFixed(2)],
      ['Tax', 'Total GST', '', summary.totalTax.toStringAsFixed(2)],
      [
        'Tax Split',
        'GST Bills',
        summary.gstSplit.gstBillCount,
        summary.gstSplit.gstGrandTotal.toStringAsFixed(2),
      ],
      [
        'Tax Split',
        'Non-GST Bills',
        summary.gstSplit.nonGstBillCount,
        summary.gstSplit.nonGstGrandTotal.toStringAsFixed(2),
      ],
      [
        'Channel',
        'Dine-In Table Bills',
        summary.channels.tableCount,
        summary.channels.tableTotal.toStringAsFixed(2),
      ],
      [
        'Channel',
        'Direct Counter Bills',
        summary.channels.directCounterCount,
        summary.channels.directCounterTotal.toStringAsFixed(2),
      ],
      [
        'Channel',
        'Takeaway Bills',
        summary.channels.takeawayCount,
        summary.channels.takeawayTotal.toStringAsFixed(2),
      ],
      [
        'Drawer',
        'Opening Float',
        '',
        summary.paymentBreakdown.openingFloat.toStringAsFixed(2),
      ],
      [
        'Drawer',
        'Cash Sales',
        summary.paymentBreakdown.cashBillCount,
        summary.paymentBreakdown.cash.toStringAsFixed(2),
      ],
      [
        'Drawer',
        'UPI Sales',
        summary.paymentBreakdown.upiBillCount,
        summary.paymentBreakdown.upi.toStringAsFixed(2),
      ],
      [
        'Drawer',
        'Card Sales',
        summary.paymentBreakdown.cardBillCount,
        summary.paymentBreakdown.card.toStringAsFixed(2),
      ],
      [
        'Drawer',
        'Cash Expenses Out',
        '',
        summary.paymentBreakdown.cashExpenses.toStringAsFixed(2),
      ],
      [
        'Drawer',
        'Expected Cash in Drawer',
        '',
        summary.paymentBreakdown.expectedCashInDrawer.toStringAsFixed(2),
      ],
      [
        'P&L',
        'Total Expenses',
        summary.expenseCount,
        summary.totalExpenses.toStringAsFixed(2),
      ],
      ['P&L', 'Net Profit', '', summary.netProfit.toStringAsFixed(2)],
      for (final d in summary.topDishes)
        ['Top Dish', d.name, d.qty, d.revenue.toStringAsFixed(2)],
    ];

    return CsvJsonUtils.toCsv(headers, rows);
  }

  static (double cash, double upi, double card) _tenderBucketsForBill(
    BillModel bill,
  ) {
    if (bill.isVoided) return (0, 0, 0);
    switch (bill.paymentMode) {
      case PaymentMode.cash:
        return (bill.grandTotal, 0, 0);
      case PaymentMode.upi:
        return (0, bill.grandTotal, 0);
      case PaymentMode.card:
        return (0, 0, bill.grandTotal);
      case PaymentMode.split:
        double cash = 0;
        double upi = 0;
        double card = 0;
        for (final entry in bill.paymentBreakdown.entries) {
          final key = entry.key.trim().toLowerCase();
          final val = entry.value;
          if (val <= 0) continue;
          if (key == 'cash') cash += val;
          if (key == 'upi') upi += val;
          if (key == 'card') card += val;
        }
        if (cash + upi + card <= 0) {
          return (PgFormatters.roundMoney(bill.grandTotal), 0, 0);
        }
        return (
          PgFormatters.roundMoney(cash),
          PgFormatters.roundMoney(upi),
          PgFormatters.roundMoney(card),
        );
    }
  }
}

class _DishAccum {
  _DishAccum({required this.menuItemId, required this.name});

  final String menuItemId;
  final String name;
  int qty = 0;
  double revenue = 0;
}
