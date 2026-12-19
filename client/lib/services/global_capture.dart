import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:Cephal/voice/background_voice_note.dart';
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

/// The tray menu's labels, in the language in use. The voice note item reads
/// [voiceNote], then [stopVoiceNote] while it records, then [savingVoiceNote]
/// while the recording is transcribed and saved.
typedef TrayLabels =
    ({
      String open,
      String newNote,
      String voiceNote,
      String stopVoiceNote,
      String savingVoiceNote,
      String quit,
    });

/// What the capture needs from the system; a fake one in tests.
abstract class CaptureBackend {
  /// Registers [hotKey] system-wide; throws when the system refuses it.
  Future<void> register(HotKey hotKey, VoidCallback onPressed);

  Future<void> unregister(HotKey hotKey);

  /// Brings the window forward: shown, restored if minimised, focused.
  Future<void> showWindow();

  /// With [on], closing the window hides it and an icon stays in the tray.
  /// Its menu has a voice note item, [voiceLabel], when [onVoiceNote] is
  /// given.
  Future<void> setKeepRunning(
    bool on, {
    required TrayLabels labels,
    required VoidCallback onOpen,
    required VoidCallback onNewNote,
    VoidCallback? onVoiceNote,
    String? voiceLabel,
    required VoidCallback onQuit,
  });

  /// The voice note item of the tray's menu now reads [label].
  void setVoiceLabel(String label);

  /// Closes the app for good.
  Future<void> quit();

  /// Calls [onCapture] each time `cephal --capture` is run while Cephal runs
  /// (Linux), [onVoiceNote] each time `cephal --voice-note` is; true when a
  /// capture is already waiting, the one that started the app (a voice note
  /// waiting is given to [onVoiceNote] at once).
  Future<bool> listenForCommands(
    VoidCallback onCapture, {
    VoidCallback? onVoiceNote,
  });

  /// The recorder panel needs a window while the app's window is off screen
  /// (hidden in the tray, minimised): the window comes back small, above the
  /// others, in a corner where the desktop allows it, and closing it calls
  /// [onClose]. False when the app's window is on screen: the panel is shown
  /// inside it.
  Future<bool> showRecorderWindow({required VoidCallback onClose});

  /// The window gets back its size and place, then goes back where it was
  /// (hidden or minimised), or stays on screen with [show].
  Future<void> leaveRecorderWindow({required bool show});
}

/// Where the recorder panel of a voice note recorded from the tray or the
/// shortcut is shown (FR-9.9).
enum RecorderPanel {
  /// No voice note going on.
  hidden,

  /// Inside the app's window, which was on screen.
  inApp,

  /// Alone in a small window: the app's window was hidden or minimised.
  window,
}

/// One system-wide shortcut of the capture: its key, saved under [prefKey],
/// and whether the system took it.
class CaptureShortcut {
  CaptureShortcut._(this.identifier, this.prefKey, this.defaultKey);

  final String identifier;
  final String prefKey;

  /// The shortcut when none was chosen.
  final HotKey defaultKey;

  HotKey? _custom;
  HotKey? _registered;
  CaptureStatus _status = CaptureStatus.unsupported;
  String? _error;

  HotKey get hotKey => _custom ?? defaultKey;
  bool get isDefault => _custom == null;
  CaptureStatus get status => _status;

  /// Why the shortcut could not be registered, as the system said it.
  String? get error => _error;

