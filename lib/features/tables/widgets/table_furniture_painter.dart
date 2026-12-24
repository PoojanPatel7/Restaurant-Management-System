import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/models/table_models.dart';
import '../../../core/theme/plategrid_theme.dart';

/// Procedural architectural top-down furniture & tableware [CustomPainter].
///
/// Renders realistic chairs/banquettes/bar-stools distributed by [capacity],
/// pulled out when active, with translucent glowing tabletops and place settings.
class PgArchitecturalTablePainter extends CustomPainter {
  const PgArchitecturalTablePainter({
    required this.shape,
    required this.capacity,
    required this.isVacant,
    required this.accentColor,
    required this.isSelected,
    required this.isHovered,
    this.rotationDeg = 0.0,
    this.guestCount = 0,
    this.pulseValue = 0.0,
    this.reducedMotion = false,
    this.isDark = true,
  });

  final PgTableShape shape;
  final int capacity;
  final bool isVacant;
  final Color accentColor;
  final bool isSelected;
  final bool isHovered;
  final double rotationDeg;
  final int guestCount;
  final double pulseValue;
  final bool reducedMotion;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final cap = capacity.clamp(1, 24);
    final activeSeats = isVacant
        ? 0
        : (guestCount > 0 ? guestCount.clamp(1, cap) : cap);
    final chairPullOut = isVacant ? 0.0 : 5.0;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    if (rotationDeg != 0) {
      canvas.rotate(rotationDeg * math.pi / 180.0);
    }

    switch (shape) {
      case PgTableShape.round:
        _paintRoundTable(canvas, size, cap, activeSeats, chairPullOut);
      case PgTableShape.diamond:
        _paintDiamondTable(canvas, size, cap, activeSeats, chairPullOut);
      case PgTableShape.booth:
        _paintBoothTable(canvas, size, cap, activeSeats, chairPullOut);
      case PgTableShape.bar:
        _paintBarTable(canvas, size, cap, activeSeats, chairPullOut);
      case PgTableShape.rectangle:
        _paintRectTable(canvas, size, cap, activeSeats, chairPullOut);
    }

    canvas.restore();

