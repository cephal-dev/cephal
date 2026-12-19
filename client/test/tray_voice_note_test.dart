import 'dart:async';
import 'dart:io';

import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/global_capture.dart';
import 'package:Cephal/voice/background_voice_note.dart';
import 'package:Cephal/voice/transcriber.dart';
import 'package:Cephal/voice/transcript.dart';
import 'package:Cephal/voice/voice_recorder.dart';
import 'package:Cephal/voice/wav.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A voice note recorded from the tray, the window left closed (FR-9.9).

class _Backend implements CaptureBackend {
  VoidCallback? voiceNote;
  VoidCallback? quitItem;
  String? voiceLabel;
  bool? keepRunning;
  final events = <String>[];

  @override
  Future<void> register(HotKey hotKey, VoidCallback onPressed) async {}

  @override
  Future<void> unregister(HotKey hotKey) async {}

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
    voiceNote = onVoiceNote;
    this.voiceLabel = voiceLabel;
    quitItem = onQuit;
  }

  @override
  void setVoiceLabel(String label) => voiceLabel = label;

  @override
  Future<void> quit() async => events.add('quit');

  VoidCallback? voiceCommand;

  @override
  Future<bool> listenForCommands(
    VoidCallback onCapture, {
    VoidCallback? onVoiceNote,
  }) async {
    voiceCommand = onVoiceNote;
    return false;
  }

  /// Whether the app's window is off screen: the recorder then gets one.
  bool windowHidden = true;
  VoidCallback? closeRecorder;
  final recorderWindow = <String>[];

  @override
  Future<bool> showRecorderWindow({required VoidCallback onClose}) async {
    if (!windowHidden) return false;
    closeRecorder = onClose;
    recorderWindow.add('show');
    return true;
  }

  @override
  Future<void> leaveRecorderWindow({required bool show}) async {
    closeRecorder = null;
    recorderWindow.add(show ? 'leave, shown' : 'leave, hidden');
  }
}

class _Recorder implements VoiceRecorder {
  _Recorder({this.allowed = true});

  final bool allowed;
  String? path;
  bool cancelled = false;

  @override
  Future<bool> hasPermission() async => allowed;

  @override
  Future<Stream<double>> start(String path) async {
    this.path = path;
    return const Stream.empty();
  }

  @override
  Future<Duration> stop() async {
    final writer = await WavWriter.open(path!);
    await writer.add(Uint8List(WavFormat.sampleRate * 2));
    await writer.close();
    return const Duration(seconds: 1);
  }

  @override
  Future<void> cancel() async => cancelled = true;

  @override
  void dispose() {}
}

class _Transcriber implements Transcriber {
  _Transcriber({required this.ready});

  final bool ready;
  final heard = Completer<void>();

  @override
  int get downloadBytes => 1;

  @override
  Future<bool> isReady() async => ready;

  @override
  Future<void> download({
    void Function(int received, int total)? onProgress,
  }) async => fail('nothing is downloaded from the tray');

  @override
  Future<void> delete() async {}

  @override
  Future<List<TranscriptSegment>> transcribe(
    String wavPath, {
    void Function(int percent)? onProgress,
  }) async {
    expect(File(wavPath).existsSync(), isTrue);
    return const [
      TranscriptSegment(Duration.zero, Duration(seconds: 1), 'Buy bread.'),
    ];
  }
}

const TrayLabels _labels = (
  open: 'Open',
  newNote: 'New note',
  voiceNote: 'Voice note',
  stopVoiceNote: 'Stop the voice note',
  savingVoiceNote: 'Saving…',
  quit: 'Quit',
);

late Database db;
late Directory dir;

