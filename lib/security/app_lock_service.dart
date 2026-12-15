import 'dart:convert';
import 'dart:math' as math;

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum AppLockMethod { pin, password, pattern }

class AppLockRateLimitException implements Exception {
  const AppLockRateLimitException(this.remaining);
  final Duration remaining;

  @override
  String toString() => 'Too many attempts. Try again in ${remaining.inSeconds} seconds.';
}

/// Stores only a salted PBKDF2 verifier in the platform secure store.
/// The entered PIN/password/pattern is never persisted as plaintext.
class AppLockService {
  AppLockService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const int _iterations = 210000;
  static const int _keyBits = 256;
  static const String _prefix = 'amitar_gallery_player.app_lock.';
  static const String _configKey = '${_prefix}config';
  // Read legacy split keys from preview builds, but write the configuration
  // as one JSON record so a secure-store failure cannot partially replace it.
  static const String _methodKey = '${_prefix}method';
  static const String _saltKey = '${_prefix}salt';
  static const String _verifierKey = '${_prefix}verifier';
  static const String _failuresKey = '${_prefix}failures';
  static const String _lockUntilKey = '${_prefix}lock_until';

  final FlutterSecureStorage _storage;
  final Pbkdf2 _kdf = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: _iterations,
    bits: _keyBits,
  );

  static String methodLabel(AppLockMethod method, {bool persian = false}) =>
      switch (method) {
        AppLockMethod.pin => persian ? 'رمز عددی' : 'PIN',
        AppLockMethod.password => persian ? 'گذرواژه' : 'Password',
        AppLockMethod.pattern => persian ? 'الگوی حرکتی' : 'Pattern',
      };

  static String? validateSecret(AppLockMethod method, String secret) {
    switch (method) {
      case AppLockMethod.pin:
        if (!RegExp(r'^\d{6,12}$').hasMatch(secret)) {
          return 'PIN must contain 6 to 12 digits.';
        }
        break;
      case AppLockMethod.password:
        if (secret.length < 8 || secret.length > 128) {
          return 'Password must contain 8 to 128 characters.';
        }
        break;
      case AppLockMethod.pattern:
        final parts = secret.split('-');
        if (parts.length < 5 || parts.length > 9 ||
            parts.any((part) => !RegExp(r'^[1-9]$').hasMatch(part)) ||
            parts.toSet().length != parts.length) {
          return 'Pattern must connect at least 5 different dots.';
        }
        break;
    }
    return null;
  }

  Future<Map<String, String>?> _readConfiguration() async {
    final raw = await _storage.read(key: _configKey);
    if (raw != null) {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('App-lock configuration is not a JSON object.');
      }
      final method = decoded['method'];
      final salt = decoded['salt'];
      final verifier = decoded['verifier'];
      final methodIsSupported = AppLockMethod.values.any(
        (item) => item.name == method,
      );
      if (!methodIsSupported || salt is! String || verifier is! String) {
        throw const FormatException('App-lock configuration is incomplete or unsupported.');
      }
      final saltBytes = base64Decode(salt);
      final verifierBytes = base64Decode(verifier);
      if (saltBytes.length != 16 || verifierBytes.length != _keyBits ~/ 8) {
        throw const FormatException('App-lock verifier has an invalid length.');
      }
      return <String, String>{
        'method': method as String,
        'salt': salt,
        'verifier': verifier,
      };
    }

    // Recover credentials from preview builds that used separate keys. A
    // partially written legacy record is treated as corruption, never as an
    // absent lock, so initialization fails closed rather than exposing data.
    final method = await _storage.read(key: _methodKey);
    final salt = await _storage.read(key: _saltKey);
    final verifier = await _storage.read(key: _verifierKey);
    if (method == null && salt == null && verifier == null) return null;
    final methodIsSupported = AppLockMethod.values.any(
      (item) => item.name == method,
    );
    if (!methodIsSupported || salt == null || verifier == null) {
      throw const FormatException('Legacy app-lock configuration is incomplete or unsupported.');
    }
    final saltBytes = base64Decode(salt);
    final verifierBytes = base64Decode(verifier);
    if (saltBytes.length != 16 || verifierBytes.length != _keyBits ~/ 8) {
      throw const FormatException('Legacy app-lock verifier has an invalid length.');
    }
    return <String, String>{
      'method': method as String,
      'salt': salt,
      'verifier': verifier,
    };
  }

  Future<AppLockMethod?> configuredMethod() async {
    final configuration = await _readConfiguration();
    if (configuration == null) return null;
    for (final method in AppLockMethod.values) {
      if (method.name == configuration['method']) return method;
    }
    return null;
  }

  Future<bool> get isConfigured async {
    final configuration = await _readConfiguration();
    if (configuration == null) return false;
    final method = configuration['method'];
    final salt = configuration['salt'];
    final verifier = configuration['verifier'];
    return AppLockMethod.values.any((item) => item.name == method) &&
        salt != null && verifier != null;
  }

  Future<void> configure(AppLockMethod method, String secret) async {
    final validation = validateSecret(method, secret);
    if (validation != null) throw FormatException(validation);

    final random = math.Random.secure();
    final salt = List<int>.generate(16, (_) => random.nextInt(256));
    final key = await _kdf.deriveKeyFromPassword(
      password: secret,
      nonce: salt,
    );
    final verifier = await key.extractBytes();

    // One secure-store write is the commit point. If it fails, the previous
    // lock configuration remains intact and verifiable.
    final record = jsonEncode(<String, String>{
      'method': method.name,
      'salt': base64Encode(salt),
      'verifier': base64Encode(verifier),
    });
    await _storage.write(key: _configKey, value: record);
    await _storage.delete(key: _methodKey);
    await _storage.delete(key: _saltKey);
    await _storage.delete(key: _verifierKey);
    await _resetFailures();
  }

  Future<bool> verify(String secret) async {
    final lockUntilRaw = await _storage.read(key: _lockUntilKey);
    if (lockUntilRaw != null) {
      final lockUntil = DateTime.tryParse(lockUntilRaw);
      if (lockUntil != null && lockUntil.isAfter(DateTime.now())) {
        throw AppLockRateLimitException(lockUntil.difference(DateTime.now()));
      }
    }

    // _readConfiguration already validates the supported method and record;
    // avoid a second secure-store round trip on every unlock attempt.
    final configuration = await _readConfiguration();
    if (configuration == null) return false;
    final salt = base64Decode(configuration['salt']!);
    final expected = base64Decode(configuration['verifier']!);
    if (salt.length != 16 || expected.length != _keyBits ~/ 8) return false;

    final key = await _kdf.deriveKeyFromPassword(password: secret, nonce: salt);
    final actual = await key.extractBytes();
    final matched = _constantTimeEquals(actual, expected);
    if (matched) {
      await _resetFailures();
      return true;
    }

    final failuresRaw = await _storage.read(key: _failuresKey);
    final failures = (int.tryParse(failuresRaw ?? '') ?? 0) + 1;
    await _storage.write(key: _failuresKey, value: failures.toString());
    if (failures >= 5) {
      final exponent = (failures - 5).clamp(0, 5).toInt();
      final seconds = (30 * (1 << exponent)).clamp(30, 900).toInt();
      final until = DateTime.now().add(Duration(seconds: seconds));
      await _storage.write(key: _lockUntilKey, value: until.toIso8601String());
      throw AppLockRateLimitException(Duration(seconds: seconds));
    }
    return false;
  }

  Future<void> clear() async {
    await _storage.delete(key: _configKey);
    await _storage.delete(key: _methodKey);
    await _storage.delete(key: _saltKey);
    await _storage.delete(key: _verifierKey);
    await _resetFailures();
  }

  Future<void> _resetFailures() async {
    await _storage.delete(key: _failuresKey);
    await _storage.delete(key: _lockUntilKey);
  }

  bool _constantTimeEquals(List<int> a, List<int> b) {
    var difference = a.length ^ b.length;
    final length = math.max(a.length, b.length);
    for (var index = 0; index < length; index++) {
      final left = index < a.length ? a[index] : 0;
      final right = index < b.length ? b[index] : 0;
      difference |= left ^ right;
    }
    return difference == 0;
  }
}
