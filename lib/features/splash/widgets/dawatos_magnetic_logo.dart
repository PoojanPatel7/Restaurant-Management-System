import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/plategrid_theme.dart';
import '../dawatos_splash_colors.dart';

/// Identifiers for every independently animated piece in Animation #14
/// ("Magnetic Snap-Together") from `docs/Dawatos — 30 Landing Page Intro Animations.html`.
enum DawatosLogoPieceId {
  cloche,
  fork,
  speed1,
  speed2,
  speed3,
  steam1,
  steam2,
  charD,
  charA1,
  charW,
  charA2,
  charT,
  charO,
  oSparkle,
  charS,
  tagline,
}

/// Pure-Dart specification for a piece's #14 Magnetic Snap-Together kinematics.
@immutable
class DawatosPieceKinematics {
  const DawatosPieceKinematics({
    required this.id,
    required this.delaySec,
    required this.durationSec,
    required this.startOffset,
    required this.startAngleDeg,
    required this.curve,
  });

  final DawatosLogoPieceId id;
  final double delaySec;
  final double durationSec;
  final Offset startOffset;
  final double startAngleDeg;
  final Curve curve;
}

/// Computed transform & opacity state for a single piece at timestamp [tSec].
@immutable
class DawatosPieceState {
  const DawatosPieceState({
    required this.opacity,
    required this.offset,
    required this.angleRadians,
    required this.scale,
  });

  final double opacity;
  final Offset offset;
  final double angleRadians;
  final double scale;
}

/// Exact #14 ("Magnetic Snap-Together") choreography engine matching the CSS
/// keyframes, spring overshoot curve `cubic-bezier(0.34, 1.45, 0.64, 1)`,
/// stagger timings, and living idle steam/sparkle motions from the reference HTML.
abstract final class DawatosAnimation14 {
  /// Magnetic spring overshoot curve (`s14Snap` in reference HTML).
  static const Curve snapCurve = Cubic(0.34, 1.45, 0.64, 1.0);

  /// Tagline glide curve (`0.22, 1.0, 0.36, 1.0` in reference HTML).
  static const Curve taglineCurve = Cubic(0.22, 1.0, 0.36, 1.0);

  static const double referenceLockupWidth = 520.0;
  static const double idleStartSec = 1.60;
  static const double steam2IdleStartSec = 1.85;
  static const double steamIdlePeriodSec = 2.80;
  static const double sparkleIdlePeriodSec = 2.50;

