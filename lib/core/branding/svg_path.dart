import 'dart:ui';

/// Tiny absolute-coordinate SVG path parser (`M L C Z` only).
///
/// The Dawatos emblem is authored with those four commands, so a full SVG
/// dependency is unnecessary and the app stays 100% offline / lightweight.
Path parseSvgPath(String d) {
  final path = Path();
  final tokens = RegExp(
    r'[MLCZ]|-?\d+(?:\.\d+)?|-?\.\d+',
  ).allMatches(d).map((m) => m.group(0)!).toList(growable: false);

  var i = 0;
  double num() => double.parse(tokens[i++]);
  String? cmd;
  while (i < tokens.length) {
    final tok = tokens[i];
    if (RegExp(r'[MLCZ]').hasMatch(tok)) {
      cmd = tok;
      i++;
      if (cmd == 'Z') {
        path.close();
        continue;
      }
    }
    switch (cmd) {
      case 'M':
        path.moveTo(num(), num());
        cmd = 'L'; // implicit lineto after the first pair
      case 'L':
        path.lineTo(num(), num());
      case 'C':
        path.cubicTo(num(), num(), num(), num(), num(), num());
      default:
        throw FormatException('Unsupported SVG path command near "$tok"');
    }
  }
  return path;
}
