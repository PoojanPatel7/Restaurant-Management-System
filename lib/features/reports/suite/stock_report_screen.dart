import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/navigation/app_router.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import 'apple_report_kit.dart';
import 'report_suite_engine.dart';

/// Page 5: Dedicated Apple-style Stock & Consumption Report (`/reports/stock`).
class StockReportScreen extends ConsumerStatefulWidget {
  const StockReportScreen({super.key});

  @override
  ConsumerState<StockReportScreen> createState() => _StockReportScreenState();
}

class _StockReportScreenState extends ConsumerState<StockReportScreen> {
  StockVelocityStatus? _statusFilter;
  String _search = '';

  Future<void> _toggleAvailability(MenuItem item) async {
    try {
      await ref.read(appDataProvider.notifier).upsertMenuItem(
            item.copyWith(isAvailable: !item.isAvailable),
          );
      if (!mounted) return;
      PgToast.success(
        context,
        !item.isAvailable
            ? '${item.name} marked Back in Stock'
            : '${item.name} marked Out of Stock',
      );
    } catch (e) {
      if (mounted) PgToast.error(context, 'Could not update stock status: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final window = ref.watch(activeSuiteDateWindowProvider);
    final data = ReportSuiteEngine.computeStock(state, window);
    final meta = kAllReportPages[4];

    final q = _search.trim().toLowerCase();
    final filtered = data.rows.where((r) {
      if (_statusFilter != null && r.status != _statusFilter) return false;
      if (q.isNotEmpty &&
          !r.item.name.toLowerCase().contains(q) &&
          !r.categoryName.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();

    return AppleReportScaffold(
      reportKey: const Key('stock_report_screen'),
      meta: meta,
      heroBadge: data.outOfStockCount > 0
          ? '${data.outOfStockCount} Out of Stock'
          : 'All ${data.totalSkus} SKUs Live',
      onExportCsv: () => copyReportCsvToClipboard(
        context,
        reportTitle: 'Stock & Prep Forecast',
        csvContent: ReportSuiteEngine.exportStockCsv(data),
      ),
      bodyChildren: [
        // Live Stockroom Hub Shortcut Card
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: tokens.surfaceCard,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: tokens.hairlineBorder),
          ),
          child: LayoutBuilder(
            builder: (ctx, c) {
              final compact = c.maxWidth < 620;
              final header = Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: const Color(0xFF007AFF).withValues(
                        alpha: tokens.isDark ? 0.22 : 0.12,
                      ),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      LucideIcons.package,
                      size: 18,
                      color: Color(0xFF007AFF),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Live Kitchen Stockroom (${state.stockItems.where((s) => s.isActive).length} SKUs · ${PgFormatters.inr(state.totalStockValuation, symbol: state.config.currencySymbol, trimZeroDecimals: true)})',
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontWeight: FontWeight.w700,
                            color: tokens.textPrimary,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                        ),
                        Text(
                          state.stockAttentionCount > 0
                              ? '${state.outOfStockCount} out of stock · ${state.lowStockCount} low stock — manage + / − inventory in Stock Hub'
                              : 'All tracked ingredients healthy — add or deduct live stock in Stock Hub',
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
              final btn = PgButton(
                label: 'Manage Live Stock (+ / −)',
                icon: LucideIcons.arrowRight,
                compact: true,
                onPressed: () {
                  final router = GoRouter.maybeOf(context);
                  if (router != null) router.go(AppRoutes.stock);
                },
              );
              if (compact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    const SizedBox(height: 12),
                    Align(alignment: Alignment.centerRight, child: btn),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: header),
                  const SizedBox(width: 12),
                  btn,
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 16),

        AppleReportKpiGrid(
          metrics: [
            ReportKpiMetric(
              label: 'Live In-Stock SKUs',
              value: '${data.inStockCount} / ${data.totalSkus}',
              subtitle: '${data.outOfStockCount} currently out of stock',
              icon: LucideIcons.packageCheck,
              accent: data.outOfStockCount > 0
                  ? const Color(0xFFFF9500)
                  : const Color(0xFF34C759),
            ),
            ReportKpiMetric(
              label: 'Portions Consumed',
              value: '${data.totalUnitsConsumed}',
              subtitle: '${data.highDemandCount} high-velocity dishes',
              icon: LucideIcons.flame,
              accent: const Color(0xFF007AFF),
            ),
            ReportKpiMetric(
              label: 'Ingredient Procurement',
              value: PgFormatters.inr(data.procurementSpend),
              subtitle: '${data.foodCostRatioPercent.toStringAsFixed(1)}% food cost ratio',
              icon: LucideIcons.shoppingBag,
              accent: data.foodCostRatioPercent <= 34
                  ? const Color(0xFF34C759)
                  : const Color(0xFFFF3B30),
            ),
            ReportKpiMetric(
              label: 'Slow-Moving SKUs',
              value: '${data.slowMoverCount}',
              subtitle: 'Prep strictly to order to cut waste',
              icon: LucideIcons.alertCircle,
              accent: const Color(0xFF5856D6),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Ingredient Procurement Monthly Trend + Category Consumption
        AppleReportTwoCol(
          left: AppleReportSectionCard(
            title: 'Monthly Ingredient & Packaging Spend',
            subtitle: 'Raw material procurement outflow across months',
            child: AppleReportBarChart(
              points: data.procurementMonthly,
              primaryColor: const Color(0xFFFF9500),
              primaryLegend: 'Procurement COGS (₹)',
            ),
          ),
          right: AppleReportSectionCard(
            title: 'Consumption by Kitchen Category',
            subtitle: 'Share of total portions prepared per category',
            child: AppleReportHorizontalBars(
              items: data.categoryConsumption.take(7).toList(),
              palette: const [
                Color(0xFFFF9500),
                Color(0xFF007AFF),
                Color(0xFF34C759),
                Color(0xFF5856D6),
                Color(0xFFAF52DE),
                Color(0xFF008771),
              ],
              isCurrency: false,
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Interactive Stock Velocity & 7-Day Prep Forecast Table
        AppleReportSectionCard(
          title: 'SKU Velocity, Stock Status & 7-Day Prep Forecast (${filtered.length})',
          subtitle:
              'Daily burn rate + recommended 7-day prep buffer (+15% safety margin). Tap toggle to restock or mark 86\'d.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 230,
                    child: TextField(
                      onChanged: (v) => setState(() => _search = v),
                      style: AppTextStyles.body.copyWith(fontSize: 13),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Search dish or category...',
                        prefixIcon: Icon(
                          LucideIcons.search,
                          size: 14,
                          color: tokens.textMuted,
                        ),
                        filled: true,
                        fillColor: tokens.surfaceLowest,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: AppRadius.pillBorder,
                          borderSide: BorderSide(color: tokens.hairlineBorder),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: AppRadius.pillBorder,
                          borderSide: BorderSide(color: tokens.hairlineBorder),
                        ),
                      ),
                    ),
                  ),
                  _StatusChip(
                    label: 'All',
                    selected: _statusFilter == null,
                    onTap: () => setState(() => _statusFilter = null),
                  ),
                  for (final st in StockVelocityStatus.values)
                    _StatusChip(
                      label: st.label,
                      selected: _statusFilter == st,
                      onTap: () => setState(() => _statusFilter = st),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              if (filtered.isEmpty)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      'No SKUs match this filter.',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textMuted,
                      ),
                    ),
                  ),
                )
              else
                for (var i = 0; i < filtered.length; i++) ...[
                  if (i > 0) Divider(height: 14, color: tokens.hairlineBorder),
                  () {
                    final r = filtered[i];
                    final col = switch (r.status) {
                      StockVelocityStatus.outOfStock => tokens.danger,
                      StockVelocityStatus.highDemand => const Color(0xFFFF9500),
                      StockVelocityStatus.healthy => tokens.success,
                      StockVelocityStatus.slowMover => tokens.textSecondary,
                    };
                    return Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    r.item.name,
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.textPrimary,
                                    ),
                                  ),
                                  AppleReportPill(
                                    label: r.status.label,
                                    color: col,
                                  ),
                                ],
                              ),
                              Text(
                                '${r.categoryName} · ${r.unitsSold} sold (${r.dailyVelocity}/day) · 7d Prep: ${r.weeklyPrepForecast} portions',
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 11.5,
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        PgButton(
                          label: r.item.isAvailable ? 'In Stock' : 'Restock',
                          variant: r.item.isAvailable
                              ? PgButtonVariant.outline
                              : PgButtonVariant.secondary,
                          compact: true,
                          onPressed: () => _toggleAvailability(r.item),
                        ),
                      ],
                    );
                  }(),
                ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        AppleReportInsightsCard(insights: data.insights),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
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
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? tokens.primary : tokens.surfaceLowest,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected ? tokens.primary : tokens.hairlineBorder,
          ),
        ),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : tokens.textSecondary,
          ),
        ),
      ),
    );
  }
}
