import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';
import 'architectural_table_node.dart';
import 'floor_layout_engine.dart';
import 'table_furniture_painter.dart';
import 'table_live_snapshot.dart';

/// View mode for the floor plan workspace.
enum FloorViewMode { canvas, grid }

/// Interactive architectural blueprint floor canvas with pan/zoom, Edit Layout
/// drag-and-snap, status spotlight dimming, and dense mobile/rush Grid fallback.
class FloorCanvasView extends StatefulWidget {
  const FloorCanvasView({
    super.key,
    required this.snapshots,
    required this.activeZone,
    required this.currencySymbol,
    required this.viewMode,
    required this.isEditMode,
    required this.selectedTableId,
    required this.spotlightFilter,
    required this.searchQuery,
    required this.pulseValue,
    required this.canManageTables,
    required this.draftOverrides,
    required this.onSelectTable,
    required this.onToggleViewMode,
    required this.onDragTableDelta,
    required this.onRotateTable,
    required this.onCycleShape,
    required this.onEditTableDetails,
    required this.onResetAutoLayout,
    required this.onSaveLayout,
    required this.onCancelEditLayout,
    required this.onAddTable,
  });

  final List<TableLiveSnapshot> snapshots;
  final String activeZone;
  final String currencySymbol;
  final FloorViewMode viewMode;
  final bool isEditMode;
  final String? selectedTableId;
  final FloorVisualState? spotlightFilter;
  final String searchQuery;
  final double pulseValue;
  final bool canManageTables;
  final Map<String, TableModel> draftOverrides;
  final ValueChanged<TableLiveSnapshot> onSelectTable;
  final ValueChanged<FloorViewMode> onToggleViewMode;
  final void Function(PositionedTable item, Offset delta) onDragTableDelta;
  final ValueChanged<TableModel> onRotateTable;
  final ValueChanged<TableModel> onCycleShape;
  final ValueChanged<TableModel> onEditTableDetails;
  final VoidCallback onResetAutoLayout;
  final VoidCallback onSaveLayout;
  final VoidCallback onCancelEditLayout;
  final VoidCallback onAddTable;

  @override
  State<FloorCanvasView> createState() => _FloorCanvasViewState();
}

class _FloorCanvasViewState extends State<FloorCanvasView> {
  final TransformationController _transformCtrl = TransformationController();
  Size _lastViewportSize = Size.zero;
  Size _lastCanvasSize = Size.zero;
  String _lastZone = '';
  double _currentScale = 1.0;

  @override
  void initState() {
    super.initState();
    _transformCtrl.addListener(_onTransformChanged);
  }

  @override
  void dispose() {
    _transformCtrl.removeListener(_onTransformChanged);
    _transformCtrl.dispose();
    super.dispose();
  }

  void _onTransformChanged() {
    final s = _transformCtrl.value.getMaxScaleOnAxis();
    if ((s - _currentScale).abs() > 0.01 && mounted) {
      setState(() => _currentScale = s);
    }
  }

  void _fitToViewport(Size viewportSize, Size canvasSize) {
    if (viewportSize.width <= 0 ||
        viewportSize.height <= 0 ||
        canvasSize.width <= 0 ||
        canvasSize.height <= 0) {
      return;
    }
    final padX = 24.0;
    final padY = 24.0;
    final scaleX = (viewportSize.width - padX) / canvasSize.width;
    final scaleY = (viewportSize.height - padY) / canvasSize.height;
    final fitScale = math.min(scaleX, scaleY).clamp(0.42, 1.12);
    final tx = math.max(0.0, (viewportSize.width - canvasSize.width * fitScale) / 2);
    final ty = math.max(0.0, (viewportSize.height - canvasSize.height * fitScale) / 2);

    final m = Matrix4.identity()
      ..translateByDouble(tx, ty, 0.0, 1.0)
      ..scaleByDouble(fitScale, fitScale, 1.0, 1.0);
    _transformCtrl.value = m;
    _currentScale = fitScale;
  }