  static const List<DawatosPieceKinematics> pieces = <DawatosPieceKinematics>[
    // Emblem parts
    DawatosPieceKinematics(
      id: DawatosLogoPieceId.cloche,
      delaySec: 0.20,
      durationSec: 0.90,
      startOffset: Offset(-70, -55),
      startAngleDeg: -18,
      curve: snapCurve,
    ),
    DawatosPieceKinematics(
      id: DawatosLogoPieceId.fork,
      delaySec: 0.32,
      durationSec: 0.90,
      startOffset: Offset(-90, 75),
      startAngleDeg: 24,
      curve: snapCurve,
    ),
    DawatosPieceKinematics(
      id: DawatosLogoPieceId.speed1,
      delaySec: 0.42,
      durationSec: 0.80,
      startOffset: Offset(-110, -30),
      startAngleDeg: 0,
      curve: snapCurve,
    ),
    DawatosPieceKinematics(
      id: DawatosLogoPieceId.speed2,
      delaySec: 0.48,
      durationSec: 0.80,
      startOffset: Offset(-130, 0),
      startAngleDeg: 0,
      curve: snapCurve,
    ),
    DawatosPieceKinematics(
      id: DawatosLogoPieceId.speed3,
      delaySec: 0.54,
      durationSec: 0.80,
      startOffset: Offset(-100, 35),
      startAngleDeg: 0,
      curve: snapCurve,
    ),
    DawatosPieceKinematics(
      id: DawatosLogoPieceId.steam1,
      delaySec: 0.60,
      durationSec: 0.85,
      startOffset: Offset(40, -60),
      startAngleDeg: 0,
      curve: snapCurve,
    ),
    DawatosPieceKinematics(
      id: DawatosLogoPieceId.steam2,
      delaySec: 0.68,
      durationSec: 0.85,
      startOffset: Offset(65, -45),
      startAngleDeg: 0,
      curve: snapCurve,
    ),

    // Wordmark "Dawatos" (staggerBase: 0.35s, staggerStep: 0.07s)
    // CSS nth-child(odd): +45, -50, +12deg | nth-child(even): +55, +50, -12deg
    DawatosPieceKinematics(
      id: DawatosLogoPieceId.charD,
      delaySec: 0.35,
      durationSec: 0.85,
      startOffset: Offset(45, -50),
      startAngleDeg: 12,
      curve: snapCurve,
    ),
    DawatosPieceKinematics(
      id: DawatosLogoPieceId.charA1,
      delaySec: 0.42,
      durationSec: 0.85,
      startOffset: Offset(55, 50),
      startAngleDeg: -12,
      curve: snapCurve,
    ),
    DawatosPieceKinematics(
      id: DawatosLogoPieceId.charW,
      delaySec: 0.49,
      durationSec: 0.85,
      startOffset: Offset(45, -50),
      startAngleDeg: 12,
      curve: snapCurve,
    ),
    DawatosPieceKinematics(
      id: DawatosLogoPieceId.charA2,
      delaySec: 0.56,
      durationSec: 0.85,
      startOffset: Offset(55, 50),
      startAngleDeg: -12,
      curve: snapCurve,
    ),
    DawatosPieceKinematics(
      id: DawatosLogoPieceId.charT,
      delaySec: 0.63,
      durationSec: 0.85,
      startOffset: Offset(45, -50),
      startAngleDeg: 12,
      curve: snapCurve,
    ),
    DawatosPieceKinematics(
      id: DawatosLogoPieceId.charO,
      delaySec: 0.70,
      durationSec: 0.85,
      startOffset: Offset(55, 50),
      startAngleDeg: -12,
      curve: snapCurve,
    ),
    DawatosPieceKinematics(
      id: DawatosLogoPieceId.oSparkle,
      delaySec: 0.70,
      durationSec: 0.85,
      startOffset: Offset(55, 50),
      startAngleDeg: -12,
      curve: snapCurve,
    ),
    DawatosPieceKinematics(
      id: DawatosLogoPieceId.charS,
      delaySec: 0.77,
      durationSec: 0.85,
      startOffset: Offset(45, -50),
      startAngleDeg: 12,
      curve: snapCurve,
    ),

    // Tagline row ("Smart Restaurant. Seamless Orders.")
    DawatosPieceKinematics(
      id: DawatosLogoPieceId.tagline,
      delaySec: 0.95,
      durationSec: 0.75,
      startOffset: Offset(0, 36),
      startAngleDeg: 0,
      curve: taglineCurve,
    ),
  ];

  static final Map<DawatosLogoPieceId, DawatosPieceKinematics> _byId = {
    for (final p in pieces) p.id: p,
  };

  /// Computes the exact position, rotation, scale, and opacity of [id] at [tSec],
  /// scaled proportionally to [renderedWidth].
  static DawatosPieceState evaluate(
    DawatosLogoPieceId id, {
    required double tSec,
    required double renderedWidth,
    bool allowIdleMotion = true,
  }) {
    final spec = _byId[id]!;
    final scaleFactor = (renderedWidth / referenceLockupWidth).clamp(0.45, 1.35);

    double opacity = 0.0;
    Offset offset = spec.startOffset * scaleFactor;
    double angleDeg = spec.startAngleDeg;
    double scale = 1.0;

    if (tSec <= spec.delaySec) {
      opacity = 0.0;
    } else if (tSec < spec.delaySec + spec.durationSec) {
      final raw = ((tSec - spec.delaySec) / spec.durationSec).clamp(0.0, 1.0);
      final eased = spec.curve.transform(raw);
      // Fade in slightly faster than magnetic travel so pieces appear crisp mid-flight.
      opacity = Curves.easeOut.transform((raw / 0.68).clamp(0.0, 1.0));
      final rem = 1.0 - eased;
      offset = spec.startOffset * scaleFactor * rem;
      angleDeg = spec.startAngleDeg * rem;
    } else {
      opacity = 1.0;
      offset = Offset.zero;
      angleDeg = 0.0;
    }

    // Apply living idle loops once settled.
    if (allowIdleMotion) {
      if (id == DawatosLogoPieceId.steam1 && tSec >= idleStartSec) {
        final phase = ((tSec - idleStartSec) / steamIdlePeriodSec) % 1.0;
        final wave = 0.5 - 0.5 * math.cos(phase * 2.0 * math.pi);
        offset += Offset(0.0, -3.5 * scaleFactor * wave);
        scale = 1.0 + 0.04 * wave;
        opacity *= (1.0 - 0.18 * wave);
      } else if (id == DawatosLogoPieceId.steam2 &&
          tSec >= steam2IdleStartSec) {
        final phase = ((tSec - steam2IdleStartSec) / steamIdlePeriodSec) % 1.0;
        final wave = 0.5 - 0.5 * math.cos(phase * 2.0 * math.pi);
        offset += Offset(0.0, -3.5 * scaleFactor * wave);
        scale = 1.0 + 0.04 * wave;
        opacity *= (1.0 - 0.18 * wave);
      } else if (id == DawatosLogoPieceId.oSparkle && tSec >= idleStartSec) {
        final phase = ((tSec - idleStartSec) / sparkleIdlePeriodSec) % 1.0;
        final wave = 0.5 - 0.5 * math.cos(phase * 2.0 * math.pi);
        scale = 1.0 + 0.14 * wave;
        angleDeg += 12.0 * wave;
        opacity *= (1.0 - 0.12 * wave);
      }
    }

    return DawatosPieceState(
      opacity: opacity.clamp(0.0, 1.0),
      offset: offset,
      angleRadians: angleDeg * math.pi / 180.0,
      scale: scale,
    );
  }
}

