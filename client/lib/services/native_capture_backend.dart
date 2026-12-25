import 'dart:io';

import 'package:Cephal/editor/open_editors.dart';
import 'package:Cephal/services/global_capture.dart';
import 'package:flutter/services.dart';
import 'package:flutter/painting.dart' show Alignment, Rect, Size;
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

/// The real system behind [GlobalCapture] (FR-9.9): `hotkey_manager` for the
/// shortcut (X11 or the GlobalShortcuts portal on Linux), `tray_manager` for
/// the tray icon (a StatusNotifierItem on Linux), `window_manager` for the
/// window.
class NativeCaptureBackend with WindowListener implements CaptureBackend {
  static const trayIconAsset = 'assets/tray/tray_icon.png';

  /// `linux/runner/my_application.cc`.
  static const _commands = MethodChannel('cephal/capture');

  bool _windowReady = false;
  bool _keepRunning = false;
  TrayIcon? _tray;
  MenuItem? _voiceItem;
  // The menu and its items, kept so that their native handles and listeners
  // live as long as the icon.
  final List<Object> _alive = [];

  Future<void> _ensureWindow() async {
    if (_windowReady) return;
    await windowManager.ensureInitialized();
    windowManager.addListener(this);
    _windowReady = true;
  }

  @override
  Future<bool> listenForCommands(
    VoidCallback onCapture, {
    VoidCallback? onVoiceNote,
  }) async {
    if (!Platform.isLinux) return false;
    _commands.setMethodCallHandler((call) async {
      if (call.method == 'capture') onCapture();
      if (call.method == 'voiceNote') onVoiceNote?.call();
    });
    final waiting = await _commands.invokeMethod<bool>('listen') ?? false;
    if (onVoiceNote != null) {
      try {
        // `cephal --voice-note` started the app.
        if (await _commands.invokeMethod<bool>('listenVoice') ?? false) {
          onVoiceNote();
        }
      } on MissingPluginException {
        // An older runner.
      }
    }
    return waiting;
  }

  /// The recorder window's size: the panel and the desktop's title bar.
  static const recorderSize = Size(420, 190);

  // While the window is the recorder's: what to give back.
  Rect? _bounds;
  bool _wasMinimized = false;
  bool _wasMaximized = false;
  bool _wasFullScreen = false;
  bool _wasOnTop = false;
  VoidCallback? _recorderClose;

  @override
  Future<bool> showRecorderWindow({required VoidCallback onClose}) async {
    await _ensureWindow();
    final minimized = await windowManager.isMinimized();
    if (await windowManager.isVisible() && !minimized) return false;
    _wasMinimized = minimized;
    _bounds = await windowManager.getBounds();
    _wasOnTop = await windowManager.isAlwaysOnTop();
    _recorderClose = onClose;
    // Closing it must not quit Cephal: it saves the recording.
    await windowManager.setPreventClose(true);
    if (minimized) await windowManager.restore();
    // A maximised or full screen window keeps its size.
    _wasFullScreen = await windowManager.isFullScreen();
    if (_wasFullScreen) await windowManager.setFullScreen(false);
    _wasMaximized = await windowManager.isMaximized();
    if (_wasMaximized) await windowManager.unmaximize();
    await windowManager.setSize(recorderSize);
    // A corner where the desktop lets apps place their windows (not on
    // Wayland, which places them itself).
    try {
      await windowManager.setAlignment(Alignment.bottomRight);
    } catch (_) {}
    await windowManager.setAlwaysOnTop(true);
    await showWindow();
    return true;
  }

  @override
  Future<void> leaveRecorderWindow({required bool show}) async {
    await _ensureWindow();
    _recorderClose = null;
    final bounds = _bounds;
    _bounds = null;
    if (!show && !_wasMinimized) await windowManager.hide();
    await windowManager.setAlwaysOnTop(_wasOnTop);
    if (bounds != null) await windowManager.setBounds(bounds);
    if (_wasMaximized) await windowManager.maximize();
    if (_wasFullScreen) await windowManager.setFullScreen(true);
    await windowManager.setPreventClose(_keepRunning);
    if (show) {
      await showWindow();
    } else if (_wasMinimized) {
      await windowManager.minimize();
    }
  }

  @override
  Future<void> register(HotKey hotKey, VoidCallback onPressed) =>
      hotKeyManager.register(hotKey, keyDownHandler: (_) => onPressed());

  @override
  Future<void> unregister(HotKey hotKey) => hotKeyManager.unregister(hotKey);

  @override
  Future<void> showWindow() async {
    // On Linux the runner does it: on Wayland a window already shown is
    // only raised and focused once it is shown anew (`present_window`).
    if (Platform.isLinux) {
      try {
        await _commands.invokeMethod<bool>('present');
        return;
      } on MissingPluginException {
        // An older runner: below.
      }
    }
    await _ensureWindow();
    if (await windowManager.isMinimized()) await windowManager.restore();
    await windowManager.show();
    await windowManager.focus();
  }

  @override
  Future<void> setKeepRunning(
    bool on, {
    required TrayLabels labels,
    required VoidCallback onOpen,
    required VoidCallback onNewNote,
    VoidCallback? onVoiceNote,
    String? voiceLabel,
    required VoidCallback onQuit,
  }) async {
    await _ensureWindow();
    _keepRunning = on;
    await windowManager.setPreventClose(on);
    _disposeTray();
    if (!on) return;

    final tray = TrayIcon.create();
    if (tray == null) throw StateError('No tray on this desktop');
    tray.icon = ImageAsset.fromAsset(trayIconAsset);
    tray.setTooltip('Cephal');
    final menu = Menu.create()!;
    for (final (label, action) in [
      (labels.open, onOpen),
      (labels.newNote, onNewNote),
      if (onVoiceNote != null) (voiceLabel ?? labels.voiceNote, onVoiceNote),
      (null, null),
      (labels.quit, onQuit),
    ]) {
      if (label == null) {
        menu.addSeparator();
        continue;
      }
      final item = MenuItem.createWithLabelAndType(label, MenuItemType.normal)!;
      item.addListener((event) {
        if (event is MenuItemClickedEvent) action!();
      });
      if (action == onVoiceNote) _voiceItem = item;
      _alive.add(item);
      menu.addItem(item);
    }
    tray.setContextMenu(menu);
    tray.setContextMenuTrigger(ContextMenuTrigger.rightClicked);
    tray.addListener((event) {
      if (event is TrayIconClickedEvent ||
          event is TrayIconDoubleClickedEvent) {
        onOpen();
      }
    });
    tray.setVisible(true);
    _tray = tray;
    _alive.add(menu);
  }

  @override
  void setVoiceLabel(String label) => _voiceItem?.label = label;

  void _disposeTray() {
    _tray?.dispose();
    _tray = null;
    _voiceItem = null;
    _alive.clear();
  }

  /// Closing the window while Cephal keeps running hides it; the notes open
  /// are saved first.
  @override
  void onWindowClose() {
    final recorderClose = _recorderClose;
    if (recorderClose != null) {
      recorderClose();
      return;
    }
    if (!_keepRunning) return;
    () async {
      await _saveOpenNotes();
      await windowManager.hide();
    }();
  }

  @override
  Future<void> quit() async {
    await _saveOpenNotes();
    _disposeTray();
    await _ensureWindow();
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  static Future<void> _saveOpenNotes() => OpenEditors.saveAll();
}
