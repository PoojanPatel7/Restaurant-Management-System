import 'dart:math' as math;

import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/models/models.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/utils/utils.dart';

/// Shared date range presets across all 7 dedicated report pages.
enum SuiteReportRange {
  today('Today'),
  last7Days('7D'),
  last30Days('30D'),
  last90Days('90D'),
  oneYear('1 Year'),
  allTime('All Time'),
  custom('Custom');

  const SuiteReportRange(this.label);
  final String label;
}

/// Persisted timeframe selection shared across the Reports Hub & all 7 pages.
final suiteReportRangeProvider = StateProvider<SuiteReportRange>(
  (_) => SuiteReportRange.oneYear,
);

/// Optional custom calendar range when [SuiteReportRange.custom] is selected.
final suiteCustomDateRangeProvider = StateProvider<DateTimeRange?>(
  (_) => null,
);

/// Resolved inclusive local date window for report calculations.
class SuiteDateWindow {
  const SuiteDateWindow({
    required this.start,
    required this.end,
    required this.preset,
    required this.priorStart,
    required this.priorEnd,
  });

  final DateTime start;
  final DateTime end;
  final SuiteReportRange preset;
  final DateTime priorStart;
  final DateTime priorEnd;

  int get spanDays =>
      math.max(1, end.difference(start).inDays + 1);

  bool contains(DateTime dt) {
    final local = dt.toLocal();
    return !local.isBefore(start) && !local.isAfter(end);
  }

  bool containsPrior(DateTime dt) {
    final local = dt.toLocal();
    return !local.isBefore(priorStart) && !local.isAfter(priorEnd);
  }

  String get label {
    if (preset == SuiteReportRange.allTime) return 'All Recorded History';
    final s = PgFormatters.date(start);
    final e = PgFormatters.date(end);
    return s == e ? s : '$s – $e';
  }

  static SuiteDateWindow resolve(
    SuiteReportRange preset, {
    DateTime? now,
    DateTimeRange? customRange,
    List<BillModel> bills = const [],
  }) {
    final ref = (now ?? DateTime.now()).toLocal();
    DateTime dayStart(DateTime d) => DateTime(d.year, d.month, d.day);
    DateTime dayEnd(DateTime d) =>
        DateTime(d.year, d.month, d.day, 23, 59, 59, 999);

    late DateTime start;
    late DateTime end;
    switch (preset) {
      case SuiteReportRange.today:
        start = dayStart(ref);
        end = dayEnd(ref);
      case SuiteReportRange.last7Days:
        start = DateTime(ref.year, ref.month, ref.day - 6);
        end = dayEnd(ref);
      case SuiteReportRange.last30Days:
        start = DateTime(ref.year, ref.month, ref.day - 29);
        end = dayEnd(ref);
      case SuiteReportRange.last90Days:
        start = DateTime(ref.year, ref.month, ref.day - 89);
        end = dayEnd(ref);
      case SuiteReportRange.oneYear:
        start = DateTime(ref.year - 1, ref.month, ref.day + 1);
        end = dayEnd(ref);
      case SuiteReportRange.allTime:
        if (bills.isNotEmpty) {
          var earliest = bills.first.createdAt.toLocal();
          var latest = earliest;
          for (final b in bills) {
            final t = b.createdAt.toLocal();
            if (t.isBefore(earliest)) earliest = t;
            if (t.isAfter(latest)) latest = t;
          }
          start = dayStart(earliest);
          end = dayEnd(latest.isAfter(ref) ? latest : ref);
        } else {
          start = DateTime(ref.year - 1, ref.month, ref.day);
          end = dayEnd(ref);
        }
      case SuiteReportRange.custom:
        if (customRange != null) {
          start = dayStart(customRange.start.toLocal());
          end = dayEnd(customRange.end.toLocal());
        } else {
          start = DateTime(ref.year, ref.month, ref.day - 29);
          end = dayEnd(ref);
        }
    }

    final span = math.max(1, end.difference(start).inDays + 1);
    final priorEndDay = DateTime(start.year, start.month, start.day - 1);
    final priorStartDay =
        DateTime(start.year, start.month, start.day - span);
    return SuiteDateWindow(
      start: start,
      end: end,
      preset: preset,
      priorStart: priorStartDay,
      priorEnd: dayEnd(priorEndDay),
    );
  }
}

/// Severity tone for actionable restaurant insights & survey recommendations.
enum InsightTone { positive, neutral, attention, warning }

/// Plain-English restaurant insight / operational survey finding.
class ReportInsight {
  const ReportInsight({
    required this.title,
    required this.detail,
    required this.metricBadge,
    required this.tone,
  });

  final String title;
  final String detail;
  final String metricBadge;
  final InsightTone tone;
}

/// Bar chart bucket shared across all 7 report pages.
class ReportChartPoint {
  const ReportChartPoint({
    required this.label,
    required this.shortLabel,
    required this.value,
    this.secondaryValue = 0,
    this.count = 0,
  });

  final String label;
  final String shortLabel;
  final double value;
  final double secondaryValue;
  final int count;
}

/// Horizontal proportional breakdown row.
class ReportProportionItem {
  const ReportProportionItem({
    required this.label,
    required this.subtitle,
    required this.value,
    required this.sharePercent,
    this.count = 0,
  });

  final String label;
  final String subtitle;
  final double value;
  final double sharePercent;
  final int count;
}

// ============================================================================
// 1. SALES REPORT DATA
// ============================================================================

class StaffSalesRow {
  const StaffSalesRow({
    required this.name,
    required this.billCount,
    required this.revenue,
    required this.avgBill,
    required this.sharePercent,
  });

  final String name;
  final int billCount;
  final double revenue;
  final double avgBill;
  final double sharePercent;
}

class SalesReportData {
  const SalesReportData({
    required this.window,
    required this.grossSales,
    required this.netSales,
    required this.totalDiscounts,
    required this.totalTax,
    required this.billCount,
    required this.voidedCount,
    required this.voidedValue,
    required this.aov,
    required this.totalUnitsSold,
    required this.avgItemsPerBill,
    required this.growthPercent,
    required this.paymentMix,
    required this.channelMix,
    required this.trendSeries,
    required this.weekdaySeries,
    required this.hourlySeries,
    required this.shiftMix,
    required this.staffLeaderboard,
    required this.peakDayLabel,
    required this.peakHourLabel,
    required this.insights,
  });

  final SuiteDateWindow window;
  final double grossSales;
  final double netSales;
  final double totalDiscounts;
  final double totalTax;
  final int billCount;
  final int voidedCount;
  final double voidedValue;
  final double aov;
  final int totalUnitsSold;
  final double avgItemsPerBill;
  final double? growthPercent;
  final List<ReportProportionItem> paymentMix;
  final List<ReportProportionItem> channelMix;
  final List<ReportChartPoint> trendSeries;
  final List<ReportChartPoint> weekdaySeries;
  final List<ReportChartPoint> hourlySeries;
  final List<ReportProportionItem> shiftMix;
  final List<StaffSalesRow> staffLeaderboard;
  final String peakDayLabel;
  final String peakHourLabel;
  final List<ReportInsight> insights;
}

// ============================================================================
// 2. EXPENSE REPORT DATA
// ============================================================================

class ExpenseCategoryStat {
  const ExpenseCategoryStat({
    required this.category,
    required this.amount,
    required this.count,
    required this.sharePercent,
    required this.avgEntry,
  });

  final String category;
  final double amount;
  final int count;
  final double sharePercent;
  final double avgEntry;
}

class ExpenseReportData {
  const ExpenseReportData({
    required this.window,
    required this.totalExpenses,
    required this.expenseCount,
    required this.avgExpense,
    required this.dailyBurnRate,
    required this.expenseToSalesRatio,
    required this.growthPercent,
    required this.categories,
    required this.monthlySeries,
    required this.paymentMix,
    required this.topExpenses,
    required this.allExpenses,
    required this.insights,
  });

  final SuiteDateWindow window;
  final double totalExpenses;
  final int expenseCount;
  final double avgExpense;
  final double dailyBurnRate;
  final double expenseToSalesRatio;
  final double? growthPercent;
  final List<ExpenseCategoryStat> categories;
  final List<ReportChartPoint> monthlySeries;
  final List<ReportProportionItem> paymentMix;
  final List<ExpenseItem> topExpenses;
  final List<ExpenseItem> allExpenses;
  final List<ReportInsight> insights;
}

// ============================================================================
// 3. GST REPORT DATA
// ============================================================================

class GstSlabStat {
  const GstSlabStat({
    required this.ratePercent,
    required this.taxableAmount,
    required this.cgst,
    required this.sgst,
    required this.totalTax,
    required this.itemUnits,
  });

  final double ratePercent;
  final double taxableAmount;
  final double cgst;
  final double sgst;
  final double totalTax;
  final int itemUnits;
}

class GstComplianceItem {
  const GstComplianceItem({
    required this.label,
    required this.detail,
    required this.passed,
  });

  final String label;
  final String detail;
  final bool passed;
}

class GstReportData {
  const GstReportData({
    required this.window,
    required this.totalInvoices,
    required this.gstInvoicesCount,
    required this.nonGstInvoicesCount,
    required this.taxableTurnover,
    required this.cgstTotal,
    required this.sgstTotal,
    required this.totalGstCollected,
    required this.gstGrandTotal,
    required this.nonGstTurnover,
    required this.slabs,
    required this.monthlySeries,
    required this.registerBills,
    required this.checklist,
    required this.insights,
  });

  final SuiteDateWindow window;
  final int totalInvoices;
  final int gstInvoicesCount;
  final int nonGstInvoicesCount;
  final double taxableTurnover;
  final double cgstTotal;
  final double sgstTotal;
  final double totalGstCollected;
  final double gstGrandTotal;
  final double nonGstTurnover;
  final List<GstSlabStat> slabs;
  final List<ReportChartPoint> monthlySeries;
  final List<BillModel> registerBills;
  final List<GstComplianceItem> checklist;
  final List<ReportInsight> insights;
}

// ============================================================================
// 4. ALL TABLES REPORT DATA
// ============================================================================