/// Tightly cropped transparent sprite belonging to one DAWATOS logo piece.
class DawatosLogoSprite {
  const DawatosLogoSprite({
    required this.id,
    required this.image,
    required this.normalizedBounds,
  });

  final DawatosLogoPieceId id;
  final ui.Image image;

  /// Position inside the normalized `0..1 x 0..1` logo content box.
  final Rect normalizedBounds;
}

/// Cached transparent piece sprites decoded once from the unmodified official
/// `assets/images/dawatos_desktop_logo.png` asset.
class DawatosLogoSpriteSheet {
  const DawatosLogoSpriteSheet({
    required this.contentAspectRatio,
    required this.sprites,
  });

  final double contentAspectRatio;
  final Map<DawatosLogoPieceId, DawatosLogoSprite> sprites;

  static const String assetPath = 'assets/images/dawatos_desktop_logo.png';
  static const int _cropX = 140;
  static const int _cropY = 245;
  static const int _cropW = 1380;
  static const int _cropH = 395;

  static DawatosLogoSpriteSheet? _cached;
  static Future<DawatosLogoSpriteSheet?>? _inFlight;

  static DawatosLogoSpriteSheet? get cached => _cached;

  /// Loads and segments the official desktop logo asset once into memory.
  static Future<DawatosLogoSpriteSheet?> load() {
    if (_cached != null) return Future<DawatosLogoSpriteSheet?>.value(_cached);
    if (_inFlight != null) return _inFlight!;
    final future = _decodeAndSegment();
    _inFlight = future;
    return future.then((sheet) {
      if (sheet != null) {
        _cached = sheet;
      } else {
        _inFlight = null;
      }
      return sheet;
    });
  }

