import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import '../reports_calculator.dart';

/// Per-graph date range presets available across all Dashboard analytics cards.
enum DashboardGraphPreset {
  today('Today'),
  days7('7D'),
  days30('30D'),
  custom('Custom');

  const DashboardGraphPreset(this.label);
  final String label;
}

/// Immutable per-graph range value supporting Today, 7D, 30D, and Custom dates.
@immutable
class DashboardGraphRange {
  const DashboardGraphRange({required this.preset, this.customRange});

  final DashboardGraphPreset preset;
  final DateTimeRange? customRange;

  ReportDateRange resolve(DateTime refNow) {
    final now = refNow.toLocal();
    final dayStart = DateTime(now.year, now.month, now.day);
    final dayEnd = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);

    return switch (preset) {
      DashboardGraphPreset.today => ReportDateRange(
        start: dayStart,
        end: dayEnd,
      ),
      DashboardGraphPreset.days7 => ReportDateRange(
        start: DateTime(now.year, now.month, now.day - 6),
        end: dayEnd,
      ),
      DashboardGraphPreset.days30 => ReportDateRange(
        start: DateTime(now.year, now.month, now.day - 29),
        end: dayEnd,
      ),
      DashboardGraphPreset.custom =>
        customRange == null
            ? ReportDateRange(start: dayStart, end: dayEnd)
            : ReportDateRange(
                start: DateTime(
                  customRange!.start.year,
                  customRange!.start.month,
                  customRange!.start.day,
                ),
                end: DateTime(
                  customRange!.end.year,
                  customRange!.end.month,
                  customRange!.end.day,
                  23,
                  59,
                  59,
                  999,
                ),
              ),
    };
  }

  String labelFor(DateTime refNow) {
    switch (preset) {
      case DashboardGraphPreset.today:
        return 'Today';
      case DashboardGraphPreset.days7:
        return 'Last 7 Days';
      case DashboardGraphPreset.days30:
        return 'Last 30 Days';
      case DashboardGraphPreset.custom:
        final range = resolve(refNow);
        final fmt = DateFormat('d MMM');
        final s = fmt.format(range.start);
        final e = fmt.format(range.end);
        return s == e ? s : '$s – $e';
    }
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DashboardGraphRange &&
        other.preset == preset &&
        other.customRange == customRange;
  }

  @override
  int get hashCode => Object.hash(preset, customRange);
}

/// Compact Apple HIG recessed segmented control (`Today | 7D | 30D | Custom`)
/// embedded independently inside each Dashboard graph card header.
class DashboardGraphRangeSelector extends StatelessWidget {
  const DashboardGraphRangeSelector({
    super.key,
    required this.value,
    required this.referenceNow,
    required this.onChanged,
    this.keyPrefix,
  });

  final DashboardGraphRange value;
  final DateTime referenceNow;
  final ValueChanged<DashboardGraphRange> onChanged;
  final String? keyPrefix;

  Future<void> _pickCustomRange(BuildContext context) async {
    final current = value.resolve(referenceNow);
    final lastDate = DateTime(
      referenceNow.year,
      referenceNow.month,
      referenceNow.day,
    );
    final initialStart = current.start.isAfter(lastDate)
        ? lastDate
        : DateTime(current.start.year, current.start.month, current.start.day);
    final initialEnd = current.end.isAfter(lastDate)
        ? lastDate
        : DateTime(current.end.year, current.end.month, current.end.day);

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: lastDate.add(const Duration(days: 1)),
      initialDateRange: DateTimeRange(start: initialStart, end: initialEnd),
      helpText: 'Select graph date range',
      builder: (ctx, child) {
        return Theme(
          data: Theme.of(ctx),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );

    if (picked != null) {
      onChanged(
        DashboardGraphRange(
          preset: DashboardGraphPreset.custom,
          customRange: picked,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final trackColor = tokens.isDark
        ? tokens.surfaceElevated.withValues(alpha: 0.65)
        : tokens.surfaceLowest;

    String customLabel() {
      if (value.preset != DashboardGraphPreset.custom ||
          value.customRange == null) {
        return 'Custom';
      }
      final fmt = DateFormat('d/M');
      final s = fmt.format(value.customRange!.start);
      final e = fmt.format(value.customRange!.end);
      return s == e ? s : '$s–$e';
    }

    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final preset in DashboardGraphPreset.values)
            _RangeSegmentButton(
              key: keyPrefix != null
                  ? ValueKey('${keyPrefix}_${preset.name}')
                  : null,
              label: preset == DashboardGraphPreset.custom
                  ? customLabel()
                  : preset.label,
              icon: preset == DashboardGraphPreset.custom
                  ? LucideIcons.calendarDays
                  : null,
              selected: value.preset == preset,
              onTap: () {
                if (preset == DashboardGraphPreset.custom) {
                  _pickCustomRange(context);
                } else {
                  onChanged(DashboardGraphRange(preset: preset));
                }
              },
            ),
        ],
      ),
    );
  }
}

class _RangeSegmentButton extends StatelessWidget {
  const _RangeSegmentButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PgAsyncInkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      showProgressBar: false,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? tokens.surfaceCard : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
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
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 11.5,
                color: selected ? tokens.primary : tokens.textSecondary,
              ),
              const SizedBox(width: 3),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? tokens.textPrimary : tokens.textSecondary,
                fontFeatures: AppTextStyles.tabular,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
