import 'dart:math' as math;
import 'dart:ui';

import '../../../core/models/table_models.dart';

/// Positioned table descriptor on the virtual architectural floor canvas.
class PositionedTable {
  const PositionedTable({
    required this.table,
    required this.rect,
    required this.baseSize,
    required this.zoneOrigin,
  });

  final TableModel table;

  /// Axis-aligned bounding box on the active canvas (including chair clearance).
  final Rect rect;

  /// Unrotated furniture node size centered inside [rect].
  final Size baseSize;

  /// Origin offset of the table's zone wing in All-Zones mode (`Offset.zero` in single zone).
  final Offset zoneOrigin;

  Offset get center => rect.center;
}

/// Architectural zone wing frame rendered when multiple zones are visible together.
class ZoneWingFrame {
  const ZoneWingFrame({
    required this.zone,
    required this.bounds,
    required this.tableCount,
  });

  final String zone;
  final Rect bounds;
  final int tableCount;
}

/// Complete layout computation result for a set of tables.
class FloorLayoutResult {
  const FloorLayoutResult({
    required this.tables,
    required this.canvasSize,
    this.zoneWings = const [],
  });

  final List<PositionedTable> tables;
  final Size canvasSize;
  final List<ZoneWingFrame> zoneWings;
}

/// Pure, deterministic architectural floor-plan layout engine.
///
/// Scales cleanly from 1..8 seeded tables up to 80–100+ tables with zero overlaps,
/// dynamic canvas growth, and 20px grid snapping for Edit Layout mode.
abstract final class FloorLayoutEngine {
  static const double gridStep = 20.0;
  static const double minCanvasWidth = 1040.0;
  static const double minCanvasHeight = 680.0;
  static const double canvasRightMargin = 120.0;
  static const double canvasBottomMargin = 120.0;
  static const double aisleHorizontal = 36.0;
  static const double aisleVertical = 40.0;
  static const double wingPadding = 48.0;
  static const double wingHeaderHeight = 44.0;
  static const double minSeparation = 18.0;

  static const List<String> _preferredZoneOrder = <String>[
    'Main Hall',
    'Outdoor',
    'AC Lounge',
  ];

  /// Computes the logical footprint (including chair clearance) for [capacity] and [shape].
  static Size footprintFor({
    required int capacity,
    required PgTableShape shape,
  }) {
    final cap = capacity.clamp(1, 50);
    return switch (shape) {
      PgTableShape.round =>
        cap <= 2
            ? const Size(128, 128)
            : cap <= 5
            ? const Size(148, 148)
            : cap <= 8
            ? const Size(172, 172)
            : const Size(196, 196),
      PgTableShape.diamond =>
        cap <= 4
            ? const Size(152, 152)
            : cap <= 8
            ? const Size(176, 176)
            : const Size(200, 200),
      PgTableShape.booth =>
        cap <= 4
            ? const Size(168, 148)
            : cap <= 6
            ? const Size(212, 152)
            : const Size(256, 160),
      PgTableShape.bar =>
        cap <= 2
            ? const Size(140, 108)
            : cap <= 4
            ? const Size(196, 112)
            : cap <= 6
            ? const Size(244, 116)
            : const Size(292, 120),
      PgTableShape.rectangle =>
        cap <= 2
            ? const Size(132, 108)
            : cap <= 4
            ? const Size(164, 124)
            : cap <= 8
            ? const Size(236, 146)
            : const Size(292, 156),
    };
  }

  /// Axis-aligned bounding size after applying [rotationDeg].
  static Size rotatedBounds(Size base, double rotationDeg) {
    final norm = ((rotationDeg % 360) + 360) % 360;
    if (norm < 0.01 || (norm - 180).abs() < 0.01) return base;
    if ((norm - 90).abs() < 0.01 || (norm - 270).abs() < 0.01) {
      return Size(base.height, base.width);
    }
    final rad = norm * math.pi / 180.0;
    final cos = math.cos(rad).abs();
    final sin = math.sin(rad).abs();
    return Size(
      (base.width * cos + base.height * sin).ceilToDouble(),
      (base.width * sin + base.height * cos).ceilToDouble(),
    );
  }

  /// Snaps [value] to the nearest [gridStep] (`20px`) and clamps to `>= 20.0`.
  static double snapCoordinate(double value, {double minValue = 20.0}) {
    final snapped = (value / gridStep).roundToDouble() * gridStep;
    return math.max(minValue, snapped);
  }

