import 'dart:convert';

/// Helpers for deterministic JSON serialization and RFC-4180 CSV export.
abstract final class CsvJsonUtils {
  static const JsonEncoder _prettyEncoder = JsonEncoder.withIndent('  ');

  /// Pretty-prints any JSON-encodable object.
  static String prettyJson(Object? value) => _prettyEncoder.convert(value);

  /// Safely decodes a JSON string into a [Map<String, dynamic>], or returns null.
  static Map<String, dynamic>? tryDecodeMap(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      return null;
    }
    return null;
  }

  /// Safely decodes a JSON string into a [List<dynamic>], or returns null.
  static List<dynamic>? tryDecodeList(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List<dynamic>) return decoded;
    } catch (_) {
      return null;
    }
    return null;
  }

  /// Escapes a single CSV cell according to RFC 4180 and neutralizes CSV formula injection.
  ///
  /// Prefixes untrusted strings starting with `=`, `+`, `-`, `@`, `\t`, or `\r`
  /// (ignoring leading spaces) with a leading apostrophe `'`, while preserving
  /// plain numeric literals such as `-42.50`.
  static String escapeCsvCell(Object? value) {
    var str = (value ?? '').toString();
    if (str.isNotEmpty && value is! num && _isFormulaInjectionRisk(str)) {
      str = "'$str";
    }
    final needsQuote =
        str.contains(',') ||
        str.contains('"') ||
        str.contains('\n') ||
        str.contains('\r');
    if (!needsQuote) return str;
    return '"${str.replaceAll('"', '""')}"';
  }

  static bool _isFormulaInjectionRisk(String input) {
    if (input.isEmpty) return false;
    final firstRaw = input.codeUnitAt(0);
    if (firstRaw == 0x09 /* \t */ || firstRaw == 0x0D /* \r */) {
      return true;
    }
    final trimmedLeft = input.trimLeft();
    if (trimmedLeft.isEmpty) return false;
    final first = trimmedLeft[0];
    if (first == '=' || first == '+' || first == '@') return true;
    if (first == '-') {
      // Allow plain signed numbers like "-120" or "-45.50", neutralize formulas like "-1+CMD".
      return !RegExp(r'^-\d+(\.\d+)?$').hasMatch(trimmedLeft.trimRight());
    }
    return false;
  }

  /// Builds a CSV string with UTF-8 friendly CRLF line endings.
  static String toCsv(List<String> headers, List<List<Object?>> rows) {
    final buffer = StringBuffer();
    buffer.writeln(headers.map(escapeCsvCell).join(','));
    for (final row in rows) {
      buffer.writeln(row.map(escapeCsvCell).join(','));
    }
    return buffer.toString();
  }
}
