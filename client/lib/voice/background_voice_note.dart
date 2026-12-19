import 'dart:async';
import 'dart:io';

import 'package:Cephal/voice/transcriber.dart';
import 'package:Cephal/voice/transcript.dart';
import 'package:Cephal/voice/voice_note_service.dart';
import 'package:Cephal/voice/voice_recorder.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Where a voice note recorded with no window stands (FR-9.9).
enum BackgroundVoiceState {
  /// Nothing recorded: the next [BackgroundVoiceNote.toggle] starts.
  idle,

  /// Recording: the next [BackgroundVoiceNote.toggle] stops and saves.
  recording,

  /// The recording is being transcribed and saved.
  saving,
}

/// A voice note recorded from the tray or the voice note shortcut (FR-9.9),
/// the window left closed: [toggle] starts the microphone, [toggle] again
/// stops it, then the recording is transcribed when the speech model is there
/// (else kept alone, nothing is downloaded without asking) and saved as a note
/// in the Inbox, as the voice note sheet does (FR-9.7). The small recorder
/// panel (`components/tray_recorder.dart`) shows [wave] and [elapsed].
class BackgroundVoiceNote extends ChangeNotifier {
  BackgroundVoiceNote({required this.title, this.onSaved});

  /// The note's title, in the language in use.
  final String Function(DateTime now) title;

  /// Called with the note's id once it is saved.
  void Function(String noteId)? onSaved;

  VoiceRecorder? _recorder;
  Directory? _folder;
  StreamSubscription<double>? _levels;
  final _clock = Stopwatch();
  BackgroundVoiceState _state = BackgroundVoiceState.idle;
  bool _transcribing = false;
  String? _savedNote;
  bool _failed = false;

  BackgroundVoiceState get state => _state;

  /// The level of the voice in the last seconds, from 0 to 1, newest last.
  final ValueNotifier<List<double>> wave = ValueNotifier(const []);

  /// How long the recording going on, or the last one, has lasted.
  Duration get elapsed => _clock.elapsed;

  /// While saving: the speech model is writing what was said.
  bool get transcribing => _transcribing;

  /// The note the last recording made, until the next one starts.
  String? get savedNote => _savedNote;

  /// The last recording could not be saved.
  bool get failed => _failed;

  static const _waveLength = 120;

  /// Starts a recording, or stops the one going on and saves it. Ignored
  /// while one is being saved.
  Future<void> toggle() async {
    switch (_state) {
      case BackgroundVoiceState.idle:
        await _start();
      case BackgroundVoiceState.recording:
        await _stop();
      case BackgroundVoiceState.saving:
        return;
    }
  }

  void _set(BackgroundVoiceState value) {
    _state = value;
    notifyListeners();
  }

  Future<void> _start() async {
    final recorder = VoiceRecorder.create();
    try {
      if (!await recorder.hasPermission()) {
        debugPrint('Voice note from the tray: no microphone');
        recorder.dispose();
        return;
      }
      final folder = await Directory.systemTemp.createTemp('cephal-recording-');
      _folder = folder;
      _recorder = recorder;
      _savedNote = null;
      _failed = false;
      wave.value = const [];
      _clock
        ..reset()
        ..start();
      _set(BackgroundVoiceState.recording);
      final levels = await recorder.start(p.join(folder.path, 'voice.wav'));
      _levels = levels.listen((level) {
        final next = [...wave.value, level];
        wave.value =
            next.length > _waveLength
                ? next.sublist(next.length - _waveLength)
                : next;
      });
    } catch (e) {
      debugPrint('Voice note from the tray: recording failed: $e');
      await _cleanUp();
      _set(BackgroundVoiceState.idle);
    }
  }

  Future<void> _stop() async {
    final recorder = _recorder!;
    final path = p.join(_folder!.path, 'voice.wav');
    _clock.stop();
    _set(BackgroundVoiceState.saving);
    try {
      await recorder.stop();
      var paragraphs = const <String>[];
      final transcriber = Transcriber.current;
      if (await transcriber.isReady()) {
        _transcribing = true;
        notifyListeners();
        try {
          paragraphs = Transcript.paragraphs(await transcriber.transcribe(path));
        } catch (e) {
          // The recording is kept alone: nothing is lost.
          debugPrint('Voice note from the tray: transcription failed: $e');
        }
      }
      final id = await VoiceNoteService.create(
        wavPath: path,
        title: title(DateTime.now()),
        paragraphs: paragraphs,
      );
      _savedNote = id;
      onSaved?.call(id);
    } catch (e) {
      debugPrint('Voice note from the tray: saving failed: $e');
      _failed = true;
    } finally {
      _transcribing = false;
      await _cleanUp();
      _set(BackgroundVoiceState.idle);
    }
  }

  Future<void> _cleanUp() async {
    await _levels?.cancel();
    _levels = null;
    _clock.stop();
    _recorder?.dispose();
    _recorder = null;
    final folder = _folder;
    _folder = null;
    try {
      await folder?.delete(recursive: true);
    } catch (_) {}
  }

  /// Quitting, or Cancel in the recorder panel: a recording going on is
  /// dropped.
  Future<void> cancel() async {
    if (_state != BackgroundVoiceState.recording) return;
    try {
      await _recorder?.cancel();
    } catch (_) {}
    await _cleanUp();
    _set(BackgroundVoiceState.idle);
  }
}
