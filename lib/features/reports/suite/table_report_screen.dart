import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import 'apple_report_kit.dart';
import 'report_suite_engine.dart';

/// Page 4: Dedicated Apple-style All Tables Report (`/reports/tables`).
class TableReportScreen extends ConsumerStatefulWidget {
  const TableReportScreen({super.key});

  @override
  ConsumerState<TableReportScreen> createState() => _TableReportScreenState();
}

class _TableReportScreenState extends ConsumerState<TableReportScreen> {
  String _selectedZone = 'All';

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final window = ref.watch(activeSuiteDateWindowProvider);
    final data = ReportSuiteEngine.computeTables(state, window);
    final meta = kAllReportPages[3];

    final zoneNames = ['All', ...data.zones.map((z) => z.zone)];
    final visibleTables = _selectedZone == 'All'
        ? data.tables
        : data.tables.where((t) => t.zone == _selectedZone).toList();

    return AppleReportScaffold(
      reportKey: const Key('table_report_screen'),
      meta: meta,
      heroBadge: '${data.totalTables} Tables · ${data.totalSeats} Seats',
      onExportCsv: () => copyReportCsvToClipboard(
        context,
        reportTitle: 'All Tables Report',
        csvContent: ReportSuiteEngine.exportTablesCsv(data),
      ),
      bodyChildren: [
        AppleReportKpiGrid(
          metrics: [
            ReportKpiMetric(
              label: 'Dine-In Floor Revenue',
              value: PgFormatters.inr(data.totalDineInRevenue),
              subtitle: '${data.totalDineInBills} settled table bills',
              icon: LucideIcons.grid,
              accent: const Color(0xFF008771),
            ),
            ReportKpiMetric(
              label: 'Avg Revenue / Table',
              value: PgFormatters.inr(data.avgRevenuePerTable),
              subtitle: '${PgFormatters.inr(data.avgRevenuePerSeat)} per seat across floor',
              icon: LucideIcons.armchair,
              accent: const Color(0xFF007AFF),
            ),
            ReportKpiMetric(
              label: 'Avg Dining Turn Time',
              value: '${data.avgTurnMinutes.toStringAsFixed(0)} min',
              subtitle: 'Open-to-settlement table cycle',
              icon: LucideIcons.timer,
              accent: const Color(0xFFFF9500),
            ),
            ReportKpiMetric(
              label: 'Star Table & Zone',
              value: data.topTableCode,
              subtitle: 'Leading zone: ${data.topZoneName}',
              icon: LucideIcons.award,
              accent: const Color(0xFF5856D6),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Zone Comparison + Hourly Table Occupancy
        AppleReportTwoCol(
          left: AppleReportSectionCard(
            title: 'Zone Performance Comparison',
            subtitle: 'Revenue, seatings & average dining turn time per floor zone',
            child: AppleReportHorizontalBars(
              items: [
                for (final z in data.zones)
                  ReportProportionItem(
                    label: z.zone,
                    subtitle:
                        '${z.tableCount} tables (${z.seatCount} seats) · ${z.billCount} bills · ${z.avgTurnMinutes.toStringAsFixed(0)}m avg turn',
                    value: z.revenue,
                    sharePercent: z.sharePercent,
                    count: z.billCount,
                  ),
              ],
              palette: const [
                Color(0xFF008771),
                Color(0xFF007AFF),
                Color(0xFF5856D6),
                Color(0xFFFF9500),
              ],
            ),
          ),
          right: AppleReportSectionCard(
            title: 'Hourly Table Seating Rush',
            subtitle: 'Number of table checkouts per hour (8 AM – 11 PM)',
            child: AppleReportBarChart(
              points: data.hourlyOccupancy,
              primaryColor: const Color(0xFF008771),
              isCurrency: false,
              height: 185,
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Complete Table-by-Table Directory
        AppleReportSectionCard(
          title: 'Table-by-Table Performance (${visibleTables.length})',
          subtitle: 'Ranked by revenue with tier rating (Star · Steady · Underutilized)',
          trailing: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final z in zoneNames)
                GestureDetector(
                  onTap: () => setState(() => _selectedZone = z),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: _selectedZone == z
                          ? tokens.primary
                          : tokens.surfaceLowest,
                      borderRadius: AppRadius.pillBorder,
                    ),
                    child: Text(
                      z,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: _selectedZone == z
                            ? Colors.white
                            : tokens.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          child: visibleTables.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      'No tables found in this zone.',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textMuted,
                      ),
                    ),
                  ),
                )
              : Column(
                  children: [
                    for (var i = 0; i < visibleTables.length; i++) ...[
                      if (i > 0) Divider(height: 14, color: tokens.hairlineBorder),
                      () {
                        final t = visibleTables[i];
                        final tierColor = switch (t.tier) {
                          'Star' => tokens.success,
                          'Underutilized' => const Color(0xFFFF9500),
                          _ => tokens.primary,
                        };
                        return Row(
                          children: [
                            Container(
                              width: 44,
                              height: 36,
                              decoration: BoxDecoration(
                                color: tierColor.withValues(
                                  alpha: tokens.isDark ? 0.20 : 0.11,
                                ),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                t.code,
                                style: AppTextStyles.monoSmall.copyWith(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: tierColor,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        '${t.name} · ${t.zone}',
                                        style: AppTextStyles.bodyMedium.copyWith(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: tokens.textPrimary,
                                        ),
                                      ),
                                      AppleReportPill(
                                        label: t.tier,
                                        color: tierColor,
                                      ),
                                    ],
                                  ),
                                  Text(
                                    '${t.capacity} seats · ${t.billCount} bills · Avg ${PgFormatters.inr(t.avgBill)} · ${t.avgTurnMinutes.toStringAsFixed(0)}m turn',
                                    style: AppTextStyles.caption.copyWith(
                                      fontSize: 11.5,
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  PgFormatters.inr(t.revenue),
                                  style: AppTextStyles.monoSmall.copyWith(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                                Text(
                                  '${PgFormatters.inrCompact(t.revenuePerSeat)}/seat',
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 10.5,
                                    color: tokens.textMuted,
                                  ),
                                ),
                              ],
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
