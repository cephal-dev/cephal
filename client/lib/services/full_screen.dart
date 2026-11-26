import 'package:flutter/foundation.dart';
import 'package:window_manager/window_manager.dart';

/// Full screen on desktop, for the focus mode (FR-3.27). Phones have nothing
/// to do: the app already fills the screen.
class FullScreen {
  FullScreen._();

  static bool get supported =>
      !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.linux ||
        TargetPlatform.macOS ||
        TargetPlatform.windows => true,
        _ => false,
      };

  static bool _ready = false;

  /// Puts the window in full screen, or back. A failure only leaves the
  /// window as it is.
  static Future<void> set(bool on) async {
    if (!supported) return;
    try {
      if (!_ready) {
        await windowManager.ensureInitialized();
        _ready = true;
      }
      await windowManager.setFullScreen(on);
    } catch (e) {
      debugPrint('Full screen failed: $e');
    }
  }
}
