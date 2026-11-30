import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A Ctrl+key (Cmd+key on macOS) shortcut anywhere in the app (FR-4.8,
/// FR-3.19): Ctrl+N for a quick note, and the others of the home screen.
///
/// It listens to the hardware keyboard instead of using `Shortcuts`: those only
/// fire when the focused widget is inside the widget that declares them, so
/// they stop working as soon as focus is elsewhere (after coming back from a
/// note, on a button, in a dialog).
class QuickNoteShortcut {
  /// [key] with Ctrl or Cmd; with [commandOnlyOnMac], Ctrl+[key] is left to the
  /// text fields on macOS (Ctrl+D deletes forward there), only Cmd counts.
  /// [when] can leave the key to the rest of the app (an open note has its
  /// own Ctrl+F); [allowShift] is for keys that need Shift on some layouts.
  QuickNoteShortcut(
    this.onTrigger, {
    this.key = LogicalKeyboardKey.keyN,
    this.commandOnlyOnMac = false,
    this.when,
    this.allowShift = false,
  });

  /// True while the shortcuts must do nothing (the app is locked, FR-11.11).
  static bool Function()? blocked;

  final VoidCallback onTrigger;
  final LogicalKeyboardKey key;
  final bool commandOnlyOnMac;
  final bool Function()? when;
  final bool allowShift;
  bool _attached = false;

  void attach() {
    if (_attached) return;
    _attached = true;
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  void detach() {
    if (!_attached) return;
    _attached = false;
    HardwareKeyboard.instance.removeHandler(_onKey);
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (blocked?.call() ?? false) return false;
    if (event.logicalKey != key) return false;

    final keyboard = HardwareKeyboard.instance;
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    if (commandOnlyOnMac && mac) {
      if (!keyboard.isMetaPressed) return false;
    } else if (!keyboard.isControlPressed && !keyboard.isMetaPressed) {
      return false;
    }
    if ((keyboard.isShiftPressed && !allowShift) || keyboard.isAltPressed) {
      return false;
    }
    if (when != null && !when!()) return false;

    onTrigger();
    return true;
  }
}
