/// Pure, zero-dependency, 100% offline JavaScript QR Code generator
/// (ISO/IEC 18004, Byte mode, Error Correction Level M, Versions 1–14).
///
/// Bundled as a Dart string constant and served at `GET /order/assets/qr.js`
/// (or optionally inlined inside the Customer QR HTML page). Supports UTF-8
/// payloads up to ~362 bytes at ECL M, cleanly encoding PlateGrid session
/// payloads such as:
/// `{"type":"PLATEGRID_CART","sessionId":"...","tableId":"...","token":"..."}`
const String pureJsQrScript = r'''/* PlateGrid Local — Offline Pure-JS QR Code Generator (ISO/IEC 18004, ECL M, V1-V14) */
(function (root) {
  'use strict';

  // --- GF(256) Log / Antilog Tables (primitive poly x^8 + x^4 + x^3 + x^2 + 1 = 0x11D) ---
  var EXP = new Array(512);
  var LOG = new Array(256);
  (function initGaloisField() {
    var x = 1;
    for (var i = 0; i < 255; i++) {
      EXP[i] = x;
      EXP[i + 255] = x;
      LOG[x] = i;
      x <<= 1;
      if (x & 0x100) x ^= 0x11D;
    }
    LOG[0] = 0;
  })();

  function gfMul(a, b) {
    if (a === 0 || b === 0) return 0;
    return EXP[LOG[a] + LOG[b]];
  }

  function polyMul(p, q) {
    var out = new Array(p.length + q.length - 1);
    for (var i = 0; i < out.length; i++) out[i] = 0;
    for (var a = 0; a < p.length; a++) {
      for (var b = 0; b < q.length; b++) {
        out[a + b] ^= gfMul(p[a], q[b]);
      }
    }
    return out;
  }

  function rsGeneratorPoly(degree) {
    var g = [1];
    for (var i = 0; i < degree; i++) {
      g = polyMul(g, [1, EXP[i]]);
    }
    return g;
  }

  function rsComputeEcc(data, eccLen) {
    var gen = rsGeneratorPoly(eccLen);
    var msg = data.slice();
    for (var i = 0; i < eccLen; i++) msg.push(0);
    for (var idx = 0; idx < data.length; idx++) {
      var coef = msg[idx];
      if (coef !== 0) {
        for (var j = 1; j < gen.length; j++) {
          msg[idx + j] ^= gfMul(gen[j], coef);
        }
      }
    }
    return msg.slice(data.length);
  }

  // --- ISO/IEC 18004 Alignment Pattern Centers (Versions 1..14) ---
  var ALIGNMENT_COORDS = [
    [],
    [6, 18],
    [6, 22],
    [6, 26],
    [6, 30],
    [6, 34],
    [6, 22, 38],
    [6, 24, 42],
    [6, 26, 46],
    [6, 28, 50],
    [6, 30, 54],
    [6, 32, 58],
    [6, 34, 62],
    [6, 26, 46, 66]
  ];

  // --- ISO/IEC 18004 Table 9: ECL M Reed-Solomon Block Specs (Versions 1..14) ---
  // Each entry is array of [blockCount, totalCodewordsPerBlock, dataCodewordsPerBlock]
  var RS_BLOCKS_M = [
    [[1, 26, 16]],
    [[1, 44, 28]],
    [[1, 70, 44]],
    [[2, 50, 32]],
    [[2, 67, 43]],
    [[4, 43, 27]],
    [[4, 49, 31]],
    [[2, 60, 38], [2, 61, 39]],
    [[3, 58, 36], [2, 59, 37]],
    [[4, 69, 43], [1, 70, 44]],
    [[1, 80, 50], [4, 81, 51]],
    [[6, 58, 36], [2, 59, 37]],
    [[8, 59, 37], [1, 60, 38]],
    [[4, 64, 40], [5, 65, 41]]
  ];

  function getBlockList(version) {
    var specs = RS_BLOCKS_M[version - 1];
    var blocks = [];
    for (var i = 0; i < specs.length; i++) {
      var count = specs[i][0];
      var total = specs[i][1];
      var dataCount = specs[i][2];
      for (var j = 0; j < count; j++) {
        blocks.push({ totalCount: total, dataCount: dataCount });
      }
    }
    return blocks;
  }

  function getDataCodewordCapacity(version) {
    var blocks = getBlockList(version);
    var sum = 0;
    for (var i = 0; i < blocks.length; i++) sum += blocks[i].dataCount;
    return sum;
  }

  // --- UTF-8 Byte Encoder (zero dependency on TextEncoder for older WebViews) ---
  function utf8Bytes(str) {
    var bytes = [];
    var s = String(str);
    for (var i = 0; i < s.length; i++) {
      var code = s.charCodeAt(i);
      if (code < 0x80) {
        bytes.push(code);
      } else if (code < 0x800) {
        bytes.push(0xC0 | (code >> 6), 0x80 | (code & 0x3F));
      } else if (code >= 0xD800 && code <= 0xDBFF && i + 1 < s.length) {
        var next = s.charCodeAt(++i);
        var cp = 0x10000 + (((code & 0x3FF) << 10) | (next & 0x3FF));
        bytes.push(
          0xF0 | (cp >> 18),
          0x80 | ((cp >> 12) & 0x3F),
          0x80 | ((cp >> 6) & 0x3F),
          0x80 | (cp & 0x3F)
        );
      } else {
        bytes.push(
          0xE0 | (code >> 12),
          0x80 | ((code >> 6) & 0x3F),
          0x80 | (code & 0x3F)
        );
      }
    }
    return bytes;
  }

  function selectVersion(byteLen) {
    for (var v = 1; v <= 14; v++) {
      var countBits = v <= 9 ? 8 : 16;
      var totalDataBytes = getDataCodewordCapacity(v);
      var requiredBits = 4 + countBits + byteLen * 8;
      if (requiredBits <= totalDataBytes * 8) return v;
    }
    throw new Error('QR payload too large for offline V1-V14 ECL-M encoder (' + byteLen + ' bytes).');
  }

  // --- Bit Buffer ---
  function BitBuffer() {
    this.bits = [];
  }
  BitBuffer.prototype.put = function (num, length) {
    for (var i = length - 1; i >= 0; i--) {
      this.bits.push((num >>> i) & 1);
    }
  };
  BitBuffer.prototype.toBytes = function (targetDataBytes) {
    var totalBits = targetDataBytes * 8;
    // Terminator (up to 4 zero bits)
    for (var t = 0; t < 4 && this.bits.length < totalBits; t++) {
      this.bits.push(0);
    }
    // Byte alignment padding
    while (this.bits.length % 8 !== 0) {
      this.bits.push(0);
    }
    var out = [];
    for (var i = 0; i < this.bits.length; i += 8) {
      var b = 0;
      for (var k = 0; k < 8; k++) {
        b = (b << 1) | this.bits[i + k];
      }
      out.push(b);
    }
    // Alternating pad bytes 0xEC, 0x11
    var pad = [0xEC, 0x11];
    var pIdx = 0;
    while (out.length < targetDataBytes) {
      out.push(pad[pIdx & 1]);
      pIdx++;
    }
    return out;
  };

  function buildInterleavedCodewords(bytes, version) {
    var blocks = getBlockList(version);
    var totalDataBytes = getDataCodewordCapacity(version);
    var buf = new BitBuffer();
    // Byte mode indicator = 0100
    buf.put(4, 4);
    // Character count indicator
    buf.put(bytes.length, version <= 9 ? 8 : 16);
    for (var i = 0; i < bytes.length; i++) {
      buf.put(bytes[i], 8);
    }
    var rawData = buf.toBytes(totalDataBytes);

    var dataBlocks = [];
    var eccBlocks = [];
    var offset = 0;
    var maxDataLen = 0;
    var maxEccLen = 0;

    for (var b = 0; b < blocks.length; b++) {
      var dc = blocks[b].dataCount;
      var ec = blocks[b].totalCount - dc;
      var dSlice = rawData.slice(offset, offset + dc);
      offset += dc;
      dataBlocks.push(dSlice);
      eccBlocks.push(rsComputeEcc(dSlice, ec));
      if (dc > maxDataLen) maxDataLen = dc;
      if (ec > maxEccLen) maxEccLen = ec;
    }

    var interleaved = [];
    for (var d = 0; d < maxDataLen; d++) {
      for (var bd = 0; bd < dataBlocks.length; bd++) {
        if (d < dataBlocks[bd].length) interleaved.push(dataBlocks[bd][d]);
      }
    }
    for (var e = 0; e < maxEccLen; e++) {
      for (var be = 0; be < eccBlocks.length; be++) {
        if (e < eccBlocks[be].length) interleaved.push(eccBlocks[be][e]);
      }
    }
    return interleaved;
  }

  // --- BCH Format Info (ECL M = 00) & Version Info ---
  function getBchDigit(data) {
    var digit = 0;
    while (data !== 0) {
      digit++;
      data >>>= 1;
    }
    return digit;
  }

  var G15 = (1 << 10) | (1 << 8) | (1 << 5) | (1 << 4) | (1 << 2) | (1 << 1) | 1;
  var G15_MASK = (1 << 14) | (1 << 12) | (1 << 10) | (1 << 4) | (1 << 1);
  var G18 = (1 << 12) | (1 << 11) | (1 << 10) | (1 << 9) | (1 << 8) | (1 << 5) | (1 << 2) | 1;

  function bchTypeInfo(maskPattern) {
    // Error Correction Level M indicator = 0 (binary 00)
    var data = (0 << 3) | maskPattern;
    var d = data << 10;
    while (getBchDigit(d) - getBchDigit(G15) >= 0) {
      d ^= G15 << (getBchDigit(d) - getBchDigit(G15));
    }
    return ((data << 10) | d) ^ G15_MASK;
  }

  function bchVersionInfo(version) {
    var d = version << 12;
    while (getBchDigit(d) - getBchDigit(G18) >= 0) {
      d ^= G18 << (getBchDigit(d) - getBchDigit(G18));
    }
    return (version << 12) | d;
  }

  // --- Matrix Construction & Pattern Placement ---
  function createMatrix(size) {
    var m = new Array(size);
    for (var r = 0; r < size; r++) {
      m[r] = new Array(size);
      for (var c = 0; c < size; c++) m[r][c] = null;
    }
    return m;
  }

  function placeFinderPattern(modules, row, col) {
    var size = modules.length;
    for (var r = -1; r <= 7; r++) {
      if (row + r < 0 || row + r >= size) continue;
      for (var c = -1; c <= 7; c++) {
        if (col + c < 0 || col + c >= size) continue;
        var inOuter = (r >= 0 && r <= 6 && (c === 0 || c === 6)) ||
                      (c >= 0 && c <= 6 && (r === 0 || r === 6));
        var inCenter = r >= 2 && r <= 4 && c >= 2 && c <= 4;
        modules[row + r][col + c] = inOuter || inCenter;
      }
    }
  }

  function placeAlignmentPatterns(modules, version) {
    var coords = ALIGNMENT_COORDS[version - 1];
    for (var i = 0; i < coords.length; i++) {
      for (var j = 0; j < coords.length; j++) {
        var row = coords[i];
        var col = coords[j];
        if (modules[row][col] !== null) continue;
        for (var r = -2; r <= 2; r++) {
          for (var c = -2; c <= 2; c++) {
            modules[row + r][col + c] =
              (r === -2 || r === 2 || c === -2 || c === 2 || (r === 0 && c === 0));
          }
        }
      }
    }
  }

  function placeTimingPatterns(modules) {
    var size = modules.length;
    for (var i = 8; i < size - 8; i++) {
      if (modules[i][6] === null) modules[i][6] = (i % 2 === 0);
      if (modules[6][i] === null) modules[6][i] = (i % 2 === 0);
    }
  }

  function placeVersionInfo(modules, version, reserveOnly) {
    if (version < 7) return;
    var size = modules.length;
    var bits = bchVersionInfo(version);
    for (var i = 0; i < 18; i++) {
      var mod = !reserveOnly && ((bits >> i) & 1) === 1;
      var a = Math.floor(i / 3);
      var b = (i % 3) + size - 11;
      modules[a][b] = mod;
      modules[b][a] = mod;
    }
  }

  function placeFormatInfo(modules, maskPattern, reserveOnly) {
    var size = modules.length;
    var bits = bchTypeInfo(maskPattern);
    // Vertical + horizontal copy #1
    for (var i = 0; i < 15; i++) {
      var mod = !reserveOnly && ((bits >> i) & 1) === 1;
      if (i < 6) {
        modules[i][8] = mod;
      } else if (i < 8) {
        modules[i + 1][8] = mod;
      } else {
        modules[size - 15 + i][8] = mod;
      }
      if (i < 8) {
        modules[8][size - i - 1] = mod;
      } else if (i < 9) {
        modules[8][15 - i - 1 + 1] = mod;
      } else {
        modules[8][15 - i - 1] = mod;
      }
    }
    // Fixed dark module
    modules[size - 8][8] = true;
  }

  function maskBit(maskPattern, r, c) {
    switch (maskPattern) {
      case 0: return (r + c) % 2 === 0;
      case 1: return r % 2 === 0;
      case 2: return c % 3 === 0;
      case 3: return (r + c) % 3 === 0;
      case 4: return (Math.floor(r / 2) + Math.floor(c / 3)) % 2 === 0;
      case 5: return ((r * c) % 2) + ((r * c) % 3) === 0;
      case 6: return (((r * c) % 2) + ((r * c) % 3)) % 2 === 0;
      case 7: return (((r + c) % 2) + ((r * c) % 3)) % 2 === 0;
      default: return false;
    }
  }

  function mapData(modules, codewords, maskPattern) {
    var size = modules.length;
    var inc = -1;
    var row = size - 1;
    var bitIndex = 7;
    var byteIndex = 0;

    for (var col = size - 1; col > 0; col -= 2) {
      if (col === 6) col--;
      while (true) {
        for (var c = 0; c < 2; c++) {
          var cc = col - c;
          if (modules[row][cc] === null) {
            var dark = false;
            if (byteIndex < codewords.length) {
              dark = ((codewords[byteIndex] >>> bitIndex) & 1) === 1;
            }
            if (maskBit(maskPattern, row, cc)) {
              dark = !dark;
            }
            modules[row][cc] = dark;
            bitIndex--;
            if (bitIndex === -1) {
              byteIndex++;
              bitIndex = 7;
            }
          }
        }
        row += inc;
        if (row < 0 || row >= size) {
          row -= inc;
          inc = -inc;
          break;
        }
      }
    }
  }

  // --- ISO/IEC 18004 Penalty Scoring (N1..N4) ---
  function computePenalty(modules) {
    var n = modules.length;
    var penalty = 0;
    var r, c, run, last;

    // N1: 5+ consecutive same-color modules in rows & columns
    for (r = 0; r < n; r++) {
      run = 1;
      last = modules[r][0];
      for (c = 1; c < n; c++) {
        if (modules[r][c] === last) {
          run++;
        } else {
          if (run >= 5) penalty += 3 + (run - 5);
          last = modules[r][c];
          run = 1;
        }
      }
      if (run >= 5) penalty += 3 + (run - 5);
    }
    for (c = 0; c < n; c++) {
      run = 1;
      last = modules[0][c];
      for (r = 1; r < n; r++) {
        if (modules[r][c] === last) {
          run++;
        } else {
          if (run >= 5) penalty += 3 + (run - 5);
          last = modules[r][c];
          run = 1;
        }
      }
      if (run >= 5) penalty += 3 + (run - 5);
    }

    // N2: 2x2 same-color blocks
    for (r = 0; r < n - 1; r++) {
      for (c = 0; c < n - 1; c++) {
        var v = modules[r][c];
        if (v === modules[r][c + 1] && v === modules[r + 1][c] && v === modules[r + 1][c + 1]) {
          penalty += 3;
        }
      }
    }

    // N3: 1:1:3:1:1 finder-like pattern with 4 light modules on either side
    function checkN3Line(getVal) {
      var hits = 0;
      for (var i = 0; i <= n - 11; i++) {
        var p1 = getVal(i) && !getVal(i + 1) && getVal(i + 2) && getVal(i + 3) && getVal(i + 4) &&
                 !getVal(i + 5) && getVal(i + 6) && !getVal(i + 7) && !getVal(i + 8) && !getVal(i + 9) && !getVal(i + 10);
        var p2 = !getVal(i) && !getVal(i + 1) && !getVal(i + 2) && !getVal(i + 3) && getVal(i + 4) &&
                 !getVal(i + 5) && getVal(i + 6) && getVal(i + 7) && getVal(i + 8) && !getVal(i + 9) && getVal(i + 10);
        if (p1 || p2) hits++;
      }
      return hits * 40;
    }
    for (r = 0; r < n; r++) {
      penalty += checkN3Line(function (idx) { return modules[r][idx]; });
    }
    for (c = 0; c < n; c++) {
      penalty += checkN3Line(function (idx) { return modules[idx][c]; });
    }

    // N4: Proportion of dark modules relative to 50%
    var darkCount = 0;
    for (r = 0; r < n; r++) {
      for (c = 0; c < n; c++) {
        if (modules[r][c]) darkCount++;
      }
    }
    var ratio = Math.abs((100 * darkCount) / (n * n) - 50) / 5;
    penalty += Math.floor(ratio) * 10;

    return penalty;
  }

  function buildMatrixForMask(version, codewords, maskPattern, reserveOnly) {
    var size = version * 4 + 17;
    var modules = createMatrix(size);
    placeFinderPattern(modules, 0, 0);
    placeFinderPattern(modules, size - 7, 0);
    placeFinderPattern(modules, 0, size - 7);
    placeAlignmentPatterns(modules, version);
    placeTimingPatterns(modules);
    placeFormatInfo(modules, maskPattern, reserveOnly);
    placeVersionInfo(modules, version, reserveOnly);
    mapData(modules, codewords, maskPattern);
    return modules;
  }

  function encode(text) {
    var bytes = utf8Bytes(text);
    var version = selectVersion(bytes.length);
    var codewords = buildInterleavedCodewords(bytes, version);

    var bestMask = 0;
    var bestPenalty = Infinity;
    for (var m = 0; m < 8; m++) {
      var candidate = buildMatrixForMask(version, codewords, m, false);
      var score = computePenalty(candidate);
      if (score < bestPenalty) {
        bestPenalty = score;
        bestMask = m;
      }
    }

    var finalModules = buildMatrixForMask(version, codewords, bestMask, false);
    return {
      version: version,
      mask: bestMask,
      size: finalModules.length,
      modules: finalModules
    };
  }

  var SAFE_HEX_RE = /^#[0-9a-fA-F]{3}(?:[0-9a-fA-F]{3})?(?:[0-9a-fA-F]{2})?$/;

  function sanitizeHexColor(value, fallback) {
    if (typeof value === 'string' && SAFE_HEX_RE.test(value.trim())) {
      return value.trim();
    }
    return fallback;
  }

  function sanitizeInt(value, fallback, minVal, maxVal) {
    if (typeof value !== 'number' || !isFinite(value)) return fallback;
    var n = Math.floor(value);
    if (n < minVal) return minVal;
    if (n > maxVal) return maxVal;
    return n;
  }

  function renderSvg(text, options) {
    var opts = options || {};
    var margin = sanitizeInt(opts.margin, 4, 0, 16);
    var size = sanitizeInt(opts.size, 240, 64, 2048);
    var dark = sanitizeHexColor(opts.dark, '#14171F');
    var light = sanitizeHexColor(opts.light, '#FFFFFF');

    var qr = encode(text);
    var n = qr.size;
    var total = n + margin * 2;
    var path = [];

    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (qr.modules[r][c]) {
          path.push('M' + (c + margin) + ',' + (r + margin) + 'h1v1h-1z');
        }
      }
    }

    return '<svg ' +
      'viewBox="0 0 ' + total + ' ' + total + '" ' +
      'width="' + size + '" height="' + size + '" ' +
      'shape-rendering="crispEdges" role="img" aria-label="PlateGrid Order QR Code">' +
      '<rect width="' + total + '" height="' + total + '" fill="' + light + '"/>' +
      '<path d="' + path.join('') + '" fill="' + dark + '"/>' +
      '</svg>';
  }

  function renderCanvas(canvas, text, options) {
    var opts = options || {};
    var margin = sanitizeInt(opts.margin, 4, 0, 16);
    var size = sanitizeInt(opts.size, 240, 64, 2048);
    var dark = sanitizeHexColor(opts.dark, '#14171F');
    var light = sanitizeHexColor(opts.light, '#FFFFFF');

    var qr = encode(text);
    var n = qr.size;
    var total = n + margin * 2;
    var cell = Math.max(1, Math.floor(size / total));
    var actualSize = cell * total;

    canvas.width = actualSize;
    canvas.height = actualSize;
    var ctx = canvas.getContext('2d');
    ctx.fillStyle = light;
    ctx.fillRect(0, 0, actualSize, actualSize);
    ctx.fillStyle = dark;

    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (qr.modules[r][c]) {
          ctx.fillRect((c + margin) * cell, (r + margin) * cell, cell, cell);
        }
      }
    }
    return qr;
  }

  root.PlateGridQR = {
    encode: encode,
    renderSvg: renderSvg,
    renderCanvas: renderCanvas,
    utf8Bytes: utf8Bytes
  };
})(typeof window !== 'undefined' ? window : globalThis);
''';