class TablePerformanceRow {
  const TablePerformanceRow({
    required this.tableId,
    required this.code,
    required this.name,
    required this.zone,
    required this.capacity,
    required this.billCount,
    required this.sessionCount,
    required this.revenue,
    required this.avgBill,
    required this.revenuePerSeat,
    required this.avgTurnMinutes,
    required this.sharePercent,
    required this.tier,
  });

  final String tableId;
  final String code;
  final String name;
  final String zone;
  final int capacity;
  final int billCount;
  final int sessionCount;
  final double revenue;
  final double avgBill;
  final double revenuePerSeat;
  final double avgTurnMinutes;
  final double sharePercent;
  final String tier; // Star | Steady | Underutilized
}

class ZonePerformanceStat {
  const ZonePerformanceStat({
    required this.zone,
    required this.tableCount,
    required this.seatCount,
    required this.billCount,
    required this.revenue,
    required this.avgTurnMinutes,
    required this.sharePercent,
  });

  final String zone;
  final int tableCount;
  final int seatCount;
  final int billCount;
  final double revenue;
  final double avgTurnMinutes;
  final double sharePercent;
}

class TableReportData {
  const TableReportData({
    required this.window,
    required this.totalTables,
    required this.totalSeats,
    required this.totalDineInRevenue,
    required this.totalDineInBills,
    required this.avgRevenuePerTable,
    required this.avgRevenuePerSeat,
    required this.avgTurnMinutes,
    required this.topTableCode,
    required this.topZoneName,
    required this.zones,
    required this.tables,
    required this.hourlyOccupancy,
    required this.insights,
  });

  final SuiteDateWindow window;
  final int totalTables;
  final int totalSeats;
  final double totalDineInRevenue;
  final int totalDineInBills;
  final double avgRevenuePerTable;
  final double avgRevenuePerSeat;
  final double avgTurnMinutes;
  final String topTableCode;
  final String topZoneName;
  final List<ZonePerformanceStat> zones;
  final List<TablePerformanceRow> tables;
  final List<ReportChartPoint> hourlyOccupancy;
  final List<ReportInsight> insights;
}

// ============================================================================
// 5. STOCK & CONSUMPTION REPORT DATA
// ============================================================================

enum StockVelocityStatus {
  outOfStock('Out of Stock'),
  highDemand('High Demand'),
  healthy('Healthy'),
  slowMover('Slow Mover');

  const StockVelocityStatus(this.label);
  final String label;
}

class StockVelocityRow {
  const StockVelocityRow({
    required this.item,
    required this.categoryName,
    required this.unitsSold,
    required this.dailyVelocity,
    required this.weeklyPrepForecast,
    required this.revenue,
    required this.status,
  });

  final MenuItem item;
  final String categoryName;
  final int unitsSold;
  final double dailyVelocity;
  final int weeklyPrepForecast;
  final double revenue;
  final StockVelocityStatus status;
}

class StockReportData {
  const StockReportData({
    required this.window,
    required this.totalSkus,
    required this.inStockCount,
    required this.outOfStockCount,
    required this.highDemandCount,
    required this.slowMoverCount,
    required this.procurementSpend,
    required this.foodCostRatioPercent,
    required this.totalUnitsConsumed,
    required this.rows,
    required this.categoryConsumption,
    required this.procurementMonthly,
    required this.insights,
  });

  final SuiteDateWindow window;
  final int totalSkus;
  final int inStockCount;
  final int outOfStockCount;
  final int highDemandCount;
  final int slowMoverCount;
  final double procurementSpend;
  final double foodCostRatioPercent;
  final int totalUnitsConsumed;
  final List<StockVelocityRow> rows;
  final List<ReportProportionItem> categoryConsumption;
  final List<ReportChartPoint> procurementMonthly;
  final List<ReportInsight> insights;
}

// ============================================================================
// 6. MENU ENGINEERING REPORT DATA
// ============================================================================

enum MenuBcgQuadrant {
  star('Star', 'High Popularity · High Revenue — Feature & Protect'),
  plowhorse('Plowhorse', 'High Volume · Lower Price — Bundle or Reprice +5%'),
  puzzle('Puzzle', 'High Price · Lower Volume — Highlight & Upsell'),
  dog('Dog', 'Low Volume · Low Revenue — Refresh or Trim');

  const MenuBcgQuadrant(this.label, this.advice);
  final String label;
  final String advice;
}

class MenuEngineeringRow {
  const MenuEngineeringRow({
    required this.item,
    required this.categoryName,
    required this.unitsSold,
    required this.revenue,
    required this.sharePercent,
    required this.avgSellingPrice,
    required this.quadrant,
  });

  final MenuItem item;
  final String categoryName;
  final int unitsSold;
  final double revenue;
  final double sharePercent;
  final double avgSellingPrice;
  final MenuBcgQuadrant quadrant;
}

class MenuCategoryPerf {
  const MenuCategoryPerf({
    required this.categoryId,
    required this.categoryName,
    required this.dishCount,
    required this.unitsSold,
    required this.revenue,
    required this.sharePercent,
  });

  final String categoryId;
  final String categoryName;
  final int dishCount;
  final int unitsSold;
  final double revenue;
  final double sharePercent;
}

class MenuReportData {
  const MenuReportData({
    required this.window,
    required this.totalDishes,
    required this.soldDishesCount,
    required this.unsoldDishesCount,
    required this.totalUnitsSold,
    required this.totalMenuRevenue,
    required this.avgDishPrice,
    required this.addOnAttachPercent,
    required this.variantUsagePercent,
    required this.starCount,
    required this.plowhorseCount,
    required this.puzzleCount,
    required this.dogCount,
    required this.dietaryMix,
    required this.categories,
    required this.rows,
    required this.insights,
  });

  final SuiteDateWindow window;
  final int totalDishes;
  final int soldDishesCount;
  final int unsoldDishesCount;
  final int totalUnitsSold;
  final double totalMenuRevenue;
  final double avgDishPrice;
  final double addOnAttachPercent;
  final double variantUsagePercent;
  final int starCount;
  final int plowhorseCount;
  final int puzzleCount;
  final int dogCount;
  final List<ReportProportionItem> dietaryMix;
  final List<MenuCategoryPerf> categories;
  final List<MenuEngineeringRow> rows;
  final List<ReportInsight> insights;
}

// ============================================================================
// 7. PROFIT & LOSS REPORT DATA
// ============================================================================

class MonthlyPnlRow {
  const MonthlyPnlRow({
    required this.monthKey,
    required this.label,
    required this.revenue,
    required this.cogs,
    required this.opex,
    required this.netProfit,
    required this.marginPercent,
    required this.billCount,
  });

  final String monthKey;
  final String label;
  final double revenue;
  final double cogs;
  final double opex;
  final double netProfit;
  final double marginPercent;
  final int billCount;
}

class PnlReportData {
  const PnlReportData({
    required this.window,
    required this.grossSales,
    required this.discounts,
    required this.voidedValue,
    required this.netRevenue,
    required this.cogsTotal,
    required this.grossProfit,
    required this.grossMarginPercent,
    required this.operatingExpenses,
    required this.netProfit,
    required this.netMarginPercent,
    required this.gstCollected,
    required this.dailyBreakEven,
    required this.avgDailyRevenue,
    required this.healthScore,
    required this.healthGrade,
    required this.expenseGroups,
    required this.monthlyRows,
    required this.insights,
  });

  final SuiteDateWindow window;
  final double grossSales;
  final double discounts;
  final double voidedValue;
  final double netRevenue;
  final double cogsTotal;
  final double grossProfit;
  final double grossMarginPercent;
  final double operatingExpenses;
  final double netProfit;
  final double netMarginPercent;
  final double gstCollected;
  final double dailyBreakEven;
  final double avgDailyRevenue;
  final int healthScore;
  final String healthGrade;
  final List<ReportProportionItem> expenseGroups;
  final List<MonthlyPnlRow> monthlyRows;
  final List<ReportInsight> insights;
}

// ============================================================================
// MASTER COMPUTATION ENGINE (Single-Pass, Fast for 1-Year Big Data)
// ============================================================================

abstract final class ReportSuiteEngine {
  static bool _isCogsCategory(String rawCategory) {
    final c = rawCategory.trim().toLowerCase();
    return c.contains('ingredient') ||
        c.contains('grocer') ||
        c.contains('veg') ||
        c.contains('dairy') ||
        c.contains('meat') ||
        c.contains('packaging') ||
        c.contains('raw') ||
        c.contains('beverage') ||
        c.contains('stock') ||
        c.contains('spice') ||
        c.contains('inventory');
  }

  static double? _pctGrowth(double current, double prior) {
    if (prior <= 0) return null;
    return PgFormatters.roundMoney(((current - prior) / prior) * 100);
  }

  static String _monthKey(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}';

  static String _monthLabel(DateTime dt) => DateFormat('MMM yy').format(dt);
  static String _monthShort(DateTime dt) => DateFormat('MMM').format(dt);

  static List<DateTime> _monthsInWindow(SuiteDateWindow w) {
    final out = <DateTime>[];
    var cursor = DateTime(w.start.year, w.start.month, 1);
    final limit = DateTime(w.end.year, w.end.month, 1);
    var guard = 0;
    while (!cursor.isAfter(limit) && guard < 24) {
      out.add(cursor);
      cursor = DateTime(cursor.year, cursor.month + 1, 1);
      guard++;
    }
    if (out.isEmpty) out.add(DateTime(w.end.year, w.end.month, 1));
    return out;
  }

