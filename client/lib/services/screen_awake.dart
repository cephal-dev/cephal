import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps the phone's screen on while a voice note is recorded (FR-9.7): the
/// microphone is not used in the background, so a screen turning off would
/// cut the recording. Android sets `FLAG_KEEP_SCREEN_ON` in `MainActivity`,
/// iOS turns the idle timer off in `AppDelegate`; desktops do nothing.
class ScreenAwake {
  static const _channel = MethodChannel('cephal/screen_awake');

  /// Replaced in tests.
  static Future<void> Function(bool on) set = _set;

  static Future<void> _set(bool on) async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    try {
      await _channel.invokeMethod('keepOn', on);
    } catch (e) {
      debugPrint('Keeping the screen on failed: $e');
    }
  }
}
