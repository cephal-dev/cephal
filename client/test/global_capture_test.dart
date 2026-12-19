import 'package:Cephal/components/global_capture_settings.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/global_capture.dart';
import 'package:Cephal/voice/background_voice_note.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The global capture shortcut and the tray (FR-9.9).
class _FakeBackend implements CaptureBackend {
  final registered = <HotKey>[];
  final events = <String>[];
  VoidCallback? pressed;
  Set<PhysicalKeyboardKey> refused = {};
  bool? keepRunning;
  TrayLabels? labels;
  VoidCallback? trayNewNote;
  VoidCallback? trayQuit;

  @override
  Future<void> register(HotKey hotKey, VoidCallback onPressed) async {
    if (refused.contains(hotKey.key)) {
      throw PlatformException(code: 'taken', message: 'Already grabbed');
    }
    registered.add(hotKey);
    pressed = onPressed;
  }

  @override
  Future<void> unregister(HotKey hotKey) async {
    registered.removeWhere((k) => k.key == hotKey.key);
    events.add('unregister ${GlobalCapture.label(hotKey)}');
  }

  @override
  Future<void> showWindow() async => events.add('show');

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
    keepRunning = on;
    this.labels = labels;
    trayNewNote = onNewNote;
    trayVoiceNote = onVoiceNote;
    this.voiceLabel = voiceLabel;
    trayQuit = onQuit;
  }

  VoidCallback? trayVoiceNote;
  String? voiceLabel;

  @override
  void setVoiceLabel(String label) => voiceLabel = label;

  @override
  Future<void> quit() async => events.add('quit');

  bool startedByCommand = false;
  VoidCallback? command;

  @override
  Future<bool> listenForCommands(
    VoidCallback onCapture, {
    VoidCallback? onVoiceNote,
  }) async {
    command = onCapture;
    return startedByCommand;
  }

  @override
  Future<bool> showRecorderWindow({required VoidCallback onClose}) async =>
      false;

  @override
  Future<void> leaveRecorderWindow({required bool show}) async {}
}

const TrayLabels _labels = (
  open: 'Open',
  newNote: 'New note',
  voiceNote: 'Voice note',
  stopVoiceNote: 'Stop the voice note',
  savingVoiceNote: 'Saving…',
  quit: 'Quit',
);