  // ── 1. SALES REPORT ────────────────────────────────────────────────────────
  static SalesReportData computeSales(
    PlateGridState state,
    SuiteDateWindow window,
  ) {
    double grossSales = 0;
    double netSales = 0;
    double totalDiscounts = 0;
    double totalTax = 0;
    int billCount = 0;
    int voidedCount = 0;
    double voidedValue = 0;
    int totalUnits = 0;
    double priorNetSales = 0;

    double cashAmt = 0, upiAmt = 0, cardAmt = 0;
    int cashCnt = 0, upiCnt = 0, cardCnt = 0, splitCnt = 0;
    double dineInAmt = 0, directAmt = 0, takeawayAmt = 0;
    int dineInCnt = 0, directCnt = 0, takeawayCnt = 0;

    final hourlySales = List<double>.filled(24, 0);
    final hourlyCounts = List<int>.filled(24, 0);
    final weekdaySales = List<double>.filled(7, 0); // 0=Mon..6=Sun
    final weekdayCounts = List<int>.filled(7, 0);
    final shiftSales = <String, double>{
      'Breakfast (6–11 AM)': 0,
      'Lunch (11 AM–4 PM)': 0,
      'Evening (4–7 PM)': 0,
      'Dinner (7 PM–1 AM)': 0,
    };
    final shiftCounts = <String, int>{
      for (final k in shiftSales.keys) k: 0,
    };

    final staffRev = <String, double>{};
    final staffCnt = <String, int>{};

    final useMonthlyTrend = window.spanDays > 45;
    final months = _monthsInWindow(window);
    final monthTotals = <String, double>{for (final m in months) _monthKey(m): 0};
    final monthCounts = <String, int>{for (final m in months) _monthKey(m): 0};
    final dayTotals = <String, double>{};
    final dayCounts = <String, int>{};

    for (final b in state.bills) {
      if (window.containsPrior(b.createdAt) && !b.isVoided) {
        priorNetSales += b.grandTotal;
      }
      if (!window.contains(b.createdAt)) continue;
      if (b.isVoided) {
        voidedCount++;
        voidedValue += b.grandTotal;
        continue;
      }

      billCount++;
      grossSales += b.subtotal;
      totalDiscounts += b.discountAmount;
      totalTax += b.totalTax;
      netSales += b.grandTotal;

      for (final item in b.items) {
        if (!item.isVoided) totalUnits += item.qty;
      }

      switch (b.paymentMode) {
        case PaymentMode.cash:
          cashAmt += b.grandTotal;
          cashCnt++;
        case PaymentMode.upi:
          upiAmt += b.grandTotal;
          upiCnt++;
        case PaymentMode.card:
          cardAmt += b.grandTotal;
          cardCnt++;
        case PaymentMode.split:
          splitCnt++;
          final c = b.paymentBreakdown['cash'] ?? 0;
          final u = b.paymentBreakdown['upi'] ?? 0;
          final cd = b.paymentBreakdown['card'] ?? 0;
          if (c + u + cd > 0) {
            cashAmt += c;
            upiAmt += u;
            cardAmt += cd;
          } else {
            cashAmt += b.grandTotal;
          }
      }

      switch (b.orderType) {
        case OrderType.table:
          dineInAmt += b.grandTotal;
          dineInCnt++;
        case OrderType.directCounter:
          directAmt += b.grandTotal;
          directCnt++;
        case OrderType.takeaway:
          takeawayAmt += b.grandTotal;
          takeawayCnt++;
      }

      final local = b.createdAt.toLocal();
      hourlySales[local.hour] += b.grandTotal;
      hourlyCounts[local.hour]++;

      final wd = (local.weekday - 1).clamp(0, 6);
      weekdaySales[wd] += b.grandTotal;
      weekdayCounts[wd]++;

      final shiftKey = local.hour >= 6 && local.hour < 11
          ? 'Breakfast (6–11 AM)'
          : (local.hour >= 11 && local.hour < 16
                ? 'Lunch (11 AM–4 PM)'
                : (local.hour >= 16 && local.hour < 19
                      ? 'Evening (4–7 PM)'
                      : 'Dinner (7 PM–1 AM)'));
      shiftSales[shiftKey] = (shiftSales[shiftKey] ?? 0) + b.grandTotal;
      shiftCounts[shiftKey] = (shiftCounts[shiftKey] ?? 0) + 1;

      final staffName =
          b.createdByName.trim().isEmpty ? 'Counter Staff' : b.createdByName.trim();
      staffRev[staffName] = (staffRev[staffName] ?? 0) + b.grandTotal;
      staffCnt[staffName] = (staffCnt[staffName] ?? 0) + 1;

      if (useMonthlyTrend) {
        final mk = _monthKey(local);
        if (monthTotals.containsKey(mk)) {
          monthTotals[mk] = monthTotals[mk]! + b.grandTotal;
          monthCounts[mk] = monthCounts[mk]! + 1;
        }
      } else {
        final dk = DateFormat('yyyy-MM-dd').format(local);
        dayTotals[dk] = (dayTotals[dk] ?? 0) + b.grandTotal;
        dayCounts[dk] = (dayCounts[dk] ?? 0) + 1;
      }
    }

    final trendSeries = <ReportChartPoint>[];
    if (useMonthlyTrend) {
      for (final m in months) {
        final mk = _monthKey(m);
        trendSeries.add(
          ReportChartPoint(
            label: _monthLabel(m),
            shortLabel: _monthShort(m),
            value: PgFormatters.roundMoney(monthTotals[mk] ?? 0),
            count: monthCounts[mk] ?? 0,
          ),
        );
      }
    } else if (window.spanDays == 1) {
      for (var h = 8; h <= 23; h++) {
        final hLabel = h == 12
            ? '12P'
            : (h > 12 ? '${h - 12}P' : '${h}A');
        trendSeries.add(
          ReportChartPoint(
            label: '$h:00',
            shortLabel: hLabel,
            value: PgFormatters.roundMoney(hourlySales[h]),
            count: hourlyCounts[h],
          ),
        );
      }
    } else {
      final totalDays = math.min(window.spanDays, 31);
      final baseStart = DateTime(
        window.end.year,
        window.end.month,
        window.end.day - (totalDays - 1),
      );
      for (var i = 0; i < totalDays; i++) {
        final d = DateTime(baseStart.year, baseStart.month, baseStart.day + i);
        final dk = DateFormat('yyyy-MM-dd').format(d);
        trendSeries.add(
          ReportChartPoint(
            label: DateFormat('dd MMM').format(d),
            shortLabel: DateFormat('d').format(d),
            value: PgFormatters.roundMoney(dayTotals[dk] ?? 0),
            count: dayCounts[dk] ?? 0,
          ),
        );
      }
    }

    const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    var peakWdIdx = 0;
    for (var i = 1; i < 7; i++) {
      if (weekdaySales[i] > weekdaySales[peakWdIdx]) peakWdIdx = i;
    }
    var peakHr = 19;
    for (var h = 0; h < 24; h++) {
      if (hourlySales[h] > hourlySales[peakHr]) peakHr = h;
    }
    final peakHourFormatted =
        DateFormat('h a').format(DateTime(2027, 1, 1, peakHr));

    final payTotal = math.max(1.0, cashAmt + upiAmt + cardAmt);
    final paymentMix = [
      ReportProportionItem(
        label: 'UPI / Digital',
        subtitle: '$upiCnt direct + $splitCnt split bills',
        value: PgFormatters.roundMoney(upiAmt),
        sharePercent: PgFormatters.roundMoney((upiAmt / payTotal) * 100),
        count: upiCnt,
      ),
      ReportProportionItem(
        label: 'Cash',
        subtitle: '$cashCnt settled bills',
        value: PgFormatters.roundMoney(cashAmt),
        sharePercent: PgFormatters.roundMoney((cashAmt / payTotal) * 100),
        count: cashCnt,
      ),
      ReportProportionItem(
        label: 'Card',
        subtitle: '$cardCnt card swipes',
        value: PgFormatters.roundMoney(cardAmt),
        sharePercent: PgFormatters.roundMoney((cardAmt / payTotal) * 100),
        count: cardCnt,
      ),
    ];

    final chTotal = math.max(1.0, dineInAmt + directAmt + takeawayAmt);
    final channelMix = [
      ReportProportionItem(
        label: 'Dine-In Tables',
        subtitle: '$dineInCnt table bills',
        value: PgFormatters.roundMoney(dineInAmt),
        sharePercent: PgFormatters.roundMoney((dineInAmt / chTotal) * 100),
        count: dineInCnt,
      ),
      ReportProportionItem(
        label: 'Takeaway',
        subtitle: '$takeawayCnt parcel orders',
        value: PgFormatters.roundMoney(takeawayAmt),
        sharePercent: PgFormatters.roundMoney((takeawayAmt / chTotal) * 100),
        count: takeawayCnt,
      ),
      ReportProportionItem(
        label: 'Direct Counter',
        subtitle: '$directCnt quick bills',
        value: PgFormatters.roundMoney(directAmt),
        sharePercent: PgFormatters.roundMoney((directAmt / chTotal) * 100),
        count: directCnt,
      ),
    ];

    final shiftTotal = math.max(
      1.0,
      shiftSales.values.fold<double>(0, (a, b) => a + b),
    );
    final shiftMix = shiftSales.entries
        .map(
          (e) => ReportProportionItem(
            label: e.key,
            subtitle: '${shiftCounts[e.key] ?? 0} bills',
            value: PgFormatters.roundMoney(e.value),
            sharePercent: PgFormatters.roundMoney((e.value / shiftTotal) * 100),
            count: shiftCounts[e.key] ?? 0,
          ),
        )
        .toList();

    final staffRows = staffRev.entries.map((e) {
      final cnt = staffCnt[e.key] ?? 1;
      return StaffSalesRow(
        name: e.key,
        billCount: cnt,
        revenue: PgFormatters.roundMoney(e.value),
        avgBill: PgFormatters.roundMoney(e.value / cnt),
        sharePercent: netSales > 0
            ? PgFormatters.roundMoney((e.value / netSales) * 100)
            : 0,
      );
    }).toList()
      ..sort((a, b) => b.revenue.compareTo(a.revenue));

    final aov = billCount > 0 ? PgFormatters.roundMoney(netSales / billCount) : 0.0;
    final avgItems = billCount > 0 ? (totalUnits / billCount) : 0.0;
    final digitalShare = ((upiAmt + cardAmt) / payTotal) * 100;
    final discountRate = grossSales > 0 ? (totalDiscounts / grossSales) * 100 : 0.0;
    final voidRate =
        (billCount + voidedCount) > 0
            ? (voidedCount / (billCount + voidedCount)) * 100
            : 0.0;

    final insights = <ReportInsight>[
      ReportInsight(
        title: 'Peak Service Window',
        detail:
            '${dayNames[peakWdIdx]} is your highest-earning day and $peakHourFormatted is your busiest billing hour. Schedule extra kitchen & floor staff 30 mins ahead.',
        metricBadge: '${dayNames[peakWdIdx]} · $peakHourFormatted',
        tone: InsightTone.positive,
      ),
      ReportInsight(
        title: 'Digital vs Cash Payment Mix',
        detail:
            'Digital payments (UPI + Card) account for ${digitalShare.toStringAsFixed(1)}% of collections — faster checkouts and cleaner cash reconciliation.',
        metricBadge: '${digitalShare.toStringAsFixed(0)}% Digital',
        tone: digitalShare >= 55 ? InsightTone.positive : InsightTone.neutral,
      ),
      ReportInsight(
        title: discountRate > 6.5 ? 'Discount Leakage Watch' : 'Healthy Discount Discipline',
        detail:
            'Total discounts represent ${discountRate.toStringAsFixed(1)}% of gross sales (${PgFormatters.inr(totalDiscounts)}). Void rate is ${voidRate.toStringAsFixed(1)}% ($voidedCount bills).',
        metricBadge: '${discountRate.toStringAsFixed(1)}% Disc',
        tone: discountRate > 6.5 || voidRate > 4
            ? InsightTone.attention
            : InsightTone.positive,
      ),
    ];

    return SalesReportData(
      window: window,
      grossSales: PgFormatters.roundMoney(grossSales),
      netSales: PgFormatters.roundMoney(netSales),
      totalDiscounts: PgFormatters.roundMoney(totalDiscounts),
      totalTax: PgFormatters.roundMoney(totalTax),
      billCount: billCount,
      voidedCount: voidedCount,
      voidedValue: PgFormatters.roundMoney(voidedValue),
      aov: aov,
      totalUnitsSold: totalUnits,
      avgItemsPerBill: double.parse(avgItems.toStringAsFixed(1)),
      growthPercent: _pctGrowth(netSales, priorNetSales),
      paymentMix: paymentMix,
      channelMix: channelMix,
      trendSeries: trendSeries,
      weekdaySeries: [
        for (var i = 0; i < 7; i++)
          ReportChartPoint(
            label: dayNames[i],
            shortLabel: dayNames[i],
            value: PgFormatters.roundMoney(weekdaySales[i]),
            count: weekdayCounts[i],
          ),
      ],
      hourlySeries: [
        for (var h = 8; h <= 23; h++)
          ReportChartPoint(
            label: DateFormat('h a').format(DateTime(2027, 1, 1, h)),
            shortLabel: h == 12
                ? '12P'
                : (h > 12 ? '${h - 12}P' : '${h}A'),
            value: PgFormatters.roundMoney(hourlySales[h]),
            count: hourlyCounts[h],
          ),
      ],
      shiftMix: shiftMix,
      staffLeaderboard: staffRows,
      peakDayLabel: dayNames[peakWdIdx],
      peakHourLabel: peakHourFormatted,
      insights: insights,
    );
  }