  /// Snaps an offset to the 20px architectural grid.
  static Offset snapOffset(Offset raw, {double minValue = 20.0}) {
    return Offset(
      snapCoordinate(raw.dx, minValue: minValue),
      snapCoordinate(raw.dy, minValue: minValue),
    );
  }

  /// Computes total virtual floor canvas bounds enclosing all [tables].
  static Size computeCanvasBounds(List<PositionedTable> tables) {
    if (tables.isEmpty) {
      return const Size(minCanvasWidth, minCanvasHeight);
    }
    double maxRight = 0;
    double maxBottom = 0;
    for (final item in tables) {
      if (item.rect.right > maxRight) maxRight = item.rect.right;
      if (item.rect.bottom > maxBottom) maxBottom = item.rect.bottom;
    }
    return Size(
      math.max(minCanvasWidth, maxRight + canvasRightMargin),
      math.max(minCanvasHeight, maxBottom + canvasBottomMargin),
    );
  }

  /// Computes non-overlapping architectural positions for [tables].
  ///
  /// When [groupByZone] is `true` and multiple zones exist, arranges each zone into
  /// its own framed architectural wing so tables from separate zones never collide.
  static FloorLayoutResult computeLayout(
    List<TableModel> tables, {
    bool groupByZone = false,
  }) {
    if (tables.isEmpty) {
      return const FloorLayoutResult(
        tables: [],
        canvasSize: Size(minCanvasWidth, minCanvasHeight),
      );
    }

    if (!groupByZone) {
      final positioned = _layoutSingleGroup(
        tables,
        zoneOrigin: Offset.zero,
        stageMargin: const Offset(60, 60),
      );
      return FloorLayoutResult(
        tables: positioned,
        canvasSize: computeCanvasBounds(positioned),
      );
    }

    // Group tables by zone in deterministic preferred order.
    final byZone = <String, List<TableModel>>{};
    for (final t in tables) {
      final z = t.zone.trim().isEmpty ? 'Main Hall' : t.zone.trim();
      byZone.putIfAbsent(z, () => <TableModel>[]).add(t);
    }

    final orderedZones = <String>[];
    for (final pref in _preferredZoneOrder) {
      if (byZone.containsKey(pref)) orderedZones.add(pref);
    }
    final remaining =
        byZone.keys.where((z) => !orderedZones.contains(z)).toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    orderedZones.addAll(remaining);

    if (orderedZones.length <= 1) {
      final positioned = _layoutSingleGroup(
        tables,
        zoneOrigin: Offset.zero,
        stageMargin: const Offset(60, 60),
      );
      return FloorLayoutResult(
        tables: positioned,
        canvasSize: computeCanvasBounds(positioned),
      );
    }

    // Layout each zone in local coordinates first, then compose into a clean 2-column
    // or stacked architectural campus so 8..100+ tables across zones remain scannable.
    final localResults = <String, List<PositionedTable>>{};
    final localSizes = <String, Size>{};
    for (final zone in orderedZones) {
      final items = _layoutSingleGroup(
        byZone[zone]!,
        zoneOrigin: Offset.zero,
        stageMargin: const Offset(28, wingHeaderHeight + 16),
      );
      double maxR = 0;
      double maxB = 0;
      for (final p in items) {
        if (p.rect.right > maxR) maxR = p.rect.right;
        if (p.rect.bottom > maxB) maxB = p.rect.bottom;
      }
      localResults[zone] = items;
      localSizes[zone] = Size(
        math.max(420.0, maxR + 28.0),
        math.max(240.0, maxB + 28.0),
      );
    }

    // Pack zone wings cleanly in rows (up to 2 wings side-by-side when compact,
    // or full-width bands for large zones).
    final allPositioned = <PositionedTable>[];
    final wings = <ZoneWingFrame>[];
    final maxCampusRowWidth = math.max(
      1480.0,
      localSizes.values.fold<double>(0, (m, s) => math.max(m, s.width)) * 1.15,
    );

    var cursorX = 48.0;
    var cursorY = 56.0;
    var rowMaxHeight = 0.0;

    for (final zone in orderedZones) {
      final wingSize = localSizes[zone]!;
      if (cursorX > 48.0 && cursorX + wingSize.width > maxCampusRowWidth) {
        cursorX = 48.0;
        cursorY += rowMaxHeight + 36.0;
        rowMaxHeight = 0.0;
      }

      final origin = Offset(cursorX, cursorY);
      wings.add(
        ZoneWingFrame(
          zone: zone,
          bounds: Rect.fromLTWH(origin.dx, origin.dy, wingSize.width, wingSize.height),
          tableCount: localResults[zone]!.length,
        ),
      );

      for (final item in localResults[zone]!) {
        allPositioned.add(
          PositionedTable(
            table: item.table,
            rect: item.rect.shift(origin),
            baseSize: item.baseSize,
            zoneOrigin: origin,
          ),
        );
      }

      cursorX += wingSize.width + 36.0;
      rowMaxHeight = math.max(rowMaxHeight, wingSize.height);
    }

    var maxRight = 0.0;
    var maxBottom = 0.0;
    for (final w in wings) {
      maxRight = math.max(maxRight, w.bounds.right);
      maxBottom = math.max(maxBottom, w.bounds.bottom);
    }
    final canvasSize = Size(
      math.max(minCanvasWidth, maxRight + 80.0),
      math.max(minCanvasHeight, maxBottom + 100.0),
    );

    return FloorLayoutResult(
      tables: allPositioned,
      canvasSize: canvasSize,
      zoneWings: wings,
    );
  }

