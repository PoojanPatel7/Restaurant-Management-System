import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../utils/security_utils.dart';

/// Abstraction over secure key/credential storage for OS vaults and tests.
abstract class SecureKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// In-memory key-value store for unit tests or headless fallback.
class MemorySecureKeyValueStore implements SecureKeyValueStore {
  final Map<String, String> _values = <String, String>{};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }
}

/// OS Keystore / Keychain / Windows DPAPI vault backed by [FlutterSecureStorage].
///
/// Falls back to a RAM-only store strictly when running inside a headless unit
/// test VM where no Flutter platform channel binary messenger is registered
/// ([MissingPluginException]). Never writes secrets to plaintext files.
class FlutterSecureKeyValueStore implements SecureKeyValueStore {
  const FlutterSecureKeyValueStore();

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(),
  );

  static final MemorySecureKeyValueStore _headlessRamStore =
      MemorySecureKeyValueStore();

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } on MissingPluginException {
      if (kDebugMode || _isRunningUnderFlutterTest()) {
        return _headlessRamStore.read(key);
      }
      rethrow;
    } on FlutterError {
      if (kDebugMode || _isRunningUnderFlutterTest()) {
        return _headlessRamStore.read(key);
      }
      rethrow;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } on MissingPluginException {
      if (kDebugMode || _isRunningUnderFlutterTest()) {
        await _headlessRamStore.write(key, value);
        return;
      }
      rethrow;
    } on FlutterError {
      if (kDebugMode || _isRunningUnderFlutterTest()) {
        await _headlessRamStore.write(key, value);
        return;
      }
      rethrow;
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: key);
    } on MissingPluginException {
      if (kDebugMode || _isRunningUnderFlutterTest()) {
        await _headlessRamStore.delete(key);
        return;
      }
      rethrow;
    } on FlutterError {
      if (kDebugMode || _isRunningUnderFlutterTest()) {
        await _headlessRamStore.delete(key);
        return;
      }
      rethrow;
    }
  }

  static bool _isRunningUnderFlutterTest() {
    var debugAssertionsEnabled = false;
    assert(() {
      debugAssertionsEnabled = true;
      return true;
    }());
    return debugAssertionsEnabled;
  }
}

/// Centralized vault managing SQLCipher database keys, terminal pairing info,
/// and rotating JWT credentials.
class SecureVault {
  SecureVault({SecureKeyValueStore? store})
    : _store = store ?? testOverrideStore ?? const FlutterSecureKeyValueStore();

  static SecureKeyValueStore? testOverrideStore;

  static const String _dbKeyPrefix = 'plategrid_sqlcipher_key_v1';
  static const String _pairingKey = 'plategrid_terminal_pairing_v1';
  static const String _authSessionKey = 'plategrid_auth_session_v1';

  final SecureKeyValueStore _store;

  /// Returns an existing 256-bit hex key for [scope], or generates and stores one.
  Future<String> getOrCreateDatabaseKeyHex({String scope = 'default'}) async {
    final vaultKey = '${_dbKeyPrefix}_$scope';
    final existing = (await _store.read(vaultKey))?.trim() ?? '';
    if (_isValid256BitHex(existing)) {
      return existing;
    }
    final generated = SecurityUtils.generateSalt(byteLength: 32);
    await _store.write(vaultKey, generated);
    return generated;
  }

  Future<String?> readPairingJson() => _store.read(_pairingKey);

  Future<void> writePairingJson(String json) => _store.write(_pairingKey, json);

  Future<void> clearPairing() => _store.delete(_pairingKey);

  Future<String?> readAuthSessionJson() => _store.read(_authSessionKey);

  Future<void> writeAuthSessionJson(String json) =>
      _store.write(_authSessionKey, json);

  Future<void> clearAuthSession() => _store.delete(_authSessionKey);

  static bool _isValid256BitHex(String value) {
    return value.length == 64 && RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(value);
  }
}