  // ── 2. EXPENSE REPORT ──────────────────────────────────────────────────────
  static ExpenseReportData computeExpenses(
    PlateGridState state,
    SuiteDateWindow window,
  ) {
    double totalExp = 0;
    double priorExp = 0;
    double salesInWindow = 0;
    final filtered = <ExpenseItem>[];
    final catAmt = <String, double>{};
    final catCnt = <String, int>{};
    final payAmt = <PaymentMode, double>{};
    final payCnt = <PaymentMode, int>{};

    final months = _monthsInWindow(window);
    final monthTotals = <String, double>{for (final m in months) _monthKey(m): 0};
    final monthCounts = <String, int>{for (final m in months) _monthKey(m): 0};

    for (final b in state.bills) {
      if (!b.isVoided && window.contains(b.createdAt)) {
        salesInWindow += b.grandTotal;
      }
    }

    for (final e in state.expenses) {
      if (window.containsPrior(e.date)) {
        priorExp += e.amount;
      }
      if (!window.contains(e.date)) continue;
      filtered.add(e);
      totalExp += e.amount;
      final cat = e.category.trim().isEmpty ? 'General' : e.category.trim();
      catAmt[cat] = (catAmt[cat] ?? 0) + e.amount;
      catCnt[cat] = (catCnt[cat] ?? 0) + 1;
      payAmt[e.paymentMode] = (payAmt[e.paymentMode] ?? 0) + e.amount;
      payCnt[e.paymentMode] = (payCnt[e.paymentMode] ?? 0) + 1;

      final mk = _monthKey(e.date.toLocal());
      if (monthTotals.containsKey(mk)) {
        monthTotals[mk] = monthTotals[mk]! + e.amount;
        monthCounts[mk] = monthCounts[mk]! + 1;
      }
    }

    filtered.sort((a, b) => b.date.compareTo(a.date));
    final topExpenses = List<ExpenseItem>.from(filtered)
      ..sort((a, b) => b.amount.compareTo(a.amount));

    final categories = catAmt.entries.map((entry) {
      final cnt = catCnt[entry.key] ?? 1;
      return ExpenseCategoryStat(
        category: entry.key,
        amount: PgFormatters.roundMoney(entry.value),
        count: cnt,
        sharePercent: totalExp > 0
            ? PgFormatters.roundMoney((entry.value / totalExp) * 100)
            : 0,
        avgEntry: PgFormatters.roundMoney(entry.value / cnt),
      );
    }).toList()
      ..sort((a, b) => b.amount.compareTo(a.amount));

    final paymentMix = payAmt.entries.map((entry) {
      return ReportProportionItem(
        label: entry.key.label,
        subtitle: '${payCnt[entry.key] ?? 0} entries',
        value: PgFormatters.roundMoney(entry.value),
        sharePercent: totalExp > 0
            ? PgFormatters.roundMoney((entry.value / totalExp) * 100)
            : 0,
        count: payCnt[entry.key] ?? 0,
      );
    }).toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final ratio =
        salesInWindow > 0 ? PgFormatters.roundMoney((totalExp / salesInWindow) * 100) : 0.0;
    final topCat = categories.isNotEmpty ? categories.first : null;
    final dailyBurn = PgFormatters.roundMoney(totalExp / window.spanDays);

    final insights = <ReportInsight>[
      ReportInsight(
        title: topCat != null
            ? 'Largest Spend: ${topCat.category}'
            : 'No Expenses Recorded',
        detail: topCat != null
            ? '${topCat.category} accounts for ${topCat.sharePercent.toStringAsFixed(1)}% (${PgFormatters.inr(topCat.amount)}) across ${topCat.count} entries. Negotiate monthly bulk rates to trim 4–6%.'
            : 'Log supplier purchases, rent, utilities, and salaries to unlock full cost analysis.',
        metricBadge:
            topCat != null ? '${topCat.sharePercent.toStringAsFixed(0)}% Share' : '0 Entries',
        tone: topCat != null && topCat.sharePercent > 45
            ? InsightTone.attention
            : InsightTone.neutral,
      ),
      ReportInsight(
        title: ratio <= 72 ? 'Healthy Cost-to-Sales Ratio' : 'High Operating Burn Alert',
        detail:
            'Total expenses consume ${ratio.toStringAsFixed(1)}% of sales revenue (avg daily burn ${PgFormatters.inr(dailyBurn)}). Target restaurant benchmark is 60%–72%.',
        metricBadge: '${ratio.toStringAsFixed(1)}% of Sales',
        tone: ratio <= 72
            ? InsightTone.positive
            : (ratio <= 85 ? InsightTone.attention : InsightTone.warning),
      ),
    ];

    return ExpenseReportData(
      window: window,
      totalExpenses: PgFormatters.roundMoney(totalExp),
      expenseCount: filtered.length,
      avgExpense: filtered.isNotEmpty
          ? PgFormatters.roundMoney(totalExp / filtered.length)
          : 0,
      dailyBurnRate: dailyBurn,
      expenseToSalesRatio: ratio,
      growthPercent: _pctGrowth(totalExp, priorExp),
      categories: categories,
      monthlySeries: [
        for (final m in months)
          ReportChartPoint(
            label: _monthLabel(m),
            shortLabel: _monthShort(m),
            value: PgFormatters.roundMoney(monthTotals[_monthKey(m)] ?? 0),
            count: monthCounts[_monthKey(m)] ?? 0,
          ),
      ],
      paymentMix: paymentMix,
      topExpenses: topExpenses.take(10).toList(),
      allExpenses: filtered,
      insights: insights,
    );
  }

