import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// How long the app may stay in the background before it locks again.
enum LockDelay {
  immediately(Duration.zero),
  oneMinute(Duration(minutes: 1)),
  fiveMinutes(Duration(minutes: 5));

  const LockDelay(this.duration);
  final Duration duration;
}

/// The answer to a code typed on the lock screen.
enum UnlockResult { unlocked, wrong, waiting }

/// Where the lock settings live. The app uses the platform's secure storage;
/// tests use [MemoryLockStore].
abstract class LockStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> delete();
}

class SecureLockStore implements LockStore {
  static const _key = 'app_lock';
  final _storage = const FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _key);
  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);
  @override
  Future<void> delete() => _storage.delete(key: _key);
}

class MemoryLockStore implements LockStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

/// The device's biometrics (fingerprint, face). Linux has none.
abstract class Biometrics {
  Future<bool> available();
  Future<bool> authenticate(String reason);
}

class DeviceBiometrics implements Biometrics {
  final _auth = LocalAuthentication();

  static bool get _supportedPlatform =>
      Platform.isAndroid ||
      Platform.isIOS ||
      Platform.isMacOS ||
      Platform.isWindows;

  @override
  Future<bool> available() async {
    if (!_supportedPlatform) return false;
    try {
      return await _auth.isDeviceSupported() &&
          (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (e) {
      debugPrint('Biometrics unavailable: $e');
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
    } catch (e) {
      debugPrint('Biometric unlock failed: $e');
      return false;
    }
  }
}

/// The app lock (FR-11.11): a code, and optionally the device's biometrics,
/// to open the app and to come back to it after [delay] in the background.
///
/// The code is kept only as a salted PBKDF2-HMAC-SHA256 hash in the
/// platform's secure storage, with the count of wrong codes, so quitting the
/// app does not reset the wait. **The notes are not encrypted**: the lock
/// keeps others from reading the screen, the disk relies on the device's own
/// encryption.
class AppLockService with ChangeNotifier {
  AppLockService({
    LockStore? store,
    Biometrics? biometrics,
    DateTime Function()? clock,
    this.iterations = defaultIterations,
  }) : _store = store ?? SecureLockStore(),
       biometrics = biometrics ?? DeviceBiometrics(),
       _clock = clock ?? DateTime.now;

  /// The lock of the running app, for code that is not under its widget.
  static AppLockService? current;

  static const defaultIterations = 30000;
  static const minCodeLength = 4;
  static const maxCodeLength = 12;

  /// Wrong codes allowed before the app makes the user wait.
  static const freeAttempts = 5;
  static const firstWait = Duration(seconds: 30);
  static const maxWait = Duration(minutes: 15);

  final LockStore _store;
  final Biometrics biometrics;
  final DateTime Function() _clock;
  final int iterations;

  _LockData? _data;
  bool _locked = false;
  bool _biometricsAvailable = false;
  DateTime? _backgroundSince;
  bool _inBackground = false;
  int _holds = 0;

  /// Called after the data was replaced from the lock screen (a backup
  /// restored because the code was forgotten): the home screen reloads.
  VoidCallback? onDataReplaced;

  bool get enabled => _data != null;
  bool get locked => _locked;
  LockDelay get delay => _data?.delay ?? LockDelay.immediately;
  bool get biometricsEnabled => _data?.biometrics ?? false;

  /// Whether this device can unlock with biometrics at all.
  bool get biometricsAvailable => _biometricsAvailable;

  /// Biometrics are offered on the lock screen.
  bool get canUseBiometrics => biometricsEnabled && _biometricsAvailable;

  /// Until when no code is accepted, after too many wrong ones; null when a
  /// code may be typed now.
  DateTime? get waitUntil {
    final until = _data?.waitUntil;
    if (until == null || !until.isAfter(_clock())) return null;
    return until;
  }

  /// Reads the settings; a set lock starts locked.
  Future<void> load() async {
    try {
      final raw = await _store.read();
      _data = raw == null ? null : _LockData.fromJson(jsonDecode(raw));
    } catch (e) {
      debugPrint('Reading the app lock failed: $e');
      _data = null;
    }
    _locked = enabled;
    _biometricsAvailable = await biometrics.available();
    await _applySecureWindow();
    notifyListeners();
  }

  static bool isValidCode(String code) =>
      RegExp(r'^\d+$').hasMatch(code) &&
      code.length >= minCodeLength &&
      code.length <= maxCodeLength;

  /// Turns the lock on with [code], or changes the code when it is on.
  Future<void> setCode(String code) async {
    if (!isValidCode(code)) throw ArgumentError.value(code, 'code');
    final salt = _randomSalt();
    final hash = await _hash(code, salt, iterations);
    final old = _data;
    _data = _LockData(
      salt: salt,
      hash: hash,
      iterations: iterations,
      delay: old?.delay ?? LockDelay.immediately,
      biometrics: old?.biometrics ?? false,
    );
    _locked = false;
    await _save();
  }

  /// Turns the lock off and forgets the code.
  Future<void> disable() async {
    _data = null;
    _locked = false;
    await _store.delete();
    await _applySecureWindow();
    notifyListeners();
  }

  Future<void> setDelay(LockDelay delay) async {
    final data = _data;
    if (data == null) return;
    _data = data.copyWith(delay: delay);
    await _save();
  }

  Future<void> setBiometrics(bool on) async {
    final data = _data;
    if (data == null) return;
    _data = data.copyWith(biometrics: on);
    await _save();
  }

  /// Checks [code] without unlocking: for the settings, which ask for the
  /// current code before changing anything. Wrong codes count as on the lock
  /// screen.
  Future<UnlockResult> check(String code) async {
    final data = _data;
    if (data == null) return UnlockResult.unlocked;
    if (waitUntil != null) return UnlockResult.waiting;
    final hash = await _hash(code, data.salt, data.iterations);
    if (_sameBytes(hash, data.hash)) {
      if (data.failures != 0 || data.waitUntil != null) {
        _data = data.copyWith(failures: 0, clearWait: true);
        await _save();
      }
      return UnlockResult.unlocked;
    }
    final failures = data.failures + 1;
    DateTime? until;
    if (failures >= freeAttempts) {
      // 30 s after the fifth wrong code, then twice as long each time.
      final extra = failures - freeAttempts;
      final seconds = firstWait.inSeconds * pow(2, min(extra, 10));
      until = _clock().add(
        Duration(seconds: min(seconds.toInt(), maxWait.inSeconds)),
      );
    }
    _data = data.copyWith(failures: failures, waitUntil: until);
    await _save();
    return UnlockResult.wrong;
  }

  /// The lock screen's code: unlocks when it is right.
  Future<UnlockResult> unlock(String code) async {
    final result = await check(code);
    if (result == UnlockResult.unlocked) {
      _locked = false;
      notifyListeners();
    }
    return result;
  }

  /// Asks for the device's biometrics; unlocks when they pass.
  Future<bool> unlockWithBiometrics(String reason) async {
    if (!canUseBiometrics || !_locked) return false;
    final ok = await biometrics.authenticate(reason);
    if (ok && _locked) {
      _locked = false;
      notifyListeners();
    }
    return ok;
  }

  /// Locks now (when the lock is on).
  /// Whether something keeps the app from locking now.
  bool get keptUnlocked => _holds > 0;

  /// Keeps the app from locking until the returned callback is called: a
  /// voice note being recorded (FR-9.7) goes on while the screen is off or
  /// the user looks at another app. Once the last hold is released while the
  /// app is in the background, the delay starts from then.
  VoidCallback keepUnlocked() {
    _holds++;
    var released = false;
    return () {
      if (released) return;
      released = true;
      _holds--;
      if (_holds == 0 && _inBackground) {
        _backgroundSince = null;
        onBackground();
      }
    };
  }

  void lock() {
    if (!enabled || _locked) return;
    _locked = true;
    notifyListeners();
  }

  /// The app went to the background.
  void onBackground() {
    _inBackground = true;
    if (!enabled || keptUnlocked) return;
    _backgroundSince ??= _clock();
    if (delay == LockDelay.immediately) lock();
  }

  /// The app came back: it locks if it stayed away at least [delay].
  void onForeground() {
    _inBackground = false;
    final since = _backgroundSince;
    _backgroundSince = null;
    if (!enabled || since == null) return;
    if (_clock().difference(since) >= delay.duration) lock();
  }

  /// The data was replaced by a backup from the lock screen: the lock of the
  /// forgotten code goes, the home screen reloads.
  Future<void> dataReplaced() async {
    await disable();
    onDataReplaced?.call();
  }

  Future<void> _save() async {
    final data = _data;
    if (data == null) {
      await _store.delete();
    } else {
      await _store.write(jsonEncode(data.toJson()));
    }
    await _applySecureWindow();
    notifyListeners();
  }

  static const _secureWindow = MethodChannel('cephal/secure_window');

  /// On Android, hides the app in the recent apps screen while the lock is
  /// on (FLAG_SECURE).
  Future<void> _applySecureWindow() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _secureWindow.invokeMethod('setSecure', enabled);
    } catch (e) {
      debugPrint('Setting the secure window failed: $e');
    }
  }

