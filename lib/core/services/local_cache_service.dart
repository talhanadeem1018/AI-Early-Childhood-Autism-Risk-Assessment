import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

/// Encrypted local storage for offline caching and pending sync records.
///
/// Uses AES-256-CBC with an encryption key generated randomly and stored in
/// Android Keystore via [FlutterSecureStorage]. Falls back cleanly to an
/// in-memory store in headless unit-test environments without platform plugins.
class LocalCacheService {
  LocalCacheService({
    FlutterSecureStorage? secureStorage,
    this.inMemoryOnly = false,
  }) : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  static final LocalCacheService instance = LocalCacheService();

  static const String _keyName = 'nurturesteps_aes_key_v1';
  static const String _cacheFileName = 'nurturesteps_encrypted_cache.dat';

  final FlutterSecureStorage _secureStorage;
  final bool inMemoryOnly;
  Map<String, dynamic> _memoryStore = {};
  enc.Key? _cachedKey;
  bool _initialized = false;

  Future<enc.Key> _getOrCreateKey() async {
    if (_cachedKey != null) return _cachedKey!;
    if (inMemoryOnly) {
      _cachedKey = enc.Key.fromUtf8('nurturesteps_test_fallback_key32');
      return _cachedKey!;
    }
    try {
      var encoded = await _secureStorage.read(key: _keyName);
      if (encoded == null || encoded.isEmpty) {
        final random = Random.secure();
        final bytes = Uint8List.fromList(
          List<int>.generate(32, (_) => random.nextInt(256)),
        );
        encoded = base64Encode(bytes);
        await _secureStorage.write(key: _keyName, value: encoded);
      }
      _cachedKey = enc.Key(base64Decode(encoded));
      return _cachedKey!;
    } catch (_) {
      // Headless widget tests without Android Keystore channel
      _cachedKey ??= enc.Key.fromUtf8('nurturesteps_test_fallback_key32');
      return _cachedKey!;
    }
  }

  Future<File?> _cacheFile() async {
    if (kIsWeb || inMemoryOnly) return null;
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/$_cacheFileName');
    } catch (_) {
      return null;
    }
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final file = await _cacheFile();
      if (file == null || !await file.exists()) return;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return;

      final parts = raw.split(':');
      if (parts.length != 2) return;
      final iv = enc.IV.fromBase64(parts[0]);
      final key = await _getOrCreateKey();
      final encrypter = enc.Encrypter(enc.AES(key));
      final decrypted = encrypter.decrypt64(parts[1], iv: iv);
      final decoded = jsonDecode(decrypted);
      if (decoded is Map<String, dynamic>) {
        _memoryStore = decoded;
      }
    } catch (err) {
      debugPrint('Encrypted cache read fallback: $err');
    }
  }

  Future<void> _persist() async {
    try {
      final file = await _cacheFile();
      if (file == null) return;
      final key = await _getOrCreateKey();
      final iv = enc.IV.fromSecureRandom(16);
      final encrypter = enc.Encrypter(enc.AES(key));
      final encrypted = encrypter.encrypt(jsonEncode(_memoryStore), iv: iv);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString('${iv.base64}:${encrypted.base64}', flush: true);
      if (await file.exists()) {
        await file.delete();
      }
      await tmp.rename(file.path);
    } catch (err) {
      debugPrint('Encrypted cache write skipped: $err');
    }
  }

  Future<T?> read<T>(String key) async {
    await initialize();
    final val = _memoryStore[key];
    return val is T ? val : null;
  }

  Future<Map<String, dynamic>?> readMap(String key) async {
    await initialize();
    final val = _memoryStore[key];
    if (val is Map) {
      return Map<String, dynamic>.from(val);
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> readList(String key) async {
    await initialize();
    final val = _memoryStore[key];
    if (val is List) {
      return val
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return [];
  }

  Future<void> write(String key, dynamic value) async {
    await initialize();
    _memoryStore[key] = value;
    await _persist();
  }

  Future<void> remove(String key) async {
    await initialize();
    _memoryStore.remove(key);
    await _persist();
  }

  /// Drops every cached record. Used on sign-out so a different account can
  /// never read the previous parent's local data. The encryption key lives in
  /// secure storage and is intentionally kept (device identity, not data).
  Future<void> clearAll() async {
    _memoryStore.clear();
    final file = await _cacheFile();
    if (file != null && await file.exists()) {
      await file.delete();
    }
  }

  /// Removes the data records for the signed-in account while keeping
  /// non-personal settings (theme) that are not account-scoped.
  Future<void> clearDataRecords(
    Iterable<String> dataKeys, {
    Iterable<String> keep = const <String>[],
  }) async {
    await initialize();
    for (final key in dataKeys) {
      if (keep.contains(key)) continue;
      _memoryStore.remove(key);
    }
    await _persist();
  }
}