  void _zoomBy(double factor, Size viewportSize) {
    final nextScale = (_currentScale * factor).clamp(0.42, 1.85);
    final ratio = nextScale / _currentScale;
    final focal = Offset(viewportSize.width / 2, viewportSize.height / 2);
    final current = _transformCtrl.value.clone();
    final next = Matrix4.identity()
      ..translateByDouble(focal.dx, focal.dy, 0.0, 1.0)
      ..scaleByDouble(ratio, ratio, 1.0, 1.0)
      ..translateByDouble(-focal.dx, -focal.dy, 0.0, 1.0)
      ..multiply(current);
    _transformCtrl.value = next;
  }

  bool _matchesFilters(TableLiveSnapshot snap) {
    if (widget.spotlightFilter != null &&
        snap.visualState != widget.spotlightFilter) {
      return false;
    }
    final q = widget.searchQuery.trim().toLowerCase();
    if (q.isNotEmpty) {
      final haystack = [
        snap.table.code,
        snap.table.name,
        snap.table.zone,
        snap.waiterName ?? '',
        ...snap.linkedKots.map((k) => k.kotNumber),
      ].join(' ').toLowerCase();
      if (!haystack.contains(q)) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final effectiveSnapshots = widget.snapshots.map((snap) {
      final override = widget.draftOverrides[snap.table.id];
      if (override == null) return snap;
      return TableLiveSnapshot(
        table: override,
        effectiveStatus: snap.effectiveStatus,
        session: snap.session,
        linkedKots: snap.linkedKots,
        subtotal: snap.subtotal,
        tax: snap.tax,
        total: snap.total,
        itemCount: snap.itemCount,
        elapsed: snap.elapsed,
        isRush: snap.isRush,
      );
    }).toList();

    final hasFilterActive =
        widget.spotlightFilter != null || widget.searchQuery.trim().isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: tokens.surfaceLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: widget.isEditMode
              ? tokens.primary.withValues(alpha: 0.65)
              : tokens.hairlineBorder,
          width: widget.isEditMode ? 1.5 : 1.0,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.isEditMode) _buildEditBanner(tokens),
          Expanded(
            child: effectiveSnapshots.isEmpty
                ? _buildEmptyZone(tokens)
                : (widget.viewMode == FloorViewMode.grid
                      ? _buildGridFallback(
                          tokens,
                          effectiveSnapshots,
                          hasFilterActive,
                        )
                      : _buildBlueprintCanvas(
                          tokens,
                          effectiveSnapshots,
                          hasFilterActive,
                        )),
          ),
        ],
      ),
    );
  }

  Widget _buildEditBanner(PgDesignTokens tokens) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: tokens.primaryTint,
        border: Border(
          bottom: BorderSide(color: tokens.primary.withValues(alpha: 0.35)),
        ),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.compass, size: 16, color: tokens.primary),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  'Layout Edit Mode • Drag tables to reposition, click to rotate or change shape',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              PgButton(
                label: 'Reset Auto-Layout',
                icon: LucideIcons.rotateCcw,
                variant: PgButtonVariant.outline,
                compact: true,
                onPressed: widget.onResetAutoLayout,
              ),
              PgButton(
                label: 'Cancel',
                variant: PgButtonVariant.ghost,
                compact: true,
                onPressed: widget.onCancelEditLayout,
              ),
              PgButton(
                label: 'Save Layout',
                icon: LucideIcons.check,
                variant: PgButtonVariant.secondary,
                compact: true,
                onPressed: widget.onSaveLayout,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyZone(PgDesignTokens tokens) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: PgEmptyState(
          title: 'No tables in ${widget.activeZone == 'All' ? 'this floor plan' : widget.activeZone}',
          message:
              'Add a dining table to start tracking live orders, furniture layouts, and QR tents.',
          icon: LucideIcons.layoutGrid,
          actionLabel: widget.canManageTables ? 'Add Table' : null,
          onAction: widget.canManageTables ? widget.onAddTable : null,
        ),
      ),
    );
  }

  Widget _buildBlueprintCanvas(
    PgDesignTokens tokens,
    List<TableLiveSnapshot> snapshots,
    bool hasFilterActive,
  ) {
    final snapById = {for (final s in snapshots) s.table.id: s};
    final tables = snapshots.map((s) => s.table).toList();
    final layout = FloorLayoutEngine.computeLayout(
      tables,
      groupByZone: widget.activeZone == 'All',
    );
    final canvasSize = layout.canvasSize;

    final selectedEditTable =
        widget.isEditMode && widget.selectedTableId != null
        ? snapById[widget.selectedTableId]?.table
        : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportSize = Size(constraints.maxWidth, constraints.maxHeight);
        final shouldRefit =
            _lastZone != widget.activeZone ||
            _lastViewportSize == Size.zero ||
            (_lastCanvasSize.width - canvasSize.width).abs() > 160 ||
            (_lastCanvasSize.height - canvasSize.height).abs() > 160;

        if (shouldRefit &&
            viewportSize.width > 0 &&
            viewportSize.height > 0) {
          _lastZone = widget.activeZone;
          _lastViewportSize = viewportSize;
          _lastCanvasSize = canvasSize;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _fitToViewport(viewportSize, canvasSize);
          });
        }

        return Stack(
          children: [
            InteractiveViewer(
              transformationController: _transformCtrl,
              minScale: 0.42,
              maxScale: 1.85,
              boundaryMargin: const EdgeInsets.all(140),
              constrained: false,
              panEnabled: true,
              scaleEnabled: true,
              child: SizedBox(
                width: canvasSize.width,
                height: canvasSize.height,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Static blueprint grid & architectural room frame
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: _BlueprintGridPainter(
                            isEditMode: widget.isEditMode,
                            isDark: tokens.isDark,
                            zoneLabel: widget.activeZone == 'All'
                                ? 'ALL FLOOR ZONES'
                                : widget.activeZone.toUpperCase(),
                            wings: layout.zoneWings,
                          ),
                        ),
                      ),
                    ),
                    // Zone wing title tags in All-Zones campus mode
                    for (final wing in layout.zoneWings)
                      Positioned(
                        left: wing.bounds.left + 16,
                        top: wing.bounds.top + 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.surfaceDefault.withValues(alpha: 0.92),
                            borderRadius: AppRadius.pillBorder,
                            border: Border.all(color: tokens.hairlineBorder),
                          ),
                          child: Text(
                            '${wing.zone.toUpperCase()} • ${wing.tableCount} TABLES',
                            style: AppTextStyles.label.copyWith(
                              color: tokens.textSecondary,
                              fontSize: 10,
                              letterSpacing: 0.9,
                            ),
                          ),
                        ),
                      ),
                    // Positioned architectural table nodes
                    for (final item in layout.tables)
                      if (snapById.containsKey(item.table.id))
                        Positioned(
                          left: item.rect.left,
                          top: item.rect.top,
                          width: item.rect.width,
                          height: item.rect.height,
                          child: Center(
                            child: ArchitecturalTableNode(
                              key: ValueKey('floor_node_${item.table.id}'),
                              snapshot: snapById[item.table.id]!,
                              size: item.baseSize,
                              currencySymbol: widget.currencySymbol,
                              isSelected: widget.selectedTableId == item.table.id,
                              isDimmed:
                                  hasFilterActive &&
                                  !_matchesFilters(snapById[item.table.id]!),
                              isEditMode: widget.isEditMode,
                              pulseValue: widget.pulseValue,
                              onTap: () =>
                                  widget.onSelectTable(snapById[item.table.id]!),
                              onDragUpdate: widget.isEditMode
                                  ? (delta) => widget.onDragTableDelta(
                                      item,
                                      delta / _currentScale,
                                    )
                                  : null,
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ),

            // Edit mode floating quick-action bar for selected table
            if (selectedEditTable != null)
              Positioned(
                left: AppSpacing.md,
                bottom: AppSpacing.md,
                child: _EditQuickToolbar(
                  table: selectedEditTable,
                  onRotate: () => widget.onRotateTable(selectedEditTable),
                  onCycleShape: () => widget.onCycleShape(selectedEditTable),
                  onEditDetails: () =>
                      widget.onEditTableDetails(selectedEditTable),
                ),
              ),

            // Bottom-right floating dark-glass viewport controls
            Positioned(
              right: AppSpacing.md,
              bottom: AppSpacing.md,
              child: _ViewportControlPill(
                scalePercent: (_currentScale * 100).round(),
                viewMode: widget.viewMode,
                onZoomOut: () => _zoomBy(0.84, viewportSize),
                onFitAll: () => _fitToViewport(viewportSize, canvasSize),
                onZoomIn: () => _zoomBy(1.18, viewportSize),
                onToggleMode: () => widget.onToggleViewMode(FloorViewMode.grid),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildGridFallback(
    PgDesignTokens tokens,
    List<TableLiveSnapshot> snapshots,
    bool hasFilterActive,
  ) {
    return Stack(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final gap = PgScreenMetrics.gridGapFor(constraints.maxWidth);
            final cols = PgScreenMetrics.columnsFor(
              constraints.maxWidth - (AppSpacing.lg * 2),
              minTileWidth: 210,
              minCols: 1,
              maxCols: 5,
              spacing: gap,
            );
            return GridView.builder(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                76,
              ),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: gap,
                mainAxisSpacing: gap,
                mainAxisExtent: 152,
              ),
              itemCount: snapshots.length,
              itemBuilder: (context, idx) {
                final snap = snapshots[idx];
                final dimmed = hasFilterActive && !_matchesFilters(snap);
                return _CompactGridTableCard(
                  snapshot: snap,
                  currencySymbol: widget.currencySymbol,
                  isSelected: widget.selectedTableId == snap.table.id,
                  isDimmed: dimmed,
                  pulseValue: widget.pulseValue,
                  onTap: () => widget.onSelectTable(snap),
                );
              },
            );
          },
        ),
        Positioned(
          right: AppSpacing.md,
          bottom: AppSpacing.md,
          child: _ViewportControlPill(
            scalePercent: 100,
            viewMode: widget.viewMode,
            onZoomOut: null,
            onFitAll: null,
            onZoomIn: null,
            onToggleMode: () => widget.onToggleViewMode(FloorViewMode.canvas),
          ),
        ),
      ],
    );
  }
}