  static Uint8List _randomSalt() {
    final random = Random.secure();
    return Uint8List.fromList(List.generate(16, (_) => random.nextInt(256)));
  }

  /// PBKDF2-HMAC-SHA256 of [code], away from the UI thread.
  static Future<Uint8List> _hash(String code, Uint8List salt, int iterations) =>
      Isolate.run(() => pbkdf2(utf8.encode(code), salt, iterations, 32));

  /// PBKDF2 (RFC 8018) with HMAC-SHA256.
  @visibleForTesting
  static Uint8List pbkdf2(
    List<int> password,
    List<int> salt,
    int iterations,
    int length,
  ) {
    final hmac = Hmac(sha256, password);
    final out = BytesBuilder();
    for (var block = 1; out.length < length; block++) {
      final counter = [
        (block >> 24) & 0xff,
        (block >> 16) & 0xff,
        (block >> 8) & 0xff,
        block & 0xff,
      ];
      var u = hmac.convert([...salt, ...counter]).bytes;
      final t = List<int>.of(u);
      for (var i = 1; i < iterations; i++) {
        u = hmac.convert(u).bytes;
        for (var j = 0; j < t.length; j++) {
          t[j] ^= u[j];
        }
      }
      out.add(t);
    }
    return Uint8List.fromList(out.takeBytes().sublist(0, length));
  }

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}

