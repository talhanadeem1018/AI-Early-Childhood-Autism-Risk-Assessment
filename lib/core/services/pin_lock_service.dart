import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class PinVerifyResult {
  const PinVerifyResult({
    required this.success,
    this.locked = false,
    this.remainingAttempts = 5,
    this.errorMessage,
  });

  final bool success;
  final bool locked;
  final int remainingAttempts;
  final String? errorMessage;
}

/// Manages the optional 6-digit app PIN (FR-10, NFR-S09, NFR-S15).
/// Stores a salted SHA-256 hash in [FlutterSecureStorage], tracks failed attempts,
/// and enforces temporary lockout to prevent brute-force attacks.
class PinLockService {
  PinLockService({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static final PinLockService instance = PinLockService();

  static const String _pinHashKey = 'nurturesteps_pin_hash_v1';
  static const String _pinSaltKey = 'nurturesteps_pin_salt_v1';
  static const String _failedAttemptsKey = 'nurturesteps_pin_failed_attempts';
  static const String _lockedUntilKey = 'nurturesteps_pin_locked_until';

  final FlutterSecureStorage _storage;
  String? _memHash;
  String? _memSalt;
  int _memFailedAttempts = 0;
  DateTime? _memLockedUntil;
  String? _accountId;

  /// Binds PIN storage to the signed-in account. Two accounts on the same
  /// device never share a PIN, and signing out does not clear the PIN.
  void setActiveAccount(String? accountId) {
    final next = (accountId == null || accountId.trim().isEmpty)
        ? null
        : accountId.trim();
    if (next == _accountId) return;
    _accountId = next;
    _memHash = null;
    _memSalt = null;
    _memFailedAttempts = 0;
    _memLockedUntil = null;
  }

  String? get activeAccountId => _accountId;

  String _key(String base) =>
      _accountId == null ? base : '${base}_acct_$_accountId';

  static const int maxAttempts = 5;
  static const int lockoutMinutes = 15;

  String _hashPin(String pin, String salt) {
    final bytes = utf8.encode('$salt::$pin');
    return sha256.convert(bytes).toString();
  }

  Future<bool> isPinEnabled() async {
    try {
      final stored = await _storage.read(key: _key(_pinHashKey));
      if (stored != null && stored.isNotEmpty) return true;
    } catch (_) {}
    return _memHash != null && _memHash!.isNotEmpty;
  }

  Future<void> setPin(String pin) async {
    if (pin.length != 6 || int.tryParse(pin) == null) {
      throw ArgumentError('PIN must be exactly 6 digits');
    }
    final random = Random.secure();
    final saltBytes = List<int>.generate(16, (_) => random.nextInt(256));
    final salt = base64Encode(saltBytes);
    final hash = _hashPin(pin, salt);
    _memSalt = salt;
    _memHash = hash;
    _memFailedAttempts = 0;
    _memLockedUntil = null;
    try {
      await _storage.write(key: _key(_pinSaltKey), value: salt);
      await _storage.write(key: _key(_pinHashKey), value: hash);
      await _storage.delete(key: _key(_failedAttemptsKey));
      await _storage.delete(key: _key(_lockedUntilKey));
    } catch (_) {}
  }

  Future<PinVerifyResult> verifyPin(String pin) async {
    final now = DateTime.now();

    // Check lockout
    DateTime? lockedUntil;
    try {
      final storedLock = await _storage.read(key: _key(_lockedUntilKey));
      if (storedLock != null) {
        lockedUntil = DateTime.tryParse(storedLock);
      }
    } catch (_) {}
    lockedUntil ??= _memLockedUntil;

    if (lockedUntil != null && now.isBefore(lockedUntil)) {
      final remainingMins = lockedUntil.difference(now).inMinutes + 1;
      return PinVerifyResult(
        success: false,
        locked: true,
        remainingAttempts: 0,
        errorMessage: 'Account locked for security. Please try again in $remainingMins minute(s).',
      );
    }

    try {
      String? salt;
      String? hash;
      try {
        salt = await _storage.read(key: _key(_pinSaltKey));
        hash = await _storage.read(key: _key(_pinHashKey));
      } catch (_) {}
      salt ??= _memSalt;
      hash ??= _memHash;

      if (salt == null || hash == null) {
        return const PinVerifyResult(
          success: false,
          errorMessage: 'No PIN is configured on this device.',
        );
      }

      final isMatch = _hashPin(pin, salt) == hash;
      if (isMatch) {
        _memFailedAttempts = 0;
        _memLockedUntil = null;
        try {
          await _storage.delete(key: _key(_failedAttemptsKey));
          await _storage.delete(key: _key(_lockedUntilKey));
        } catch (_) {}
        return const PinVerifyResult(success: true);
      } else {
        // Increment failed attempts
        _memFailedAttempts++;
        int attempts = _memFailedAttempts;
        try {
          final storedAttempts = await _storage.read(key: _key(_failedAttemptsKey));
          if (storedAttempts != null) {
            attempts = (int.tryParse(storedAttempts) ?? 0) + 1;
          }
          await _storage.write(
            key: _key(_failedAttemptsKey),
            value: attempts.toString(),
          );
        } catch (_) {}

        final remaining = maxAttempts - attempts;
        if (remaining <= 0) {
          final lockEnd = now.add(const Duration(minutes: lockoutMinutes));
          _memLockedUntil = lockEnd;
          try {
            await _storage.write(
              key: _key(_lockedUntilKey),
              value: lockEnd.toIso8601String(),
            );
          } catch (_) {}
          return const PinVerifyResult(
            success: false,
            locked: true,
            remainingAttempts: 0,
            errorMessage: 'Too many incorrect attempts. App locked for 15 minutes.',
          );
        }

        return PinVerifyResult(
          success: false,
          remainingAttempts: remaining,
          errorMessage: 'Incorrect PIN. $remaining attempt(s) remaining.',
        );
      }
    } catch (e) {
      return PinVerifyResult(
        success: false,
        errorMessage: 'PIN verification failed: $e',
      );
    }
  }

  Future<void> removePin() async {
    _memSalt = null;
    _memHash = null;
    _memFailedAttempts = 0;
    _memLockedUntil = null;
    try {
      await _storage.delete(key: _key(_pinSaltKey));
      await _storage.delete(key: _key(_pinHashKey));
      await _storage.delete(key: _key(_failedAttemptsKey));
      await _storage.delete(key: _key(_lockedUntilKey));
    } catch (_) {}
  }
}