    if (isSelected) {
      _paintSelectionHalo(canvas, size);
    }
  }

  void _paintRectTable(
    Canvas canvas,
    Size size,
    int cap,
    int activeSeats,
    double pullOut,
  ) {
    final hasHeadChairs = cap >= 6;
    final insetX = hasHeadChairs ? 24.0 : 14.0;
    const insetY = 22.0;
    final tableRect = Rect.fromCenter(
      center: Offset.zero,
      width: math.max(54.0, size.width - insetX * 2),
      height: math.max(44.0, size.height - insetY * 2),
    );
    final tableRRect = RRect.fromRectAndRadius(
      tableRect,
      const Radius.circular(10),
    );

    // Distribute chairs along top, bottom, and optional left/right ends.
    final headCount = hasHeadChairs ? 2 : 0;
    final sideTotal = math.max(1, cap - headCount);
    final topCount = (sideTotal / 2).ceil();
    final bottomCount = sideTotal - topCount;

    final seatPositions = <({Offset chairPos, Offset platePos, double angle})>[];

    for (var i = 0; i < topCount; i++) {
      final frac = (i + 1) / (topCount + 1);
      final x = tableRect.left + tableRect.width * frac;
      seatPositions.add((
        chairPos: Offset(x, tableRect.top - 10 - pullOut),
        platePos: Offset(x, tableRect.top + 11),
        angle: 0.0,
      ));
    }
    for (var i = 0; i < bottomCount; i++) {
      final frac = (i + 1) / (bottomCount + 1);
      final x = tableRect.left + tableRect.width * frac;
      seatPositions.add((
        chairPos: Offset(x, tableRect.bottom + 10 + pullOut),
        platePos: Offset(x, tableRect.bottom - 11),
        angle: math.pi,
      ));
    }
    if (hasHeadChairs) {
      seatPositions.add((
        chairPos: Offset(tableRect.left - 10 - pullOut, 0),
        platePos: Offset(tableRect.left + 12, 0),
        angle: -math.pi / 2,
      ));
      seatPositions.add((
        chairPos: Offset(tableRect.right + 10 + pullOut, 0),
        platePos: Offset(tableRect.right - 12, 0),
        angle: math.pi / 2,
      ));
    }

    for (var i = 0; i < seatPositions.length; i++) {
      final seat = seatPositions[i];
      _drawChair(
        canvas,
        seat.chairPos,
        seat.angle,
        isOccupied: !isVacant && i < activeSeats,
      );
    }

    final tablePath = Path()..addRRect(tableRRect);
    _paintTableSurface(canvas, tablePath, tableRect);

    if (!isVacant) {
      for (var i = 0; i < math.min(activeSeats, seatPositions.length); i++) {
        final seat = seatPositions[i];
        _drawPlaceSetting(canvas, seat.platePos, seat.angle);
      }
    }
  }

  void _paintRoundTable(
    Canvas canvas,
    Size size,
    int cap,
    int activeSeats,
    double pullOut,
  ) {
    final radius = math.max(28.0, (math.min(size.width, size.height) / 2) - 24.0);
    final chairRingRadius = radius + 10.0 + pullOut;
    final plateRingRadius = math.max(12.0, radius - 11.0);

    final angles = List<double>.generate(
      cap,
      (i) => (-math.pi / 2) + (2 * math.pi * i / cap),
    );

    for (var i = 0; i < angles.length; i++) {
      final theta = angles[i];
      final pos = Offset(
        math.cos(theta) * chairRingRadius,
        math.sin(theta) * chairRingRadius,
      );
      _drawChair(
        canvas,
        pos,
        theta + math.pi / 2,
        isOccupied: !isVacant && i < activeSeats,
      );
    }

    final tableRect = Rect.fromCircle(center: Offset.zero, radius: radius);
    final tablePath = Path()..addOval(tableRect);
    _paintTableSurface(canvas, tablePath, tableRect);

    if (!isVacant) {
      for (var i = 0; i < math.min(activeSeats, angles.length); i++) {
        final theta = angles[i];
        final platePos = Offset(
          math.cos(theta) * plateRingRadius,
          math.sin(theta) * plateRingRadius,
        );
        _drawPlaceSetting(canvas, platePos, theta + math.pi / 2);
      }
    }
  }

  void _paintDiamondTable(
    Canvas canvas,
    Size size,
    int cap,
    int activeSeats,
    double pullOut,
  ) {
    final side = math.max(46.0, math.min(size.width, size.height) * 0.56);
    final half = side / 2;
    final chairRadius = half + 11.0 + pullOut;
    final plateRadius = math.max(10.0, half - 11.0);

    // 45-degree rotated square table with chairs centered on each angled edge.
    final baseAngles = <double>[
      -math.pi * 0.75,
      -math.pi * 0.25,
      math.pi * 0.25,
      math.pi * 0.75,
    ];
    final angles = <double>[];
    for (var i = 0; i < cap; i++) {
      if (i < 4) {
        angles.add(baseAngles[i]);
      } else {
        angles.add((-math.pi / 2) + (2 * math.pi * i / cap));
      }
    }

    for (var i = 0; i < angles.length; i++) {
      final theta = angles[i];
      final pos = Offset(
        math.cos(theta) * chairRadius,
        math.sin(theta) * chairRadius,
      );
      _drawChair(
        canvas,
        pos,
        theta + math.pi / 2,
        isOccupied: !isVacant && i < activeSeats,
      );
    }

    canvas.save();
    canvas.rotate(math.pi / 4);
    final rect = Rect.fromCenter(center: Offset.zero, width: side, height: side);
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(10));
    final path = Path()..addRRect(rrect);
    _paintTableSurface(canvas, path, rect);
    canvas.restore();

    if (!isVacant) {
      for (var i = 0; i < math.min(activeSeats, angles.length); i++) {
        final theta = angles[i];
        final platePos = Offset(
          math.cos(theta) * plateRadius,
          math.sin(theta) * plateRadius,
        );
        _drawPlaceSetting(canvas, platePos, theta + math.pi / 2);
      }
    }
  }

  void _paintBoothTable(
    Canvas canvas,
    Size size,
    int cap,
    int activeSeats,
    double pullOut,
  ) {
    final outerW = math.max(92.0, size.width - 22.0);
    final outerH = math.max(76.0, size.height - 26.0);
    final sofaThickness = 15.0;

    // U-shaped banquette wrapping Left, Top, Right; front/bottom is open entry.
    final uRect = Rect.fromCenter(
      center: Offset(0, -4),
      width: outerW,
      height: outerH - 10,
    );
    final sofaFill = isVacant
        ? (isDark
              ? AppColors.darkSurfaceElevated
              : AppColors.lightSurfaceElevated)
        : Color.lerp(
            isDark
                ? AppColors.darkSurfaceHover
                : AppColors.lightSurfaceElevated,
            accentColor,
            0.22,
          )!;
    final sofaStroke = isVacant
        ? (isDark ? AppColors.darkBorderStrong : AppColors.lightBorderStrong)
        : accentColor.withValues(alpha: 0.65);

    final sofaPaint = Paint()
      ..color = sofaFill
      ..style = PaintingStyle.fill;
    final sofaBorder = Paint()
      ..color = sofaStroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    final leftWing = RRect.fromRectAndRadius(
      Rect.fromLTWH(uRect.left, uRect.top, sofaThickness, uRect.height),
      const Radius.circular(7),
    );
    final rightWing = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        uRect.right - sofaThickness,
        uRect.top,
        sofaThickness,
        uRect.height,
      ),
      const Radius.circular(7),
    );
    final topBack = RRect.fromRectAndRadius(
      Rect.fromLTWH(uRect.left, uRect.top, uRect.width, sofaThickness),
      const Radius.circular(7),
    );

    canvas.drawRRect(leftWing, sofaPaint);
    canvas.drawRRect(rightWing, sofaPaint);
    canvas.drawRRect(topBack, sofaPaint);
    canvas.drawRRect(leftWing, sofaBorder);
    canvas.drawRRect(rightWing, sofaBorder);
    canvas.drawRRect(topBack, sofaBorder);

    // Subtle stitched cushion lines along the top banquette.
    final stitchPaint = Paint()
      ..color = isVacant
          ? (isDark ? AppColors.darkBorder : AppColors.lightBorder)
          : accentColor.withValues(alpha: 0.35)
      ..strokeWidth = 1.0;
    for (final frac in [0.33, 0.66]) {
      final sx = uRect.left + uRect.width * frac;
      canvas.drawLine(
        Offset(sx, uRect.top + 3),
        Offset(sx, uRect.top + sofaThickness - 3),
        stitchPaint,
      );
    }

    // Inner dining table inside the U-booth.
    final tableRect = Rect.fromLTWH(
      uRect.left + sofaThickness + 7,
      uRect.top + sofaThickness + 7,
      math.max(48.0, uRect.width - (sofaThickness + 7) * 2),
      math.max(40.0, uRect.height - sofaThickness - 4),
    );

    // Front open-side chairs for larger booth capacities.
    final frontChairs = cap >= 5 ? (cap >= 7 ? 2 : 1) : 0;
    for (var i = 0; i < frontChairs; i++) {
      final frac = (i + 1) / (frontChairs + 1);
      final cx = tableRect.left + tableRect.width * frac;
      _drawChair(
        canvas,
        Offset(cx, tableRect.bottom + 10 + pullOut),
        math.pi,
        isOccupied: !isVacant && (i + 3) < activeSeats,
      );
    }

    final tablePath = Path()
      ..addRRect(RRect.fromRectAndRadius(tableRect, const Radius.circular(8)));
    _paintTableSurface(canvas, tablePath, tableRect);

    if (!isVacant) {
      final places = <({Offset pos, double angle})>[
        (
          pos: Offset(tableRect.left + tableRect.width * 0.32, tableRect.top + 10),
          angle: 0,
        ),
        (
          pos: Offset(tableRect.left + tableRect.width * 0.68, tableRect.top + 10),
          angle: 0,
        ),
        (
          pos: Offset(tableRect.left + 11, tableRect.center.dy + 4),
          angle: -math.pi / 2,
        ),
        (
          pos: Offset(tableRect.right - 11, tableRect.center.dy + 4),
          angle: math.pi / 2,
        ),
      ];
      for (var i = 0; i < math.min(activeSeats, places.length); i++) {
        _drawPlaceSetting(canvas, places[i].pos, places[i].angle);
      }
    }
  }

  void _paintBarTable(
    Canvas canvas,
    Size size,
    int cap,
    int activeSeats,
    double pullOut,
  ) {
    final counterW = math.max(84.0, size.width - 28.0);
    final counterH = math.max(38.0, size.height - 46.0);
    final counterRect = Rect.fromCenter(
      center: const Offset(0, -10),
      width: counterW,
      height: counterH,
    );

    final stoolCount = cap.clamp(2, 10);
    final stoolPositions = <Offset>[];
    for (var i = 0; i < stoolCount; i++) {
      final frac = (i + 1) / (stoolCount + 1);
      final sx = counterRect.left + counterRect.width * frac;
      final sy = counterRect.bottom + 12 + pullOut;
      stoolPositions.add(Offset(sx, sy));
      _drawBarStool(
        canvas,
        Offset(sx, sy),
        isOccupied: !isVacant && i < activeSeats,
      );
    }

    final tablePath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(counterRect, const Radius.circular(14)),
      );
    _paintTableSurface(canvas, tablePath, counterRect);

    if (!isVacant) {
      for (var i = 0; i < math.min(activeSeats, stoolPositions.length); i++) {
        _drawPlaceSetting(
          canvas,
          Offset(stoolPositions[i].dx, counterRect.bottom - 10),
          math.pi,
          compact: true,
        );
      }
    }
  }

  void _paintTableSurface(Canvas canvas, Path path, Rect bounds) {
    if (!isVacant) {
      final glowStrength = reducedMotion ? 0.28 : (0.28 + pulseValue * 0.14);
      final outerBloom = Paint()
        ..color = accentColor.withValues(alpha: glowStrength)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);
      canvas.drawPath(path, outerBloom);

      final innerBloom = Paint()
        ..color = accentColor.withValues(alpha: glowStrength * 0.7)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
      canvas.drawPath(path, innerBloom);
    }

    final fillColor = isVacant
        ? (isDark
              ? AppColors.darkSurfaceElevated
              : AppColors.lightSurfaceElevated)
        : Color.lerp(
            isDark ? AppColors.darkSurfaceCard : AppColors.lightSurfaceCard,
            accentColor,
            isDark ? 0.22 : 0.16,
          )!;

    canvas.drawPath(path, Paint()..color = fillColor);

    final borderColor = isVacant
        ? (isHovered
              ? (isDark
                    ? AppColors.darkBorderStrong
                    : AppColors.lightBorderStrong)
              : (isDark ? AppColors.darkBorder : AppColors.lightBorder))
        : accentColor;

    canvas.drawPath(
      path,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = isVacant ? 1.1 : 1.9,
    );

    // Subtle recessed architectural bevel line.
    if (bounds.width > 40 && bounds.height > 36) {
      final insetRect = bounds.deflate(4.5);
      canvas.drawRRect(
        RRect.fromRectAndRadius(insetRect, const Radius.circular(6)),
        Paint()
          ..color = (isVacant
                  ? (isDark
                        ? AppColors.darkTextPrimary
                        : AppColors.lightTextPrimary)
                  : accentColor)
              .withValues(alpha: isVacant ? 0.05 : 0.16)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8,
      );
    }
  }

  void _drawChair(
    Canvas canvas,
    Offset pos,
    double angleRad, {
    required bool isOccupied,
  }) {
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.rotate(angleRad);

    final seatColor = isOccupied
        ? Color.lerp(
            isDark
                ? AppColors.darkSurfaceHover
                : AppColors.lightSurfaceElevated,
            accentColor,
            0.24,
          )!
        : (isDark
              ? AppColors.darkSurfaceElevated
              : AppColors.lightSurfaceElevated);
    final strokeColor = isOccupied
        ? accentColor.withValues(alpha: 0.72)
        : (isDark ? AppColors.darkBorderStrong : AppColors.lightBorderStrong);

    final seatRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: 20, height: 12),
      const Radius.circular(4),
    );
    canvas.drawRRect(seatRect, Paint()..color = seatColor);
    canvas.drawRRect(
      seatRect,
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Curved backrest on outer side (-Y in local chair space).
    final backRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: const Offset(0, -6.5), width: 22, height: 4.5),
      const Radius.circular(2.5),
    );
    canvas.drawRRect(
      backRect,
      Paint()
        ..color = isOccupied
            ? accentColor.withValues(alpha: 0.75)
            : (isDark ? AppColors.darkBorderStrong : AppColors.lightBorder),
    );

    canvas.restore();
  }

  void _drawBarStool(
    Canvas canvas,
    Offset pos, {
    required bool isOccupied,
  }) {
    final fillColor = isOccupied
        ? Color.lerp(
            isDark
                ? AppColors.darkSurfaceHover
                : AppColors.lightSurfaceElevated,
            accentColor,
            0.28,
          )!
        : (isDark
              ? AppColors.darkSurfaceElevated
              : AppColors.lightSurfaceElevated);
    final strokeColor = isOccupied
        ? accentColor.withValues(alpha: 0.78)
        : (isDark ? AppColors.darkBorderStrong : AppColors.lightBorderStrong);

    canvas.drawCircle(pos, 8.2, Paint()..color = fillColor);
    canvas.drawCircle(
      pos,
      8.2,
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    canvas.drawCircle(
      pos,
      3.5,
      Paint()
        ..color = strokeColor.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
  }

  void _drawPlaceSetting(
    Canvas canvas,
    Offset pos,
    double angleRad, {
    bool compact = false,
  }) {
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.rotate(angleRad);

    final r = compact ? 4.6 : 5.6;
    final plateInk =
        isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final plateFill = Paint()..color = plateInk.withValues(alpha: 0.10);
    final plateRim = Paint()
      ..color = plateInk.withValues(alpha: 0.62)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.95;
    final innerRim = Paint()
      ..color = plateInk.withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.65;

    canvas.drawCircle(Offset.zero, r, plateFill);
    canvas.drawCircle(Offset.zero, r, plateRim);
    canvas.drawCircle(Offset.zero, r * 0.56, innerRim);

    if (!compact) {
      final cutleryPaint = Paint()
        ..color = plateInk.withValues(alpha: 0.42)
        ..strokeWidth = 0.85
        ..strokeCap = StrokeCap.round;
      // Fork & knife hairlines flanking the plate.
      canvas.drawLine(Offset(-r - 2.6, -3), Offset(-r - 2.6, 3), cutleryPaint);
      canvas.drawLine(Offset(r + 2.6, -3), Offset(r + 2.6, 3), cutleryPaint);
      // Tiny glass circle offset near top-right of place setting.
      canvas.drawCircle(
        Offset(r + 2.2, -5.0),
        2.1,
        Paint()
          ..color = (isDark ? AppColors.darkPrimary : AppColors.lightPrimary)
              .withValues(alpha: 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8,
      );
    }

    canvas.restore();
  }

  void _paintSelectionHalo(Canvas canvas, Size size) {
    final haloRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(2, 2, size.width - 4, size.height - 4),
      const Radius.circular(14),
    );
    final primaryAccent =
        isDark ? AppColors.darkPrimary : AppColors.lightPrimary;
    final haloColor = isVacant
        ? primaryAccent
        : (isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary);
    canvas.drawRRect(
      haloRect,
      Paint()
        ..color = haloColor.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    // 4 architectural corner bracket ticks.
    final bracketPaint = Paint()
      ..color = primaryAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    const len = 10.0;
    const pad = 2.0;
    final w = size.width;
    final h = size.height;

    canvas.drawPath(
      Path()
        ..moveTo(pad, pad + len)
        ..lineTo(pad, pad)
        ..lineTo(pad + len, pad)
        ..moveTo(w - pad - len, pad)
        ..lineTo(w - pad, pad)
        ..lineTo(w - pad, pad + len)
        ..moveTo(pad, h - pad - len)
        ..lineTo(pad, h - pad)
        ..lineTo(pad + len, h - pad)
        ..moveTo(w - pad - len, h - pad)
        ..lineTo(w - pad, h - pad)
        ..lineTo(w - pad, h - pad - len),
      bracketPaint,
    );
  }

  @override
  bool shouldRepaint(PgArchitecturalTablePainter oldDelegate) {
    return oldDelegate.shape != shape ||
        oldDelegate.capacity != capacity ||
        oldDelegate.isVacant != isVacant ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.isSelected != isSelected ||
        oldDelegate.isHovered != isHovered ||
        oldDelegate.rotationDeg != rotationDeg ||
        oldDelegate.guestCount != guestCount ||
        oldDelegate.pulseValue != pulseValue ||
        oldDelegate.reducedMotion != reducedMotion ||
        oldDelegate.isDark != isDark;
  }
}