  // ── 3. GST REPORT ──────────────────────────────────────────────────────────
  static GstReportData computeGst(
    PlateGridState state,
    SuiteDateWindow window,
  ) {
    int gstCount = 0;
    int nonGstCount = 0;
    double taxableTurnover = 0;
    double cgstTotal = 0;
    double sgstTotal = 0;
    double totalGst = 0;
    double gstGrandTotal = 0;
    double nonGstTurnover = 0;

    final slabTaxable = <double, double>{};
    final slabCgst = <double, double>{};
    final slabSgst = <double, double>{};
    final slabUnits = <double, int>{};

    final months = _monthsInWindow(window);
    final monthTax = <String, double>{for (final m in months) _monthKey(m): 0};
    final monthTurnover = <String, double>{
      for (final m in months) _monthKey(m): 0,
    };

    final register = <BillModel>[];

    for (final b in state.bills) {
      if (b.isVoided || !window.contains(b.createdAt)) continue;
      register.add(b);
      final netBeforeTax = math.max(0.0, b.subtotal - b.discountAmount);
      final mk = _monthKey(b.createdAt.toLocal());

      if (b.gstEnabled) {
        gstCount++;
        taxableTurnover += netBeforeTax;
        cgstTotal += b.cgstAmount;
        sgstTotal += b.sgstAmount;
        totalGst += b.totalTax;
        gstGrandTotal += b.grandTotal;
        if (monthTax.containsKey(mk)) {
          monthTax[mk] = monthTax[mk]! + b.totalTax;
          monthTurnover[mk] = monthTurnover[mk]! + netBeforeTax;
        }

        // Proportionally allocate discount across line items for slab accuracy
        final discountRatio =
            b.subtotal > 0 ? (b.discountAmount / b.subtotal).clamp(0.0, 1.0) : 0.0;
        for (final item in b.items) {
          if (item.isVoided) continue;
          final rate = item.gstPercent;
          final itemTaxable = item.lineSubtotal * (1.0 - discountRatio);
          final itemTax = itemTaxable * (rate / 100.0);
          slabTaxable[rate] = (slabTaxable[rate] ?? 0) + itemTaxable;
          slabCgst[rate] = (slabCgst[rate] ?? 0) + (itemTax / 2.0);
          slabSgst[rate] = (slabSgst[rate] ?? 0) + (itemTax / 2.0);
          slabUnits[rate] = (slabUnits[rate] ?? 0) + item.qty;
        }
      } else {
        nonGstCount++;
        nonGstTurnover += b.grandTotal;
        slabTaxable[0.0] = (slabTaxable[0.0] ?? 0) + b.grandTotal;
        slabUnits[0.0] = (slabUnits[0.0] ?? 0) +
            b.items.where((i) => !i.isVoided).fold<int>(0, (s, i) => s + i.qty);
      }
    }

    register.sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final slabs = slabTaxable.keys.toList()..sort();
    final slabStats = [
      for (final r in slabs)
        GstSlabStat(
          ratePercent: r,
          taxableAmount: PgFormatters.roundMoney(slabTaxable[r] ?? 0),
          cgst: PgFormatters.roundMoney(slabCgst[r] ?? 0),
          sgst: PgFormatters.roundMoney(slabSgst[r] ?? 0),
          totalTax: PgFormatters.roundMoney(
            (slabCgst[r] ?? 0) + (slabSgst[r] ?? 0),
          ),
          itemUnits: slabUnits[r] ?? 0,
        ),
    ];

    final cfg = state.config;
    final hasGstin = cfg.gstin.trim().length >= 15;
    final hasFssai = cfg.fssaiNumber.trim().isNotEmpty;
    final taxBalanced = (cgstTotal - sgstTotal).abs() <= 1.0;

    final checklist = [
      GstComplianceItem(
        label: 'GSTIN Registration Configured',
        detail: hasGstin
            ? 'Active GSTIN: ${cfg.gstin.trim().toUpperCase()}'
            : 'Add your 15-character GSTIN in Restaurant & Billing Settings.',
        passed: hasGstin,
      ),
      GstComplianceItem(
        label: 'FSSAI Food License on Invoices',
        detail: hasFssai
            ? 'License #${cfg.fssaiNumber.trim()}'
            : 'Add FSSAI number to print on every tax invoice.',
        passed: hasFssai,
      ),
      GstComplianceItem(
        label: 'CGST / SGST 50-50 Split Balanced',
        detail: taxBalanced
            ? 'CGST ${PgFormatters.inr(cgstTotal)} matches SGST ${PgFormatters.inr(sgstTotal)}.'
            : 'Minor rounding drift detected — review manual tax overrides.',
        passed: taxBalanced,
      ),
      GstComplianceItem(
        label: 'GSTR-1 Invoice Register Ready',
        detail: '$gstCount taxable + $nonGstCount exempt invoices compiled cleanly.',
        passed: register.isNotEmpty,
      ),
    ];

    final effRate = taxableTurnover > 0
        ? (totalGst / taxableTurnover) * 100
        : 0.0;

    final insights = [
      ReportInsight(
        title: 'Net GST Liability Payable',
        detail:
            'Total output tax collected is ${PgFormatters.inr(totalGst)} (CGST ${PgFormatters.inr(cgstTotal)} + SGST ${PgFormatters.inr(sgstTotal)}) at an effective blended rate of ${effRate.toStringAsFixed(2)}%.',
        metricBadge: '${effRate.toStringAsFixed(1)}% Effective',
        tone: InsightTone.positive,
      ),
      if (nonGstCount > 0)
        ReportInsight(
          title: 'Non-GST / Exempt Billing Split',
          detail:
              '$nonGstCount invoices (${PgFormatters.inr(nonGstTurnover)}) were billed without GST. Keep separated in GSTR-1 Nil/Exempt summary.',
          metricBadge: '$nonGstCount Exempt',
          tone: InsightTone.neutral,
        ),
    ];

    return GstReportData(
      window: window,
      totalInvoices: register.length,
      gstInvoicesCount: gstCount,
      nonGstInvoicesCount: nonGstCount,
      taxableTurnover: PgFormatters.roundMoney(taxableTurnover),
      cgstTotal: PgFormatters.roundMoney(cgstTotal),
      sgstTotal: PgFormatters.roundMoney(sgstTotal),
      totalGstCollected: PgFormatters.roundMoney(totalGst),
      gstGrandTotal: PgFormatters.roundMoney(gstGrandTotal),
      nonGstTurnover: PgFormatters.roundMoney(nonGstTurnover),
      slabs: slabStats,
      monthlySeries: [
        for (final m in months)
          ReportChartPoint(
            label: _monthLabel(m),
            shortLabel: _monthShort(m),
            value: PgFormatters.roundMoney(monthTax[_monthKey(m)] ?? 0),
            secondaryValue:
                PgFormatters.roundMoney(monthTurnover[_monthKey(m)] ?? 0),
          ),
      ],
      registerBills: register,
      checklist: checklist,
      insights: insights,
    );
  }

  // ── 4. ALL TABLES REPORT ───────────────────────────────────────────────────
  static TableReportData computeTables(
    PlateGridState state,
    SuiteDateWindow window,
  ) {
    final tableById = <String, TableModel>{for (final t in state.tables) t.id: t};
    final tableByCode = <String, TableModel>{
      for (final t in state.tables) t.code.toUpperCase(): t,
    };

    final revByTable = <String, double>{};
    final billsByTable = <String, int>{};
    final sessionsByTable = <String, int>{};
    final turnSumByTable = <String, double>{};
    final turnCntByTable = <String, int>{};
    final hourlyOcc = List<int>.filled(24, 0);

    double totalDineInRev = 0;
    int totalDineInBills = 0;

    for (final s in state.sessions) {
      if (!window.contains(s.createdAt)) continue;
      final t = tableById[s.tableId] ?? tableByCode[s.tableCode.toUpperCase()];
      final key = t?.id ?? s.tableId;
      sessionsByTable[key] = (sessionsByTable[key] ?? 0) + 1;
      if (s.closedAt != null) {
        final mins = s.closedAt!.difference(s.createdAt).inMinutes.clamp(5, 300);
        turnSumByTable[key] = (turnSumByTable[key] ?? 0) + mins;
        turnCntByTable[key] = (turnCntByTable[key] ?? 0) + 1;
      }
    }

    for (final b in state.bills) {
      if (b.isVoided || !window.contains(b.createdAt)) continue;
      if (b.orderType != OrderType.table &&
          (b.tableId == null || b.tableId!.isEmpty) &&
          (b.tableCode == null || b.tableCode!.isEmpty)) {
        continue;
      }
      final t = (b.tableId != null ? tableById[b.tableId!] : null) ??
          (b.tableCode != null ? tableByCode[b.tableCode!.toUpperCase()] : null);
      final key = t?.id ?? b.tableId ?? b.tableCode ?? 'unknown';
      revByTable[key] = (revByTable[key] ?? 0) + b.grandTotal;
      billsByTable[key] = (billsByTable[key] ?? 0) + 1;
      totalDineInRev += b.grandTotal;
      totalDineInBills++;
      hourlyOcc[b.createdAt.toLocal().hour]++;
    }

    final totalTables = state.tables.length;
    final totalSeats = state.tables.fold<int>(0, (s, t) => s + t.capacity);
    final avgRevPerTable =
        totalTables > 0 ? totalDineInRev / totalTables : 0.0;

    final rows = <TablePerformanceRow>[];
    for (final t in state.tables) {
      final rev = revByTable[t.id] ?? 0;
      final cnt = billsByTable[t.id] ?? 0;
      final sessCnt = math.max(cnt, sessionsByTable[t.id] ?? 0);
      final avgTurn = (turnCntByTable[t.id] ?? 0) > 0
          ? (turnSumByTable[t.id]! / turnCntByTable[t.id]!)
          : (cnt > 0 ? 46.0 : 0.0);
      final tier = rev >= avgRevPerTable * 1.15 && rev > 0
          ? 'Star'
          : (rev < avgRevPerTable * 0.65 ? 'Underutilized' : 'Steady');
      rows.add(
        TablePerformanceRow(
          tableId: t.id,
          code: t.code,
          name: t.name,
          zone: t.zone,
          capacity: t.capacity,
          billCount: cnt,
          sessionCount: sessCnt,
          revenue: PgFormatters.roundMoney(rev),
          avgBill: cnt > 0 ? PgFormatters.roundMoney(rev / cnt) : 0,
          revenuePerSeat:
              t.capacity > 0 ? PgFormatters.roundMoney(rev / t.capacity) : 0,
          avgTurnMinutes: double.parse(avgTurn.toStringAsFixed(0)),
          sharePercent: totalDineInRev > 0
              ? PgFormatters.roundMoney((rev / totalDineInRev) * 100)
              : 0,
          tier: tier,
        ),
      );
    }
    rows.sort((a, b) => b.revenue.compareTo(a.revenue));

    final zoneMap = <String, List<TablePerformanceRow>>{};
    for (final r in rows) {
      zoneMap.putIfAbsent(r.zone, () => []).add(r);
    }
    final zones = zoneMap.entries.map((entry) {
      final list = entry.value;
      final zRev = list.fold<double>(0, (s, r) => s + r.revenue);
      final zBills = list.fold<int>(0, (s, r) => s + r.billCount);
      final zSeats = list.fold<int>(0, (s, r) => s + r.capacity);
      final activeTurns = list.where((r) => r.avgTurnMinutes > 0).toList();
      final zTurn = activeTurns.isNotEmpty
          ? activeTurns.fold<double>(0, (s, r) => s + r.avgTurnMinutes) /
                activeTurns.length
          : 0.0;
      return ZonePerformanceStat(
        zone: entry.key,
        tableCount: list.length,
        seatCount: zSeats,
        billCount: zBills,
        revenue: PgFormatters.roundMoney(zRev),
        avgTurnMinutes: double.parse(zTurn.toStringAsFixed(0)),
        sharePercent: totalDineInRev > 0
            ? PgFormatters.roundMoney((zRev / totalDineInRev) * 100)
            : 0,
      );
    }).toList()
      ..sort((a, b) => b.revenue.compareTo(a.revenue));

    final allActiveTurns = rows.where((r) => r.avgTurnMinutes > 0).toList();
    final avgTurn = allActiveTurns.isNotEmpty
        ? allActiveTurns.fold<double>(0, (s, r) => s + r.avgTurnMinutes) /
              allActiveTurns.length
        : 0.0;

    final topTable = rows.isNotEmpty ? rows.first : null;
    final underTables = rows.where((r) => r.tier == 'Underutilized').toList();
    final topZone = zones.isNotEmpty ? zones.first : null;

    final insights = [
      if (topTable != null && topTable.revenue > 0)
        ReportInsight(
          title: 'Top-Performing Table: ${topTable.code} (${topTable.zone})',
          detail:
              '${topTable.code} generated ${PgFormatters.inr(topTable.revenue)} across ${topTable.billCount} seatings (${PgFormatters.inr(topTable.revenuePerSeat)} per seat).',
          metricBadge: '${topTable.sharePercent.toStringAsFixed(1)}% Floor Share',
          tone: InsightTone.positive,
        ),
      if (underTables.isNotEmpty)
        ReportInsight(
          title: '${underTables.length} Underutilized Tables Detected',
          detail:
              'Tables ${underTables.take(4).map((t) => t.code).join(', ')} earn below 65% of floor average. Consider rotating walk-in guests there or pairing for group reservations.',
          metricBadge: '${underTables.length} Tables',
          tone: InsightTone.attention,
        ),
      ReportInsight(
        title: 'Dining Turn Speed Survey',
        detail:
            'Average table turn duration is ${avgTurn.toStringAsFixed(0)} mins across $totalSeats seats. ${avgTurn > 65 ? "Encourage QR table ordering & instant UPI bills to lift rush-hour turns by 12–15%." : "Healthy table turnover pace for casual/family dining."}',
        metricBadge: '${avgTurn.toStringAsFixed(0)} min avg',
        tone: avgTurn <= 65 ? InsightTone.positive : InsightTone.attention,
      ),
    ];

    return TableReportData(
      window: window,
      totalTables: totalTables,
      totalSeats: totalSeats,
      totalDineInRevenue: PgFormatters.roundMoney(totalDineInRev),
      totalDineInBills: totalDineInBills,
      avgRevenuePerTable: PgFormatters.roundMoney(avgRevPerTable),
      avgRevenuePerSeat:
          totalSeats > 0 ? PgFormatters.roundMoney(totalDineInRev / totalSeats) : 0,
      avgTurnMinutes: double.parse(avgTurn.toStringAsFixed(0)),
      topTableCode: topTable?.code ?? '—',
      topZoneName: topZone?.zone ?? 'Main Hall',
      zones: zones,
      tables: rows,
      hourlyOccupancy: [
        for (var h = 8; h <= 23; h++)
          ReportChartPoint(
            label: DateFormat('h a').format(DateTime(2027, 1, 1, h)),
            shortLabel: h == 12
                ? '12P'
                : (h > 12 ? '${h - 12}P' : '${h}A'),
            value: hourlyOcc[h].toDouble(),
            count: hourlyOcc[h],
          ),
      ],
      insights: insights,
    );
  }

