import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/navigation/app_router.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import 'report_suite_engine.dart';

/// Descriptor for each of the 7 dedicated report pages.
class ReportNavMeta {
  const ReportNavMeta({
    required this.id,
    required this.route,
    required this.title,
    required this.shortLabel,
    required this.subtitle,
    required this.icon,
    required this.accent,
  });

  final String id;
  final String route;
  final String title;
  final String shortLabel;
  final String subtitle;
  final IconData icon;
  final Color accent;
}

const List<ReportNavMeta> kAllReportPages = [
  ReportNavMeta(
    id: 'sales',
    route: AppRoutes.reportsSales,
    title: 'Sales Report',
    shortLabel: 'Sales',
    subtitle: 'Revenue trends, peak hours, payment mix, channels & staff leaderboard',
    icon: LucideIcons.trendingUp,
    accent: Color(0xFF007AFF),
  ),
  ReportNavMeta(
    id: 'expenses',
    route: AppRoutes.reportsExpenses,
    title: 'Expense Report',
    shortLabel: 'Expenses',
    subtitle: 'Category spend, monthly burn rate, vendor outliers & cost ratio',
    icon: LucideIcons.wallet,
    accent: Color(0xFFFF3B30),
  ),
  ReportNavMeta(
    id: 'gst',
    route: AppRoutes.reportsGst,
    title: 'GST Report',
    shortLabel: 'GST',
    subtitle: 'GSTR-1 tax slabs, CGST/SGST split, invoice register & compliance check',
    icon: LucideIcons.landmark,
    accent: Color(0xFF5856D6),
  ),
  ReportNavMeta(
    id: 'tables',
    route: AppRoutes.reportsTables,
    title: 'All Tables Report',
    shortLabel: 'Tables',
    subtitle: 'Table & zone revenue, dining turn speed, spend/seat & floor efficiency',
    icon: LucideIcons.grid,
    accent: Color(0xFF008771),
  ),
  ReportNavMeta(
    id: 'stock',
    route: AppRoutes.reportsStock,
    title: 'Stock Report',
    shortLabel: 'Stock',
    subtitle: 'SKU availability, consumption velocity, 7-day prep forecast & COGS',
    icon: LucideIcons.package,
    accent: Color(0xFFFF9500),
  ),
  ReportNavMeta(
    id: 'menu',
    route: AppRoutes.reportsMenu,
    title: 'Menu Report',
    shortLabel: 'Menu',
    subtitle: 'BCG matrix (Stars, Plowhorses, Puzzles, Dogs), dietary & add-on mix',
    icon: LucideIcons.utensils,
    accent: Color(0xFFAF52DE),
  ),
  ReportNavMeta(
    id: 'pnl',
    route: AppRoutes.reportsPnl,
    title: 'Profit & Loss',
    shortLabel: 'Profit & Loss',
    subtitle: 'Income statement, Gross/Net margin, break-even target & health grade',
    icon: LucideIcons.pieChart,
    accent: Color(0xFF34C759),
  ),
];

/// Copies report CSV to clipboard and shows clean Apple confirmation toast.
Future<void> copyReportCsvToClipboard(
  BuildContext context, {
  required String reportTitle,
  required String csvContent,
}) async {
  await Clipboard.setData(ClipboardData(text: csvContent));
  if (!context.mounted) return;
  PgToast.success(
    context,
    '$reportTitle CSV Copied',
    subtitle: 'Paste directly into Excel, Tally, or Google Sheets.',
  );
}

/// Shared Apple-style scaffold for all 7 dedicated report pages:
/// - RBAC gate (`canAccessReports`)
/// - `< Reports` back pill + horizontal quick report switcher strip
/// - Shared timeframe segmented selector (`Today`, `7D`, `30D`, `90D`, `1 Year`, `All`, `Custom`)
/// - Hero summary banner with CSV export & custom action slot
class AppleReportScaffold extends ConsumerWidget {
  const AppleReportScaffold({
    super.key,
    required this.reportKey,
    required this.meta,
    required this.bodyChildren,
    this.heroBadge,
    this.onExportCsv,
    this.extraActions = const [],
  });

