import 'package:flutter/material.dart' show DateTimeRange;
import 'package:intl/intl.dart';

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
        start: DateTime(ref.year, ref.month, ref.day - 1),
        end: dayEnd(DateTime(ref.year, ref.month, ref.day - 1)),
      ),
      ReportDatePreset.last7Days => ReportDateRange(
        start: DateTime(ref.year, ref.month, ref.day - 6),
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

  /// Resolves the matching prior comparison window and human label for [preset].
  static (ReportDateRange range, String label) previousFor(
    ReportDatePreset preset,
    ReportDateRange current,
  ) {
    DateTime dayEnd(DateTime d) =>
        DateTime(d.year, d.month, d.day, 23, 59, 59, 999);

    switch (preset) {
      case ReportDatePreset.today:
        final prevDay = DateTime(
          current.start.year,
          current.start.month,
          current.start.day - 1,
        );
        return (
          ReportDateRange(start: prevDay, end: dayEnd(prevDay)),
          'yesterday',
        );
      case ReportDatePreset.yesterday:
        final prevDay = DateTime(
          current.start.year,
          current.start.month,
          current.start.day - 1,
        );
        return (
          ReportDateRange(start: prevDay, end: dayEnd(prevDay)),
          'prior day',
        );
      case ReportDatePreset.last7Days:
        final prevStart = DateTime(
          current.start.year,
          current.start.month,
          current.start.day - 7,
        );
        final prevEndDay = DateTime(
          current.start.year,
          current.start.month,
          current.start.day - 1,
        );
        return (
          ReportDateRange(start: prevStart, end: dayEnd(prevEndDay)),
          'prior 7 days',
        );
      case ReportDatePreset.thisMonth:
        final prevYear = current.start.month == 1
            ? current.start.year - 1
            : current.start.year;
        final prevMonth =
            current.start.month == 1 ? 12 : current.start.month - 1;
        final lastDayOfPrevMonth = DateTime(prevYear, prevMonth + 1, 0).day;
        final endDay = current.end.day.clamp(1, lastDayOfPrevMonth);
        return (
          ReportDateRange(
            start: DateTime(prevYear, prevMonth, 1),
            end: dayEnd(DateTime(prevYear, prevMonth, endDay)),
          ),
          'prior month',
        );
      case ReportDatePreset.custom:
        final startDay = DateTime(
          current.start.year,
          current.start.month,
          current.start.day,
        );
        final endDay = DateTime(
          current.end.year,
          current.end.month,
          current.end.day,
        );
        final spanDays = endDay.difference(startDay).inDays + 1;
        final prevStart = DateTime(
          startDay.year,
          startDay.month,
          startDay.day - spanDays,
        );
        final prevEnd = DateTime(
          startDay.year,
          startDay.month,
          startDay.day - 1,
        );
        return (
          ReportDateRange(start: prevStart, end: dayEnd(prevEnd)),
          'prior period',
        );
    }
  }
}

/// Aggregated dish ranking item for Top 10 Dishes analytics.
class DishPerformance {
  const DishPerformance({
    this.rank = 0,
    required this.menuItemId,
    required this.name,
    required this.qty,
    required this.revenue,
    required this.sharePercent,
  });

  final int rank;
  final String menuItemId;
  final String name;
  final int qty;
  final double revenue;
  final double sharePercent;

  String get itemName => name;
  int get quantitySold => qty;
}

/// Adaptive hourly or daily trend bucket for Reports Revenue, Profit & Expense Trend.
class PnlTrendBucket {
  const PnlTrendBucket({
    required this.label,
    required this.shortLabel,
    this.netSales = 0,
    this.expenses = 0,
    this.netProfit = 0,
    this.billCount = 0,
    this.expenseCount = 0,
  });

  final String label;
  final String shortLabel;
  final double netSales;
  final double expenses;
  final double netProfit;
  final int billCount;
  final int expenseCount;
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

  double sharePercentFor(double amount) => grandTotal <= 0
      ? 0.0
      : PgFormatters.roundMoney((amount / grandTotal) * 100.0);

  double get tableSharePercent => sharePercentFor(tableTotal);
  double get directCounterSharePercent => sharePercentFor(directCounterTotal);
  double get takeawaySharePercent => sharePercentFor(takeawayTotal);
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

  double sharePercentFor(double amount) => totalCollected <= 0
      ? 0.0
      : PgFormatters.roundMoney((amount / totalCollected) * 100.0);

  double get cashSharePercent => sharePercentFor(cash);
  double get upiSharePercent => sharePercentFor(upi);
  double get cardSharePercent => sharePercentFor(card);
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

/// Ordered hourly revenue & order-count bucket for dashboard sparklines & area charts.
class DashboardHourlyBucket {
  const DashboardHourlyBucket({
    required this.hour,
    required this.shortLabel,
    required this.axisLabel,
    this.totalSales = 0,
    this.digitalSales = 0,
    this.billCount = 0,
  });

  final int hour;
  final String shortLabel;
  final String axisLabel;
  final double totalSales;
  final double digitalSales;
  final int billCount;
}

/// Hourly order density bucket for the "Most Busy Times & Rush Hours" graph.
class DashboardBusyHourBucket {
  const DashboardBusyHourBucket({
    required this.hour,
    required this.shortLabel,
    required this.axisLabel,
    this.orderCount = 0,
    this.todayOrderCount = 0,
    this.totalSales = 0,
    this.todaySales = 0,
    this.intensity = 0.0,
  });

  final int hour;
  final String shortLabel;
  final String axisLabel;
  final int orderCount;
  final int todayOrderCount;
  final double totalSales;
  final double todaySales;
  final double intensity;
}

/// Aggregated service period slot (Breakfast, Lunch, Evening, Dinner).
class DashboardServiceSlot {
  const DashboardServiceSlot({
    required this.label,
    required this.timeRange,
    this.orderCount = 0,
    this.revenue = 0,
    this.sharePercent = 0,
    this.isPeak = false,
  });

  final String label;
  final String timeRange;
  final int orderCount;
  final double revenue;
  final double sharePercent;
  final bool isPeak;
}

/// Daily sales momentum point for the 7-day dashboard column chart.
class DashboardDailyTrendPoint {
  const DashboardDailyTrendPoint({
    required this.date,
    required this.dayLabel,
    required this.shortDate,
    this.netSales = 0,
    this.billCount = 0,
    this.isToday = false,
  });

  final DateTime date;
  final String dayLabel;
  final String shortDate;
  final double netSales;
  final int billCount;
  final bool isToday;
}

/// Range-filtered sales curve dataset used by `DashboardHourlySalesChart`.
class DashboardSalesCurveData {
  const DashboardSalesCurveData({
    required this.buckets,
    required this.peakLabel,
    required this.peakIndex,
    required this.totalSales,
    required this.cashSales,
    required this.digitalSales,
    required this.billCount,
    required this.isMultiDay,
  });

  final List<DashboardHourlyBucket> buckets;
  final String peakLabel;
  final int? peakIndex;
  final double totalSales;
  final double cashSales;
  final double digitalSales;
  final int billCount;
  final bool isMultiDay;
}

/// Range-filtered busy-hour density & service slot dataset.
class DashboardBusyHoursData {
  const DashboardBusyHoursData({
    required this.buckets,
    required this.busiestWindowLabel,
    required this.busiestPeriodLabel,
    required this.serviceSlots,
    required this.totalOrders,
  });

