import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the global shortcut stands, shown in its settings (FR-9.9).
enum CaptureStatus {
  /// Not a desktop: nothing to register.
  unsupported,

  /// Being registered (on Wayland the desktop may ask the user first).
  registering,

  /// Registered: the shortcut works from any app.
  ready,

  /// The system refused it: taken by another app, or no global shortcuts
  /// on this desktop (Wayland without the GlobalShortcuts portal).
  failed,
}

/// The tray menu's labels, in the language in use.
typedef TrayLabels = ({String open, String newNote, String quit});

/// What the capture needs from the system; a fake one in tests.
abstract class CaptureBackend {
  /// Registers [hotKey] system-wide; throws when the system refuses it.
  Future<void> register(HotKey hotKey, VoidCallback onPressed);

  Future<void> unregister(HotKey hotKey);

  /// Brings the window forward: shown, restored if minimised, focused.
  Future<void> showWindow();

  /// With [on], closing the window hides it and an icon stays in the tray;
  /// [onClose] then runs instead of closing.
  Future<void> setKeepRunning(
    bool on, {
    required TrayLabels labels,
    required VoidCallback onOpen,
    required VoidCallback onNewNote,
    required VoidCallback onQuit,
  });

  /// Closes the app for good.
  Future<void> quit();
}

/// The global capture shortcut (FR-9.9): a system-wide shortcut, Ctrl+Alt+N
/// by default (Cmd+Option+N on macOS), brings Cephal forward on a new Inbox
/// note. An option keeps Cephal in the tray when its window is closed, so the
/// shortcut (and task reminders) keep working.
class GlobalCapture extends ChangeNotifier {
  GlobalCapture({
    required this.backend,
    required this.labels,
    bool? desktop,
    TargetPlatform? platform,
  }) : desktop =
           desktop ??
           (!kIsWeb &&
               (Platform.isLinux || Platform.isMacOS || Platform.isWindows)),
       _platform = platform ?? defaultTargetPlatform;

  /// The one the app uses, set in `main.dart`; null on phones.
  static GlobalCapture? current;

  static const hotKeyKey = 'capture.hotkey';
  static const trayKey = 'capture.tray';

  final CaptureBackend backend;
  final TrayLabels Function() labels;
  final bool desktop;
  final TargetPlatform _platform;

  /// Opens a new Inbox note; set by the home screen.
  VoidCallback? onCapture;

  /// True while the app is locked (FR-11.11): the shortcut then only brings
  /// the window forward, on the lock screen.
  bool Function()? blocked;

  HotKey? _hotKey;
  bool _keepRunning = false;
  CaptureStatus _status = CaptureStatus.unsupported;
  String? _error;
  HotKey? _registered;

  /// Ctrl+Alt+N, Cmd+Option+N on macOS.
  HotKey get defaultHotKey => HotKey(
    identifier: 'cephal-capture',
    key: PhysicalKeyboardKey.keyN,
    modifiers: [
      _platform == TargetPlatform.macOS
          ? HotKeyModifier.meta
          : HotKeyModifier.control,
      HotKeyModifier.alt,
    ],
  );

  HotKey get hotKey => _hotKey ?? defaultHotKey;
  bool get isDefault => _hotKey == null;
  bool get keepRunning => _keepRunning;
  CaptureStatus get status => _status;

  /// Why the shortcut could not be registered, as the system said it.
  String? get error => _error;

  Future<void> load() async {
    if (!desktop) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(hotKeyKey);
      if (saved != null) _hotKey = _decode(saved);
      _keepRunning = prefs.getBool(trayKey) ?? false;
    } catch (e) {
      debugPrint('Capture settings unreadable: $e');
    }
  }

  /// Registers the shortcut, and the tray when it is on.
  Future<void> start() async {
    if (!desktop) return;
    await _register();
    if (_keepRunning) await _applyKeepRunning();
  }

  /// Another shortcut; null goes back to the default. Kept even when the
  /// system refuses it, so the settings show which one failed.
  Future<void> setHotKey(HotKey? value) async {
    if (!desktop) return;
    _hotKey =
        value == null
            ? null
            : HotKey(
              identifier: 'cephal-capture',
              key: value.key,
              modifiers: value.modifiers,
            );
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_hotKey == null) {
        await prefs.remove(hotKeyKey);
      } else {
        await prefs.setString(hotKeyKey, jsonEncode(_hotKey!.toJson()));
      }
    } catch (e) {
      debugPrint('Capture shortcut not saved: $e');
    }
    await _register();
  }

  Future<void> setKeepRunning(bool on) async {
    if (!desktop || on == _keepRunning) return;
    _keepRunning = on;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(trayKey, on);
    } catch (e) {
      debugPrint('Capture tray setting not saved: $e');
    }
    await _applyKeepRunning();
  }

  /// The tray menu's labels follow the language.
  Future<void> refreshLabels() async {
    if (desktop && _keepRunning) await _applyKeepRunning();
  }

  /// The shortcut was pressed: the window comes forward on a new note.
  Future<void> capture() async {
    await backend.showWindow();
    if (blocked?.call() ?? false) return;
    onCapture?.call();
  }

  Future<void> _register() async {
    final previous = _registered;
    _registered = null;
    if (previous != null) {
      try {
        await backend.unregister(previous);
      } catch (e) {
        debugPrint('Capture shortcut not released: $e');
      }
    }
    _status = CaptureStatus.registering;
    _error = null;
    notifyListeners();
    final key = hotKey;
    try {
      await backend.register(key, () => capture());
      _registered = key;
      _status = CaptureStatus.ready;
    } catch (e) {
      _status = CaptureStatus.failed;
      _error = e is PlatformException ? (e.message ?? e.code) : '$e';
      debugPrint('Capture shortcut refused: $e');
    }
    notifyListeners();
  }

  Future<void> _applyKeepRunning() async {
    try {
      await backend.setKeepRunning(
        _keepRunning,
        labels: labels(),
        onOpen: () => backend.showWindow(),
        onNewNote: () => capture(),
        onQuit: () => backend.quit(),
      );
    } catch (e) {
      debugPrint('Tray failed: $e');
    }
  }

  static HotKey? _decode(String saved) {
    try {
      final json = jsonDecode(saved) as Map<String, dynamic>;
      final key = HotKey.fromJson(json);
      return HotKey(
        identifier: 'cephal-capture',
        key: key.key,
        modifiers: key.modifiers,
      );
    } catch (e) {
      debugPrint('Capture shortcut unreadable: $e');
      return null;
    }
  }

  /// The shortcut as the user reads it: "Ctrl+Alt+N", "⌘⌥N" on macOS.
  static String label(HotKey key, {TargetPlatform? platform}) {
    final mac = (platform ?? defaultTargetPlatform) == TargetPlatform.macOS;
    final parts = <String>[
      for (final modifier in [
        HotKeyModifier.control,
        HotKeyModifier.alt,
        HotKeyModifier.shift,
        HotKeyModifier.meta,
      ])
        if (key.modifiers?.contains(modifier) ?? false)
          switch (modifier) {
            HotKeyModifier.control => mac ? '⌃' : 'Ctrl',
            HotKeyModifier.alt => mac ? '⌥' : 'Alt',
            HotKeyModifier.shift => mac ? '⇧' : 'Shift',
            HotKeyModifier.meta => mac ? '⌘' : 'Super',
            _ => modifier.name,
          },
      keyLabel(key.key),
    ];
    return parts.join(mac ? '' : '+');
  }

  static String keyLabel(KeyboardKey key) => key.keyLabel;
}