  static Future<DawatosLogoSpriteSheet?> _decodeAndSegment() async {
    try {
      final data = await rootBundle.load(assetPath);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      final fullImg = frame.image;
      final byteData = await fullImg.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      final fullW = fullImg.width;
      final fullH = fullImg.height;
      fullImg.dispose();
      codec.dispose();

      if (byteData == null ||
          fullW < _cropX + _cropW ||
          fullH < _cropY + _cropH) {
        return null;
      }

      final rgba = byteData.buffer.asUint8List();
      final totalPixels = _cropW * _cropH;
      final cropRgba = Uint8List(totalPixels * 4);
      final labels = Int32List(totalPixels);

      // Step 1: Copy cropped region & extract smooth anti-aliased ink alpha
      // by keying out the #FEFEFE logo backdrop.
      for (var y = 0; y < _cropH; y++) {
        final srcRow = (_cropY + y) * fullW;
        final dstRow = y * _cropW;
        for (var x = 0; x < _cropW; x++) {
          final sIdx = (srcRow + _cropX + x) * 4;
          final dIdx = (dstRow + x) * 4;
          final r = rgba[sIdx];
          final g = rgba[sIdx + 1];
          final b = rgba[sIdx + 2];

          final dist = math.max(
            253 - r,
            math.max(253 - g, 253 - b),
          );
          if (dist <= 3) {
            cropRgba[dIdx] = 0;
            cropRgba[dIdx + 1] = 0;
            cropRgba[dIdx + 2] = 0;
            cropRgba[dIdx + 3] = 0;
          } else {
            final alphaRatio = (dist / 26.0).clamp(0.0, 1.0);
            final alpha = (alphaRatio * 255.0).round();
            if (alphaRatio < 0.999) {
              // Un-premultiply fringe against #FEFEFE to avoid white halos.
              final bg = 254.0 * (1.0 - alphaRatio);
              cropRgba[dIdx] = ((r - bg) / alphaRatio).clamp(0, 255).round();
              cropRgba[dIdx + 1] = ((g - bg) / alphaRatio)
                  .clamp(0, 255)
                  .round();
              cropRgba[dIdx + 2] = ((b - bg) / alphaRatio)
                  .clamp(0, 255)
                  .round();
            } else {
              cropRgba[dIdx] = r;
              cropRgba[dIdx + 1] = g;
              cropRgba[dIdx + 2] = b;
            }
            cropRgba[dIdx + 3] = alpha;
          }
        }
      }

      // Step 2: Fast 4-connected component labeling on core ink pixels.
      final queue = Queue<int>();
      final compMeta = <_RawComponent>[];
      var currentLabel = 0;

      for (var sy = 0; sy < _cropH; sy++) {
        for (var sx = 0; sx < _cropW; sx++) {
          final idx = sy * _cropW + sx;
          if (labels[idx] != 0 || cropRgba[idx * 4 + 3] < 130) continue;

          currentLabel++;
          labels[idx] = currentLabel;
          queue.addLast(idx);

          var minX = sx;
          var maxX = sx;
          var minY = sy;
          var maxY = sy;
          var count = 0;

          while (queue.isNotEmpty) {
            final cur = queue.removeFirst();
            final cx = cur % _cropW;
            final cy = cur ~/ _cropW;
            count++;
            if (cx < minX) minX = cx;
            if (cx > maxX) maxX = cx;
            if (cy < minY) minY = cy;
            if (cy > maxY) maxY = cy;

            if (cx > 0) {
              final n = cur - 1;
              if (labels[n] == 0 && cropRgba[n * 4 + 3] >= 130) {
                labels[n] = currentLabel;
                queue.addLast(n);
              }
            }
            if (cx + 1 < _cropW) {
              final n = cur + 1;
              if (labels[n] == 0 && cropRgba[n * 4 + 3] >= 130) {
                labels[n] = currentLabel;
                queue.addLast(n);
              }
            }
            if (cy > 0) {
              final n = cur - _cropW;
              if (labels[n] == 0 && cropRgba[n * 4 + 3] >= 130) {
                labels[n] = currentLabel;
                queue.addLast(n);
              }
            }
            if (cy + 1 < _cropH) {
              final n = cur + _cropW;
              if (labels[n] == 0 && cropRgba[n * 4 + 3] >= 130) {
                labels[n] = currentLabel;
                queue.addLast(n);
              }
            }
          }

          compMeta.add(
            _RawComponent(
              label: currentLabel,
              minX: minX,
              minY: minY,
              maxX: maxX,
              maxY: maxY,
              count: count,
            ),
          );
        }
      }

      // Step 3: Map connected components onto the exact 16 DAWATOS pieces.
      final labelToPiece = <int, DawatosLogoPieceId>{};
      final wordmarkMain = <_RawComponent>[];
      final wordmarkSparkles = <_RawComponent>[];

      for (final c in compMeta) {
        if (c.count < 12) continue;
        final absX0 = _cropX + c.minX;
        final absY0 = _cropY + c.minY;
        final absX1 = _cropX + c.maxX;
        final absY1 = _cropY + c.maxY;

        if (absY0 >= 580) {
          labelToPiece[c.label] = DawatosLogoPieceId.tagline;
        } else if (absX1 < 505) {
          // Emblem components
          if (absY1 < 336 && absX0 >= 370) {
            labelToPiece[c.label] = absX0 < 395
                ? DawatosLogoPieceId.steam1
                : DawatosLogoPieceId.steam2;
          } else if (absX1 < 295 && absY0 >= 400 && absY1 <= 525) {
            if (absY1 <= 442) {
              labelToPiece[c.label] = DawatosLogoPieceId.speed1;
            } else if (absY1 <= 480) {
              labelToPiece[c.label] = DawatosLogoPieceId.speed2;
            } else {
              labelToPiece[c.label] = DawatosLogoPieceId.speed3;
            }
          } else if (c.count >= 14000) {
            labelToPiece[c.label] = DawatosLogoPieceId.cloche;
          } else {
            labelToPiece[c.label] = DawatosLogoPieceId.fork;
          }
        } else {
          if (c.count >= 3000) {
            wordmarkMain.add(c);
          } else {
            wordmarkSparkles.add(c);
          }
        }
      }

      wordmarkMain.sort((a, b) => a.minX.compareTo(b.minX));
      const wordmarkOrder = <DawatosLogoPieceId>[
        DawatosLogoPieceId.charD,
        DawatosLogoPieceId.charA1,
        DawatosLogoPieceId.charW,
        DawatosLogoPieceId.charA2,
        DawatosLogoPieceId.charT,
        DawatosLogoPieceId.charO,
        DawatosLogoPieceId.charS,
      ];
      for (var i = 0; i < wordmarkMain.length && i < wordmarkOrder.length; i++) {
        labelToPiece[wordmarkMain[i].label] = wordmarkOrder[i];
      }
      for (final s in wordmarkSparkles) {
        labelToPiece[s.label] = DawatosLogoPieceId.oSparkle;
      }

      // Step 4: Expand labels into anti-aliased fringe pixels (`alpha > 0`).
      final pixelPiece = List<DawatosLogoPieceId?>.filled(totalPixels, null);
      for (var i = 0; i < totalPixels; i++) {
        pixelPiece[i] = labelToPiece[labels[i]];
      }
      for (var pass = 0; pass < 3; pass++) {
        final next = List<DawatosLogoPieceId?>.from(pixelPiece);
        for (var y = 0; y < _cropH; y++) {
          final row = y * _cropW;
          for (var x = 0; x < _cropW; x++) {
            final idx = row + x;
            if (pixelPiece[idx] != null || cropRgba[idx * 4 + 3] == 0) {
              continue;
            }
            DawatosLogoPieceId? found;
            if (x > 0) found ??= pixelPiece[idx - 1];
            if (x + 1 < _cropW) found ??= pixelPiece[idx + 1];
            if (y > 0) found ??= pixelPiece[idx - _cropW];
            if (y + 1 < _cropH) found ??= pixelPiece[idx + _cropW];
            if (found != null) next[idx] = found;
          }
        }
        for (var i = 0; i < totalPixels; i++) {
          pixelPiece[i] = next[i];
        }
      }

      // Step 5: Compute overall tight content bounds and tight per-piece sprites.
      var globalMinX = _cropW;
      var globalMinY = _cropH;
      var globalMaxX = 0;
      var globalMaxY = 0;

      final pieceBounds = <DawatosLogoPieceId, List<int>>{};
      for (var y = 0; y < _cropH; y++) {
        final row = y * _cropW;
        for (var x = 0; x < _cropW; x++) {
          final pid = pixelPiece[row + x];
          if (pid == null) continue;
          if (x < globalMinX) globalMinX = x;
          if (y < globalMinY) globalMinY = y;
          if (x > globalMaxX) globalMaxX = x;
          if (y > globalMaxY) globalMaxY = y;
          final b = pieceBounds.putIfAbsent(
            pid,
            () => <int>[_cropW, _cropH, 0, 0],
          );
          if (x < b[0]) b[0] = x;
          if (y < b[1]) b[1] = y;
          if (x > b[2]) b[2] = x;
          if (y > b[3]) b[3] = y;
        }
      }

      final contentW = (globalMaxX - globalMinX + 1).toDouble();
      final contentH = (globalMaxY - globalMinY + 1).toDouble();
      if (contentW <= 0 || contentH <= 0) return null;

      final sprites = <DawatosLogoPieceId, DawatosLogoSprite>{};
      for (final entry in pieceBounds.entries) {
        final pid = entry.key;
        final b = entry.value;
        final pw = b[2] - b[0] + 1;
        final ph = b[3] - b[1] + 1;
        final buf = Uint8List(pw * ph * 4);
        for (var py = 0; py < ph; py++) {
          final srcY = b[1] + py;
          for (var px = 0; px < pw; px++) {
            final srcX = b[0] + px;
            final sIdx = srcY * _cropW + srcX;
            if (pixelPiece[sIdx] != pid) continue;
            final srcOff = sIdx * 4;
            final dstOff = (py * pw + px) * 4;
            buf[dstOff] = cropRgba[srcOff];
            buf[dstOff + 1] = cropRgba[srcOff + 1];
            buf[dstOff + 2] = cropRgba[srcOff + 2];
            buf[dstOff + 3] = cropRgba[srcOff + 3];
          }
        }
        final img = await _decodeRgba(buf, pw, ph);
        sprites[pid] = DawatosLogoSprite(
          id: pid,
          image: img,
          normalizedBounds: Rect.fromLTWH(
            (b[0] - globalMinX) / contentW,
            (b[1] - globalMinY) / contentH,
            pw / contentW,
            ph / contentH,
          ),
        );
      }

      return DawatosLogoSpriteSheet(
        contentAspectRatio: contentW / contentH,
        sprites: sprites,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<ui.Image> _decodeRgba(Uint8List rgba, int w, int h) {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      w,
      h,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    return completer.future;
  }
}

class _RawComponent {
  const _RawComponent({
    required this.label,
    required this.minX,
    required this.minY,
    required this.maxX,
    required this.maxY,
    required this.count,
  });

  final int label;
  final int minX;
  final int minY;
  final int maxX;
  final int maxY;
  final int count;
}

/// Renders the official DAWATOS desktop logo using Animation #14
/// (**Magnetic Snap-Together**) from `docs/Dawatos — 30 Landing Page Intro Animations.html`.
///
/// Each element of the unmodified `assets/images/dawatos_desktop_logo.png` asset
/// flies in from its staggered directional offset and rotation, snaps into
/// magnetic lock with spring overshoot (`Cubic(0.34, 1.45, 0.64, 1)`), and
/// sustains gentle living idle motion on the steam wisps and `'o'` sparkle.
class DawatosMagneticLogo extends StatefulWidget {
  const DawatosMagneticLogo({
    super.key,
    required this.palette,
    required this.width,
    required this.elapsedSeconds,
    this.staticFallback = false,
  });

  final DawatosSplashColors palette;
  final double width;

  /// Current launch elapsed timestamp in seconds (`0.0` to `5.0+`).
  final double elapsedSeconds;

  /// Renders the settled official logo asset directly (used for reduced motion
  /// and deterministic static test snapshots).
  final bool staticFallback;

  @override
  State<DawatosMagneticLogo> createState() => _DawatosMagneticLogoState();
}

class _DawatosMagneticLogoState extends State<DawatosMagneticLogo> {
  DawatosLogoSpriteSheet? _sheet;

  @override
  void initState() {
    super.initState();
    _sheet = DawatosLogoSpriteSheet.cached;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.staticFallback && _sheet == null) {
      unawaited(_ensureSpritesLoaded());
    }
  }

  Future<void> _ensureSpritesLoaded() async {
    final loaded = await DawatosLogoSpriteSheet.load();
    if (!mounted || loaded == null) return;
    if (!identical(_sheet, loaded)) {
      setState(() => _sheet = loaded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final reduced = PgMotion.reduced(context);
    final padH = (widget.width * 0.068).clamp(18.0, 30.0);
    final padV = (widget.width * 0.056).clamp(14.0, 26.0);
    final contentWidth = (widget.width - padH * 2).clamp(180.0, 480.0);
    final contentAspectRatio = _sheet?.contentAspectRatio ?? (1350.0 / 364.0);
    final contentHeight = contentWidth / contentAspectRatio;

    // Gentle plinth settle & subtle magnetic completion sheen at 1.65s..2.50s.
    final plinthIn = widget.staticFallback || reduced
        ? 1.0
        : Curves.easeOutCubic.transform(
            (widget.elapsedSeconds / 0.35).clamp(0.0, 1.0),
          );
    final sheenRatio = widget.staticFallback || reduced
        ? -1.0
        : ((widget.elapsedSeconds - 1.65) / 0.90);
    final showSheen = sheenRatio > 0.0 && sheenRatio < 1.0;

    return Semantics(
      label: 'DAWATOS — Smart Restaurant. Seamless Orders.',
      image: true,
      child: Opacity(
        opacity: plinthIn,
        child: Container(
          width: widget.width,
          padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV),
          decoration: BoxDecoration(
            color: palette.logoPlinth,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: palette.isDark ? palette.borderStrong : palette.border,
            ),
            boxShadow: [
              BoxShadow(
                color: palette.shadowColor,
                blurRadius: palette.isDark ? 28 : 22,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          // Let pieces swoop in seamlessly over the light canvas, while
          // keeping sharp contrast inside the white plinth in dark mode.
          clipBehavior: palette.isDark ? Clip.antiAlias : Clip.none,
          child: SizedBox(
            width: contentWidth,
            height: contentHeight,
            child: Stack(
              clipBehavior: palette.isDark ? Clip.antiAlias : Clip.none,
              children: [
                if (widget.staticFallback ||
                    reduced ||
                    (_sheet == null && widget.elapsedSeconds >= 1.8))
                  Positioned.fill(
                    child: ClipRect(
                      child: Builder(
                        builder: (context) {
                          final imgScale = contentWidth / 1350.0;
                          return Stack(
                            clipBehavior: Clip.hardEdge,
                            children: [
                              Positioned(
                                left: -154.0 * imgScale,
                                top: -258.0 * imgScale,
                                width: 1672.0 * imgScale,
                                height: 941.0 * imgScale,
                                child: Image.asset(
                                  DawatosLogoSpriteSheet.assetPath,
                                  fit: BoxFit.fill,
                                  filterQuality: FilterQuality.high,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  )
                else if (_sheet != null)
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _MagneticSnapLogoPainter(
                        sheet: _sheet!,
                        elapsedSeconds: widget.elapsedSeconds,
                        allowIdleMotion: !reduced,
                      ),
                    ),
                  ),
                if (showSheen)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment(
                                -1.4 + sheenRatio * 2.8 - 0.45,
                                -0.5,
                              ),
                              end: Alignment(
                                -1.4 + sheenRatio * 2.8 + 0.45,
                                0.5,
                              ),
                              colors: [
                                Colors.white.withValues(alpha: 0.0),
                                palette.primarySoft.withValues(alpha: 0.34),
                                Colors.white.withValues(alpha: 0.0),
                              ],
                              stops: const [0.0, 0.5, 1.0],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MagneticSnapLogoPainter extends CustomPainter {
  const _MagneticSnapLogoPainter({
    required this.sheet,
    required this.elapsedSeconds,
    required this.allowIdleMotion,
  });

  final DawatosLogoSpriteSheet sheet;
  final double elapsedSeconds;
  final bool allowIdleMotion;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    for (final spec in DawatosAnimation14.pieces) {
      final sprite = sheet.sprites[spec.id];
      if (sprite == null) continue;

      final state = DawatosAnimation14.evaluate(
        spec.id,
        tSec: elapsedSeconds,
        renderedWidth: size.width,
        allowIdleMotion: allowIdleMotion,
      );
      if (state.opacity <= 0.005) continue;

      final dstRect = Rect.fromLTWH(
        sprite.normalizedBounds.left * size.width,
        sprite.normalizedBounds.top * size.height,
        sprite.normalizedBounds.width * size.width,
        sprite.normalizedBounds.height * size.height,
      );
      final srcRect = Rect.fromLTWH(
        0,
        0,
        sprite.image.width.toDouble(),
        sprite.image.height.toDouble(),
      );
      final center = dstRect.center;

      canvas.save();
      canvas.translate(center.dx + state.offset.dx, center.dy + state.offset.dy);
      if (state.angleRadians != 0.0) {
        canvas.rotate(state.angleRadians);
      }
      if (state.scale != 1.0) {
        canvas.scale(state.scale, state.scale);
      }
      canvas.translate(-center.dx, -center.dy);

      final paint = Paint()
        ..filterQuality = FilterQuality.high
        ..color = Color.fromRGBO(255, 255, 255, state.opacity);
      canvas.drawImageRect(sprite.image, srcRect, dstRect, paint);

      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _MagneticSnapLogoPainter oldDelegate) {
    return oldDelegate.sheet != sheet ||
        oldDelegate.elapsedSeconds != elapsedSeconds ||
        oldDelegate.allowIdleMotion != allowIdleMotion;
  }
}