class _LockData {
  const _LockData({
    required this.salt,
    required this.hash,
    required this.iterations,
    required this.delay,
    required this.biometrics,
    this.failures = 0,
    this.waitUntil,
  });

  final Uint8List salt;
  final Uint8List hash;
  final int iterations;
  final LockDelay delay;
  final bool biometrics;
  final int failures;
  final DateTime? waitUntil;

  _LockData copyWith({
    LockDelay? delay,
    bool? biometrics,
    int? failures,
    DateTime? waitUntil,
    bool clearWait = false,
  }) => _LockData(
    salt: salt,
    hash: hash,
    iterations: iterations,
    delay: delay ?? this.delay,
    biometrics: biometrics ?? this.biometrics,
    failures: failures ?? this.failures,
    waitUntil: clearWait ? null : (waitUntil ?? this.waitUntil),
  );

  Map<String, Object?> toJson() => {
    'version': 1,
    'salt': base64Encode(salt),
    'hash': base64Encode(hash),
    'iterations': iterations,
    'delay': delay.name,
    'biometrics': biometrics,
    'failures': failures,
    'waitUntil': waitUntil?.millisecondsSinceEpoch,
  };

  factory _LockData.fromJson(Map<String, dynamic> json) => _LockData(
    salt: base64Decode(json['salt'] as String),
    hash: base64Decode(json['hash'] as String),
    iterations: json['iterations'] as int,
    delay: LockDelay.values.asNameMap()[json['delay']] ?? LockDelay.immediately,
    biometrics: json['biometrics'] as bool? ?? false,
    failures: json['failures'] as int? ?? 0,
    waitUntil: json['waitUntil'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(json['waitUntil'] as int),
  );
}