  // ── 5. STOCK & CONSUMPTION REPORT ──────────────────────────────────────────
  static StockReportData computeStock(
    PlateGridState state,
    SuiteDateWindow window,
  ) {
    final catNames = <String, String>{
      for (final c in state.menuCategories) c.id: c.name,
    };
    final qtyByItem = <String, int>{};
    final revByItem = <String, double>{};
    double totalSales = 0;
    int totalUnits = 0;

    for (final b in state.bills) {
      if (b.isVoided || !window.contains(b.createdAt)) continue;
      totalSales += b.grandTotal;
      for (final line in b.items) {
        if (line.isVoided) continue;
        qtyByItem[line.menuItemId] =
            (qtyByItem[line.menuItemId] ?? 0) + line.qty;
        revByItem[line.menuItemId] =
            (revByItem[line.menuItemId] ?? 0) + line.lineSubtotal;
        totalUnits += line.qty;
      }
    }

    final months = _monthsInWindow(window);
    final procMonthly = <String, double>{for (final m in months) _monthKey(m): 0};
    double procurementSpend = 0;
    for (final e in state.expenses) {
      if (!window.contains(e.date)) continue;
      if (_isCogsCategory(e.category)) {
        procurementSpend += e.amount;
        final mk = _monthKey(e.date.toLocal());
        if (procMonthly.containsKey(mk)) {
          procMonthly[mk] = procMonthly[mk]! + e.amount;
        }
      }
    }

    final avgQty = state.menuItems.isNotEmpty
        ? totalUnits / state.menuItems.length
        : 0.0;
    final catQty = <String, int>{};
    final rows = <StockVelocityRow>[];
    int inStock = 0, outOfStock = 0, highDemand = 0, slowMover = 0;

    for (final item in state.menuItems) {
      final catName = catNames[item.categoryId] ?? 'Uncategorized';
      final qty = qtyByItem[item.id] ?? 0;
      final rev = revByItem[item.id] ?? 0;
      final dailyVel = qty / window.spanDays;
      final weeklyForecast = (dailyVel * 7 * 1.15).ceil(); // 15% safety buffer
      catQty[catName] = (catQty[catName] ?? 0) + qty;

      late StockVelocityStatus status;
      if (!item.isAvailable) {
        status = StockVelocityStatus.outOfStock;
        outOfStock++;
      } else {
        inStock++;
        if (qty >= math.max(5, avgQty * 1.45)) {
          status = StockVelocityStatus.highDemand;
          highDemand++;
        } else if (qty <= math.max(1, avgQty * 0.25)) {
          status = StockVelocityStatus.slowMover;
          slowMover++;
        } else {
          status = StockVelocityStatus.healthy;
        }
      }

      rows.add(
        StockVelocityRow(
          item: item,
          categoryName: catName,
          unitsSold: qty,
          dailyVelocity: double.parse(dailyVel.toStringAsFixed(1)),
          weeklyPrepForecast: weeklyForecast,
          revenue: PgFormatters.roundMoney(rev),
          status: status,
        ),
      );
    }

    rows.sort((a, b) {
      // Out of stock & high demand rise to attention cleanly when sorted by qty
      return b.unitsSold.compareTo(a.unitsSold);
    });

    final catTotal = math.max(1, totalUnits);
    final categoryConsumption = catQty.entries
        .map(
          (e) => ReportProportionItem(
            label: e.key,
            subtitle: '${e.value} portions moved',
            value: e.value.toDouble(),
            sharePercent: PgFormatters.roundMoney((e.value / catTotal) * 100),
            count: e.value,
          ),
        )
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final foodCostPct = totalSales > 0
        ? PgFormatters.roundMoney((procurementSpend / totalSales) * 100)
        : 0.0;

    final insights = [
      if (outOfStock > 0)
        ReportInsight(
          title: '$outOfStock Menu Items Marked Out of Stock',
          detail:
              'Items currently unavailable on POS & Live QR Menu can cost repeat orders. Restock high-demand items or toggle back online directly below.',
          metricBadge: '$outOfStock Out of Stock',
          tone: InsightTone.warning,
        ),
      ReportInsight(
        title: foodCostPct <= 34
            ? 'Food & Ingredient Cost Under Control'
            : 'Food Cost Above 34% Target',
        detail:
            'Ingredient & packaging procurement totaled ${PgFormatters.inr(procurementSpend)} (${foodCostPct.toStringAsFixed(1)}% of sales). Ideal restaurant COGS target is 28%–34%.',
        metricBadge: '${foodCostPct.toStringAsFixed(1)}% COGS',
        tone: foodCostPct <= 34
            ? InsightTone.positive
            : InsightTone.attention,
      ),
      ReportInsight(
        title: '7-Day Kitchen Prep & Safety Buffer',
        detail:
            '$highDemand fast-moving dishes need priority daily mise-en-place (+15% weekend buffer), while $slowMover slow movers should be prepped strictly to order to cut wastage.',
        metricBadge: '$highDemand Fast · $slowMover Slow',
        tone: InsightTone.neutral,
      ),
    ];

    return StockReportData(
      window: window,
      totalSkus: state.menuItems.length,
      inStockCount: inStock,
      outOfStockCount: outOfStock,
      highDemandCount: highDemand,
      slowMoverCount: slowMover,
      procurementSpend: PgFormatters.roundMoney(procurementSpend),
      foodCostRatioPercent: foodCostPct,
      totalUnitsConsumed: totalUnits,
      rows: rows,
      categoryConsumption: categoryConsumption,
      procurementMonthly: [
        for (final m in months)
          ReportChartPoint(
            label: _monthLabel(m),
            shortLabel: _monthShort(m),
            value: PgFormatters.roundMoney(procMonthly[_monthKey(m)] ?? 0),
          ),
      ],
      insights: insights,
    );
  }