  static List<PositionedTable> _layoutSingleGroup(
    List<TableModel> tables, {
    required Offset zoneOrigin,
    required Offset stageMargin,
  }) {
    final sorted = List<TableModel>.from(tables)
      ..sort((a, b) => a.code.toLowerCase().compareTo(b.code.toLowerCase()));

    final hasAnyPositioned = sorted.any((t) => t.hasExplicitLayout);

    // Curated architectural dining arrangement for 1..8 unpositioned tables.
    if (!hasAnyPositioned && sorted.length <= 8) {
      return _layoutCuratedDiningRoom(
        sorted,
        zoneOrigin: zoneOrigin,
        stageMargin: stageMargin,
      );
    }

    // Separate explicitly positioned tables first so unpositioned ones avoid them.
    final result = <PositionedTable>[];
    final occupied = <Rect>[];
    final unpositioned = <TableModel>[];

    for (final t in sorted) {
      final baseSize = footprintFor(
        capacity: t.capacity,
        shape: t.effectiveShape,
      );
      final aabb = rotatedBounds(baseSize, t.layoutRotationDeg);
      if (t.hasExplicitLayout) {
        final x = math.max(20.0, t.layoutX!);
        final y = math.max(20.0, t.layoutY!);
        final rect = Rect.fromLTWH(x, y, aabb.width, aabb.height);
        occupied.add(rect);
        result.add(
          PositionedTable(
            table: t,
            rect: rect,
            baseSize: baseSize,
            zoneOrigin: zoneOrigin,
          ),
        );
      } else {
        unpositioned.add(t);
      }
    }

    if (unpositioned.isEmpty) return result;

    // Choose responsive architectural column count for 9..100+ tables.
    final total = sorted.length;
    final cols = total <= 4
        ? 2
        : total <= 9
        ? 3
        : total <= 16
        ? 4
        : total <= 30
        ? 5
        : total <= 48
        ? 6
        : total <= 70
        ? 8
        : 10;

    // Pre-compute max cell size per slot or dynamic row/column cursors so big
    // banquets never overlap adjacent smaller tables.
    final rowCount = (unpositioned.length / cols).ceil();
    final colWidths = List<double>.filled(cols, 140.0);
    final rowHeights = List<double>.filled(rowCount, 120.0);

    for (var i = 0; i < unpositioned.length; i++) {
      final t = unpositioned[i];
      final base = footprintFor(capacity: t.capacity, shape: t.effectiveShape);
      final aabb = rotatedBounds(base, t.layoutRotationDeg);
      final c = i % cols;
      final r = i ~/ cols;
      colWidths[c] = math.max(colWidths[c], aabb.width);
      rowHeights[r] = math.max(rowHeights[r], aabb.height);
    }

    final colXs = List<double>.filled(cols, stageMargin.dx);
    for (var c = 1; c < cols; c++) {
      colXs[c] = snapCoordinate(
        colXs[c - 1] + colWidths[c - 1] + aisleHorizontal,
      );
    }

    final rowYs = List<double>.filled(rowCount, stageMargin.dy);
    for (var r = 1; r < rowCount; r++) {
      rowYs[r] = snapCoordinate(
        rowYs[r - 1] + rowHeights[r - 1] + aisleVertical,
      );
    }

    for (var i = 0; i < unpositioned.length; i++) {
      final t = unpositioned[i];
      final base = footprintFor(capacity: t.capacity, shape: t.effectiveShape);
      final aabb = rotatedBounds(base, t.layoutRotationDeg);
      final c = i % cols;
      final r = i ~/ cols;

      // Center table within its architectural aisle cell.
      var x = snapCoordinate(colXs[c] + (colWidths[c] - aabb.width) / 2);
      var y = snapCoordinate(rowYs[r] + (rowHeights[r] - aabb.height) / 2);

      // Ensure zero overlap with any explicitly positioned tables.
      var candidate = Rect.fromLTWH(x, y, aabb.width, aabb.height);
      final maxRowWidth = colXs.last + colWidths.last + aisleHorizontal;
      var safety = 0;
      while (_overlapsAny(candidate, occupied) && safety < 500) {
        safety++;
        x = snapCoordinate(x + 40.0);
        if (x + aabb.width > math.max(minCanvasWidth, maxRowWidth)) {
          x = snapCoordinate(stageMargin.dx);
          y = snapCoordinate(y + 40.0);
        }
        candidate = Rect.fromLTWH(x, y, aabb.width, aabb.height);
      }

      occupied.add(candidate);
      result.add(
        PositionedTable(
          table: t,
          rect: candidate,
          baseSize: base,
          zoneOrigin: zoneOrigin,
        ),
      );
    }

    return result;
  }