  final Key reportKey;
  final ReportNavMeta meta;
  final List<Widget> bodyChildren;
  final String? heroBadge;
  final VoidCallback? onExportCsv;
  final List<Widget> extraActions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.pgTokens;
    final user = ref.watch(currentUserProvider);
    final canAccess =
        user != null &&
        (user.role == UserRole.admin || user.permissions.canAccessReports);

    if (!canAccess) {
      return Scaffold(
        key: reportKey,
        backgroundColor: tokens.canvas,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(LucideIcons.lock, size: 36, color: tokens.textMuted),
                const SizedBox(height: 12),
                Text(
                  'Reports Access Restricted',
                  style: AppTextStyles.h2.copyWith(color: tokens.textPrimary),
                ),
                const SizedBox(height: 6),
                Text(
                  'Ask an Admin to enable Reports permission for your account.',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final activePreset = ref.watch(suiteReportRangeProvider);
    final window = ref.watch(activeSuiteDateWindowProvider);

    return Scaffold(
      key: reportKey,
      backgroundColor: tokens.canvas,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final pad = PgScreenMetrics.pagePaddingFor(constraints.maxWidth);
            return SingleChildScrollView(
              padding: pad.copyWith(top: 14, bottom: 44),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1220),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Top Apple Navigation Bar: `< Reports` + Quick Page Switcher
                      _ReportTopNavStrip(currentId: meta.id),
                      const SizedBox(height: 14),

                      // Hero Header + Timeframe Bar
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: tokens.surfaceCard,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: tokens.hairlineBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              spacing: 14,
                              runSpacing: 12,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color: meta.accent.withValues(
                                          alpha: tokens.isDark ? 0.22 : 0.12,
                                        ),
                                        borderRadius: BorderRadius.circular(13),
                                      ),
                                      alignment: Alignment.center,
                                      child: Icon(
                                        meta.icon,
                                        size: 21,
                                        color: meta.accent,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Flexible(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 4,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            children: [
                                              Text(
                                                meta.title,
                                                style: AppTextStyles.h2
                                                    .copyWith(
                                                      color: tokens.textPrimary,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                              ),
                                              if (heroBadge != null)
                                                AppleReportPill(
                                                  label: heroBadge!,
                                                  color: meta.accent,
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${meta.subtitle} · ${window.label}',
                                            style: AppTextStyles.caption
                                                .copyWith(
                                                  color: tokens.textSecondary,
                                                  fontSize: 12.5,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    ...extraActions,
                                    if (onExportCsv != null)
                                      PgButton(
                                        key: Key('export_csv_${meta.id}_btn'),
                                        label: 'Export CSV',
                                        icon: LucideIcons.download,
                                        variant: PgButtonVariant.outline,
                                        compact: true,
                                        onPressed: onExportCsv,
                                      ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            AppleReportTimeframeBar(
                              selected: activePreset,
                              onSelect: (next) async {
                                if (next == SuiteReportRange.custom) {
                                  final picked = await showDateRangePicker(
                                    context: context,
                                    firstDate: DateTime(2020),
                                    lastDate: DateTime(2030),
                                    initialDateRange: DateTimeRange(
                                      start: window.start,
                                      end: window.end,
                                    ),
                                  );
                                  if (picked != null) {
                                    ref
                                        .read(
                                          suiteCustomDateRangeProvider.notifier,
                                        )
                                        .state = picked;
                                    ref
                                        .read(suiteReportRangeProvider.notifier)
                                        .state = SuiteReportRange.custom;
                                  }
                                } else {
                                  ref
                                      .read(suiteReportRangeProvider.notifier)
                                      .state = next;
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      ...bodyChildren,
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ReportTopNavStrip extends StatelessWidget {
  const _ReportTopNavStrip({required this.currentId});

  final String currentId;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          PgPressable(
            key: const Key('reports_back_hub_btn'),
            onTap: () => GoRouter.maybeOf(context)?.go(AppRoutes.reports),
            borderRadius: AppRadius.pillBorder,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: tokens.surfaceCard,
                borderRadius: AppRadius.pillBorder,
                border: Border.all(color: tokens.hairlineBorder),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.chevronLeft,
                    size: 14,
                    color: tokens.primary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'All Reports',
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: tokens.surfaceCard,
              borderRadius: AppRadius.pillBorder,
              border: Border.all(color: tokens.hairlineBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final r in kAllReportPages)
                  PgPressable(
                    key: Key('report_switcher_${r.id}'),
                    onTap: () => GoRouter.maybeOf(context)?.go(r.route),
                    borderRadius: AppRadius.pillBorder,
                    child: AnimatedContainer(
                      duration: PgMotion.duration(
                        context,
                        const Duration(milliseconds: 140),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 5.5,
                      ),
                      decoration: BoxDecoration(
                        color: r.id == currentId
                            ? tokens.primary
                            : Colors.transparent,
                        borderRadius: AppRadius.pillBorder,
                      ),
                      child: Text(
                        r.shortLabel,
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 12,
                          fontWeight: r.id == currentId
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: r.id == currentId
                              ? Colors.white
                              : tokens.textSecondary,
                        ),
                      ),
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

/// Shared Apple segmented timeframe bar (`Today`, `7D`, `30D`, `90D`, `1 Year`, `All`, `Custom`).
class AppleReportTimeframeBar extends StatelessWidget {
  const AppleReportTimeframeBar({
    super.key,
    required this.selected,
    required this.onSelect,
  });

  final SuiteReportRange selected;
  final ValueChanged<SuiteReportRange> onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: tokens.surfaceLowest,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(color: tokens.hairlineBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final preset in SuiteReportRange.values)
              PgPressable(
                key: Key('report_range_${preset.name}'),
                onTap: () => onSelect(preset),
                borderRadius: AppRadius.pillBorder,
                child: AnimatedContainer(
                  duration: PgMotion.duration(
                    context,
                    const Duration(milliseconds: 140),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: preset == selected
                        ? tokens.surfaceCard
                        : Colors.transparent,
                    borderRadius: AppRadius.pillBorder,
                    boxShadow: preset == selected
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.06),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ]
                        : const [],
                  ),
                  child: Text(
                    preset.label,
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 12,
                      fontWeight: preset == selected
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: preset == selected
                          ? tokens.textPrimary
                          : tokens.textSecondary,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Compact Apple pill badge.
class AppleReportPill extends StatelessWidget {
  const AppleReportPill({
    super.key,
    required this.label,
    required this.color,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: tokens.isDark ? 0.22 : 0.12),
        borderRadius: AppRadius.pillBorder,
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTextStyles.caption.copyWith(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

/// Data model for a single KPI tile in [AppleReportKpiGrid].
class ReportKpiMetric {
  const ReportKpiMetric({
    required this.label,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.accent,
    this.deltaText,
    this.deltaPositive = true,
  });

  final String label;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final String? deltaText;
  final bool deltaPositive;
}

/// Responsive 2-or-4 column Apple KPI strip.
class AppleReportKpiGrid extends StatelessWidget {
  const AppleReportKpiGrid({super.key, required this.metrics});

  final List<ReportKpiMetric> metrics;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return LayoutBuilder(
      builder: (ctx, c) {
        final cols = c.maxWidth >= 960
            ? math.min(4, metrics.length)
            : (c.maxWidth >= 560 ? 2 : 1);
        final spacing = 12.0;
        final itemW = (c.maxWidth - (spacing * (cols - 1))) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final m in metrics)
              Container(
                width: itemW,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: tokens.surfaceCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: tokens.hairlineBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: m.accent.withValues(
                              alpha: tokens.isDark ? 0.22 : 0.12,
                            ),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          alignment: Alignment.center,
                          child: Icon(m.icon, size: 15, color: m.accent),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            m.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ),
                        if (m.deltaText != null)
                          AppleReportPill(
                            label: m.deltaText!,
                            color: m.deltaPositive
                                ? tokens.success
                                : tokens.danger,
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      m.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.h1.copyWith(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: tokens.textPrimary,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      m.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11.5,
                        color: tokens.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Clean Apple card wrapper used across every report section.
class AppleReportSectionCard extends StatelessWidget {
  const AppleReportSectionCard({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (ctx, c) {
              final stackHeader = trailing != null && c.maxWidth < 600;
              final titleBlock = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTextStyles.h3.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: tokens.textPrimary,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 12,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ],
              );
              if (stackHeader) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    titleBlock,
                    const SizedBox(height: 10),
                    trailing!,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: titleBlock),
                  if (trailing != null) ...[
                    const SizedBox(width: 12),
                    Flexible(fit: FlexFit.loose, child: trailing!),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}

/// Clean Apple rounded vertical bar chart supporting single or paired comparison bars.
class AppleReportBarChart extends StatelessWidget {
  const AppleReportBarChart({
    super.key,
    required this.points,
    required this.primaryColor,
    this.secondaryColor,
    this.primaryLegend,
    this.secondaryLegend,
    this.isCurrency = true,
    this.height = 196,
  });

  final List<ReportChartPoint> points;
  final Color primaryColor;
  final Color? secondaryColor;
  final String? primaryLegend;
  final String? secondaryLegend;
  final bool isCurrency;
  final double height;

  String _fmt(double v) =>
      isCurrency ? PgFormatters.inrCompact(v) : v.toStringAsFixed(0);

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    if (points.isEmpty) {
      return SizedBox(
        height: 110,
        child: Center(
          child: Text(
            'No data points in this timeframe.',
            style: AppTextStyles.caption.copyWith(color: tokens.textMuted),
          ),
        ),
      );
    }

    var maxVal = 1.0;
    for (final p in points) {
      maxVal = math.max(maxVal, math.max(p.value.abs(), p.secondaryValue.abs()));
    }

    final showSecondary = secondaryColor != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (primaryLegend != null || secondaryLegend != null) ...[
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              if (primaryLegend != null)
                _LegendDot(color: primaryColor, label: primaryLegend!),
              if (secondaryLegend != null && secondaryColor != null)
                _LegendDot(color: secondaryColor!, label: secondaryLegend!),
            ],
          ),
          const SizedBox(height: 12),
        ],
        SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final p in points)
                Expanded(
                  child: Tooltip(
                    message: showSecondary
                        ? '${p.label}\n${primaryLegend ?? "Primary"}: ${_fmt(p.value)}\n${secondaryLegend ?? "Secondary"}: ${_fmt(p.secondaryValue)}'
                        : '${p.label}: ${_fmt(p.value)}${p.count > 0 ? " (${p.count})" : ""}',
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2.5),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Flexible(
                                    child: FractionallySizedBox(
                                      heightFactor: (p.value.abs() / maxVal)
                                          .clamp(0.03, 1.0),
                                      child: Container(
                                        constraints: BoxConstraints(
                                          maxWidth: showSecondary ? 14 : 24,
                                          minWidth: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: p.value < 0
                                              ? tokens.danger
                                              : primaryColor,
                                          borderRadius:
                                              const BorderRadius.vertical(
                                                top: Radius.circular(6),
                                              ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (showSecondary) ...[
                                    const SizedBox(width: 2),
                                    Flexible(
                                      child: FractionallySizedBox(
                                        heightFactor:
                                            (p.secondaryValue.abs() / maxVal)
                                                .clamp(0.03, 1.0),
                                        child: Container(
                                          constraints: const BoxConstraints(
                                            maxWidth: 14,
                                            minWidth: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: secondaryColor,
                                            borderRadius:
                                                const BorderRadius.vertical(
                                                  top: Radius.circular(6),
                                                ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            p.shortLabel,
                            maxLines: 1,
                            overflow: TextOverflow.clip,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 10,
                              color: tokens.textMuted,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: AppTextStyles.caption.copyWith(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: tokens.textSecondary,
          ),
        ),
      ],
    );
  }
}

/// Clean Apple proportional horizontal progress bars.
class AppleReportHorizontalBars extends StatelessWidget {
  const AppleReportHorizontalBars({
    super.key,
    required this.items,
    required this.palette,
    this.isCurrency = true,
  });

  final List<ReportProportionItem> items;
  final List<Color> palette;
  final bool isCurrency;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(
          'No breakdown available for this timeframe.',
          style: AppTextStyles.caption.copyWith(color: tokens.textMuted),
        ),
      );
    }

    return Column(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          () {
            final item = items[i];
            final color = palette[i % palette.length];
            final valStr = isCurrency
                ? PgFormatters.inr(item.value)
                : '${item.value.toStringAsFixed(0)} units';
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      valStr,
                      style: AppTextStyles.monoSmall.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 44,
                      child: Text(
                        '${item.sharePercent.toStringAsFixed(1)}%',
                        textAlign: TextAlign.right,
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 11.5,
                          color: tokens.textMuted,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: AppRadius.pillBorder,
                  child: LinearProgressIndicator(
                    value: (item.sharePercent / 100).clamp(0.0, 1.0),
                    minHeight: 7,
                    backgroundColor: tokens.surfaceLowest,
                    valueColor: AlwaysStoppedAnimation<Color>(color),
                  ),
                ),
                if (item.subtitle.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    item.subtitle,
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 11,
                      color: tokens.textMuted,
                    ),
                  ),
                ],
              ],
            );
          }(),
        ],
      ],
    );
  }
}

/// Restaurant Health & Survey Recommendations card rendered on every report page.
class AppleReportInsightsCard extends StatelessWidget {
  const AppleReportInsightsCard({
    super.key,
    required this.insights,
    this.title = 'Restaurant Analysis & Survey Insights',
  });

  final List<ReportInsight> insights;
  final String title;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return AppleReportSectionCard(
      title: title,
      subtitle: 'Automated operational findings based on your live POS data',
      child: Column(
        children: [
          for (var i = 0; i < insights.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            () {
              final ins = insights[i];
              final (icon, color) = switch (ins.tone) {
                InsightTone.positive => (
                  LucideIcons.checkCircle2,
                  tokens.success,
                ),
                InsightTone.neutral => (LucideIcons.sparkles, tokens.primary),
                InsightTone.attention => (
                  LucideIcons.alertCircle,
                  const Color(0xFFFF9500),
                ),
                InsightTone.warning => (
                  LucideIcons.alertTriangle,
                  tokens.danger,
                ),
              };
              return Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: tokens.surfaceLowest,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: tokens.hairlineBorder),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: color.withValues(
                          alpha: tokens.isDark ? 0.22 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      alignment: Alignment.center,
                      child: Icon(icon, size: 15, color: color),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                ins.title,
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.textPrimary,
                                ),
                              ),
                              AppleReportPill(
                                label: ins.metricBadge,
                                color: color,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            ins.detail,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 12.5,
                              color: tokens.textSecondary,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }(),
          ],
        ],
      ),
    );
  }
}

/// Responsive 2-column row on wide viewports that stacks cleanly on mobile/tablet.
class AppleReportTwoCol extends StatelessWidget {
  const AppleReportTwoCol({
    super.key,
    required this.left,
    required this.right,
    this.leftFlex = 1,
    this.rightFlex = 1,
    this.breakpoint = 900,
  });

  final Widget left;
  final Widget right;
  final int leftFlex;
  final int rightFlex;
  final double breakpoint;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (ctx, c) {
        if (c.maxWidth < breakpoint) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              left,
              const SizedBox(height: 16),
              right,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: leftFlex, child: left),
            const SizedBox(width: 16),
            Expanded(flex: rightFlex, child: right),
          ],
        );
      },
    );
  }
}
