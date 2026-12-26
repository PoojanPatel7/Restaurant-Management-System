import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';

/// Left batch-selection table list with tri-state Select All, optional search
/// for larger venues (>10 tables), and separate checkbox vs preview selection.
class QrTableSelectorPane extends StatefulWidget {
  const QrTableSelectorPane({
    super.key,
    required this.tables,
    required this.activeTableId,
    required this.selectedIds,
    required this.onSelectPreview,
    required this.onToggleBatch,
    required this.onToggleSelectAll,
    this.isCloudOnline = true,
  });

  final List<TableModel> tables;
  final String? activeTableId;
  final Set<String> selectedIds;
  final ValueChanged<TableModel> onSelectPreview;
  final ValueChanged<TableModel> onToggleBatch;
  final VoidCallback onToggleSelectAll;
  final bool isCloudOnline;

  @override
  State<QrTableSelectorPane> createState() => _QrTableSelectorPaneState();
}

class _QrTableSelectorPaneState extends State<QrTableSelectorPane> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;
    final reducedMotion = PgMotion.reduced(context);

    final total = widget.tables.length;
    final selectedCount = widget.tables
        .where((t) => widget.selectedIds.contains(t.id))
        .length;
    final bool? selectAllValue = selectedCount == 0
        ? false
        : (selectedCount == total ? true : null);

    final filtered = _query.trim().isEmpty
        ? widget.tables
        : widget.tables.where((t) {
            final q = _query.trim().toLowerCase();
            return t.code.toLowerCase().contains(q) ||
                t.zone.toLowerCase().contains(q) ||
                t.name.toLowerCase().contains(q);
          }).toList();

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'TABLES ($total)',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                      color: colors.onSurfaceVariant,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                  ),
                ),
                InkWell(
                  onTap: widget.onToggleSelectAll,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Checkbox(
                          value: selectAllValue,
                          tristate: true,
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          activeColor: colors.primary,
                          checkColor: colors.onPrimary,
                          onChanged: (_) => widget.onToggleSelectAll(),
                        ),
                        const SizedBox(width: 2),
                        Text(
                          'Select All',
                          style: AppTextStyles.caption.copyWith(
                            color: colors.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (total > 10) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.sm,
              ),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _query = v),
                style: AppTextStyles.caption.copyWith(color: colors.onSurface),
                decoration: InputDecoration(
                  hintText: 'Filter tables...',
                  isDense: true,
                  prefixIcon: Icon(
                    LucideIcons.search,
                    size: 14,
                    color: colors.onSurfaceVariant,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: 8,
                  ),
                ),
              ),
            ),
          ],
          Divider(height: 1, color: tokens.border),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.all(AppSpacing.sm),
              itemCount: filtered.length,
              separatorBuilder: (_, _) => const SizedBox(height: 4),
              itemBuilder: (context, index) {
                final table = filtered[index];
                final isActive = table.id == widget.activeTableId;
                final isChecked = widget.selectedIds.contains(table.id);

                return AnimatedContainer(
                  duration: reducedMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  height: 48,
                  decoration: BoxDecoration(
                    color: isActive
                        ? colors.primary.withValues(alpha: 0.11)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isActive ? colors.primary : Colors.transparent,
                      width: isActive ? 1.4 : 1.0,
                    ),
                  ),
                  child: Row(
                    children: [
                      Checkbox(
                        value: isChecked,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        activeColor: colors.primary,
                        checkColor: colors.onPrimary,
                        onChanged: (_) => widget.onToggleBatch(table),
                      ),
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => widget.onSelectPreview(table),
                          child: Padding(
                            padding: const EdgeInsets.only(right: AppSpacing.sm),
                            child: Row(
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: widget.isCloudOnline
                                        ? colors.primary
                                        : colors.secondary,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${table.code} • ${table.zone}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      fontSize: 13,
                                      fontWeight: isActive
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: isActive
                                          ? colors.onSurface
                                          : colors.onSurfaceVariant,
                                      fontFeatures: AppTextStyles.tabular,
                                    ),
                                  ),
                                ),
                                Icon(
                                  LucideIcons.qrCode,
                                  size: 14,
                                  color: isActive
                                      ? colors.primary
                                      : colors.onSurfaceVariant.withValues(
                                          alpha: 0.6,
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