Future<List<String>> _texts() async => [
  for (final row in await db.rawQuery('''
    SELECT c.content AS content FROM block b
    JOIN block_content c ON c.block_id = b.id
    WHERE b.type IN ('heading1', 'paragraph') ORDER BY b.type, b."order"
  '''))
    row['content'] as String,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late _Backend backend;
  late BackgroundVoiceNote voice;
  late GlobalCapture capture;
  late _Recorder recorder;
  final saved = <String>[];

  setUp(() async {
    SharedPreferences.setMockInitialValues({GlobalCapture.trayKey: true});
    dir = await Directory.systemTemp.createTemp('cephal-tray-voice-test-');
    AttachmentStore.instance = AttachmentStore(dir.path);
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: BlockDatabase.schemaVersion,
        onCreate: BlockDatabase.onCreate,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    BlockDatabase.useDatabaseForTesting(db);
    recorder = _Recorder();
    VoiceRecorder.create = () => recorder;
    saved.clear();
    backend = _Backend();
    voice = BackgroundVoiceNote(
      title: (_) => 'Voice note 16 Dec',
      onSaved: saved.add,
    );
    capture = GlobalCapture(
      backend: backend,
      labels: () => _labels,
      desktop: true,
      platform: TargetPlatform.linux,
      environment: const {},
      voice: voice,
    );
    await capture.load();
    await capture.start();
  });

  tearDown(() async {
    Transcriber.current = null;
    VoiceRecorder.create = MicrophoneRecorder.new;
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
    await dir.delete(recursive: true);
  });

  test('the tray records, then saves the transcript in a note', () async {
    Transcriber.current = _Transcriber(ready: true);
    expect(backend.voiceLabel, 'Voice note');

    backend.voiceNote!();
    await _until(() => voice.state != BackgroundVoiceState.idle);
    expect(voice.state, BackgroundVoiceState.recording);
    expect(backend.voiceLabel, 'Stop the voice note');
    expect(backend.events, isEmpty, reason: 'the window stays closed');

    final done = voice.toggle();
    expect(backend.voiceLabel, 'Saving…');
    await done;
    expect(voice.state, BackgroundVoiceState.idle);
    expect(backend.voiceLabel, 'Voice note');
    expect(saved, hasLength(1));
    expect(await _texts(), ['Voice note 16 Dec', 'Buy bread.']);
    final audio = await db.rawQuery(
      "SELECT id FROM block WHERE type = 'audio'",
    );
    expect(audio, hasLength(1));
    expect(File(recorder.path!).existsSync(), isFalse, reason: 'cleaned up');
    expect(backend.events, isEmpty);
  });

  test('without the speech model, the recording is kept alone', () async {
    Transcriber.current = _Transcriber(ready: false);
    await voice.toggle();
    await voice.toggle();
    expect(saved, hasLength(1));
    expect(await _texts(), ['Voice note 16 Dec', '']);
  });

  test('no microphone: nothing starts', () async {
    recorder = _Recorder(allowed: false);
    await voice.toggle();
    expect(voice.state, BackgroundVoiceState.idle);
    expect(backend.voiceLabel, 'Voice note');
  });

  test('the recorder gets a small window, says the note is saved, then goes '
      'away', () async {
    Transcriber.current = _Transcriber(ready: true);
    await capture.toggleVoiceNote();
    await _until(() => capture.panel != RecorderPanel.hidden);
    expect(capture.panel, RecorderPanel.window);
    expect(backend.recorderWindow, ['show']);

    await capture.stopVoiceNote();
    await _until(() => capture.done);
    expect(voice.savedNote, saved.single);
    expect(capture.panel, RecorderPanel.window, reason: 'it says it is saved');

    final opened = <String>[];
    capture.onOpenNote = opened.add;
    await capture.openSavedNote();
    expect(capture.panel, RecorderPanel.hidden);
    expect(backend.recorderWindow, ['show', 'leave, shown']);
    expect(opened, [saved.single]);
  });

  test('the saved recorder goes away by itself; Cancel at once', () async {
    Transcriber.current = _Transcriber(ready: false);
    await capture.toggleVoiceNote();
    await _until(() => capture.panel != RecorderPanel.hidden);
    await capture.toggleVoiceNote();
    await _until(() => capture.done);
    await _until(
      () => capture.panel == RecorderPanel.hidden,
      within: GlobalCapture.doneFor * 2,
    );
    expect(capture.panel, RecorderPanel.hidden);
    expect(backend.recorderWindow, ['show', 'leave, hidden']);

    await capture.toggleVoiceNote();
    await _until(() => capture.panel != RecorderPanel.hidden);
    await capture.cancelVoiceNote();
    await _until(() => capture.panel == RecorderPanel.hidden);
    expect(capture.panel, RecorderPanel.hidden);
    expect(recorder.cancelled, isTrue);
    expect(saved, hasLength(1), reason: 'the cancelled one is not saved');
  });

  test('closing the recorder window saves the recording', () async {
    Transcriber.current = _Transcriber(ready: false);
    backend.voiceCommand!();
    await _until(() => backend.closeRecorder != null);
    backend.closeRecorder!();
    await _until(() => saved.isNotEmpty);
    expect(saved, hasLength(1));
  });

  test('with the window on screen, the recorder is shown inside it', () async {
    Transcriber.current = _Transcriber(ready: false);
    backend.windowHidden = false;
    await capture.toggleVoiceNote();
    await _until(() => capture.panel != RecorderPanel.hidden);
    expect(capture.panel, RecorderPanel.inApp);
    await capture.closeRecorderPanel();
    expect(backend.recorderWindow, isEmpty);
    await capture.cancelVoiceNote();
  });

  test('quitting drops a recording; turning the tray off saves it', () async {
    Transcriber.current = _Transcriber(ready: false);
    await voice.toggle();
    backend.quitItem!();
    await _until(() => backend.events.isNotEmpty);
    expect(recorder.cancelled, isTrue);
    expect(backend.events, ['quit']);
    expect(saved, isEmpty);

    await voice.toggle();
    await capture.setKeepRunning(false);
    await _until(() => saved.isNotEmpty);
    expect(saved, hasLength(1));
  });
}

/// Waits, up to 5 s, until [done] holds. The tray's voice note does real
/// file work (a temporary folder made and deleted), which
/// `pumpEventQueue` does not wait for on a slow disk (#230).
Future<void> _until(
  bool Function() done, {
  Duration within = const Duration(seconds: 5),
}) async {
  final end = DateTime.now().add(within);
  while (!done() && DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}