class _BlueprintGridPainter extends CustomPainter {
  const _BlueprintGridPainter({
    required this.isEditMode,
    required this.isDark,
    required this.zoneLabel,
    required this.wings,
  });

  final bool isEditMode;
  final bool isDark;
  final String zoneLabel;
  final List<ZoneWingFrame> wings;

  @override
  void paint(Canvas canvas, Size size) {
    final gridColor = isEditMode
        ? (isDark ? AppColors.darkPrimary : AppColors.lightPrimary)
              .withValues(alpha: 0.18)
        : (isDark
              ? AppColors.darkBorder.withValues(alpha: 0.55)
              : AppColors.lightBorder.withValues(alpha: 0.65));
    final majorGridColor = isEditMode
        ? (isDark ? AppColors.darkPrimary : AppColors.lightPrimary)
              .withValues(alpha: 0.28)
        : (isDark
              ? AppColors.darkBorderStrong.withValues(alpha: 0.65)
              : AppColors.lightBorderStrong.withValues(alpha: 0.45));

    const step = 20.0;
    const majorEvery = 5;

    final minorPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.7;
    final majorPaint = Paint()
      ..color = majorGridColor
      ..strokeWidth = 1.0;

    var colIdx = 0;
    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        colIdx % majorEvery == 0 ? majorPaint : minorPaint,
      );
      colIdx++;
    }
    var rowIdx = 0;
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        rowIdx % majorEvery == 0 ? majorPaint : minorPaint,
      );
      rowIdx++;
    }

    // Outer architectural perimeter frame
    final frameRect = Rect.fromLTWH(16, 16, size.width - 32, size.height - 32);
    canvas.drawRRect(
      RRect.fromRectAndRadius(frameRect, const Radius.circular(12)),
      Paint()
        ..color = (isDark ? AppColors.darkBorderStrong : AppColors.lightBorder)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    // Structural architectural markers (Kitchen Pass & Main Entrance)
    _drawArchMarker(
      canvas,
      'KITCHEN PASS',
      Offset(size.width / 2, 16),
      (isDark ? AppColors.darkSecondary : AppColors.lightSecondary)
          .withValues(alpha: 0.55),
      isDark,
    );
    _drawArchMarker(
      canvas,
      'MAIN ENTRANCE',
      Offset(size.width / 2, size.height - 16),
      (isDark ? AppColors.darkPrimary : AppColors.lightPrimary)
          .withValues(alpha: 0.45),
      isDark,
    );

    // Subtle zone watermark
    final watermarkPainter = TextPainter(
      text: TextSpan(
        text: zoneLabel,
        style: TextStyle(
          fontFamily: AppTextStyles.monoFontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: 3.2,
          color: (isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted)
              .withValues(alpha: 0.25),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    watermarkPainter.paint(canvas, const Offset(32, 26));

    // Wing frames in All Zones view
    for (final wing in wings) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(wing.bounds, const Radius.circular(14)),
        Paint()
          ..color = (isDark
                  ? AppColors.darkSurfaceCard
                  : AppColors.lightSurfaceCard)
              .withValues(alpha: 0.36),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(wing.bounds, const Radius.circular(14)),
        Paint()
          ..color = (isDark ? AppColors.darkBorderStrong : AppColors.lightBorder)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1,
      );
    }
  }

  void _drawArchMarker(
    Canvas canvas,
    String text,
    Offset center,
    Color color,
    bool isDark,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: AppTextStyles.monoFontFamily,
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.6,
          color: isDark
              ? AppColors.darkTextSecondary
              : AppColors.lightTextSecondary,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final pillRect = Rect.fromCenter(
      center: center,
      width: tp.width + 24,
      height: 18,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(pillRect, const Radius.circular(9)),
      Paint()
        ..color = isDark
            ? AppColors.darkSurfaceCard
            : AppColors.lightSurfaceCard,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(pillRect, const Radius.circular(9)),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(_BlueprintGridPainter oldDelegate) {
    return oldDelegate.isEditMode != isEditMode ||
        oldDelegate.isDark != isDark ||
        oldDelegate.zoneLabel != zoneLabel ||
        oldDelegate.wings.length != wings.length;
  }
}

class _ViewportControlPill extends StatelessWidget {
  const _ViewportControlPill({
    required this.scalePercent,
    required this.viewMode,
    required this.onZoomOut,
    required this.onFitAll,
    required this.onZoomIn,
    required this.onToggleMode,
  });

  final int scalePercent;
  final FloorViewMode viewMode;
  final VoidCallback? onZoomOut;
  final VoidCallback? onFitAll;
  final VoidCallback? onZoomIn;
  final VoidCallback onToggleMode;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final isCanvas = viewMode == FloorViewMode.canvas;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: tokens.surfaceDefault.withValues(alpha: 0.94),
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: tokens.hairlineBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isCanvas) ...[
            _ControlIconBtn(
              tooltip: 'Zoom Out',
              icon: LucideIcons.minus,
              onPressed: onZoomOut,
            ),
            PgAsyncInkWell(
              borderRadius: AppRadius.pillBorder,
              showProgressBar: false,
              onTap: onFitAll,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Text(
                  'Fit • $scalePercent%',
                  style: AppTextStyles.monoSmall.copyWith(
                    color: tokens.textPrimary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            _ControlIconBtn(
              tooltip: 'Zoom In',
              icon: LucideIcons.plus,
              onPressed: onZoomIn,
            ),
            Container(
              width: 1,
              height: 18,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              color: tokens.hairlineBorder,
            ),
          ],
          PgAsyncInkWell(
            borderRadius: AppRadius.pillBorder,
            showProgressBar: false,
            onTap: onToggleMode,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isCanvas ? LucideIcons.layoutGrid : LucideIcons.compass,
                    size: 14,
                    color: tokens.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    isCanvas ? 'Grid View' : 'Canvas View',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ControlIconBtn extends StatelessWidget {
  const _ControlIconBtn({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PgAsyncIconButton(
      tooltip: tooltip,
      showSuccessFeedback: false,
      onPressed: onPressed,
      icon: Icon(icon, size: 15, color: tokens.textPrimary),
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      padding: EdgeInsets.zero,
    );
  }
}

class _EditQuickToolbar extends StatelessWidget {
  const _EditQuickToolbar({
    required this.table,
    required this.onRotate,
    required this.onCycleShape,
    required this.onEditDetails,
  });

  final TableModel table;
  final VoidCallback onRotate;
  final VoidCallback onCycleShape;
  final VoidCallback onEditDetails;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: tokens.surfaceDefault.withValues(alpha: 0.96),
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: tokens.primary.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            table.code,
            style: AppTextStyles.monoSmall.copyWith(
              color: tokens.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 8),
          _MiniToolChip(
            icon: LucideIcons.rotateCw,
            label: 'Rotate 45°',
            onTap: onRotate,
          ),
          const SizedBox(width: 6),
          _MiniToolChip(
            icon: LucideIcons.shapes,
            label: table.effectiveShape.label,
            onTap: onCycleShape,
          ),
          const SizedBox(width: 6),
          _MiniToolChip(
            icon: LucideIcons.pencil,
            label: 'Details',
            onTap: onEditDetails,
          ),
        ],
      ),
    );
  }
}

class _MiniToolChip extends StatelessWidget {
  const _MiniToolChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PgAsyncInkWell(
      borderRadius: AppRadius.pillBorder,
      showProgressBar: false,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: tokens.surfaceHigh,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(color: tokens.hairlineBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: tokens.textPrimary),
            const SizedBox(width: 4),
            Text(
              label,
              style: AppTextStyles.caption.copyWith(
                color: tokens.textPrimary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactGridTableCard extends StatelessWidget {
  const _CompactGridTableCard({
    required this.snapshot,
    required this.currencySymbol,
    required this.isSelected,
    required this.isDimmed,
    required this.pulseValue,
    required this.onTap,
  });

  final TableLiveSnapshot snapshot;
  final String currencySymbol;
  final bool isSelected;
  final bool isDimmed;
  final double pulseValue;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reduced = PgMotion.reduced(context);
    final table = snapshot.table;
    final visual = snapshot.visualState;
    final isVacant = visual == FloorVisualState.vacant;
    final accent = visual.accentColor(tokens);

    return AnimatedOpacity(
      opacity: isDimmed ? 0.25 : 1.0,
      duration: PgMotion.duration(context, PgMotion.fast),
      child: PgPressable(
        pressedScale: 0.98,
        borderRadius: AppRadius.cardBorder,
        onTap: onTap,
        child: AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.fast),
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: isVacant
                ? tokens.surfaceDefault
                : Color.lerp(tokens.surfaceDefault, accent, 0.14),
            borderRadius: AppRadius.cardBorder,
            border: Border.all(
              color: isSelected
                  ? tokens.primary
                  : (isVacant ? tokens.hairlineBorder : accent),
              width: isSelected ? 2.0 : (isVacant ? 1.0 : 1.5),
            ),
            boxShadow: isVacant
                ? const []
                : tokens.subtleGlow(
                    accent,
                    intensity: 0.45,
                    reducedMotion: reduced,
                  ),
          ),
          child: Row(
            children: [
              // Mini procedural furniture thumbnail
              SizedBox(
                width: 68,
                height: 68,
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: PgArchitecturalTablePainter(
                      shape: table.effectiveShape,
                      capacity: table.capacity,
                      isVacant: isVacant,
                      accentColor: accent,
                      isSelected: false,
                      isHovered: false,
                      guestCount: snapshot.activeGuestCount,
                      pulseValue: pulseValue,
                      reducedMotion: reduced,
                      isDark: tokens.isDark,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        Text(
                          table.code,
                          style: AppTextStyles.monoMedium.copyWith(
                            color: tokens.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            table.name,
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${table.zone} • ${table.capacity}p',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textMuted,
                        fontSize: 11,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    if (isVacant)
                      Text(
                        'Free • Ready',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    else
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            PgFormatters.inr(
                              snapshot.effectiveStatus ==
                                      TableStatus.billPrinted
                                  ? snapshot.total
                                  : snapshot.subtotal,
                              symbol: currencySymbol,
                              trimZeroDecimals: true,
                            ),
                            style: AppTextStyles.mono.copyWith(
                              color: accent,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            PgFormatters.elapsed(snapshot.elapsed),
                            style: AppTextStyles.monoSmall.copyWith(
                              color: tokens.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
