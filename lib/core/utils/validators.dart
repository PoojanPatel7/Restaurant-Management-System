/// Form and domain validation helpers returning an error message or null when valid.
abstract final class PgValidators {
  static String? required(String? value, {String label = 'This field'}) {
    if (value == null || value.trim().isEmpty) {
      return '$label is required';
    }
    return null;
  }

  static String? username(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Username is required';
    if (v.length < 3) return 'Username must be at least 3 characters';
    if (!RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(v)) {
      return 'Only letters, numbers, dot, underscore, and dash allowed';
    }
    return null;
  }

  static String? pin(String? value, {int minLength = 4, int maxLength = 6}) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'PIN is required';
    if (!RegExp('^\\d{$minLength,$maxLength}\$').hasMatch(v)) {
      return 'PIN must be $minLength–$maxLength digits';
    }
    return null;
  }

  static String? password(String? value, {int minLength = 6}) {
    final v = value ?? '';
    if (v.isEmpty) return 'Password is required';
    if (v.length < minLength) {
      return 'Password must be at least $minLength characters';
    }
    return null;
  }

  static String? nonNegativeAmount(String? value, {String label = 'Amount'}) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return '$label is required';
    final parsed = double.tryParse(v);
    if (parsed == null || parsed.isNaN || parsed.isInfinite) {
      return 'Enter a valid number for $label';
    }
    if (parsed < 0) return '$label cannot be negative';
    return null;
  }

  static String? positiveAmount(String? value, {String label = 'Amount'}) {
    final base = nonNegativeAmount(value, label: label);
    if (base != null) return base;
    if (double.parse(value!.trim()) <= 0) {
      return '$label must be greater than 0';
    }
    return null;
  }

  static String? percent(String? value, {String label = 'Percentage'}) {
    final base = nonNegativeAmount(value, label: label);
    if (base != null) return base;
    if (double.parse(value!.trim()) > 100) {
      return '$label cannot exceed 100%';
    }
    return null;
  }

  static String? port(String? value) {
    final v = value?.trim() ?? '';
    final parsed = int.tryParse(v);
    if (parsed == null || parsed < 1024 || parsed > 65535) {
      return 'Port must be between 1024 and 65535';
    }
    return null;
  }

  static String? phoneOptional(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return null;
    final digits = v.replaceAll(RegExp(r'[\s\-+()]'), '');
    if (!RegExp(r'^\d{7,15}$').hasMatch(digits)) {
      return 'Enter a valid phone number';
    }
    return null;
  }

  static String? gstinOptional(String? value) {
    final v = value?.trim().toUpperCase() ?? '';
    if (v.isEmpty) return null;
    if (!RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z]{1}[1-9A-Z]{1}Z[0-9A-Z]{1}$')
        .hasMatch(v)) {
      return 'Invalid 15-character GSTIN format';
    }
    return null;
  }

  static String? ipv4(String? value) {
    final v = value?.trim() ?? '';
    if (!isValidIpv4(v)) return 'Enter a valid IPv4 address';
    return null;
  }

  /// Strips IPv4-mapped IPv6 prefix (`::ffff:`), brackets, and surrounding whitespace.
  static String normalizeIp(String raw) {
    var clean = raw.trim();
    if (clean.startsWith('[') && clean.endsWith(']') && clean.length > 2) {
      clean = clean.substring(1, clean.length - 1);
    }
    final pctIdx = clean.indexOf('%');
    if (pctIdx > 0) {
      clean = clean.substring(0, pctIdx);
    }
    if (clean.toLowerCase().startsWith('::ffff:')) {
      clean = clean.substring(7);
    }
    return clean.toLowerCase();
  }

  /// Returns `true` when [value] is a syntactically valid dotted-quad IPv4 address.
  static bool isValidIpv4(String value) {
    final v = normalizeIp(value);
    final parts = v.split('.');
    if (parts.length != 4) return false;
    for (final p in parts) {
      if (p.isEmpty || p.length > 3 || !RegExp(r'^\d+$').hasMatch(p)) {
        return false;
      }
      final n = int.tryParse(p);
      if (n == null || n < 0 || n > 255) return false;
    }
    return true;
  }

  /// Returns `true` for loopback addresses (`127.0.0.0/8`, `::1`, `localhost`).
  static bool isLoopbackIp(String value) {
    final v = normalizeIp(value);
    if (v == '::1' || v == 'localhost') return true;
    if (!isValidIpv4(v)) return false;
    return v.startsWith('127.');
  }

  /// Returns `true` strictly for RFC1918 private LAN IPv4 addresses:
  /// `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`.
  ///
  /// Explicitly rejects public IPs, `0.0.0.0`, link-local `169.254.x.x`, and CGNAT.
  static bool isPrivateLanIpv4(String value) {
    final v = normalizeIp(value);
    if (!isValidIpv4(v)) return false;
    final octets = v.split('.').map(int.parse).toList();
    if (octets[0] == 10) return true;
    if (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31) return true;
    if (octets[0] == 192 && octets[1] == 168) return true;
    return false;
  }

  /// Returns `true` if [value] is a private RFC1918 LAN IPv4 or loopback address.
  static bool isPrivateOrLoopbackIp(String value) {
    return isLoopbackIp(value) || isPrivateLanIpv4(value);
  }

  /// Returns `true` if two IPv4 addresses share the same `/24` local subnet.
  static bool isSameSubnet24(String ipA, String ipB) {
    final a = normalizeIp(ipA);
    final b = normalizeIp(ipB);
    if (!isValidIpv4(a) || !isValidIpv4(b)) return false;
    final partsA = a.split('.');
    final partsB = b.split('.');
    return partsA[0] == partsB[0] &&
        partsA[1] == partsB[1] &&
        partsA[2] == partsB[2];
  }

  /// Returns `true` for `localhost` or valid mDNS `*.local` hostnames (zero public domains).
  static bool isValidLocalHostname(String value) {
    final v = value.trim().toLowerCase();
    if (v.isEmpty || v.length > 253) return false;
    if (v == 'localhost') return true;
    if (!v.endsWith('.local')) return false;
    final labels = v.split('.');
    if (labels.length < 2) return false;
    final labelRegex = RegExp(r'^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$');
    return labels.every(labelRegex.hasMatch);
  }

  /// Returns `true` ONLY for RFC1918 private IPv4, loopback, or `.local` hostnames.
  ///
  /// Blocks public IPs, public domains, `169.254.x.x` metadata IPs, `0.0.0.0`,
  /// embedded credentials (`user:pass@host`), paths, whitespace, and SSRF targets.
  static bool isAllowedLanHost(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return false;
    if (trimmed.contains('@') ||
        trimmed.contains('/') ||
        trimmed.contains('\\') ||
        trimmed.contains(' ') ||
        trimmed.contains('?') ||
        trimmed.contains('#')) {
      return false;
    }
    return isPrivateOrLoopbackIp(trimmed) || isValidLocalHostname(trimmed);
  }

  /// Validates a LAN host input (private RFC1918 IPv4, loopback, or `.local` alias).
  static String? lanHost(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Host IP or .local alias is required';
    if (!isAllowedLanHost(v)) {
      return 'Only private LAN IPs (192.168.x.x, 10.x.x.x, 172.16–31.x.x), localhost, or *.local aliases are allowed';
    }
    return null;
  }

  /// Validates an optional local hostname alias (e.g. `plategrid.local`).
  static String? hostAliasOptional(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return null;
    if (!isValidLocalHostname(v) || v.toLowerCase() == 'localhost') {
      return 'Use a valid .local hostname (e.g., plategrid.local)';
    }
    return null;
  }

  /// Strictly validates a LAN HTTP/HTTPS URL against SSRF, credentials-in-URL, and public hosts.
  static bool isSafeLanHttpUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty || trimmed.length > 512) return false;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) return false;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return false;
    if (uri.userInfo.isNotEmpty) return false;
    if (!isAllowedLanHost(uri.host)) return false;
    final effectivePort = uri.hasPort ? uri.port : (scheme == 'https' ? 443 : 80);
    if (effectivePort < 1 || effectivePort > 65535) return false;
    return true;
  }

  /// Validates a safe table code (`^[A-Za-z0-9_-]{1,16}$`).
  static String? tableCode(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Table code is required';
    if (!RegExp(r'^[A-Za-z0-9_-]{1,16}$').hasMatch(v)) {
      return 'Use 1–16 letters, digits, dash, or underscore only';
    }
    return null;
  }

  /// Validates an integer within `[min, max]`.
  static String? positiveInt(
    String? value, {
    String label = 'Quantity',
    int min = 1,
    int max = 999,
  }) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return '$label is required';
    final parsed = int.tryParse(v);
    if (parsed == null) return 'Enter a whole number for $label';
    if (parsed < min) return '$label must be at least $min';
    if (parsed > max) return '$label cannot exceed $max';
    return null;
  }

  /// Validates dish preparation time in minutes (1–300).
  static String? prepMinutes(String? value) {
    return positiveInt(value, label: 'Prep time', min: 1, max: 300);
  }

  /// Validates a finite amount within `[min, max]`.
  static String? moneyRange(
    String? value, {
    String label = 'Amount',
    double min = 0,
    double max = 10000000,
    bool allowZero = true,
  }) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return '$label is required';
    final parsed = double.tryParse(v);
    if (parsed == null || parsed.isNaN || parsed.isInfinite) {
      return 'Enter a valid number for $label';
    }
    if (allowZero ? parsed < min : parsed <= min) {
      return allowZero
          ? '$label cannot be less than $min'
          : '$label must be greater than $min';
    }
    if (parsed > max) {
      return '$label cannot exceed $max';
    }
    return null;
  }

  /// Validates maximum string length.
  static String? maxLength(
    String? value,
    int max, {
    String label = 'This field',
  }) {
    final v = value?.trim() ?? '';
    if (v.length > max) {
      return '$label cannot exceed $max characters';
    }
    return null;
  }

  /// Validates an optional person/customer name (rejects control chars & pure punctuation).
  static String? personNameOptional(String? value, {int max = 80}) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return null;
    if (v.length > max) {
      return 'Name cannot exceed $max characters';
    }
    if (RegExp(r'[\x00-\x1F\x7F]').hasMatch(v)) {
      return 'Name contains invalid characters';
    }
    if (!RegExp(r'[A-Za-z0-9\u00C0-\u024F\u0900-\u0DFF]').hasMatch(v)) {
      return 'Enter a valid name';
    }
    return null;
  }

  /// Validates optional freeform notes length and control characters.
  static String? notesOptional(String? value, {int max = 300}) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return null;
    if (v.length > max) {
      return 'Notes cannot exceed $max characters';
    }
    if (RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]').hasMatch(v)) {
      return 'Notes contain invalid characters';
    }
    return null;
  }
}