  static List<PositionedTable> _layoutCuratedDiningRoom(
    List<TableModel> sorted, {
    required Offset zoneOrigin,
    required Offset stageMargin,
  }) {
    final count = sorted.length;
    final cols = count <= 2
        ? count
        : count <= 4
        ? 2
        : count <= 6
        ? 3
        : 4;
    final rows = (count / cols).ceil();

    final colWidths = List<double>.filled(cols, 140.0);
    final rowHeights = List<double>.filled(rows, 128.0);
    final sizes = <Size>[];
    final aabbs = <Size>[];

    for (var i = 0; i < count; i++) {
      final t = sorted[i];
      final base = footprintFor(capacity: t.capacity, shape: t.effectiveShape);
      final aabb = rotatedBounds(base, t.layoutRotationDeg);
      sizes.add(base);
      aabbs.add(aabb);
      final c = i % cols;
      final r = i ~/ cols;
      colWidths[c] = math.max(colWidths[c], aabb.width);
      rowHeights[r] = math.max(rowHeights[r], aabb.height);
    }

    final gapX = cols <= 3 ? 64.0 : 48.0;
    final gapY = rows <= 2 ? 64.0 : 48.0;

    final colXs = List<double>.filled(cols, stageMargin.dx);
    for (var c = 1; c < cols; c++) {
      colXs[c] = snapCoordinate(colXs[c - 1] + colWidths[c - 1] + gapX);
    }

    final rowYs = List<double>.filled(rows, stageMargin.dy);
    for (var r = 1; r < rows; r++) {
      rowYs[r] = snapCoordinate(rowYs[r - 1] + rowHeights[r - 1] + gapY);
    }

    // Center the curated dining room block horizontally on a 1040px canvas when
    // using standard stage margin.
    final totalBlockW = colXs.last + colWidths.last - stageMargin.dx;
    final extraCenterOffsetX =
        zoneOrigin == Offset.zero && stageMargin.dx == 60.0
        ? math.max(
            0.0,
            snapCoordinate(
              (minCanvasWidth - totalBlockW) / 2,
              minValue: 40.0,
            ) -
                stageMargin.dx,
          )
        : 0.0;

    final result = <PositionedTable>[];
    for (var i = 0; i < count; i++) {
      final t = sorted[i];
      final base = sizes[i];
      final aabb = aabbs[i];
      final c = i % cols;
      final r = i ~/ cols;

      // Subtle architectural stagger on middle column for organic dining-room rhythm.
      final staggerY = (cols >= 3 && c.isOdd && rows >= 2) ? 16.0 : 0.0;
      final x = snapCoordinate(
        colXs[c] + extraCenterOffsetX + (colWidths[c] - aabb.width) / 2,
      );
      final y = snapCoordinate(
        rowYs[r] + staggerY + (rowHeights[r] - aabb.height) / 2,
      );

      result.add(
        PositionedTable(
          table: t,
          rect: Rect.fromLTWH(x, y, aabb.width, aabb.height),
          baseSize: base,
          zoneOrigin: zoneOrigin,
        ),
      );
    }
    return result;
  }

  static bool _overlapsAny(Rect candidate, List<Rect> occupied) {
    final inflated = candidate.inflate(minSeparation);
    for (final rect in occupied) {
      if (inflated.overlaps(rect)) return true;
    }
    return false;
  }
}
