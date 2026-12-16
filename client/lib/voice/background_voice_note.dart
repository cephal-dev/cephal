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

/// A voice note recorded from the tray (FR-9.9), the window left closed:
/// [toggle] starts the microphone, [toggle] again stops it, then the
/// recording is transcribed when the speech model is there (else kept alone,
/// nothing is downloaded without asking) and saved as a note in the Inbox,
/// as the voice note sheet does (FR-9.7).
class BackgroundVoiceNote extends ChangeNotifier {
  BackgroundVoiceNote({required this.title, this.onSaved});

  /// The note's title, in the language in use.
  final String Function(DateTime now) title;

  /// Called with the note's id once it is saved.
  void Function(String noteId)? onSaved;

  VoiceRecorder? _recorder;
  Directory? _folder;
  BackgroundVoiceState _state = BackgroundVoiceState.idle;

  BackgroundVoiceState get state => _state;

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
      _set(BackgroundVoiceState.recording);
      await recorder.start(p.join(folder.path, 'voice.wav'));
    } catch (e) {
      debugPrint('Voice note from the tray: recording failed: $e');
      await _cleanUp();
      _set(BackgroundVoiceState.idle);
    }
  }

  Future<void> _stop() async {
    final recorder = _recorder!;
    final path = p.join(_folder!.path, 'voice.wav');
    _set(BackgroundVoiceState.saving);
    try {
      await recorder.stop();
      var paragraphs = const <String>[];
      final transcriber = Transcriber.current;
      if (await transcriber.isReady()) {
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
      onSaved?.call(id);
    } catch (e) {
      debugPrint('Voice note from the tray: saving failed: $e');
    } finally {
      await _cleanUp();
      _set(BackgroundVoiceState.idle);
    }
  }

  Future<void> _cleanUp() async {
    _recorder?.dispose();
    _recorder = null;
    final folder = _folder;
    _folder = null;
    try {
      await folder?.delete(recursive: true);
    } catch (_) {}
  }

  /// Quitting: a recording going on is dropped.
  Future<void> cancel() async {
    if (_state != BackgroundVoiceState.recording) return;
    try {
      await _recorder?.cancel();
    } catch (_) {}
    await _cleanUp();
    _set(BackgroundVoiceState.idle);
  }
}
