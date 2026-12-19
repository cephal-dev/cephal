import 'dart:async';

import 'package:Cephal/components/recorder_panel.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/global_capture.dart';
import 'package:Cephal/voice/background_voice_note.dart';
import 'package:Cephal/voice/voice_recorder.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The recorder panel of a voice note from the tray or its shortcut (FR-9.9).

class _Backend implements CaptureBackend {
  _Backend({required this.hidden});

  final bool hidden;
  final calls = <String>[];

  @override
  Future<void> register(HotKey hotKey, VoidCallback onPressed) async {}
  @override
  Future<void> unregister(HotKey hotKey) async {}
  @override
  Future<void> showWindow() async => calls.add('show');
  @override
  Future<void> setKeepRunning(
    bool on, {
    required TrayLabels labels,
    required VoidCallback onOpen,
    required VoidCallback onNewNote,
    VoidCallback? onVoiceNote,
    String? voiceLabel,
    required VoidCallback onQuit,
  }) async {}
  @override
  void setVoiceLabel(String label) {}
  @override
  Future<void> quit() async {}
  @override
  Future<bool> listenForCommands(
    VoidCallback onCapture, {
    VoidCallback? onVoiceNote,
  }) async => false;
  @override
  Future<bool> showRecorderWindow({required VoidCallback onClose}) async {
    calls.add('recorder window');
    return hidden;
  }

  @override
  Future<void> leaveRecorderWindow({required bool show}) async =>
      calls.add('leave');
}

class _Recorder implements VoiceRecorder {
  final levels = StreamController<double>();
  bool cancelled = false;

  @override
  Future<bool> hasPermission() async => true;
  @override
  Future<Stream<double>> start(String path) async => levels.stream;
  @override
  Future<Duration> stop() async => Duration.zero;
  @override
  Future<void> cancel() async => cancelled = true;
  @override
  void dispose() {}
}

const TrayLabels _labels = (
  open: 'Open',
  newNote: 'New note',
  voiceNote: 'Voice note',
  stopVoiceNote: 'Stop the voice note',
  savingVoiceNote: 'Saving…',
  quit: 'Quit',
);

/// Lets the file work (real) and the panel's changes (in the test's time)
/// run in turn.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
}

void main() {
  late _Recorder recorder;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    recorder = _Recorder();
    VoiceRecorder.create = () => recorder;
  });
  tearDown(() => VoiceRecorder.create = MicrophoneRecorder.new);

  Future<GlobalCapture> open(
    WidgetTester tester, {
    required bool hidden,
  }) async {
    final backend = _Backend(hidden: hidden);
    final capture = GlobalCapture(
      backend: backend,
      labels: () => _labels,
      desktop: true,
      platform: TargetPlatform.linux,
      environment: const {},
      voice: BackgroundVoiceNote(title: (_) => 'Voice note'),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder:
            (context, child) =>
                RecorderPanelLayer(capture: capture, child: child!),
        home: const Scaffold(body: Text('The notes')),
      ),
    );
    await tester.runAsync(() async {
      await capture.toggleVoiceNote();
      recorder.levels.add(0.5);
    });
    await settle(tester);
    return capture;
  }

  testWidgets('alone in its window: the time, the voice, Stop; Esc cancels', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(440, 210);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final capture = await open(tester, hidden: true);

    expect(capture.panel, RecorderPanel.window);
    expect(find.text('0:00'), findsOneWidget);
    expect(find.text('Stop and save'), findsOneWidget);
    expect(find.text('Enter: stop and save · Esc: cancel'), findsOneWidget);
    expect(find.text('The notes'), findsNothing, reason: 'the app is hidden');
    expect(tester.takeException(), isNull, reason: 'it fits');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(recorder.cancelled, isTrue);
    expect(capture.panel, RecorderPanel.hidden);
    expect(find.text('The notes'), findsOneWidget);
  });

  testWidgets('with the window on screen, a card over the app', (tester) async {
    final capture = await open(tester, hidden: false);
    expect(capture.panel, RecorderPanel.inApp);
    expect(find.text('The notes'), findsOneWidget);
    expect(find.text('Stop and save'), findsOneWidget);
    // Enter stays the editor's.
    expect(find.text('Enter: stop and save · Esc: cancel'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(capture.panel, RecorderPanel.hidden);
  });
}
