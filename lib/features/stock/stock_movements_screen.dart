import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/navigation/app_router.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import '../settings/widgets/apple_settings_kit.dart';
import 'widgets/stock_ui_kit.dart';

/// Dedicated Apple-style Stock Movement & Audit Ledger (`/stock/history`).
class StockMovementsScreen extends ConsumerStatefulWidget {
  const StockMovementsScreen({super.key});

  @override
  ConsumerState<StockMovementsScreen> createState() =>
      _StockMovementsScreenState();
}

class _StockMovementsScreenState extends ConsumerState<StockMovementsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  StockMovementType? _typeFilter;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _exportCsv(List<StockMovement> rows) async {
    const headers = <String>[
      'Timestamp',
      'Item',
      'Type',
      'Delta',
      'Before',
      'After',
      'Unit',
      'Total Cost',
      'Reason',
      'Reference',
      'Performed By',
    ];
    final csv = CsvJsonUtils.toCsv(
      headers,
      rows
          .map(
            (m) => <Object?>[
              m.createdAt.toLocal().toIso8601String(),
              m.stockItemName,
              m.type.label,
              m.quantityDelta,
              m.quantityBefore,
              m.quantityAfter,
              m.unit.shortLabel,
              m.totalCost,
              m.reason,
              m.referenceNote,
              m.performedByName,
            ],
          )
          .toList(growable: false),
    );
    await Clipboard.setData(ClipboardData(text: csv));
    if (mounted) {
      PgToast.success(context, 'Copied ${rows.length} stock movements as CSV');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final currency = state.config.currencySymbol;
    final all = state.stockMovements;
    final q = _searchCtrl.text.trim().toLowerCase();

    final filtered = all.where((m) {
      if (_typeFilter != null && m.type != _typeFilter) return false;
      if (q.isNotEmpty) {
        final match =
            m.stockItemName.toLowerCase().contains(q) ||
            m.reason.toLowerCase().contains(q) ||
            m.referenceNote.toLowerCase().contains(q) ||
            m.performedByName.toLowerCase().contains(q);
        if (!match) return false;
      }
      return true;
    }).toList();

    var inCount = 0;
    var outCount = 0;
    var inValue = 0.0;
    var wasteValue = 0.0;
    for (final m in filtered) {
      if (m.quantityDelta > 0) {
        inCount++;
        inValue += m.totalCost;
      } else if (m.quantityDelta < 0) {
        outCount++;
        if (m.type == StockMovementType.waste) {
          wasteValue += m.totalCost;
        }
      }
    }

    return ColoredBox(
      key: const Key('stock_movements_screen'),
      color: tokens.canvas,
      child: SingleChildScrollView(
        child: PgContentContainer(
          maxWidth: 1320,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final compact = w < 680;
              final cols = w >= 900 ? 4 : 2;
              const gap = 12.0;
              final cardW = (w - gap * (cols - 1)) / cols;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AppleSettingsBackBar(
                    backLabel: 'Stock & Inventory',
                    backRoute: AppRoutes.stock,
                    currentTitle: 'Movement Ledger',
                  ),
                  const SizedBox(height: 14),
                  AppleSettingsHeroCard(
                    icon: LucideIcons.history,
                    accentColor: const Color(0xFF5856D6),
                    title: 'Stock Movement Ledger',
                    subtitle:
                        'Complete immutable audit trail of every Stock In (+), Stock Out (−), Wastage, and Audit Count transaction.',
                    actions: [
                      PgButton(
                        label: 'Export CSV',
                        icon: LucideIcons.download,
                        variant: PgButtonVariant.outline,
                        onPressed: filtered.isEmpty
                            ? null
                            : () => _exportCsv(filtered),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      _LedgerKpiCard(
                        width: cardW,
                        label: 'Stock In Events (+)',
                        value: '$inCount',
                        subtitle: PgFormatters.inr(
                          inValue,
                          symbol: currency,
                          trimZeroDecimals: true,
                        ),
                        accent: tokens.success,
                        icon: LucideIcons.arrowDownLeft,
                      ),
                      _LedgerKpiCard(
                        width: cardW,
                        label: 'Stock Out Events (−)',
                        value: '$outCount',
                        subtitle: 'Kitchen usage & deductions',
                        accent: const Color(0xFFD97706),
                        icon: LucideIcons.arrowUpRight,
                      ),
                      _LedgerKpiCard(
                        width: cardW,
                        label: 'Wastage Loss',
                        value: PgFormatters.inr(
                          wasteValue,
                          symbol: currency,
                          trimZeroDecimals: true,
                        ),
                        subtitle: 'Spoilage & damaged items',
                        accent: tokens.danger,
                        icon: LucideIcons.trash2,
                      ),
                      _LedgerKpiCard(
                        width: cardW,
                        label: 'Total Entries',
                        value: '${filtered.length}',
                        subtitle: 'Of ${all.length} recorded',
                        accent: tokens.primary,
                        icon: LucideIcons.scrollText,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Filters
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: tokens.surfaceCard,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: tokens.hairlineBorder),
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: compact ? w - 48 : 260,
                          child: TextField(
                            controller: _searchCtrl,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              isDense: true,
                              hintText: 'Filter by item, reason, invoice, staff...',
                              prefixIcon: Icon(LucideIcons.search, size: 15),
                            ),
                          ),
                        ),
                        ChoiceChip(
                          label: const Text('All'),
                          selected: _typeFilter == null,
                          onSelected: (_) =>
                              setState(() => _typeFilter = null),
                        ),
                        for (final t in const [
                          StockMovementType.stockIn,
                          StockMovementType.stockOut,
                          StockMovementType.waste,
                          StockMovementType.auditAdjust,
                        ])
                          ChoiceChip(
                            label: Text(t.label),
                            selected: _typeFilter == t,
                            onSelected: (_) => setState(
                              () => _typeFilter = _typeFilter == t ? null : t,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Ledger List
                  Container(
                    decoration: BoxDecoration(
                      color: tokens.surfaceCard,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: tokens.hairlineBorder),
                    ),
                    child: filtered.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 42,
                            ),
                            child: Center(
                              child: Text(
                                'No stock movements found for this filter.',
                                style: AppTextStyles.body.copyWith(
                                  color: tokens.textMuted,
                                ),
                              ),
                            ),
                          )
                        : Column(
                            children: [
                              for (var i = 0; i < filtered.length; i++) ...[
                                if (i > 0)
                                  Divider(
                                    height: 1,
                                    color: tokens.hairlineBorder,
                                  ),
                                _MovementRow(
                                  movement: filtered[i],
                                  currency: currency,
                                  compact: compact,
                                ),
                              ],
                            ],
                          ),
                  ),
                  const SizedBox(height: 24),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _LedgerKpiCard extends StatelessWidget {
  const _LedgerKpiCard({
    required this.width,
    required this.label,
    required this.value,
    required this.subtitle,
    required this.accent,
    required this.icon,
  });

  final double width;
  final String label;
  final String value;
  final String subtitle;
  final Color accent;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      width: width,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: tokens.isDark ? 0.22 : 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 16, color: accent),
          ),
          const SizedBox(height: 10),
          Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: tokens.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            value,
            style: AppTextStyles.display.copyWith(
              fontSize: 21,
              fontWeight: FontWeight.w700,
              color: tokens.textPrimary,
              fontFeatures: AppTextStyles.tabular,
            ),
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.caption.copyWith(
              fontSize: 11,
              color: tokens.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _MovementRow extends StatelessWidget {
  const _MovementRow({
    required this.movement,
    required this.currency,
    required this.compact,
  });

  final StockMovement movement;
  final String currency;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final col = StockUiKit.movementColor(
      movement.type,
      movement.quantityDelta,
      tokens,
    );
    final beforeAfter =
        '${movement.unit.formatQty(movement.quantityBefore)} → ${movement.unit.formatQty(movement.quantityAfter)}';

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 18,
        vertical: 13,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: col.withValues(alpha: tokens.isDark ? 0.22 : 0.12),
              borderRadius: BorderRadius.circular(11),
            ),
            alignment: Alignment.center,
            child: Icon(
              StockUiKit.movementIcon(movement.type, movement.quantityDelta),
              size: 17,
              color: col,
            ),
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
                      movement.stockItemName,
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w700,
                        color: tokens.textPrimary,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: col.withValues(
                          alpha: tokens.isDark ? 0.20 : 0.12,
                        ),
                        borderRadius: AppRadius.pillBorder,
                      ),
                      child: Text(
                        movement.type.shortLabel,
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: col,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    if (movement.reason.isNotEmpty) movement.reason,
                    if (movement.referenceNote.isNotEmpty)
                      'Ref: ${movement.referenceNote}',
                    'By ${movement.performedByName}',
                  ].join(' · '),
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 12,
                    color: tokens.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$beforeAfter · ${PgFormatters.dateTime(movement.createdAt.toLocal())}',
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 11,
                    color: tokens.textMuted,
                    fontFeatures: AppTextStyles.tabular,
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
                movement.formattedDelta,
                style: AppTextStyles.bodyMedium.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: col,
                  fontFeatures: AppTextStyles.tabular,
                ),
              ),
              if (movement.totalCost > 0)
                Text(
                  PgFormatters.inr(
                    movement.totalCost,
                    symbol: currency,
                    trimZeroDecimals: true,
                  ),
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 11.5,
                    color: tokens.textSecondary,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