  // ── 6. MENU ENGINEERING REPORT ─────────────────────────────────────────────
  static MenuReportData computeMenu(
    PlateGridState state,
    SuiteDateWindow window,
  ) {
    final catNames = <String, String>{
      for (final c in state.menuCategories) c.id: c.name,
    };
    final qtyByItem = <String, int>{};
    final revByItem = <String, double>{};
    int totalUnits = 0;
    double totalRev = 0;
    int lineItemsTotal = 0;
    int linesWithAddOn = 0;
    int linesWithVariant = 0;

    for (final b in state.bills) {
      if (b.isVoided || !window.contains(b.createdAt)) continue;
      for (final line in b.items) {
        if (line.isVoided) continue;
        lineItemsTotal++;
        if (line.addOns.isNotEmpty) linesWithAddOn++;
        if (line.variantName != null && line.variantName!.trim().isNotEmpty) {
          linesWithVariant++;
        }
        qtyByItem[line.menuItemId] =
            (qtyByItem[line.menuItemId] ?? 0) + line.qty;
        revByItem[line.menuItemId] =
            (revByItem[line.menuItemId] ?? 0) + line.lineSubtotal;
        totalUnits += line.qty;
        totalRev += line.lineSubtotal;
      }
    }

    final totalDishes = state.menuItems.length;
    final avgQty = totalDishes > 0 ? (totalUnits / totalDishes) : 0.0;
    final avgPrice = totalDishes > 0
        ? state.menuItems.fold<double>(0, (s, i) => s + i.price) / totalDishes
        : 0.0;

    int soldCount = 0, unsoldCount = 0;
    int stars = 0, plowhorses = 0, puzzles = 0, dogs = 0;
    final dietRev = <DietaryType, double>{
      DietaryType.veg: 0,
      DietaryType.nonVeg: 0,
      DietaryType.egg: 0,
    };
    final dietUnits = <DietaryType, int>{
      DietaryType.veg: 0,
      DietaryType.nonVeg: 0,
      DietaryType.egg: 0,
    };
    final catQty = <String, int>{};
    final catRev = <String, double>{};
    final catDishCnt = <String, int>{};
    final rows = <MenuEngineeringRow>[];

    for (final item in state.menuItems) {
      final qty = qtyByItem[item.id] ?? 0;
      final rev = revByItem[item.id] ?? 0;
      if (qty > 0) {
        soldCount++;
      } else {
        unsoldCount++;
      }
      final highPop = qty >= avgQty && qty > 0;
      final highVal = item.price >= avgPrice;
      late MenuBcgQuadrant quad;
      if (highPop && highVal) {
        quad = MenuBcgQuadrant.star;
        stars++;
      } else if (highPop && !highVal) {
        quad = MenuBcgQuadrant.plowhorse;
        plowhorses++;
      } else if (!highPop && highVal) {
        quad = MenuBcgQuadrant.puzzle;
        puzzles++;
      } else {
        quad = MenuBcgQuadrant.dog;
        dogs++;
      }

      dietRev[item.dietaryType] = (dietRev[item.dietaryType] ?? 0) + rev;
      dietUnits[item.dietaryType] = (dietUnits[item.dietaryType] ?? 0) + qty;
      catQty[item.categoryId] = (catQty[item.categoryId] ?? 0) + qty;
      catRev[item.categoryId] = (catRev[item.categoryId] ?? 0) + rev;
      catDishCnt[item.categoryId] = (catDishCnt[item.categoryId] ?? 0) + 1;

      rows.add(
        MenuEngineeringRow(
          item: item,
          categoryName: catNames[item.categoryId] ?? 'Uncategorized',
          unitsSold: qty,
          revenue: PgFormatters.roundMoney(rev),
          sharePercent: totalRev > 0
              ? PgFormatters.roundMoney((rev / totalRev) * 100)
              : 0,
          avgSellingPrice: qty > 0
              ? PgFormatters.roundMoney(rev / qty)
              : item.price,
          quadrant: quad,
        ),
      );
    }
    rows.sort((a, b) => b.revenue.compareTo(a.revenue));

    final categories = state.menuCategories
        .map(
          (c) => MenuCategoryPerf(
            categoryId: c.id,
            categoryName: c.name,
            dishCount: catDishCnt[c.id] ?? 0,
            unitsSold: catQty[c.id] ?? 0,
            revenue: PgFormatters.roundMoney(catRev[c.id] ?? 0),
            sharePercent: totalRev > 0
                ? PgFormatters.roundMoney(((catRev[c.id] ?? 0) / totalRev) * 100)
                : 0,
          ),
        )
        .toList()
      ..sort((a, b) => b.revenue.compareTo(a.revenue));

    final dietDenom = math.max(1.0, totalRev);
    final dietaryMix = DietaryType.values
        .map(
          (d) => ReportProportionItem(
            label: d.label,
            subtitle: '${dietUnits[d] ?? 0} portions sold',
            value: PgFormatters.roundMoney(dietRev[d] ?? 0),
            sharePercent:
                PgFormatters.roundMoney(((dietRev[d] ?? 0) / dietDenom) * 100),
            count: dietUnits[d] ?? 0,
          ),
        )
        .toList();

    final addOnPct = lineItemsTotal > 0
        ? PgFormatters.roundMoney((linesWithAddOn / lineItemsTotal) * 100)
        : 0.0;
    final variantPct = lineItemsTotal > 0
        ? PgFormatters.roundMoney((linesWithVariant / lineItemsTotal) * 100)
        : 0.0;

    final topDish = rows.isNotEmpty ? rows.first : null;
    final insights = [
      if (topDish != null && topDish.revenue > 0)
        ReportInsight(
          title: 'Hero Menu Star: ${topDish.item.name}',
          detail:
              'Earned ${PgFormatters.inr(topDish.revenue)} across ${topDish.unitsSold} orders (${topDish.sharePercent.toStringAsFixed(1)}% of menu sales). Pin as a Chef Recommendation on QR Menu.',
          metricBadge: '$stars Stars',
          tone: InsightTone.positive,
        ),
      ReportInsight(
        title: 'Menu Engineering Opportunities',
        detail:
            'You have $puzzles high-margin Puzzles (promote with photos/waiter upsells) and $plowhorses Plowhorses (a gentle 5% price tweak lifts profit with minimal drop).',
        metricBadge: '$puzzles Puzzles · $plowhorses Plowhorses',
        tone: InsightTone.neutral,
      ),
      if (dogs > 0 || unsoldCount > 0)
        ReportInsight(
          title: 'Menu Simplification Candidate',
          detail:
              '$dogs low-velocity Dogs ($unsoldCount zero-sale dishes in this range) add kitchen prep complexity. Consider seasonal rotation or combo bundling.',
          metricBadge: '$dogs Dogs',
          tone: InsightTone.attention,
        ),
    ];

    return MenuReportData(
      window: window,
      totalDishes: totalDishes,
      soldDishesCount: soldCount,
      unsoldDishesCount: unsoldCount,
      totalUnitsSold: totalUnits,
      totalMenuRevenue: PgFormatters.roundMoney(totalRev),
      avgDishPrice: PgFormatters.roundMoney(avgPrice),
      addOnAttachPercent: addOnPct,
      variantUsagePercent: variantPct,
      starCount: stars,
      plowhorseCount: plowhorses,
      puzzleCount: puzzles,
      dogCount: dogs,
      dietaryMix: dietaryMix,
      categories: categories,
      rows: rows,
      insights: insights,
    );
  }

