import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Hides the app from the recent apps screen and from screenshots on Android
/// (FLAG_SECURE), while something asks for it: the app lock (FR-11.11), the
/// vault on screen (FR-11.17).
class SecureWindow {
  SecureWindow._();

  static const _channel = MethodChannel('cephal/secure_window');
  static final _askers = <Object>{};

  static Future<void> set(Object asker, bool secure) async {
    secure ? _askers.add(asker) : _askers.remove(asker);
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('setSecure', _askers.isNotEmpty);
    } catch (e) {
      debugPrint('Setting the secure window failed: $e');
    }
  }
}