  final List<DashboardBusyHourBucket> buckets;
  final String busiestWindowLabel;
  final String busiestPeriodLabel;
  final List<DashboardServiceSlot> serviceSlots;
  final int totalOrders;
}

/// Range-filtered sales momentum column dataset.
class DashboardMomentumData {
  const DashboardMomentumData({
    required this.points,
    required this.totalSales,
    required this.avgPerSlot,
    required this.totalBills,
    required this.bestPoint,
    required this.isSingleDay,
  });

  final List<DashboardDailyTrendPoint> points;
  final double totalSales;
  final double avgPerSlot;
  final int totalBills;
  final DashboardDailyTrendPoint? bestPoint;
  final bool isSingleDay;
}

/// Range-filtered payment/channel mix & top 5 dishes dataset.
class DashboardMixDishesData {
  const DashboardMixDishesData({
    required this.paymentBreakdown,
    required this.channelBreakdown,
    required this.topDishes,
    required this.totalSales,
    required this.activeBillCount,
  });

  final PaymentBreakdown paymentBreakdown;
  final ChannelBreakdown channelBreakdown;
  final List<DishPerformance> topDishes;
  final double totalSales;
  final int activeBillCount;
}

/// Live per-table summary used by the dashboard floor plan mini-map.
class DashboardTableEntry {
  const DashboardTableEntry({
    required this.table,
    required this.effectiveStatus,
    this.session,
    this.linkedKots = const [],
    this.total = 0,
    this.itemCount = 0,
    this.isOverdue = false,
    this.elapsed = Duration.zero,
  });

  final TableModel table;
  final TableStatus effectiveStatus;
  final TableSession? session;
  final List<KotOrder> linkedKots;
  final double total;
  final int itemCount;
  final bool isOverdue;
  final Duration elapsed;
}

/// Live Command Center operational snapshot derived strictly from real models.
class DashboardSnapshot {
  const DashboardSnapshot({
    required this.asOf,
    required this.todayNetSales,
    required this.yesterdayNetSales,
    required this.salesDeltaPercent,
    required this.todaySettledBillsCount,
    required this.averageTicketValue,
    required this.cashSalesToday,
    required this.digitalSalesToday,
    required this.hourlyBuckets,
    required this.peakHourLabel,
    required this.peakHourIndex,
    required this.totalTables,
    required this.activeTables,
    required this.vacantTables,
    required this.draftTables,
    required this.diningTables,
    required this.billingTables,
    required this.occupancyRatio,
    required this.tableEntries,
    required this.pendingQrDraftsCount,
    required this.avgQrWaitMinutes,
    required this.openKotsCount,
    required this.prepCount,
    required this.readyCount,
    required this.overdueCount,
    required this.avgPrepMinutes,
    required this.shiftName,
    required this.shiftStartedAt,
    required this.shiftDuration,
    this.todayExpenses = 0,
    this.todayNetProfit = 0,
    this.todayTotalTax = 0,
    this.todayDiscounts = 0,
    this.todayItemsSoldCount = 0,
    this.liveOpenTablesValue = 0,
    this.totalMenuItems = 0,
    this.unavailableMenuItems = 0,
    this.paymentBreakdown = const PaymentBreakdown(),
    this.channelBreakdown = const ChannelBreakdown(),
    this.topDishes = const [],
    this.topDishesIsWeeklyFallback = false,
    this.weeklyTrend = const [],
    this.busyHourBuckets = const [],
    this.busiestWindowLabel = '—',
    this.busiestPeriodLabel = '—',
    this.serviceSlots = const [],
  });

  final DateTime asOf;
  final double todayNetSales;
  final double yesterdayNetSales;
  final double? salesDeltaPercent;
  final int todaySettledBillsCount;
  final double averageTicketValue;
  final double cashSalesToday;
  final double digitalSalesToday;
  final List<DashboardHourlyBucket> hourlyBuckets;
  final String peakHourLabel;
  final int? peakHourIndex;
  final int totalTables;
  final int activeTables;
  final int vacantTables;
  final int draftTables;
  final int diningTables;
  final int billingTables;
  final double occupancyRatio;
  final List<DashboardTableEntry> tableEntries;
  final int pendingQrDraftsCount;
  final double? avgQrWaitMinutes;
  final int openKotsCount;
  final int prepCount;
  final int readyCount;
  final int overdueCount;
  final double avgPrepMinutes;
  final String shiftName;
  final DateTime shiftStartedAt;
  final Duration shiftDuration;
  final double todayExpenses;
  final double todayNetProfit;
  final double todayTotalTax;
  final double todayDiscounts;
  final int todayItemsSoldCount;
  final double liveOpenTablesValue;
  final int totalMenuItems;
  final int unavailableMenuItems;
  final PaymentBreakdown paymentBreakdown;
  final ChannelBreakdown channelBreakdown;
  final List<DishPerformance> topDishes;
  final bool topDishesIsWeeklyFallback;
  final List<DashboardDailyTrendPoint> weeklyTrend;
  final List<DashboardBusyHourBucket> busyHourBuckets;
  final String busiestWindowLabel;
  final String busiestPeriodLabel;
  final List<DashboardServiceSlot> serviceSlots;

  double get occupancyPercent =>
      PgFormatters.roundMoney(occupancyRatio * 100.0);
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
    this.previousPeriodNetSales = 0,
    this.previousPeriodLabel = 'prior period',
    this.netSalesDeltaPercent,
    this.profitMarginPercent,
    this.trendBuckets = const [],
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

  /// Prior comparison window net sales, delta %, profit margin %, and trend buckets.
  final double previousPeriodNetSales;
  final String previousPeriodLabel;
  final double? netSalesDeltaPercent;
  final double? profitMarginPercent;
  final List<PnlTrendBucket> trendBuckets;

  int get totalBillCount => activeBillCount + voidedBillCount;
  int get voidedCount => voidedBillCount;
  double get cgstTotal => totalCgst;
  double get sgstTotal => totalSgst;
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
    final topDishes = <DishPerformance>[
      for (var i = 0; i < sortedDishes.length && i < 10; i++)
        DishPerformance(
          rank: i + 1,
          menuItemId: sortedDishes[i].menuItemId,
          name: sortedDishes[i].name,
          qty: sortedDishes[i].qty,
          revenue: PgFormatters.roundMoney(sortedDishes[i].revenue),
          sharePercent: totalDishRevenue <= 0
              ? 0
              : PgFormatters.roundMoney(
                  (sortedDishes[i].revenue / totalDishRevenue) * 100,
                ),
        ),
    ];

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
    final roundedProfit = PgFormatters.roundMoney(roundedNet - roundedExpenses);
    final aov = activeBillCount == 0
        ? 0.0
        : PgFormatters.roundMoney(roundedNet / activeBillCount);

    final (priorRange, priorLabel) = ReportDateRange.previousFor(preset, range);
    double priorNetSales = 0;
    for (final bill in bills) {
      if (!bill.isVoided && priorRange.contains(bill.createdAt)) {
        priorNetSales += bill.grandTotal;
      }
    }
    final roundedPriorNet = PgFormatters.roundMoney(priorNetSales);
    final double? netSalesDeltaPercent = roundedPriorNet > 0
        ? PgFormatters.roundMoney(
            ((roundedNet - roundedPriorNet) / roundedPriorNet) * 100.0,
          )
        : null;
    final double? profitMarginPercent = roundedNet > 0
        ? PgFormatters.roundMoney((roundedProfit / roundedNet) * 100.0)
        : null;