  // ── 7. PROFIT & LOSS REPORT ────────────────────────────────────────────────
  static PnlReportData computePnl(
    PlateGridState state,
    SuiteDateWindow window,
  ) {
    double grossSales = 0;
    double discounts = 0;
    double voidedVal = 0;
    double netRevenue = 0;
    double gstCollected = 0;
    double cogsTotal = 0;
    double opexTotal = 0;

    final months = _monthsInWindow(window);
    final mRev = <String, double>{for (final m in months) _monthKey(m): 0};
    final mCogs = <String, double>{for (final m in months) _monthKey(m): 0};
    final mOpex = <String, double>{for (final m in months) _monthKey(m): 0};
    final mBills = <String, int>{for (final m in months) _monthKey(m): 0};
    final expGroupTotals = <String, double>{};
    final expGroupCounts = <String, int>{};

    for (final b in state.bills) {
      if (!window.contains(b.createdAt)) continue;
      if (b.isVoided) {
        voidedVal += b.grandTotal;
        continue;
      }
      grossSales += b.subtotal;
      discounts += b.discountAmount;
      gstCollected += b.totalTax;
      final billNetExTax = math.max(0.0, b.subtotal - b.discountAmount);
      netRevenue += billNetExTax;
      final mk = _monthKey(b.createdAt.toLocal());
      if (mRev.containsKey(mk)) {
        mRev[mk] = mRev[mk]! + billNetExTax;
        mBills[mk] = mBills[mk]! + 1;
      }
    }

    for (final e in state.expenses) {
      if (!window.contains(e.date)) continue;
      final isCogs = _isCogsCategory(e.category);
      final mk = _monthKey(e.date.toLocal());
      if (isCogs) {
        cogsTotal += e.amount;
        if (mCogs.containsKey(mk)) mCogs[mk] = mCogs[mk]! + e.amount;
      } else {
        opexTotal += e.amount;
        if (mOpex.containsKey(mk)) mOpex[mk] = mOpex[mk]! + e.amount;
      }
      final cat = e.category.trim().isEmpty ? 'Other' : e.category.trim();
      expGroupTotals[cat] = (expGroupTotals[cat] ?? 0) + e.amount;
      expGroupCounts[cat] = (expGroupCounts[cat] ?? 0) + 1;
    }

    final grossProfit = PgFormatters.roundMoney(netRevenue - cogsTotal);
    final grossMargin = netRevenue > 0
        ? PgFormatters.roundMoney((grossProfit / netRevenue) * 100)
        : 0.0;
    final netProfit = PgFormatters.roundMoney(grossProfit - opexTotal);
    final netMargin = netRevenue > 0
        ? PgFormatters.roundMoney((netProfit / netRevenue) * 100)
        : 0.0;

    final totalExp = cogsTotal + opexTotal;
    final dailyBreakEven = PgFormatters.roundMoney(totalExp / window.spanDays);
    final avgDailyRev = PgFormatters.roundMoney(netRevenue / window.spanDays);

    // Health Score (0–100) based on Net Margin, Gross Margin & Break-Even Buffer
    var score = 50;
    if (netMargin >= 22) {
      score += 30;
    } else if (netMargin >= 15) {
      score += 24;
    } else if (netMargin >= 8) {
      score += 14;
    } else if (netMargin > 0) {
      score += 6;
    } else {
      score -= 22;
    }
    if (grossMargin >= 65) {
      score += 15;
    } else if (grossMargin >= 55) {
      score += 8;
    }
    if (avgDailyRev > dailyBreakEven * 1.15) score += 5;
    score = score.clamp(12, 99);

    final grade = score >= 90
        ? 'A+'
        : (score >= 82
              ? 'A'
              : (score >= 72
                    ? 'B+'
                    : (score >= 60 ? 'B' : (score >= 45 ? 'C' : 'D'))));

    final monthlyRows = [
      for (final m in months)
        () {
          final mk = _monthKey(m);
          final r = PgFormatters.roundMoney(mRev[mk] ?? 0);
          final c = PgFormatters.roundMoney(mCogs[mk] ?? 0);
          final o = PgFormatters.roundMoney(mOpex[mk] ?? 0);
          final p = PgFormatters.roundMoney(r - c - o);
          final mg = r > 0 ? PgFormatters.roundMoney((p / r) * 100) : 0.0;
          return MonthlyPnlRow(
            monthKey: mk,
            label: _monthLabel(m),
            revenue: r,
            cogs: c,
            opex: o,
            netProfit: p,
            marginPercent: mg,
            billCount: mBills[mk] ?? 0,
          );
        }(),
    ];

    final expDenom = math.max(1.0, totalExp);
    final expenseGroups = expGroupTotals.entries
        .map(
          (e) => ReportProportionItem(
            label: e.key,
            subtitle:
                '${expGroupCounts[e.key] ?? 0} entries · ${_isCogsCategory(e.key) ? "COGS" : "OpEx"}',
            value: PgFormatters.roundMoney(e.value),
            sharePercent: PgFormatters.roundMoney((e.value / expDenom) * 100),
            count: expGroupCounts[e.key] ?? 0,
          ),
        )
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final insights = [
      ReportInsight(
        title: netProfit >= 0
            ? 'Profitable Operation (Grade $grade)'
            : 'Operating Deficit Detected',
        detail:
            'Net operating profit is ${PgFormatters.inr(netProfit)} (${netMargin.toStringAsFixed(1)}% net margin, ${grossMargin.toStringAsFixed(1)}% gross margin). Restaurant industry benchmark net margin is 12%–20%.',
        metricBadge: 'Score $score/100',
        tone: netMargin >= 14
            ? InsightTone.positive
            : (netProfit >= 0 ? InsightTone.attention : InsightTone.warning),
      ),
      ReportInsight(
        title: 'Daily Break-Even Benchmark',
        detail:
            'You need ${PgFormatters.inr(dailyBreakEven)}/day in net revenue to cover all ingredients and overheads. You are averaging ${PgFormatters.inr(avgDailyRev)}/day.',
        metricBadge: avgDailyRev >= dailyBreakEven
            ? '+${PgFormatters.inr(avgDailyRev - dailyBreakEven)}/day buffer'
            : 'Below break-even',
        tone: avgDailyRev >= dailyBreakEven
            ? InsightTone.positive
            : InsightTone.warning,
      ),
      ReportInsight(
        title: 'GST Pass-Through Segregation',
        detail:
            '${PgFormatters.inr(gstCollected)} collected in GST is excluded from Net Operating Revenue so your real profit is never overstated before tax filing.',
        metricBadge: 'Tax Isolated',
        tone: InsightTone.neutral,
      ),
    ];

    return PnlReportData(
      window: window,
      grossSales: PgFormatters.roundMoney(grossSales),
      discounts: PgFormatters.roundMoney(discounts),
      voidedValue: PgFormatters.roundMoney(voidedVal),
      netRevenue: PgFormatters.roundMoney(netRevenue),
      cogsTotal: PgFormatters.roundMoney(cogsTotal),
      grossProfit: grossProfit,
      grossMarginPercent: grossMargin,
      operatingExpenses: PgFormatters.roundMoney(opexTotal),
      netProfit: netProfit,
      netMarginPercent: netMargin,
      gstCollected: PgFormatters.roundMoney(gstCollected),
      dailyBreakEven: dailyBreakEven,
      avgDailyRevenue: avgDailyRev,
      healthScore: score,
      healthGrade: grade,
      expenseGroups: expenseGroups,
      monthlyRows: monthlyRows,
      insights: insights,
    );
  }

  // ── CSV EXPORTERS FOR EVERY REPORT ─────────────────────────────────────────

  static String csvCell(Object? value) {
    final raw = (value ?? '').toString();
    final safe =
        (raw.startsWith('=') ||
            raw.startsWith('+') ||
            raw.startsWith('-') ||
            raw.startsWith('@'))
        ? "'$raw"
        : raw;
    if (safe.contains(',') || safe.contains('"') || safe.contains('\n')) {
      return '"${safe.replaceAll('"', '""')}"';
    }
    return safe;
  }

  static String exportSalesCsv(SalesReportData d) {
    final b = StringBuffer()
      ..writeln('Period,Orders,Revenue');
    for (final p in d.trendSeries) {
      b.writeln('${csvCell(p.label)},${p.count},${p.value.toStringAsFixed(2)}');
    }
    return b.toString();
  }

  static String exportExpensesCsv(ExpenseReportData d) {
    final b = StringBuffer()
      ..writeln('Date,Title,Category,Mode,Amount,Notes');
    for (final e in d.allExpenses) {
      b.writeln(
        '${csvCell(PgFormatters.date(e.date))},'
        '${csvCell(e.title)},'
        '${csvCell(e.category)},'
        '${csvCell(e.paymentMode.label)},'
        '${e.amount.toStringAsFixed(2)},'
        '${csvCell(e.notes)}',
      );
    }
    return b.toString();
  }

  static String exportGstCsv(GstReportData d) {
    final b = StringBuffer()
      ..writeln('InvoiceNo,Date,Type,GSTEnabled,Subtotal,Discount,TaxableValue,CGST,SGST,TotalTax,GrandTotal');
    for (final bill in d.registerBills) {
      final taxable = math.max(0.0, bill.subtotal - bill.discountAmount);
      b.writeln(
        '${csvCell(bill.billNumber)},'
        '${csvCell(PgFormatters.dateTime(bill.createdAt))},'
        '${csvCell(bill.orderType.label)},'
        '${bill.gstEnabled ? "YES" : "NO"},'
        '${bill.subtotal.toStringAsFixed(2)},'
        '${bill.discountAmount.toStringAsFixed(2)},'
        '${taxable.toStringAsFixed(2)},'
        '${bill.cgstAmount.toStringAsFixed(2)},'
        '${bill.sgstAmount.toStringAsFixed(2)},'
        '${bill.totalTax.toStringAsFixed(2)},'
        '${bill.grandTotal.toStringAsFixed(2)}',
      );
    }
    return b.toString();
  }

  static String exportTablesCsv(TableReportData d) {
    final b = StringBuffer()
      ..writeln('TableCode,Name,Zone,Seats,Bills,Revenue,AvgBill,RevPerSeat,AvgTurnMin,Tier');
    for (final t in d.tables) {
      b.writeln(
        '${csvCell(t.code)},${csvCell(t.name)},${csvCell(t.zone)},'
        '${t.capacity},${t.billCount},${t.revenue.toStringAsFixed(2)},'
        '${t.avgBill.toStringAsFixed(2)},${t.revenuePerSeat.toStringAsFixed(2)},'
        '${t.avgTurnMinutes.toStringAsFixed(0)},${csvCell(t.tier)}',
      );
    }
    return b.toString();
  }

  static String exportStockCsv(StockReportData d) {
    final b = StringBuffer()
      ..writeln('Dish,Category,Status,UnitsSold,DailyVelocity,WeeklyPrepForecast,Revenue');
    for (final r in d.rows) {
      b.writeln(
        '${csvCell(r.item.name)},${csvCell(r.categoryName)},'
        '${csvCell(r.status.label)},${r.unitsSold},'
        '${r.dailyVelocity},${r.weeklyPrepForecast},${r.revenue.toStringAsFixed(2)}',
      );
    }
    return b.toString();
  }

  static String exportMenuCsv(MenuReportData d) {
    final b = StringBuffer()
      ..writeln('Dish,Category,Diet,Price,UnitsSold,Revenue,Share%,BCGQuadrant,Recommendation');
    for (final r in d.rows) {
      b.writeln(
        '${csvCell(r.item.name)},${csvCell(r.categoryName)},'
        '${csvCell(r.item.dietaryType.label)},${r.item.price.toStringAsFixed(2)},'
        '${r.unitsSold},${r.revenue.toStringAsFixed(2)},'
        '${r.sharePercent.toStringAsFixed(1)},${csvCell(r.quadrant.label)},'
        '${csvCell(r.quadrant.advice)}',
      );
    }
    return b.toString();
  }

  static String exportPnlCsv(PnlReportData d) {
    final b = StringBuffer()
      ..writeln('Month,Bills,NetRevenue,COGS,OpEx,NetProfit,NetMargin%');
    for (final r in d.monthlyRows) {
      b.writeln(
        '${csvCell(r.label)},${r.billCount},${r.revenue.toStringAsFixed(2)},'
        '${r.cogs.toStringAsFixed(2)},${r.opex.toStringAsFixed(2)},'
        '${r.netProfit.toStringAsFixed(2)},${r.marginPercent.toStringAsFixed(1)}',
      );
    }
    return b.toString();
  }
}

/// Convenience Riverpod helper returning the active [SuiteDateWindow].
final activeSuiteDateWindowProvider = Provider<SuiteDateWindow>((ref) {
  final preset = ref.watch(suiteReportRangeProvider);
  final custom = ref.watch(suiteCustomDateRangeProvider);
  final bills = ref.watch(appDataProvider.select((s) => s.bills));
  return SuiteDateWindow.resolve(
    preset,
    customRange: custom,
    bills: bills,
  );
});
