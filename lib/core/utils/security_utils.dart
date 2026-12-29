import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Cryptographic, HMAC, bearer-token, and redaction helpers for local security.
abstract final class SecurityUtils {
  static final Random _random = Random.secure();

  static const Set<String> _safeChecksumKeys = <String>{
    'checksumsha256',
    'restoredchecksum',
    'integrityhmacsha256',
    'hmackind',
    'serverkeyid',
    'pinchanged',
    'passwordchanged',
    'pinreset',
    'passwordreset',
  };

  /// Generates a cryptographically secure random hex salt.
  static String generateSalt({int byteLength = 16}) {
    final bytes = List<int>.generate(byteLength, (_) => _random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Generates a cryptographically secure random hex token.
  static String generateToken({int byteLength = 12}) {
    final bytes = List<int>.generate(byteLength, (_) => _random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Generates a 256-bit (by default) URL-safe base64 secret key without padding.
  static String generateSecretKey({int byteLength = 32}) {
    final bytes = List<int>.generate(byteLength, (_) => _random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  /// Generates a non-trivial cryptographically random 4-digit table PIN,
  /// rejecting repeated digits (`0000`–`9999`), sequences (`1234`, `4321`),
  /// and [previousPin].
  static String generateTablePin({String? previousPin}) {
    while (true) {
      final code = (1000 + _random.nextInt(9000)).toString();
      if (code == '1234' || code == '4321' || code == '0123') continue;
      if (code.split('').toSet().length == 1) continue;
      if (previousPin != null && code == previousPin) continue;
      return code;
    }
  }

  /// Computes a SHA-256 hex digest of [input].
  static String sha256Hex(String input) {
    final bytes = utf8.encode(input);
    return sha256.convert(bytes).toString();
  }

  /// Computes an HMAC-SHA256 hex digest over [message] using [secret].
  static String hmacSha256Hex(String secret, String message) {
    final hmac = Hmac(sha256, utf8.encode(secret));
    return hmac.convert(utf8.encode(message)).toString();
  }

  /// Computes an unpadded base64url HMAC-SHA256 digest (optionally truncated).
  static String hmacSha256Base64Url(
    String secret,
    String message, {
    int? truncateBytes,
  }) {
    final hmac = Hmac(sha256, utf8.encode(secret));
    var bytes = hmac.convert(utf8.encode(message)).bytes;
    if (truncateBytes != null && truncateBytes > 0 && truncateBytes < bytes.length) {
      bytes = bytes.sublist(0, truncateBytes);
    }
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  /// Computes a salted SHA-256 hash using key stretching rounds for PINs/passwords.
  ///
  /// Uses a deterministic domain separator and multiple SHA-256 rounds so offline
  /// verification remains fast on mobile/desktop CPUs without external native libs.
  static String hashSecret(String secret, String salt, {int rounds = 2048}) {
    List<int> digest = utf8.encode('plategrid::$salt::$secret');
    for (var i = 0; i < rounds; i++) {
      digest = sha256.convert(digest).bytes;
    }
    return digest.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Constant-time comparison to verify a plaintext [secret] against [salt] & [expectedHash].
  static bool verifySecret(
    String secret,
    String salt,
    String expectedHash, {
    int rounds = 2048,
  }) {
    if (salt.isEmpty || expectedHash.isEmpty) return false;
    final actual = hashSecret(secret, salt, rounds: rounds);
    return constantTimeEquals(actual, expectedHash);
  }

  /// Constant-time equality check for hex digests, signatures, or tokens.
  ///
  /// Avoids early return on length mismatch to prevent length timing oracles.
  static bool constantTimeEquals(String a, String b) {
    final aBytes = utf8.encode(a);
    final bBytes = utf8.encode(b);
    final maxLen = aBytes.length > bBytes.length
        ? aBytes.length
        : bBytes.length;
    var diff = aBytes.length ^ bBytes.length;
    for (var i = 0; i < maxLen; i++) {
      final x = i < aBytes.length ? aBytes[i] : 0;
      final y = i < bBytes.length ? bBytes[i] : 0;
      diff |= x ^ y;
    }
    return diff == 0;
  }

  /// Computes a compact 128-bit base64url HMAC-SHA256 signature for a table QR URL.
  ///
  /// Always sign using canonical `table.id` and `config.qrKeyVersion`.
  static String signTableQr({
    required String secret,
    required String tableId,
    required int keyVersion,
  }) {
    final normalizedId = tableId.trim().toLowerCase();
    return hmacSha256Base64Url(
      secret,
      'pg-table-qr::v$keyVersion::$normalizedId',
      truncateBytes: 16,
    );
  }

  /// Verifies a table QR HMAC signature in constant time.
  static bool verifyTableQr({
    required String secret,
    required String tableId,
    required int keyVersion,
    required String signature,
  }) {
    if (secret.trim().isEmpty ||
        tableId.trim().isEmpty ||
        signature.trim().isEmpty) {
      return false;
    }
    final expected = signTableQr(
      secret: secret,
      tableId: tableId,
      keyVersion: keyVersion,
    );
    return constantTimeEquals(expected, signature.trim());
  }

  /// Issues a compact HMAC-SHA256 signed staff Bearer token (`payload.sig`).
  static String createSignedBearerToken({
    required String secret,
    required String userId,
    required String role,
    required String jti,
    required DateTime issuedAt,
    required DateTime expiresAt,
  }) {
    final payload = <String, dynamic>{
      'sub': userId,
      'role': role,
      'jti': jti,
      'iat': issuedAt.toUtc().millisecondsSinceEpoch ~/ 1000,
      'exp': expiresAt.toUtc().millisecondsSinceEpoch ~/ 1000,
    };
    final encodedPayload = base64UrlEncode(
      utf8.encode(jsonEncode(payload)),
    ).replaceAll('=', '');
    final sig = hmacSha256Base64Url(secret, 'pg-bearer::$encodedPayload');
    return '$encodedPayload.$sig';
  }

  /// Verifies a signed Bearer token's HMAC and expiration timestamp.
  ///
  /// Returns the decoded claims map (`sub`, `role`, `jti`, `iat`, `exp`) or `null`.
  static Map<String, dynamic>? verifySignedBearerToken({
    required String secret,
    required String token,
    DateTime? now,
  }) {
    if (secret.trim().isEmpty) return null;
    final trimmed = token.trim();
    final dotIdx = trimmed.indexOf('.');
    if (dotIdx <= 0 || dotIdx != trimmed.lastIndexOf('.')) return null;

    final encodedPayload = trimmed.substring(0, dotIdx);
    final providedSig = trimmed.substring(dotIdx + 1);
    if (encodedPayload.isEmpty || providedSig.isEmpty) return null;

    final expectedSig = hmacSha256Base64Url(
      secret,
      'pg-bearer::$encodedPayload',
    );
    if (!constantTimeEquals(expectedSig, providedSig)) return null;

    try {
      final normalized = base64Url.normalize(encodedPayload);
      final rawJson = utf8.decode(base64Url.decode(normalized));
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return null;
      final claims = Map<String, dynamic>.from(decoded);
      final sub = (claims['sub'] ?? '').toString().trim();
      final jti = (claims['jti'] ?? '').toString().trim();
      final exp = (claims['exp'] as num?)?.toInt();
      if (sub.isEmpty || jti.isEmpty || exp == null) return null;

      final nowSec = (now ?? DateTime.now().toUtc()).millisecondsSinceEpoch ~/ 1000;
      if (nowSec >= exp) return null;
      return claims;
    } catch (_) {
      return null;
    }
  }

  /// Computes a keyed HMAC-SHA256 integrity tag over a backup bundle checksum.
  static String computeBackupHmac({
    required String key,
    required String checksumSha256,
    required int schemaVersion,
  }) {
    return hmacSha256Hex(key, 'pg-backup::v$schemaVersion::$checksumSha256');
  }

  /// Returns a non-reversible 12-char fingerprint identifying a server secret key.
  static String keyFingerprint(String secret) {
    if (secret.trim().isEmpty) return '';
    return sha256Hex('pg-key-fp::$secret').substring(0, 12);
  }

  /// Computes a privacy-preserving SHA-256 fingerprint for customer session binding.
  static String hashDeviceFingerprint(String clientFp, String userAgent) {
    return sha256Hex('pg-fp::${clientFp.trim()}::${userAgent.trim()}');
  }

  /// Masks a raw LAN IPv4/IPv6 address for non-admin displays (`•••.•••.•••.42`).
  static String maskIpAddress(String ip) {
    var clean = ip.trim();
    if (clean.toLowerCase().startsWith('::ffff:')) {
      clean = clean.substring(7);
    }
    if (clean.isEmpty ||
        clean == '127.0.0.1' ||
        clean == '::1' ||
        clean.toLowerCase() == 'localhost') {
      return 'local-host';
    }
    final parts = clean.split('.');
    if (parts.length == 4 && parts.every((p) => int.tryParse(p) != null)) {
      return '•••.•••.•••.${parts[3]}';
    }
    if (clean.contains(':')) {
      return 'local-ipv6';
    }
    return clean;
  }

  /// Recursively redacts sensitive credential/token keys from audit metadata maps.
  static Map<String, dynamic> redactSensitiveMap(Map<String, dynamic> input) {
    if (input.isEmpty) return <String, dynamic>{};
    final result = <String, dynamic>{};
    for (final entry in input.entries) {
      final key = entry.key;
      if (_isSensitiveKey(key)) {
        result[key] = '[REDACTED]';
      } else if (entry.value is Map) {
        result[key] = redactSensitiveMap(
          Map<String, dynamic>.from(entry.value as Map),
        );
      } else if (entry.value is List) {
        result[key] = (entry.value as List)
            .map(
              (item) => item is Map
                  ? redactSensitiveMap(Map<String, dynamic>.from(item))
                  : item,
            )
            .toList();
      } else {
        result[key] = entry.value;
      }
    }
    return result;
  }

  static bool _isSensitiveKey(String rawKey) {
    final normalized = rawKey.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (normalized.isEmpty || _safeChecksumKeys.contains(normalized)) {
      return false;
    }
    return normalized == 'pin' ||
        normalized == 'tablepin' ||
        normalized == 'sig' ||
        normalized == 'signature' ||
        normalized.contains('token') ||
        normalized.contains('secret') ||
        normalized.contains('synckey') ||
        normalized.contains('apikey') ||
        normalized.contains('password') ||
        normalized.contains('passwd') ||
        normalized.contains('pinhash') ||
        normalized.contains('pinsalt') ||
        normalized.contains('passphrase') ||
        normalized.contains('bearer') ||
        normalized.contains('authorization') ||
        normalized.contains('cookie') ||
        normalized.contains('hmac') ||
        normalized.contains('boundclientip') ||
        normalized.contains('bounddevicefingerprint') ||
        normalized.contains('salt') ||
        normalized.contains('hash');
  }

  /// Computes a deterministic SHA-256 checksum over a JSON-encodable structure.
  ///
  /// Keys in nested maps are sorted recursively so checksums remain identical
  /// across serialization runs.
  static String computeCanonicalChecksum(Object? data) {
    final canonical = canonicalize(data);
    return sha256Hex(jsonEncode(canonical));
  }

  /// Returns a copy of [value] with map keys recursively sorted alphabetically.
  static Object? canonicalize(Object? value) {
    if (value is Map) {
      final sortedKeys = value.keys.map((k) => k.toString()).toList()..sort();
      return <String, Object?>{
        for (final key in sortedKeys) key: canonicalize(value[key]),
      };
    }
    if (value is List) {
      return value.map(canonicalize).toList();
    }
    return value;
  }
}
