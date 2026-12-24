import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/utils/utils.dart';
import '../../billing/bill_calculator.dart';

/// Sort options for the Menu Catalog center grid/list.
enum MenuSortOption {
  code('Code'),
  nameAsc('Name (A–Z)'),
  priceAsc('Price (Low–High)'),
  priceDesc('Price (High–Low)'),
  popular('Popular');

  const MenuSortOption(this.label);
  final String label;
}

/// Availability quick-filter state driven by the header summary pill cluster.
enum MenuAvailabilityFilter {
  all('All'),
  active('Active'),
  outOfStock('Out of Stock');

  const MenuAvailabilityFilter(this.label);
  final String label;
}

/// Presentation density mode for the Menu Catalog center pane.
enum MenuViewMode {
  grid('Grid'),
  list('List');

  const MenuViewMode(this.label);
  final String label;
}

/// Real 7-day sales aggregation for a single [MenuItem] derived from non-voided bills.
@immutable
class MenuWeeklyStats {
  const MenuWeeklyStats({this.orderCount = 0, this.revenue = 0.0});

  final int orderCount;
  final double revenue;

  bool get hasOrders => orderCount > 0;
}

/// GST breakdown for a [MenuItem] matching [BillCalculator]'s tax calculation.
@immutable
class MenuItemPriceBreakdown {
  const MenuItemPriceBreakdown({
    required this.basePrice,
    required this.gstPercent,
    required this.gstAmount,
    required this.finalPrice,
  });

  final double basePrice;
  final double gstPercent;
  final double gstAmount;
  final double finalPrice;
}

/// Computes exact pre-GST base price, GST amount, and final price for [item]
/// (or custom override [overrideBasePrice] / [overrideGstPercent]).
MenuItemPriceBreakdown computeMenuItemBreakdown(
  MenuItem item, {
  double? overrideBasePrice,
  double? overrideGstPercent,
}) {
  final rawBase = overrideBasePrice ?? item.price;
  final base = rawBase.isFinite && rawBase >= 0 ? rawBase : 0.0;
  final rawGst = overrideGstPercent ?? item.gstPercent;
  final gstPct = rawGst.isFinite ? rawGst.clamp(0.0, 100.0).toDouble() : 0.0;
  final gstAmt = PgFormatters.roundMoney(base * (gstPct / 100.0));
  final total = PgFormatters.roundMoney(base + gstAmt);
  return MenuItemPriceBreakdown(
    basePrice: PgFormatters.roundMoney(base),
    gstPercent: gstPct,
    gstAmount: gstAmt,
    finalPrice: total,
  );
}

/// Aggregates real 7-day item sales quantities and pre-tax revenue from [bills].
Map<String, MenuWeeklyStats> computeWeeklyMenuStats(
  List<BillModel> bills, {
  DateTime? now,
}) {
  final ref = (now ?? DateTime.now()).toUtc();
  final cutoff = ref.subtract(const Duration(days: 7));
  final counts = <String, int>{};
  final revenues = <String, double>{};

  for (final bill in bills) {
    if (bill.isVoided) continue;
    final created = bill.createdAt.toUtc();
    if (created.isBefore(cutoff)) continue;
    for (final line in bill.items) {
      if (line.isVoided || line.qty <= 0 || line.menuItemId.isEmpty) continue;
      counts[line.menuItemId] = (counts[line.menuItemId] ?? 0) + line.qty;
      revenues[line.menuItemId] =
          (revenues[line.menuItemId] ?? 0.0) +
          BillCalculator.safeItemSubtotal(line);
    }
  }

  return {
    for (final id in counts.keys)
      id: MenuWeeklyStats(
        orderCount: counts[id] ?? 0,
        revenue: PgFormatters.roundMoney(revenues[id] ?? 0.0),
      ),
  };
}

/// Returns a clean Material/Lucide category emblem icon without requiring food photos.
IconData resolveMenuCategoryIcon(String categoryName) {
  final lower = categoryName.trim().toLowerCase();
  if (lower.contains('beverage') ||
      lower.contains('drink') ||
      lower.contains('coffee') ||
      lower.contains('tea') ||
      lower.contains('juice') ||
      lower.contains('shake')) {
    return LucideIcons.coffee;
  }
  if (lower.contains('dessert') ||
      lower.contains('sweet') ||
      lower.contains('cake') ||
      lower.contains('ice')) {
    return LucideIcons.cakeSlice;
  }
  if (lower.contains('starter') ||
      lower.contains('appetizer') ||
      lower.contains('snack') ||
      lower.contains('chaat') ||
      lower.contains('fries')) {
    return LucideIcons.flame;
  }
  if (lower.contains('combo') ||
      lower.contains('thali') ||
      lower.contains('meal') ||
      lower.contains('box')) {
    return LucideIcons.package;
  }
  if (lower.contains('pizza')) {
    return LucideIcons.pizza;
  }
  if (lower.contains('salad') || lower.contains('healthy')) {
    return LucideIcons.salad;
  }
  if (lower.contains('soup') ||
      lower.contains('main') ||
      lower.contains('curry') ||
      lower.contains('biryani')) {
    return LucideIcons.soup;
  }
  return LucideIcons.utensilsCrossed;
}
