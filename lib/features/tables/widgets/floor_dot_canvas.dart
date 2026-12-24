import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import 'minimal_table_node.dart';
import 'table_live_snapshot.dart';

/// Calm architectural dot-grid floor panel (`#0D131F`) hosting an auto-scaling
/// responsive table grid that fits 8 tables with balanced whitespace and scales
/// smoothly to 20, 40, or 60+ tables with zero overlap.
class FloorDotCanvas extends StatefulWidget {
  const FloorDotCanvas({
    super.key,
    required this.snapshots,
    required this.activeZone,
    required this.currencySymbol,
    required this.selectedTableId,
    required this.spotlightFilter,
    required this.searchQuery,
    required this.canManageTables,
    required this.onSelectTable,
    required this.onClearFilters,
    required this.onAddTable,
  });

  final List<TableLiveSnapshot> snapshots;
  final String activeZone;
  final String currencySymbol;
  final String? selectedTableId;
  final FloorVisualState? spotlightFilter;
  final String searchQuery;
  final bool canManageTables;
  final ValueChanged<TableLiveSnapshot> onSelectTable;
  final VoidCallback onClearFilters;
  final VoidCallback onAddTable;

  @override
  State<FloorDotCanvas> createState() => _FloorDotCanvasState();
}

class _FloorDotCanvasState extends State<FloorDotCanvas> {
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  bool _matchesSearch(TableLiveSnapshot snap, String query) {
    if (query.isEmpty) return true;
    final haystack = [
      snap.table.code,
      snap.table.name,
      snap.table.zone,
      snap.waiterName ?? '',
      ...snap.linkedKots.map((k) => k.kotNumber),
    ].join(' ').toLowerCase();
    return haystack.contains(query);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final canvasBg = tokens.surfaceLowest;
    final query = widget.searchQuery.trim().toLowerCase();
    final filtered = widget.snapshots
        .where((s) => _matchesSearch(s, query))
        .toList();

    final hasSpotlight = widget.spotlightFilter != null;
    final spotlightMatches = hasSpotlight
        ? filtered.where((s) => s.visualState == widget.spotlightFilter).length
        : filtered.length;

    return Container(
      decoration: BoxDecoration(
        color: canvasBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _DotGridPainter(isDark: tokens.isDark),
              ),
            ),
          ),
          if (widget.snapshots.isEmpty)
            _buildEmptyZone(tokens)
          else if (filtered.isEmpty)
            _buildNoSearchMatches(tokens)
          else
            LayoutBuilder(
              builder: (context, constraints) {
                return _buildResponsiveFloor(
                  tokens: tokens,
                  viewportWidth: constraints.maxWidth,
                  viewportHeight: constraints.maxHeight,
                  items: filtered,
                  showZeroSpotlightBanner:
                      hasSpotlight && spotlightMatches == 0,
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyZone(PgDesignTokens tokens) {
    return Center(
      child: PgEmptyState(
        icon: LucideIcons.layoutGrid,
        title: widget.activeZone == 'All'
            ? 'No tables configured'
            : 'No tables in ${widget.activeZone}',
        message:
            'Add a dining table to track live seating, orders, and payments.',
        actionLabel: widget.canManageTables ? 'Add Table' : null,
        onAction: widget.canManageTables ? widget.onAddTable : null,
      ),
    );
  }

  Widget _buildNoSearchMatches(PgDesignTokens tokens) {
    return Center(
      child: PgEmptyState(
        icon: LucideIcons.searchX,
        title: 'No matching tables',
        message: 'Try another search keyword or clear active filters.',
        actionLabel: 'Clear Filters',
        onAction: widget.onClearFilters,
      ),
    );
  }

  Widget _buildResponsiveFloor({
    required PgDesignTokens tokens,
    required double viewportWidth,
    required double viewportHeight,
    required List<TableLiveSnapshot> items,
    required bool showZeroSpotlightBanner,
  }) {
    const double gap = 28.0;
    final horizontalPad = viewportWidth >= 600 ? 28.0 : 16.0;
    final verticalPad = viewportWidth >= 600 ? 28.0 : 18.0;
    final innerWidth = math.max(120.0, viewportWidth - horizontalPad * 2);

    final int cols;
    if (viewportWidth >= 820) {
      cols = 4;
    } else if (viewportWidth >= 560) {
      cols = 3;
    } else if (viewportWidth >= 300) {
      cols = 2;
    } else {
      cols = 1;
    }

    final slotWidth = math.max(
      100.0,
      (innerWidth - (gap * (cols - 1))) / cols,
    );

    final distinctZones = <String>[];
    for (final s in items) {
      final z = s.table.zone.trim().isEmpty ? 'Main Hall' : s.table.zone.trim();
      if (!distinctZones.contains(z)) distinctZones.add(z);
    }

    final useZoneHeaders =
        widget.activeZone == 'All' &&
        distinctZones.length > 1 &&
        items.length > 10;

    final Widget bodyContent;
    if (useZoneHeaders) {
      bodyContent = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showZeroSpotlightBanner) ...[
            _buildZeroSpotlightBanner(tokens),
            const SizedBox(height: 16),
          ],
          for (var zIdx = 0; zIdx < distinctZones.length; zIdx++) ...[
            if (zIdx > 0) const SizedBox(height: 32),
            _ZoneGroupSection(
              zoneName: distinctZones[zIdx],
              items: items
                  .where(
                    (s) =>
                        (s.table.zone.trim().isEmpty
                            ? 'Main Hall'
                            : s.table.zone.trim()) ==
                        distinctZones[zIdx],
                  )
                  .toList(),
              cols: cols,
              slotWidth: slotWidth,
              gap: gap,
              currencySymbol: widget.currencySymbol,
              selectedTableId: widget.selectedTableId,
              spotlightFilter: widget.spotlightFilter,
              onSelectTable: widget.onSelectTable,
            ),
          ],
        ],
      );
    } else {
      final grid = _TableGridRows(
        items: items,
        cols: cols,
        slotWidth: slotWidth,
        gap: gap,
        currencySymbol: widget.currencySymbol,
        selectedTableId: widget.selectedTableId,
        spotlightFilter: widget.spotlightFilter,
        onSelectTable: widget.onSelectTable,
      );

      if (showZeroSpotlightBanner) {
        bodyContent = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildZeroSpotlightBanner(tokens),
            const SizedBox(height: 20),
            grid,
          ],
        );
      } else {
        bodyContent = grid;
      }
    }

    final shouldCenterVertically = !useZoneHeaders && items.length <= 10;

    return Scrollbar(
      controller: _scrollCtrl,
      thumbVisibility: items.length > 12,
      child: SingleChildScrollView(
        controller: _scrollCtrl,
        padding: EdgeInsets.symmetric(
          horizontal: horizontalPad,
          vertical: verticalPad,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: innerWidth,
            minHeight: math.max(0.0, viewportHeight - verticalPad * 2),
          ),
          child: shouldCenterVertically
              ? Center(child: bodyContent)
              : Align(
                  alignment: Alignment.topCenter,
                  child: bodyContent,
                ),
        ),
      ),
    );
  }

  Widget _buildZeroSpotlightBanner(PgDesignTokens tokens) {
    final filter = widget.spotlightFilter!;
    final color = filter.accentColor(tokens);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Text(
            'No ${filter.label} tables right now',
            style: AppTextStyles.caption.copyWith(
              color: tokens.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 10),
          PgAsyncInkWell(
            onTap: widget.onClearFilters,
            borderRadius: AppRadius.pillBorder,
            showProgressBar: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                'Clear Filters',
                style: AppTextStyles.caption.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ZoneGroupSection extends StatelessWidget {
  const _ZoneGroupSection({
    required this.zoneName,
    required this.items,
    required this.cols,
    required this.slotWidth,
    required this.gap,
    required this.currencySymbol,
    required this.selectedTableId,
    required this.spotlightFilter,
    required this.onSelectTable,
  });

  final String zoneName;
  final List<TableLiveSnapshot> items;
  final int cols;
  final double slotWidth;
  final double gap;
  final String currencySymbol;
  final String? selectedTableId;
  final FloorVisualState? spotlightFilter;
  final ValueChanged<TableLiveSnapshot> onSelectTable;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              zoneName.toUpperCase(),
              style: AppTextStyles.label.copyWith(
                color: tokens.textSecondary,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '• ${items.length}',
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.textMuted,
                fontSize: 11,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Divider(
                height: 1,
                color: tokens.hairlineBorder.withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _TableGridRows(
          items: items,
          cols: cols,
          slotWidth: slotWidth,
          gap: gap,
          currencySymbol: currencySymbol,
          selectedTableId: selectedTableId,
          spotlightFilter: spotlightFilter,
          onSelectTable: onSelectTable,
        ),
      ],
    );
  }
}

class _TableGridRows extends StatelessWidget {
  const _TableGridRows({
    required this.items,
    required this.cols,
    required this.slotWidth,
    required this.gap,
    required this.currencySymbol,
    required this.selectedTableId,
    required this.spotlightFilter,
    required this.onSelectTable,
  });

  final List<TableLiveSnapshot> items;
  final int cols;
  final double slotWidth;
  final double gap;
  final String currencySymbol;
  final String? selectedTableId;
  final FloorVisualState? spotlightFilter;
  final ValueChanged<TableLiveSnapshot> onSelectTable;

  @override
  Widget build(BuildContext context) {
    final rowCount = (items.length / cols).ceil();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var r = 0; r < rowCount; r++) ...[
          if (r > 0) SizedBox(height: gap),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (var c = 0; c < cols; c++) ...[
                if (c > 0) SizedBox(width: gap),
                _buildCell(r * cols + c),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildCell(int index) {
    if (index >= items.length) {
      return SizedBox(width: slotWidth);
    }
    final snap = items[index];
    final isDimmed =
        spotlightFilter != null && snap.visualState != spotlightFilter;
    return SizedBox(
      width: slotWidth,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: MinimalTableNode(
            key: ValueKey('floor_node_${snap.table.id}'),
            snapshot: snap,
            currencySymbol: currencySymbol,
            isSelected: selectedTableId == snap.table.id,
            isDimmed: isDimmed,
            onTap: () => onSelectTable(snap),
          ),
        ),
      ),
    );
  }
}

class _DotGridPainter extends CustomPainter {
  const _DotGridPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    const spacing = 24.0;
    const dotRadius = 0.75; // 1.5px diameter
    final dotColor = isDark
        ? AppColors.darkBorderStrong.withValues(alpha: 0.6)
        : AppColors.lightBorderStrong.withValues(alpha: 0.55);

    final paint = Paint()
      ..color = dotColor
      ..style = PaintingStyle.fill;

    for (double x = spacing / 2; x < size.width; x += spacing) {
      for (double y = spacing / 2; y < size.height; y += spacing) {
        canvas.drawCircle(Offset(x, y), dotRadius, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGridPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}