  HotKey _named(HotKey key) =>
      HotKey(identifier: identifier, key: key.key, modifiers: key.modifiers);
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
    Map<String, String>? environment,
    String? executable,
    this.voice,
  }) : _environment = environment ?? (kIsWeb ? const {} : Platform.environment),
       _executable = executable,
       desktop =
           desktop ??
           (!kIsWeb &&
               (Platform.isLinux || Platform.isMacOS || Platform.isWindows)),
       _platform = platform ?? defaultTargetPlatform {
    voice?.addListener(_onVoice);
  }

  /// The one the app uses, set in `main.dart`; null on phones.
  static GlobalCapture? current;

  static const hotKeyKey = 'capture.hotkey';
  static const voiceHotKeyKey = 'capture.voiceHotkey';
  static const trayKey = 'capture.tray';

  final CaptureBackend backend;
  final TrayLabels Function() labels;

  /// The voice note recorded from the tray or its shortcut, the window left
  /// closed; none where recording is not offered.
  final BackgroundVoiceNote? voice;
  final bool desktop;
  final TargetPlatform _platform;
  final Map<String, String> _environment;
  final String? _executable;

  VoidCallback? _onCapture;
  bool _waiting = false;

  /// Opens a note by its id; set by the home screen, for the recorder
  /// panel's "Open".
  void Function(String noteId)? onOpenNote;

  /// Opens a new Inbox note; set by the home screen. A capture asked before
  /// that (`cephal --capture` started the app) runs once it is set.
  set onCapture(VoidCallback? open) {
    _onCapture = open;
    if (open == null || !_waiting) return;
    _waiting = false;
    // Not from inside the setter: the home screen is still being set up.
    scheduleMicrotask(() => _onCapture?.call());
  }

  /// The command that captures from a shortcut made in the system's settings,
  /// for the Wayland desktops that give apps no global shortcut (GNOME before
  /// 48); null elsewhere.
  String? get fallbackCommand {
    if (!desktop || _platform != TargetPlatform.linux) return null;
    final wayland =
        _environment['XDG_SESSION_TYPE'] == 'wayland' ||
        (_environment['WAYLAND_DISPLAY']?.isNotEmpty ?? false);
    if (!wayland) return null;
    var path = _executable ?? Platform.resolvedExecutable;
    if (!RegExp(r'^[\w@%+=:,./-]+$').hasMatch(path)) {
      path = "'${path.replaceAll("'", r"'\''")}'";
    }
    return '$path --capture';
  }

  /// The same for the voice note shortcut: `cephal --voice-note`.
  String? get voiceFallbackCommand =>
      fallbackCommand?.replaceFirst(RegExp(r' --capture$'), ' --voice-note');

  /// True while the app is locked (FR-11.11): the shortcut then only brings
  /// the window forward, on the lock screen.
  bool Function()? blocked;

  bool _keepRunning = false;

  HotKey _withModifiers(PhysicalKeyboardKey key, String identifier) => HotKey(
    identifier: identifier,
    key: key,
    modifiers: [
      _platform == TargetPlatform.macOS
          ? HotKeyModifier.meta
          : HotKeyModifier.control,
      HotKeyModifier.alt,
    ],
  );

  /// The shortcut of a new note: Ctrl+Alt+N, Cmd+Option+N on macOS.
  late final CaptureShortcut noteShortcut = CaptureShortcut._(
    'cephal-capture',
    hotKeyKey,
    _withModifiers(PhysicalKeyboardKey.keyN, 'cephal-capture'),
  );

  /// The shortcut of a voice note: Ctrl+Alt+V, Cmd+Option+V on macOS; null
  /// where recording is not offered.
  late final CaptureShortcut? voiceShortcut =
      voice == null
          ? null
          : CaptureShortcut._(
            'cephal-voice-note',
            voiceHotKeyKey,
            _withModifiers(PhysicalKeyboardKey.keyV, 'cephal-voice-note'),
          );

  List<CaptureShortcut> get _shortcuts => [
    noteShortcut,
    if (voiceShortcut != null) voiceShortcut!,
  ];

  HotKey get defaultHotKey => noteShortcut.defaultKey;
  HotKey get hotKey => noteShortcut.hotKey;
  bool get isDefault => noteShortcut.isDefault;
  bool get keepRunning => _keepRunning;
  CaptureStatus get status => noteShortcut.status;

  /// Why the shortcut could not be registered, as the system said it.
  String? get error => noteShortcut.error;

  Future<void> load() async {
    if (!desktop) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final shortcut in _shortcuts) {
        final saved = prefs.getString(shortcut.prefKey);
        if (saved != null) shortcut._custom = _decode(saved, shortcut);
      }
      _keepRunning = prefs.getBool(trayKey) ?? false;
    } catch (e) {
      debugPrint('Capture settings unreadable: $e');
    }
  }

  /// Listens for `cephal --capture`, then registers the shortcut, and the tray
  /// when it is on.
  Future<void> start() async {
    if (!desktop) return;
    // First: the system may take a while to answer about the shortcut.
    await _listen();
    for (final shortcut in _shortcuts) {
      await _register(shortcut);
    }
    if (_keepRunning) await _applyKeepRunning();
  }

  /// Another shortcut for a new note; null goes back to the default. Kept
  /// even when the system refuses it, so the settings show which one failed.
  Future<void> setHotKey(HotKey? value) => setShortcut(noteShortcut, value);

  /// Another key for [shortcut]; null goes back to its default.
  Future<void> setShortcut(CaptureShortcut shortcut, HotKey? value) async {
    if (!desktop) return;
    shortcut._custom = value == null ? null : shortcut._named(value);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (shortcut._custom == null) {
        await prefs.remove(shortcut.prefKey);
      } else {
        await prefs.setString(
          shortcut.prefKey,
          jsonEncode(shortcut._custom!.toJson()),
        );
      }
    } catch (e) {
      debugPrint('Capture shortcut not saved: $e');
    }
    await _register(shortcut);
  }

  Future<void> setKeepRunning(bool on) async {
    if (!desktop || on == _keepRunning) return;
    // The tray's Stop goes with the tray: a recording going on is saved.
    if (!on && voice?.state == BackgroundVoiceState.recording) {
      unawaited(voice!.toggle());
    }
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

  /// The shortcut was pressed, or `cephal --capture` run: the window comes
  /// forward on a new note.
  Future<void> capture() async {
    await backend.showWindow();
    if (blocked?.call() ?? false) return;
    final open = _onCapture;
    if (open == null) {
      _waiting = true;
    } else {
      open();
    }
  }

  Future<void> _listen() async {
    try {
      final waiting = await backend.listenForCommands(
        () => capture(),
        onVoiceNote: voice == null ? null : () => toggleVoiceNote(),
      );
      if (waiting) await capture();
    } catch (e) {
      debugPrint('Capture command not listened to: $e');
    }
  }

  Future<void> _register(CaptureShortcut shortcut) async {
    final previous = shortcut._registered;
    shortcut._registered = null;
    if (previous != null) {
      try {
        await backend.unregister(previous);
      } catch (e) {
        debugPrint('Capture shortcut not released: $e');
      }
    }
    shortcut._status = CaptureStatus.registering;
    shortcut._error = null;
    notifyListeners();
    final key = shortcut.hotKey;
    try {
      await backend.register(
        key,
        shortcut == noteShortcut ? () => capture() : () => toggleVoiceNote(),
      );
      shortcut._registered = key;
      shortcut._status = CaptureStatus.ready;
    } catch (e) {
      shortcut._status = CaptureStatus.failed;
      shortcut._error = e is PlatformException ? (e.message ?? e.code) : '$e';
      debugPrint('Capture shortcut refused: $e');
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // The voice note of the tray and of its shortcut, and its recorder panel
  // ---------------------------------------------------------------------------

  RecorderPanel _panel = RecorderPanel.hidden;
  BackgroundVoiceState _lastVoiceState = BackgroundVoiceState.idle;
  bool _done = false;
  // A panel was asked for and not put away since.
  bool _panelWanted = false;
  Timer? _closeTimer;
  // The panel is being shown or put away: the window is changing.
  Future<void> _panelChange = Future.value();

  /// Where the recorder panel is.
  RecorderPanel get panel => _panel;

  /// The recording is over and saved (or failed): the panel says so, then
  /// goes away by itself after [doneFor].
  bool get done => _done;

  /// How long the panel stays once the note is saved.
  static const doneFor = Duration(seconds: 4);

  /// The shortcut, the tray's item or `cephal --voice-note`: starts a voice
  /// note, or stops the one going on and saves it.
  Future<void> toggleVoiceNote() async {
    final voice = this.voice;
    if (voice == null) return;
    await voice.toggle();
  }

  /// Stop in the panel: the recording is saved.
  Future<void> stopVoiceNote() async {
    if (voice?.state == BackgroundVoiceState.recording) await voice!.toggle();
  }

  /// Cancel in the panel: the recording is dropped.
  Future<void> cancelVoiceNote() async => voice?.cancel();

  /// Open in the panel: the window comes back with the note.
  Future<void> openSavedNote() async {
    final id = voice?.savedNote;
    await closeRecorderPanel(show: true);
    if (id != null && !(blocked?.call() ?? false)) onOpenNote?.call(id);
  }

  /// The panel goes away: its window goes back where it was, or comes back
  /// whole with [show].
  Future<void> closeRecorderPanel({bool show = false}) {
    _closeTimer?.cancel();
    _closeTimer = null;
    _panelWanted = false;
    return _panelChange = _panelChange.then((_) async {
      final was = _panel;
      if (was == RecorderPanel.hidden) {
        if (show) await backend.showWindow();
        return;
      }
      _panel = RecorderPanel.hidden;
      _done = false;
      notifyListeners();
      if (was == RecorderPanel.window) {
        try {
          await backend.leaveRecorderWindow(show: show);
        } catch (e) {
          debugPrint('Recorder window not put away: $e');
        }
      } else if (show) {
        await backend.showWindow();
      }
    });
  }

  void _openPanel() {
    _closeTimer?.cancel();
    _closeTimer = null;
    _done = false;
    _panelWanted = true;
    _panelChange = _panelChange.then((_) async {
      if (_panel != RecorderPanel.hidden) {
        notifyListeners();
        return;
      }
      var alone = false;
      try {
        alone = await backend.showRecorderWindow(
          onClose: () {
            // Its window closed: nothing is lost, the recording is saved.
            if (voice?.state == BackgroundVoiceState.recording) {
              unawaited(voice!.toggle());
            } else {
              unawaited(closeRecorderPanel());
            }
          },
        );
      } catch (e) {
        debugPrint('Recorder window not shown: $e');
      }
      _panel = alone ? RecorderPanel.window : RecorderPanel.inApp;
      notifyListeners();
    });
  }

  void _voiceEnded() {
    if (!_panelWanted) return;
    final voice = this.voice!;
    if (voice.savedNote == null && !voice.failed) {
      // Cancelled, or the microphone refused: nothing to say.
      unawaited(closeRecorderPanel());
      return;
    }
    _done = true;
    notifyListeners();
    _closeTimer?.cancel();
    _closeTimer = Timer(doneFor, () => unawaited(closeRecorderPanel()));
  }

  Future<void> _applyKeepRunning() async {
    try {
      await backend.setKeepRunning(
        _keepRunning,
        labels: labels(),
        onOpen: () => backend.showWindow(),
        onNewNote: () => capture(),
        onVoiceNote: voice == null ? null : () => toggleVoiceNote(),
        voiceLabel: voice == null ? null : _voiceLabel(),
        onQuit: () async {
          await voice?.cancel();
          await backend.quit();
        },
      );
    } catch (e) {
      debugPrint('Tray failed: $e');
    }
  }

  String _voiceLabel() {
    final names = labels();
    return switch (voice!.state) {
      BackgroundVoiceState.idle => names.voiceNote,
      BackgroundVoiceState.recording => names.stopVoiceNote,
      BackgroundVoiceState.saving => names.savingVoiceNote,
    };
  }

  void _onVoice() {
    final state = voice!.state;
    final previous = _lastVoiceState;
    _lastVoiceState = state;
    if (state != previous) {
      if (state == BackgroundVoiceState.recording) {
        _openPanel();
      } else if (state == BackgroundVoiceState.idle) {
        _voiceEnded();
      }
    }
    notifyListeners();
    if (!_keepRunning) return;
    try {
      backend.setVoiceLabel(_voiceLabel());
    } catch (e) {
      debugPrint('Tray voice item not updated: $e');
    }
  }

  static HotKey? _decode(String saved, CaptureShortcut shortcut) {
    try {
      final json = jsonDecode(saved) as Map<String, dynamic>;
      return shortcut._named(HotKey.fromJson(json));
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