GlobalCapture _capture(
  _FakeBackend backend, {
  TargetPlatform? platform,
  Map<String, String> environment = const {},
  BackgroundVoiceNote? voice,
}) => GlobalCapture(
  environment: environment,
  executable: '/opt/cephal/cephal',
  backend: backend,
  labels: () => _labels,
  desktop: true,
  platform: platform ?? TargetPlatform.linux,
  voice: voice,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Ctrl+Alt+N by default, Cmd+Option+N on macOS', () {
    final linux = _capture(_FakeBackend());
    expect(
      GlobalCapture.label(linux.hotKey, platform: TargetPlatform.linux),
      'Ctrl+Alt+N',
    );
    final mac = _capture(_FakeBackend(), platform: TargetPlatform.macOS);
    expect(
      GlobalCapture.label(mac.hotKey, platform: TargetPlatform.macOS),
      '⌥⌘N',
    );
    expect(mac.hotKey.modifiers, contains(HotKeyModifier.meta));
  });

  test('the shortcut brings the window forward on a new note', () async {
    final backend = _FakeBackend();
    final capture = _capture(backend);
    var notes = 0;
    capture.onCapture = () => notes++;
    await capture.load();
    await capture.start();

    expect(capture.status, CaptureStatus.ready);
    expect(backend.registered.single.key, PhysicalKeyboardKey.keyN);
    backend.pressed!();
    await Future<void>.delayed(Duration.zero);
    expect(backend.events, ['show']);
    expect(notes, 1);

    // Locked (FR-11.11): the window comes forward on the lock screen only.
    capture.blocked = () => true;
    backend.pressed!();
    await Future<void>.delayed(Duration.zero);
    expect(backend.events, ['show', 'show']);
    expect(notes, 1);
  });

  test('a refused shortcut is reported, another one can be chosen', () async {
    final backend = _FakeBackend()..refused = {PhysicalKeyboardKey.keyN};
    final capture = _capture(backend);
    await capture.load();
    await capture.start();
    expect(capture.status, CaptureStatus.failed);
    expect(capture.error, 'Already grabbed');

    await capture.setHotKey(
      HotKey(
        key: PhysicalKeyboardKey.keyJ,
        modifiers: [HotKeyModifier.control, HotKeyModifier.shift],
      ),
    );
    expect(capture.status, CaptureStatus.ready);
    expect(capture.error, isNull);
    expect(capture.isDefault, isFalse);
    expect(
      GlobalCapture.label(capture.hotKey, platform: TargetPlatform.linux),
      'Ctrl+Shift+J',
    );

    // Kept for the next launch.
    final again = _capture(_FakeBackend());
    await again.load();
    expect(again.hotKey.key, PhysicalKeyboardKey.keyJ);
    expect(again.hotKey.modifiers, [
      HotKeyModifier.control,
      HotKeyModifier.shift,
    ]);

    // Back to the default: the old one is released first.
    await capture.setHotKey(null);
    expect(backend.events, contains('unregister Ctrl+Shift+J'));
    expect(capture.isDefault, isTrue);
    expect(capture.status, CaptureStatus.failed);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(GlobalCapture.hotKeyKey), isNull);
  });

  test('cephal --capture brings the window forward on a new note', () async {
    final backend = _FakeBackend()..refused = {PhysicalKeyboardKey.keyN};
    final capture = _capture(backend);
    var notes = 0;
    capture.onCapture = () => notes++;
    await capture.load();
    await capture.start();
    expect(notes, 0);

    backend.command!();
    await Future<void>.delayed(Duration.zero);
    expect(backend.events, ['show']);
    expect(notes, 1);
  });

  test('cephal --capture starting the app waits for the home screen', () async {
    final backend = _FakeBackend()..startedByCommand = true;
    final capture = _capture(backend);
    await capture.load();
    await capture.start();
    expect(backend.events, ['show']);

    var notes = 0;
    capture.onCapture = () => notes++;
    await Future<void>.delayed(Duration.zero);
    expect(notes, 1);

    // Only once.
    capture.onCapture = () => notes++;
    await Future<void>.delayed(Duration.zero);
    expect(notes, 1);
  });

  test('a second shortcut, Ctrl+Alt+V, records a voice note', () async {
    final backend = _FakeBackend()..refused = {PhysicalKeyboardKey.keyV};
    final capture = _capture(
      backend,
      environment: const {'XDG_SESSION_TYPE': 'wayland'},
      voice: BackgroundVoiceNote(title: (_) => 'Voice note'),
    );
    await capture.load();
    await capture.start();
    final voice = capture.voiceShortcut!;
    expect(
      GlobalCapture.label(voice.hotKey, platform: TargetPlatform.linux),
      'Ctrl+Alt+V',
    );
    // Refused alone: the note's shortcut still works.
    expect(voice.status, CaptureStatus.failed);
    expect(capture.status, CaptureStatus.ready);
    expect(capture.voiceFallbackCommand, '/opt/cephal/cephal --voice-note');

    await capture.setShortcut(
      voice,
      HotKey(
        key: PhysicalKeyboardKey.keyR,
        modifiers: [HotKeyModifier.control, HotKeyModifier.shift],
      ),
    );
    expect(voice.status, CaptureStatus.ready);
    expect(backend.registered.map((k) => k.key), [
      PhysicalKeyboardKey.keyN,
      PhysicalKeyboardKey.keyR,
    ]);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(GlobalCapture.voiceHotKeyKey), isNotNull);
    expect(prefs.getString(GlobalCapture.hotKeyKey), isNull);

    final again = _capture(
      _FakeBackend(),
      voice: BackgroundVoiceNote(title: (_) => 'Voice note'),
    );
    await again.load();
    expect(again.voiceShortcut!.hotKey.key, PhysicalKeyboardKey.keyR);
    expect(again.hotKey.key, PhysicalKeyboardKey.keyN);
  });

  test('the command is offered on Linux under Wayland only', () {
    const wayland = {'XDG_SESSION_TYPE': 'wayland'};
    expect(
      _capture(_FakeBackend(), environment: wayland).fallbackCommand,
      '/opt/cephal/cephal --capture',
    );
    expect(
      _capture(
        _FakeBackend(),
        environment: const {'XDG_SESSION_TYPE': 'x11'},
      ).fallbackCommand,
      isNull,
    );
    expect(
      _capture(
        _FakeBackend(),
        platform: TargetPlatform.windows,
        environment: wayland,
      ).fallbackCommand,
      isNull,
    );
  });

  testWidgets('a shortcut refused under Wayland explains the command', (
    tester,
  ) async {
    final backend = _FakeBackend()..refused = {PhysicalKeyboardKey.keyN};
    final capture = _capture(
      backend,
      environment: const {'WAYLAND_DISPLAY': 'wayland-0'},
    );
    await tester.runAsync(() async {
      await capture.load();
      await capture.start();
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: GlobalCaptureSettings(capture: capture)),
      ),
    );
    expect(find.byKey(const ValueKey('capture-fallback')), findsOneWidget);
    expect(find.text('/opt/cephal/cephal --capture'), findsOneWidget);
  });

  test('keeping Cephal in the tray is off by default, then kept', () async {
    final backend = _FakeBackend();
    final capture = _capture(backend);
    var notes = 0;
    capture.onCapture = () => notes++;
    await capture.load();
    await capture.start();
    expect(capture.keepRunning, isFalse);
    expect(backend.keepRunning, isNull);

    await capture.setKeepRunning(true);
    expect(backend.keepRunning, isTrue);
    expect(backend.labels?.quit, 'Quit');
    backend.trayNewNote!();
    await Future<void>.delayed(Duration.zero);
    expect(notes, 1);
    backend.trayQuit!();
    await Future<void>.delayed(Duration.zero);
    expect(backend.events, contains('quit'));

    final next = _FakeBackend();
    final again = _capture(next);
    await again.load();
    await again.start();
    expect(again.keepRunning, isTrue);
    expect(next.keepRunning, isTrue);

    await again.setKeepRunning(false);
    expect(next.keepRunning, isFalse);
  });

  test('nothing on phones', () async {
    final backend = _FakeBackend();
    final capture = GlobalCapture(
      backend: backend,
      labels: () => _labels,
      desktop: false,
    );
    await capture.load();
    await capture.start();
    expect(capture.status, CaptureStatus.unsupported);
    expect(backend.registered, isEmpty);
  });

  testWidgets('the settings show the shortcut, record a new one, the tray', (
    tester,
  ) async {
    final backend = _FakeBackend()..refused = {PhysicalKeyboardKey.keyN};
    final capture = _capture(backend);
    await tester.runAsync(() async {
      await capture.load();
      await capture.start();
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: GlobalCaptureSettings(capture: capture)),
      ),
    );
    expect(find.byKey(const ValueKey('capture-status-failed')), findsOneWidget);
    expect(find.text('Already grabbed'), findsOneWidget);
    expect(find.byKey(const ValueKey('capture-reset')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('capture-change')));
    await tester.pumpAndSettle();
    expect(find.byType(HotKeyRecorderDialog), findsOneWidget);
    // A key alone is not a global shortcut.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.pump();
    expect(find.byType(HotKeyRecorderDialog), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(find.byType(HotKeyRecorderDialog), findsNothing);
    expect(capture.hotKey.key, PhysicalKeyboardKey.keyK);
    expect(capture.status, CaptureStatus.ready);
    expect(find.byKey(const ValueKey('capture-status-ready')), findsOneWidget);
    expect(find.byKey(const ValueKey('capture-reset')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('capture-tray')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(capture.keepRunning, isTrue);
    expect(backend.keepRunning, isTrue);
  });
}