    final trendBuckets = _buildTrendBuckets(
      range: range,
      billsInRange: billsInRange,
      expensesInRange: expensesInRange,
    );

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
      netProfit: roundedProfit,
      kotCount: kotsInRange.length,
      voidedKotCount: kotsInRange
          .where((k) => k.status == KotStatus.voided)
          .length,
      auditEventCount: logsInRange.length,
      billsInRange: billsInRange,
      expensesInRange: expensesInRange,
      previousPeriodNetSales: roundedPriorNet,
      previousPeriodLabel: priorLabel,
      netSalesDeltaPercent: netSalesDeltaPercent,
      profitMarginPercent: profitMarginPercent,
      trendBuckets: trendBuckets,
    );
  }

  static List<PnlTrendBucket> _buildTrendBuckets({
    required ReportDateRange range,
    required List<BillModel> billsInRange,
    required List<ExpenseItem> expensesInRange,
  }) {
    final startDay = DateTime(
      range.start.year,
      range.start.month,
      range.start.day,
    );
    final endDay = DateTime(
      range.end.year,
      range.end.month,
      range.end.day,
    );
    final isSingleDay = startDay == endDay;

    if (isSingleDay) {
      final salesByHour = <int, double>{};
      final billsByHour = <int, int>{};
      final expByHour = <int, double>{};
      final expCountByHour = <int, int>{};
      int? earliestHour;
      int? latestHour;

      for (final bill in billsInRange) {
        if (bill.isVoided) continue;
        final h = bill.createdAt.toLocal().hour;
        earliestHour =
            earliestHour == null ? h : (h < earliestHour ? h : earliestHour);
        latestHour = latestHour == null ? h : (h > latestHour ? h : latestHour);
        salesByHour[h] = PgFormatters.roundMoney(
          (salesByHour[h] ?? 0) + bill.grandTotal,
        );
        billsByHour[h] = (billsByHour[h] ?? 0) + 1;
      }

      for (final exp in expensesInRange) {
        final h = exp.date.toLocal().hour;
        earliestHour =
            earliestHour == null ? h : (h < earliestHour ? h : earliestHour);
        latestHour = latestHour == null ? h : (h > latestHour ? h : latestHour);
        expByHour[h] = PgFormatters.roundMoney(
          (expByHour[h] ?? 0) + exp.amount,
        );
        expCountByHour[h] = (expCountByHour[h] ?? 0) + 1;
      }

      final startHour =
          earliestHour != null && earliestHour < 8 ? earliestHour : 8;
      final endHour = latestHour != null && latestHour > 22 ? latestHour : 22;

      return [
        for (var h = startHour; h <= endHour; h++)
          () {
            final sales = salesByHour[h] ?? 0.0;
            final exp = expByHour[h] ?? 0.0;
            return PnlTrendBucket(
              label: _formatHourAxis(h),
              shortLabel: _formatHourShort(h),
              netSales: sales,
              expenses: exp,
              netProfit: PgFormatters.roundMoney(sales - exp),
              billCount: billsByHour[h] ?? 0,
              expenseCount: expCountByHour[h] ?? 0,
            );
          }(),
      ];
    }

    final salesByDay = <DateTime, double>{};
    final billsByDay = <DateTime, int>{};
    final expByDay = <DateTime, double>{};
    final expCountByDay = <DateTime, int>{};

    for (final bill in billsInRange) {
      if (bill.isVoided) continue;
      final local = bill.createdAt.toLocal();
      final key = DateTime(local.year, local.month, local.day);
      salesByDay[key] = PgFormatters.roundMoney(
        (salesByDay[key] ?? 0) + bill.grandTotal,
      );
      billsByDay[key] = (billsByDay[key] ?? 0) + 1;
    }

    for (final exp in expensesInRange) {
      final local = exp.date.toLocal();
      final key = DateTime(local.year, local.month, local.day);
      expByDay[key] = PgFormatters.roundMoney(
        (expByDay[key] ?? 0) + exp.amount,
      );
      expCountByDay[key] = (expCountByDay[key] ?? 0) + 1;
    }

    final totalDays = endDay.difference(startDay).inDays + 1;
    final dayFmt = DateFormat('d MMM');
    final shortFmt = totalDays > 14 ? DateFormat('d/M') : dayFmt;

    final buckets = <PnlTrendBucket>[];
    for (var d = startDay;
        !d.isAfter(endDay);
        d = DateTime(d.year, d.month, d.day + 1)) {
      final sales = salesByDay[d] ?? 0.0;
      final exp = expByDay[d] ?? 0.0;
      buckets.add(
        PnlTrendBucket(
          label: dayFmt.format(d),
          shortLabel: shortFmt.format(d),
          netSales: sales,
          expenses: exp,
          netProfit: PgFormatters.roundMoney(sales - exp),
          billCount: billsByDay[d] ?? 0,
          expenseCount: expCountByDay[d] ?? 0,
        ),
      );
    }
    return buckets;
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

  /// Generates an itemized daily expenses CSV for the selected reporting range.
  static String buildExpensesCsv(
    ReportSummary summary, {
    required RestaurantConfig config,
  }) {
    const headers = <String>[
      'Date',
      'Time',
      'Title',
      'Category',
      'Payment Mode',
      'Amount',
      'Notes',
      'Recorded By',
    ];
    final rows = summary.expensesInRange.map((e) {
      return <Object?>[
        PgFormatters.isoDateOnly(e.date),
        PgFormatters.time24(e.date),
        e.title,
        e.category,
        e.paymentMode.label,
        e.amount.toStringAsFixed(2),
        e.notes,
        e.createdByName,
      ];
    }).toList();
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

  /// KDS overdue duration matching `kds_ticket_card.dart`.
  static const Duration kdsOverdueThreshold = Duration(minutes: 18);

  /// Returns a human-readable service shift label for local [hour] (`0..23`).
  static String shiftNameForHour(int hour) {
    if (hour >= 5 && hour < 12) return 'Breakfast Shift';
    if (hour >= 12 && hour < 16) return 'Lunch Shift';
    if (hour >= 16 && hour < 19) return 'Evening Shift';
    return 'Dinner Shift';
  }

  static String _formatHourShort(int hour) {
    final h = hour % 24;
    if (h == 0) return '12 AM';
    if (h < 12) return '$h AM';
    if (h == 12) return '12 PM';
    return '${h - 12} PM';
  }

  static String _formatHourAxis(int hour) {
    final h = hour % 24;
    if (h == 0) return '12:00 AM';
    if (h < 12) return '$h:00 AM';
    if (h == 12) return '12:00 PM';
    return '${h - 12}:00 PM';
  }

  /// Computes a live Command Center [DashboardSnapshot] from current app state.
  static DashboardSnapshot calculateDashboardSnapshot({
    required List<BillModel> bills,
    required List<TableModel> tables,
    required List<TableSession> sessions,
    required List<KotOrder> kots,
    List<AuditLog> logs = const [],
    List<ExpenseItem> expenses = const [],
    List<MenuItem> menuItems = const [],
    DateTime? now,
    Duration overdueThreshold = kdsOverdueThreshold,
  }) {
    final refNow = (now ?? DateTime.now()).toLocal();
    final todaySummary = calculate(
      bills: bills,
      kots: kots,
      expenses: expenses,
      logs: logs,
      preset: ReportDatePreset.today,
      now: refNow,
    );
    final yesterdaySummary = calculate(
      bills: bills,
      preset: ReportDatePreset.yesterday,
      now: refNow,
    );

    final todayNetSales = todaySummary.netSales;
    final yesterdayNetSales = yesterdaySummary.netSales;
    final double? salesDeltaPercent = yesterdayNetSales > 0
        ? PgFormatters.roundMoney(
            ((todayNetSales - yesterdayNetSales) / yesterdayNetSales) * 100.0,
          )
        : null;

    final todaySettledBillsCount = todaySummary.activeBillCount;
    final averageTicketValue = todaySettledBillsCount == 0
        ? 0.0
        : todaySummary.aov;
    final cashSalesToday = todaySummary.paymentBreakdown.cash;
    final digitalSalesToday = PgFormatters.roundMoney(
      todaySummary.paymentBreakdown.upi + todaySummary.paymentBreakdown.card,
    );

    // Hourly buckets across today's business window (minimum 6 buckets).
    final activeTodayBills = todaySummary.billsInRange
        .where((b) => !b.isVoided)
        .toList();
    final salesByHour = <int, double>{};
    final digitalByHour = <int, double>{};
    final billsByHour = <int, int>{};
    int? earliestBillHour;
    int? latestBillHour;

    for (final bill in activeTodayBills) {
      final h = bill.createdAt.toLocal().hour;
      earliestBillHour = earliestBillHour == null
          ? h
          : (h < earliestBillHour ? h : earliestBillHour);
      latestBillHour = latestBillHour == null
          ? h
          : (h > latestBillHour ? h : latestBillHour);
      final (_, upi, card) = _tenderBucketsForBill(bill);
      salesByHour[h] = PgFormatters.roundMoney(
        (salesByHour[h] ?? 0) + bill.grandTotal,
      );
      digitalByHour[h] = PgFormatters.roundMoney(
        (digitalByHour[h] ?? 0) + upi + card,
      );
      billsByHour[h] = (billsByHour[h] ?? 0) + 1;
    }

    int endHour = latestBillHour != null && latestBillHour > refNow.hour
        ? latestBillHour
        : refNow.hour;
    int startHour = earliestBillHour != null && earliestBillHour < 8
        ? earliestBillHour
        : 8;
    if (endHour < startHour) {
      // Early morning (< 8 AM) with no daytime bills yet: track up to current hour.
      startHour = (endHour - 5).clamp(0, 23);
    }
    if (endHour - startHour + 1 < 6) {
      startHour = (endHour - 5).clamp(0, startHour);
      if (endHour - startHour + 1 < 6) {
        endHour = (startHour + 5).clamp(0, 23);
      }
    }

    final hourlyBuckets = <DashboardHourlyBucket>[
      for (var h = startHour; h <= endHour; h++)
        DashboardHourlyBucket(
          hour: h,
          shortLabel: _formatHourShort(h),
          axisLabel: _formatHourAxis(h),
          totalSales: salesByHour[h] ?? 0.0,
          digitalSales: digitalByHour[h] ?? 0.0,
          billCount: billsByHour[h] ?? 0,
        ),
    ];

    int? peakHourIndex;
    String peakHourLabel = '—';
    if (activeTodayBills.isNotEmpty) {
      var bestIdx = 0;
      for (var i = 1; i < hourlyBuckets.length; i++) {
        final cand = hourlyBuckets[i];
        final best = hourlyBuckets[bestIdx];
        if (cand.totalSales > best.totalSales ||
            (cand.totalSales == best.totalSales &&
                cand.billCount > best.billCount)) {
          bestIdx = i;
        }
      }
      if (hourlyBuckets[bestIdx].totalSales > 0 ||
          hourlyBuckets[bestIdx].billCount > 0) {
        peakHourIndex = bestIdx;
        peakHourLabel = hourlyBuckets[bestIdx].axisLabel;
      }
    }

    // Live table occupancy & mini-map entries.
    final tableEntries = <DashboardTableEntry>[];
    var vacantTables = 0;
    var draftTables = 0;
    var diningTables = 0;
    var billingTables = 0;

    for (final table in tables) {
      TableSession? session;
      if (table.currentSessionId != null &&
          table.currentSessionId!.isNotEmpty) {
        session = sessions
            .where((s) => s.sessionId == table.currentSessionId)
            .firstOrNull;
      }
      session ??= sessions
          .where((s) => s.tableId == table.id && s.isOpen)
          .firstOrNull;

      final linkedKots = kots.where((k) {
        if (k.status == KotStatus.voided) return false;
        if (session != null && k.sessionId == session.sessionId) return true;
        if (session == null &&
            k.tableId == table.id &&
            table.status != TableStatus.free) {
          return true;
        }
        return false;
      }).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

      var subtotal = 0.0;
      var tax = 0.0;
      var itemCount = 0;
      if (linkedKots.isNotEmpty) {
        for (final kot in linkedKots) {
          for (final line in kot.items) {
            if (line.isVoided) continue;
            subtotal += line.lineSubtotal;
            tax += line.lineTax;
            itemCount += line.qty;
          }
        }
      } else if (session != null && session.draftItems.isNotEmpty) {
        for (final line in session.draftItems) {
          if (line.isVoided) continue;
          subtotal += line.lineSubtotal;
          tax += line.lineTax;
          itemCount += line.qty;
        }
      }

      var effectiveStatus = table.status;
      if (effectiveStatus == TableStatus.free &&
          session != null &&
          session.isOpen) {
        effectiveStatus = switch (session.status) {
          SessionStatus.draftQr => TableStatus.draftCart,
          SessionStatus.waiterVerified => TableStatus.activeSession,
          SessionStatus.billing => TableStatus.billPrinted,
          SessionStatus.closed => TableStatus.free,
        };
      }

      final startedAt = session != null
          ? (session.verifiedAt ?? session.createdAt)
          : (linkedKots.isNotEmpty ? linkedKots.first.createdAt : null);
      final rawElapsed = startedAt == null
          ? Duration.zero
          : refNow.difference(startedAt);
      final elapsed = rawElapsed.isNegative ? Duration.zero : rawElapsed;

      final isOverdue = linkedKots.any(
        (k) =>
            k.isActiveOnKds &&
            refNow.difference(k.createdAt) > overdueThreshold,
      );

      switch (effectiveStatus) {
        case TableStatus.free:
          vacantTables += 1;
        case TableStatus.preBooked:
          vacantTables += 1;
        case TableStatus.draftCart:
          draftTables += 1;
        case TableStatus.activeSession:
          diningTables += 1;
        case TableStatus.billPrinted:
          billingTables += 1;
      }

      tableEntries.add(
        DashboardTableEntry(
          table: table,
          effectiveStatus: effectiveStatus,
          session: session,
          linkedKots: linkedKots,
          total: PgFormatters.roundMoney(subtotal + tax),
          itemCount: itemCount,
          isOverdue: isOverdue,
          elapsed: elapsed,
        ),
      );
    }

    final totalTables = tables.length;
    final activeTables = totalTables - vacantTables;
    final occupancyRatio = totalTables == 0
        ? 0.0
        : (activeTables / totalTables).clamp(0.0, 1.0);

    // QR drafts waiting & wait time.
    final draftSessions = sessions
        .where((s) => s.status == SessionStatus.draftQr)
        .toList();
    double? avgQrWaitMinutes;
    if (draftSessions.isNotEmpty) {
      final totalSeconds = draftSessions.fold<int>(0, (sum, s) {
        final diff = refNow.difference(s.createdAt).inSeconds;
        return sum + (diff > 0 ? diff : 0);
      });
      avgQrWaitMinutes = PgFormatters.roundMoney(
        (totalSeconds / draftSessions.length) / 60.0,
      );
    }

    // Live KDS breakdown.
    final openKots = kots.where((k) => k.isActiveOnKds).toList();
    var prepCount = 0;
    var readyCount = 0;
    var overdueCount = 0;
    var totalPrepSeconds = 0;

    for (final kot in openKots) {
      if (kot.status == KotStatus.ready) {
        readyCount += 1;
      } else {
        prepCount += 1;
      }
      final diff = refNow.difference(kot.createdAt);
      if (diff > overdueThreshold) {
        overdueCount += 1;
      }
      if (!diff.isNegative) {
        totalPrepSeconds += diff.inSeconds;
      }
    }
    final avgPrepMinutes = openKots.isEmpty
        ? 0.0
        : PgFormatters.roundMoney((totalPrepSeconds / openKots.length) / 60.0);

    // Shift context from earliest today activity (bill / open session / login log).
    final todayRange = ReportDateRange.resolve(
      ReportDatePreset.today,
      now: refNow,
    );
    DateTime? earliestShiftEvent;
    void considerTimestamp(DateTime dt) {
      final local = dt.toLocal();
      if (!todayRange.contains(local) || local.isAfter(refNow)) return;
      if (earliestShiftEvent == null || local.isBefore(earliestShiftEvent!)) {
        earliestShiftEvent = local;
      }
    }

    for (final bill in activeTodayBills) {
      considerTimestamp(bill.createdAt);
    }
    for (final session in sessions) {
      considerTimestamp(session.createdAt);
    }
    for (final kot in kots) {
      considerTimestamp(kot.createdAt);
    }
    for (final log in logs) {
      if (log.category == AuditCategory.auth) {
        considerTimestamp(log.timestamp);
      }
    }

    final shiftStartedAt = earliestShiftEvent ?? refNow;
    final rawShiftDuration = refNow.difference(shiftStartedAt);
    final shiftDuration =
        rawShiftDuration.isNegative ? Duration.zero : rawShiftDuration;

    // Extended financial & menu pulse metrics.
    var todayItemsSoldCount = 0;
    for (final bill in activeTodayBills) {
      for (final line in bill.items) {
        if (!line.isVoided) {
          todayItemsSoldCount += line.qty;
        }
      }
    }
    final liveOpenTablesValue = PgFormatters.roundMoney(
      tableEntries
          .where((e) => e.effectiveStatus != TableStatus.free)
          .fold<double>(0.0, (sum, e) => sum + e.total),
    );
    final totalMenuItems = menuItems.length;
    final unavailableMenuItems = menuItems.where((m) => !m.isAvailable).length;

    // Top 5 dishes (today, with 7-day fallback if today has none).
    final bool topDishesIsWeeklyFallback;
    final List<DishPerformance> topDishes;
    if (todaySummary.topDishes.isNotEmpty) {
      topDishes = todaySummary.topDishes.take(5).toList(growable: false);
      topDishesIsWeeklyFallback = false;
    } else {
      final last7Summary = calculate(
        bills: bills,
        preset: ReportDatePreset.last7Days,
        now: refNow,
      );
      topDishes = last7Summary.topDishes.take(5).toList(growable: false);
      topDishesIsWeeklyFallback = true;
    }

    // 7-day sales momentum trend.
    final dayLabelFmt = DateFormat('E');
    final shortDateFmt = DateFormat('d MMM');
    final refDayStart = DateTime(refNow.year, refNow.month, refNow.day);
    final salesByDayKey = <String, double>{};
    final billsByDayKey = <String, int>{};
    final weekStart = DateTime(
      refDayStart.year,
      refDayStart.month,
      refDayStart.day - 6,
    );
    final refDayEnd = DateTime(
      refDayStart.year,
      refDayStart.month,
      refDayStart.day,
      23,
      59,
      59,
      999,
    );
    String dayKey(DateTime d) => '${d.year}-${d.month}-${d.day}';
    for (final bill in bills) {
      if (bill.isVoided) continue;
      final local = bill.createdAt.toLocal();
      if (local.isBefore(weekStart) || local.isAfter(refDayEnd)) continue;
      final k = dayKey(local);
      salesByDayKey[k] = PgFormatters.roundMoney(
        (salesByDayKey[k] ?? 0.0) + bill.grandTotal,
      );
      billsByDayKey[k] = (billsByDayKey[k] ?? 0) + 1;
    }
    final weeklyTrend = <DashboardDailyTrendPoint>[
      for (var i = 0; i < 7; i++)
        () {
          final day = DateTime(
            refDayStart.year,
            refDayStart.month,
            refDayStart.day - (6 - i),
          );
          final k = dayKey(day);
          return DashboardDailyTrendPoint(
            date: day,
            dayLabel: dayLabelFmt.format(day),
            shortDate: shortDateFmt.format(day),
            netSales: salesByDayKey[k] ?? 0.0,
            billCount: billsByDayKey[k] ?? 0,
            isToday: i == 6,
          );
        }(),
    ];

    // Most Busy Times & Rush Hours (30-day rolling + today overlay).
    final rolling30Start = DateTime(
      refDayStart.year,
      refDayStart.month,
      refDayStart.day - 29,
    );
    final orders30d = List<int>.filled(24, 0);
    final sales30d = List<double>.filled(24, 0.0);
    final ordersToday = List<int>.filled(24, 0);
    final salesToday = List<double>.filled(24, 0.0);
    int? earliestBusyHour;
    int? latestBusyHour;

    for (final bill in bills) {
      if (bill.isVoided) continue;
      final local = bill.createdAt.toLocal();
      if (local.isBefore(rolling30Start) || local.isAfter(refDayEnd)) continue;
      final h = local.hour.clamp(0, 23);
      orders30d[h] += 1;
      sales30d[h] = PgFormatters.roundMoney(sales30d[h] + bill.grandTotal);
      if (todayRange.contains(local)) {
        ordersToday[h] += 1;
        salesToday[h] = PgFormatters.roundMoney(
          salesToday[h] + bill.grandTotal,
        );
      }
      earliestBusyHour = earliestBusyHour == null
          ? h
          : (h < earliestBusyHour ? h : earliestBusyHour);
      latestBusyHour = latestBusyHour == null
          ? h
          : (h > latestBusyHour ? h : latestBusyHour);
    }

    final busyStart = (earliestBusyHour != null && earliestBusyHour < 9
            ? earliestBusyHour
            : 9)
        .clamp(0, 23);
    final busyEnd = (latestBusyHour != null && latestBusyHour > 22
            ? latestBusyHour
            : 22)
        .clamp(0, 23);
    final maxOrders30d = orders30d.fold<int>(0, (m, v) => v > m ? v : m);

    final busyHourBuckets = <DashboardBusyHourBucket>[
      for (var h = busyStart; h <= busyEnd; h++)
        DashboardBusyHourBucket(
          hour: h,
          shortLabel: _formatHourShort(h),
          axisLabel: _formatHourAxis(h),
          orderCount: orders30d[h],
          todayOrderCount: ordersToday[h],
          totalSales: sales30d[h],
          todaySales: salesToday[h],
          intensity: maxOrders30d > 0
              ? (orders30d[h] / maxOrders30d).clamp(0.0, 1.0)
              : 0.0,
        ),
    ];

    var bestWindowStart = 0;
    var bestWindowOrders = 0;
    var bestWindowSales = 0.0;
    for (var h = 0; h <= 22; h++) {
      final combinedOrders = orders30d[h] + orders30d[h + 1];
      final combinedSales = sales30d[h] + sales30d[h + 1];
      if (combinedOrders > bestWindowOrders ||
          (combinedOrders == bestWindowOrders &&
              combinedOrders > 0 &&
              combinedSales > bestWindowSales)) {
        bestWindowStart = h;
        bestWindowOrders = combinedOrders;
        bestWindowSales = combinedSales;
      }
    }
    final busiestWindowLabel = bestWindowOrders > 0
        ? '${_formatHourShort(bestWindowStart)} – ${_formatHourShort((bestWindowStart + 2) % 24)}'
        : '—';

    // Service period rush slots.
    int sumOrders(Iterable<int> hours) =>
        hours.fold<int>(0, (sum, h) => sum + orders30d[h]);
    double sumSales(Iterable<int> hours) => PgFormatters.roundMoney(
      hours.fold<double>(0.0, (sum, h) => sum + sales30d[h]),
    );

    const breakfastHours = [5, 6, 7, 8, 9, 10, 11];
    const lunchHours = [12, 13, 14, 15];
    const eveningHours = [16, 17, 18];
    const dinnerHours = [19, 20, 21, 22, 23, 0, 1, 2, 3, 4];

    final rawSlots = <(String label, String range, int orders, double rev)>[
      (
        'Breakfast',
        '5 AM – 12 PM',
        sumOrders(breakfastHours),
        sumSales(breakfastHours),
      ),
      ('Lunch', '12 PM – 4 PM', sumOrders(lunchHours), sumSales(lunchHours)),
      (
        'Evening',
        '4 PM – 7 PM',
        sumOrders(eveningHours),
        sumSales(eveningHours),
      ),
      (
        'Dinner',
        '7 PM – 5 AM',
        sumOrders(dinnerHours),
        sumSales(dinnerHours),
      ),
    ];
    final total30dOrders = rawSlots.fold<int>(0, (s, slot) => s + slot.$3);
    var peakSlotIdx = -1;
    for (var i = 0; i < rawSlots.length; i++) {
      if (rawSlots[i].$3 <= 0) continue;
      if (peakSlotIdx == -1 ||
          rawSlots[i].$3 > rawSlots[peakSlotIdx].$3 ||
          (rawSlots[i].$3 == rawSlots[peakSlotIdx].$3 &&
              rawSlots[i].$4 > rawSlots[peakSlotIdx].$4)) {
        peakSlotIdx = i;
      }
    }
    final serviceSlots = <DashboardServiceSlot>[
      for (var i = 0; i < rawSlots.length; i++)
        DashboardServiceSlot(
          label: rawSlots[i].$1,
          timeRange: rawSlots[i].$2,
          orderCount: rawSlots[i].$3,
          revenue: rawSlots[i].$4,
          sharePercent: total30dOrders > 0
              ? PgFormatters.roundMoney(
                  (rawSlots[i].$3 / total30dOrders) * 100.0,
                )
              : 0.0,
          isPeak: i == peakSlotIdx,
        ),
    ];
    final busiestPeriodLabel =
        peakSlotIdx >= 0 ? '${rawSlots[peakSlotIdx].$1} Rush' : '—';

    return DashboardSnapshot(
      asOf: refNow,
      todayNetSales: todayNetSales,
      yesterdayNetSales: yesterdayNetSales,
      salesDeltaPercent: salesDeltaPercent,
      todaySettledBillsCount: todaySettledBillsCount,
      averageTicketValue: averageTicketValue,
      cashSalesToday: cashSalesToday,
      digitalSalesToday: digitalSalesToday,
      hourlyBuckets: hourlyBuckets,
      peakHourLabel: peakHourLabel,
      peakHourIndex: peakHourIndex,
      totalTables: totalTables,
      activeTables: activeTables,
      vacantTables: vacantTables,
      draftTables: draftTables,
      diningTables: diningTables,
      billingTables: billingTables,
      occupancyRatio: occupancyRatio,
      tableEntries: tableEntries,
      pendingQrDraftsCount: draftSessions.length,
      avgQrWaitMinutes: avgQrWaitMinutes,
      openKotsCount: openKots.length,
      prepCount: prepCount,
      readyCount: readyCount,
      overdueCount: overdueCount,
      avgPrepMinutes: avgPrepMinutes,
      shiftName: shiftNameForHour(refNow.hour),
      shiftStartedAt: shiftStartedAt,
      shiftDuration: shiftDuration,
      todayExpenses: todaySummary.totalExpenses,
      todayNetProfit: todaySummary.netProfit,
      todayTotalTax: todaySummary.totalTax,
      todayDiscounts: todaySummary.totalDiscounts,
      todayItemsSoldCount: todayItemsSoldCount,
      liveOpenTablesValue: liveOpenTablesValue,
      totalMenuItems: totalMenuItems,
      unavailableMenuItems: unavailableMenuItems,
      paymentBreakdown: todaySummary.paymentBreakdown,
      channelBreakdown: todaySummary.channels,
      topDishes: topDishes,
      topDishesIsWeeklyFallback: topDishesIsWeeklyFallback,
      weeklyTrend: weeklyTrend,
      busyHourBuckets: busyHourBuckets,
      busiestWindowLabel: busiestWindowLabel,
      busiestPeriodLabel: busiestPeriodLabel,
      serviceSlots: serviceSlots,
    );
  }

  /// Computes a sales curve dataset for any custom [ReportDateRange].
  ///
  /// Single-day ranges produce hourly buckets (minimum 6); multi-day ranges
  /// produce one bucket per calendar day across `[range.start, range.end]`.
  static DashboardSalesCurveData calculateSalesCurveForRange({
    required List<BillModel> bills,
    required ReportDateRange range,
    required DateTime now,
  }) {
    final refNow = now.toLocal();
    final startLocal = range.start.toLocal();
    final endLocal = range.end.toLocal();
    final startDay = DateTime(startLocal.year, startLocal.month, startLocal.day);
    final endDay = DateTime(endLocal.year, endLocal.month, endLocal.day);
    final spanDays = endDay.difference(startDay).inDays + 1;
    final isMultiDay = spanDays > 1;

    final activeBills = bills
        .where((b) => !b.isVoided && range.contains(b.createdAt))
        .toList();

    var totalSales = 0.0;
    var cashSales = 0.0;
    var digitalSales = 0.0;
    for (final bill in activeBills) {
      final (cash, upi, card) = _tenderBucketsForBill(bill);
      totalSales = PgFormatters.roundMoney(totalSales + bill.grandTotal);
      cashSales = PgFormatters.roundMoney(cashSales + cash);
      digitalSales = PgFormatters.roundMoney(digitalSales + upi + card);
    }

    if (!isMultiDay) {
      final isToday = startDay.year == refNow.year &&
          startDay.month == refNow.month &&
          startDay.day == refNow.day;
      final salesByHour = <int, double>{};
      final digitalByHour = <int, double>{};
      final billsByHour = <int, int>{};
      int? earliestBillHour;
      int? latestBillHour;

      for (final bill in activeBills) {
        final h = bill.createdAt.toLocal().hour;
        earliestBillHour = earliestBillHour == null
            ? h
            : (h < earliestBillHour ? h : earliestBillHour);
        latestBillHour = latestBillHour == null
            ? h
            : (h > latestBillHour ? h : latestBillHour);
        final (_, upi, card) = _tenderBucketsForBill(bill);
        salesByHour[h] = PgFormatters.roundMoney(
          (salesByHour[h] ?? 0) + bill.grandTotal,
        );
        digitalByHour[h] = PgFormatters.roundMoney(
          (digitalByHour[h] ?? 0) + upi + card,
        );
        billsByHour[h] = (billsByHour[h] ?? 0) + 1;
      }

      var endHour = isToday
          ? (latestBillHour != null && latestBillHour > refNow.hour
                ? latestBillHour
                : refNow.hour)
          : (latestBillHour != null && latestBillHour > 21
                ? latestBillHour
                : 21);
      var startHour = earliestBillHour != null && earliestBillHour < 8
          ? earliestBillHour
          : 8;
      if (endHour < startHour) {
        startHour = (endHour - 5).clamp(0, 23);
      }
      if (endHour - startHour + 1 < 6) {
        startHour = (endHour - 5).clamp(0, startHour);
        if (endHour - startHour + 1 < 6) {
          endHour = (startHour + 5).clamp(0, 23);
        }
      }

      final buckets = <DashboardHourlyBucket>[
        for (var h = startHour; h <= endHour; h++)
          DashboardHourlyBucket(
            hour: h,
            shortLabel: _formatHourShort(h),
            axisLabel: _formatHourAxis(h),
            totalSales: salesByHour[h] ?? 0.0,
            digitalSales: digitalByHour[h] ?? 0.0,
            billCount: billsByHour[h] ?? 0,
          ),
      ];

      int? peakIndex;
      var peakLabel = '—';
      if (activeBills.isNotEmpty) {
        var bestIdx = 0;
        for (var i = 1; i < buckets.length; i++) {
          final cand = buckets[i];
          final best = buckets[bestIdx];
          if (cand.totalSales > best.totalSales ||
              (cand.totalSales == best.totalSales &&
                  cand.billCount > best.billCount)) {
            bestIdx = i;
          }
        }
        if (buckets[bestIdx].totalSales > 0 || buckets[bestIdx].billCount > 0) {
          peakIndex = bestIdx;
          peakLabel = buckets[bestIdx].axisLabel;
        }
      }

      return DashboardSalesCurveData(
        buckets: buckets,
        peakLabel: peakLabel,
        peakIndex: peakIndex,
        totalSales: totalSales,
        cashSales: cashSales,
        digitalSales: digitalSales,
        billCount: activeBills.length,
        isMultiDay: false,
      );
    }

    // Multi-day curve: 1 bucket per calendar day across range.
    final shortFmt = spanDays <= 7 ? DateFormat('E') : DateFormat('d MMM');
    final axisFmt = DateFormat('d MMM');
    final salesByDay = <String, double>{};
    final digitalByDay = <String, double>{};
    final billsByDay = <String, int>{};
    String dayKey(DateTime d) => '${d.year}-${d.month}-${d.day}';

    for (final bill in activeBills) {
      final k = dayKey(bill.createdAt.toLocal());
      final (_, upi, card) = _tenderBucketsForBill(bill);
      salesByDay[k] = PgFormatters.roundMoney(
        (salesByDay[k] ?? 0.0) + bill.grandTotal,
      );
      digitalByDay[k] = PgFormatters.roundMoney(
        (digitalByDay[k] ?? 0.0) + upi + card,
      );
      billsByDay[k] = (billsByDay[k] ?? 0) + 1;
    }

    final buckets = <DashboardHourlyBucket>[
      for (var i = 0; i < spanDays; i++)
        () {
          final day = DateTime(startDay.year, startDay.month, startDay.day + i);
          final k = dayKey(day);
          return DashboardHourlyBucket(
            hour: i,
            shortLabel: shortFmt.format(day),
            axisLabel: axisFmt.format(day),
            totalSales: salesByDay[k] ?? 0.0,
            digitalSales: digitalByDay[k] ?? 0.0,
            billCount: billsByDay[k] ?? 0,
          );
        }(),
    ];

    int? peakIndex;
    var peakLabel = '—';
    if (activeBills.isNotEmpty) {
      var bestIdx = 0;
      for (var i = 1; i < buckets.length; i++) {
        if (buckets[i].totalSales > buckets[bestIdx].totalSales ||
            (buckets[i].totalSales == buckets[bestIdx].totalSales &&
                buckets[i].billCount > buckets[bestIdx].billCount)) {
          bestIdx = i;
        }
      }
      if (buckets[bestIdx].totalSales > 0 || buckets[bestIdx].billCount > 0) {
        peakIndex = bestIdx;
        peakLabel = buckets[bestIdx].axisLabel;
      }
    }

    return DashboardSalesCurveData(
      buckets: buckets,
      peakLabel: peakLabel,
      peakIndex: peakIndex,
      totalSales: totalSales,
      cashSales: cashSales,
      digitalSales: digitalSales,
      billCount: activeBills.length,
      isMultiDay: true,
    );
  }

  /// Computes hourly rush-hour density and 4 service slots for any [ReportDateRange].
  static DashboardBusyHoursData calculateBusyHoursForRange({
    required List<BillModel> bills,
    required ReportDateRange range,
  }) {
    final ordersByHour = List<int>.filled(24, 0);
    final salesByHour = List<double>.filled(24, 0.0);
    int? earliestHour;
    int? latestHour;
    var totalOrders = 0;

    for (final bill in bills) {
      if (bill.isVoided || !range.contains(bill.createdAt)) continue;
      final h = bill.createdAt.toLocal().hour.clamp(0, 23);
      ordersByHour[h] += 1;
      salesByHour[h] = PgFormatters.roundMoney(
        salesByHour[h] + bill.grandTotal,
      );
      totalOrders += 1;
      earliestHour = earliestHour == null
          ? h
          : (h < earliestHour ? h : earliestHour);
      latestHour = latestHour == null ? h : (h > latestHour ? h : latestHour);
    }

    final busyStart = (earliestHour != null && earliestHour < 9
            ? earliestHour
            : 9)
        .clamp(0, 23);
    final busyEnd = (latestHour != null && latestHour > 22 ? latestHour : 22)
        .clamp(0, 23);
    final maxOrders = ordersByHour.fold<int>(0, (m, v) => v > m ? v : m);

    final buckets = <DashboardBusyHourBucket>[
      for (var h = busyStart; h <= busyEnd; h++)
        DashboardBusyHourBucket(
          hour: h,
          shortLabel: _formatHourShort(h),
          axisLabel: _formatHourAxis(h),
          orderCount: ordersByHour[h],
          todayOrderCount: ordersByHour[h],
          totalSales: salesByHour[h],
          todaySales: salesByHour[h],
          intensity: maxOrders > 0
              ? (ordersByHour[h] / maxOrders).clamp(0.0, 1.0)
              : 0.0,
        ),
    ];

    var bestWindowStart = 0;
    var bestWindowOrders = 0;
    var bestWindowSales = 0.0;
    for (var h = 0; h <= 22; h++) {
      final combinedOrders = ordersByHour[h] + ordersByHour[h + 1];
      final combinedSales = salesByHour[h] + salesByHour[h + 1];
      if (combinedOrders > bestWindowOrders ||
          (combinedOrders == bestWindowOrders &&
              combinedOrders > 0 &&
              combinedSales > bestWindowSales)) {
        bestWindowStart = h;
        bestWindowOrders = combinedOrders;
        bestWindowSales = combinedSales;
      }
    }
    final busiestWindowLabel = bestWindowOrders > 0
        ? '${_formatHourShort(bestWindowStart)} – ${_formatHourShort((bestWindowStart + 2) % 24)}'
        : '—';

    int sumOrders(Iterable<int> hours) =>
        hours.fold<int>(0, (sum, h) => sum + ordersByHour[h]);
    double sumSales(Iterable<int> hours) => PgFormatters.roundMoney(
      hours.fold<double>(0.0, (sum, h) => sum + salesByHour[h]),
    );

    const breakfastHours = [5, 6, 7, 8, 9, 10, 11];
    const lunchHours = [12, 13, 14, 15];
    const eveningHours = [16, 17, 18];
    const dinnerHours = [19, 20, 21, 22, 23, 0, 1, 2, 3, 4];

    final rawSlots = <(String label, String range, int orders, double rev)>[
      (
        'Breakfast',
        '5 AM – 12 PM',
        sumOrders(breakfastHours),
        sumSales(breakfastHours),
      ),
      ('Lunch', '12 PM – 4 PM', sumOrders(lunchHours), sumSales(lunchHours)),
      (
        'Evening',
        '4 PM – 7 PM',
        sumOrders(eveningHours),
        sumSales(eveningHours),
      ),
      (
        'Dinner',
        '7 PM – 5 AM',
        sumOrders(dinnerHours),
        sumSales(dinnerHours),
      ),
    ];
    var peakSlotIdx = -1;
    for (var i = 0; i < rawSlots.length; i++) {
      if (rawSlots[i].$3 <= 0) continue;
      if (peakSlotIdx == -1 ||
          rawSlots[i].$3 > rawSlots[peakSlotIdx].$3 ||
          (rawSlots[i].$3 == rawSlots[peakSlotIdx].$3 &&
              rawSlots[i].$4 > rawSlots[peakSlotIdx].$4)) {
        peakSlotIdx = i;
      }
    }
    final serviceSlots = <DashboardServiceSlot>[
      for (var i = 0; i < rawSlots.length; i++)
        DashboardServiceSlot(
          label: rawSlots[i].$1,
          timeRange: rawSlots[i].$2,
          orderCount: rawSlots[i].$3,
          revenue: rawSlots[i].$4,
          sharePercent: totalOrders > 0
              ? PgFormatters.roundMoney(
                  (rawSlots[i].$3 / totalOrders) * 100.0,
                )
              : 0.0,
          isPeak: i == peakSlotIdx,
        ),
    ];
    final busiestPeriodLabel =
        peakSlotIdx >= 0 ? '${rawSlots[peakSlotIdx].$1} Rush' : '—';

    return DashboardBusyHoursData(
      buckets: buckets,
      busiestWindowLabel: busiestWindowLabel,
      busiestPeriodLabel: busiestPeriodLabel,
      serviceSlots: serviceSlots,
      totalOrders: totalOrders,
    );
  }

  /// Computes momentum bar chart columns for any [ReportDateRange].
  ///
  /// Single-day ranges group into 8 two-hour blocks (8 AM – 12 AM).
  /// Multi-day ranges produce one column per calendar day.
  static DashboardMomentumData calculateMomentumForRange({
    required List<BillModel> bills,
    required ReportDateRange range,
    required DateTime now,
  }) {
    final refNow = now.toLocal();
    final startLocal = range.start.toLocal();
    final endLocal = range.end.toLocal();
    final startDay = DateTime(startLocal.year, startLocal.month, startLocal.day);
    final endDay = DateTime(endLocal.year, endLocal.month, endLocal.day);
    final spanDays = endDay.difference(startDay).inDays + 1;
    final isSingleDay = spanDays <= 1;

    final activeBills = bills
        .where((b) => !b.isVoided && range.contains(b.createdAt))
        .toList();

    if (isSingleDay) {
      const labels = ['8A', '10A', '12P', '2P', '4P', '6P', '8P', '10P'];
      const starts = [8, 10, 12, 14, 16, 18, 20, 22];
      final sales = List<double>.filled(8, 0.0);
      final counts = List<int>.filled(8, 0);

      for (final bill in activeBills) {
        final h = bill.createdAt.toLocal().hour;
        var slot = ((h - 8) ~/ 2);
        if (slot < 0) slot = 0;
        if (slot > 7) slot = 7;
        sales[slot] = PgFormatters.roundMoney(sales[slot] + bill.grandTotal);
        counts[slot] += 1;
      }

      final isTodayDate = startDay.year == refNow.year &&
          startDay.month == refNow.month &&
          startDay.day == refNow.day;
      final currentSlot = ((refNow.hour - 8) ~/ 2).clamp(0, 7);

      final points = <DashboardDailyTrendPoint>[
        for (var i = 0; i < 8; i++)
          DashboardDailyTrendPoint(
            date: DateTime(
              startDay.year,
              startDay.month,
              startDay.day,
              starts[i],
            ),
            dayLabel: labels[i],
            shortDate:
                '${_formatHourShort(starts[i])} – ${_formatHourShort((starts[i] + 2) % 24)}',
            netSales: sales[i],
            billCount: counts[i],
            isToday: isTodayDate && i == currentSlot,
          ),
      ];

      final totalSales = PgFormatters.roundMoney(
        points.fold<double>(0.0, (s, p) => s + p.netSales),
      );
      final totalBills = activeBills.length;
      final bestPoint = totalSales > 0
          ? points.reduce((a, b) => b.netSales > a.netSales ? b : a)
          : null;

      return DashboardMomentumData(
        points: points,
        totalSales: totalSales,
        avgPerSlot: totalSales / points.length,
        totalBills: totalBills,
        bestPoint: bestPoint,
        isSingleDay: true,
      );
    }

    final dayFmt = spanDays <= 7 ? DateFormat('E') : DateFormat('d');
    final shortDateFmt = DateFormat('d MMM');
    final salesByDay = <String, double>{};
    final countsByDay = <String, int>{};
    String dayKey(DateTime d) => '${d.year}-${d.month}-${d.day}';

    for (final bill in activeBills) {
      final k = dayKey(bill.createdAt.toLocal());
      salesByDay[k] = PgFormatters.roundMoney(
        (salesByDay[k] ?? 0.0) + bill.grandTotal,
      );
      countsByDay[k] = (countsByDay[k] ?? 0) + 1;
    }

    final points = <DashboardDailyTrendPoint>[
      for (var i = 0; i < spanDays; i++)
        () {
          final day = DateTime(startDay.year, startDay.month, startDay.day + i);
          final k = dayKey(day);
          final isToday = day.year == refNow.year &&
              day.month == refNow.month &&
              day.day == refNow.day;
          return DashboardDailyTrendPoint(
            date: day,
            dayLabel: isToday && spanDays <= 7 ? 'Today' : dayFmt.format(day),
            shortDate: shortDateFmt.format(day),
            netSales: salesByDay[k] ?? 0.0,
            billCount: countsByDay[k] ?? 0,
            isToday: isToday,
          );
        }(),
    ];

    final totalSales = PgFormatters.roundMoney(
      points.fold<double>(0.0, (s, p) => s + p.netSales),
    );
    final bestPoint = totalSales > 0
        ? points.reduce((a, b) => b.netSales > a.netSales ? b : a)
        : null;

    return DashboardMomentumData(
      points: points,
      totalSales: totalSales,
      avgPerSlot: points.isEmpty ? 0.0 : totalSales / points.length,
      totalBills: activeBills.length,
      bestPoint: bestPoint,
      isSingleDay: false,
    );
  }

  /// Computes payment mix, order channel mix, and top 5 dishes for any [ReportDateRange].
  static DashboardMixDishesData calculateMixAndDishesForRange({
    required List<BillModel> bills,
    required ReportDateRange range,
    required DateTime now,
  }) {
    final summary = calculate(
      bills: bills,
      preset: ReportDatePreset.custom,
      customRange: DateTimeRange(start: range.start, end: range.end),
      now: now,
    );
    return DashboardMixDishesData(
      paymentBreakdown: summary.paymentBreakdown,
      channelBreakdown: summary.channels,
      topDishes: summary.topDishes.take(5).toList(growable: false),
      totalSales: summary.netSales,
      activeBillCount: summary.activeBillCount,
    );
  }
}

class _DishAccum {
  _DishAccum({required this.menuItemId, required this.name});

  final String menuItemId;
  final String name;
  int qty = 0;
  double revenue = 0;
}
