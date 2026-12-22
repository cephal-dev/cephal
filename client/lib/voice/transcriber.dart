import 'dart:io';

import 'package:Cephal/semantic/model_store.dart';
import 'package:Cephal/voice/transcribepsy_transcriber.dart';
import 'package:Cephal/voice/transcript.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// The speech model of the voice notes (FR-9.7), pinned to one commit of its
/// download page: TranscribePsy2-250M-EU-sub (Tether, Apache 2.0),
/// quantised, with punctuation and capitals; eight European languages,
/// found by the model. Run by qvac-fabric-speech.cpp through our package
/// `parakeet_ggml`.
class SpeechModel {
  const SpeechModel._();

  static const file = 'transcribepsy2-250m-eu-sub-q5_0-imat.gguf';

  /// The folder of `<db dir>/models/` it goes in.
  static const folder = 'transcribepsy2-250m-eu-sub-q5_0';
  static const bytes = 221505216;
  static const sha256 =
      'a176517cae2ca659a5967fc6be2cbcef3713f7df712eb6e8c50facc065e1911b';

  /// Where [file] is downloaded from, at a pinned commit.
  static const page =
      'https://huggingface.co/qvac/TranscribePsy2-250M-EU-sub-ggufs/resolve/'
      'f1e93df6b578d31f9f48a74b588f3de6c7206cab';

  /// Where the model goes under [baseDir].
  static ModelStore store(String baseDir) => ModelStore(
    baseDir,
    name: folder,
    modelFiles: [ModelFile(file, '$page/$file', bytes, sha256)],
  );

  /// Folders of models the app offered before: Whisper `small` (#206) and
  /// Whisper `base`, which gave way to TranscribePsy2, quicker and more
  /// accurate.
  static const retiredFolders = ['whisper-small-q5_1', 'whisper-base-q5_1'];

  /// The setting that chose between Whisper and TranscribePsy2.
  static const retiredPrefsKey = 'voice.model';

  /// Deletes the [retiredFolders] under [baseDir] and the old choice;
  /// called at startup.
  static Future<void> removeRetired(String baseDir) async {
    for (final folder in retiredFolders) {
      final dir = Directory(p.join(baseDir, 'models', folder));
      try {
        if (await dir.exists()) await dir.delete(recursive: true);
      } on FileSystemException {
        // Tried again at the next start.
      }
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(retiredPrefsKey);
  }
}

/// A transcription was called off while it ran.
class TranscriptionCancelled implements Exception {
  const TranscriptionCancelled();
}

/// Turns a recording into text, on the device (FR-9.7).
abstract class Transcriber {
  /// Whether the speech model is on the device.
  Future<bool> isReady();

  /// The size of the model's download, to tell the user before asking.
  int get downloadBytes;

  /// Fetches the model. Throws [ModelDownloadException].
  Future<void> download({void Function(int received, int total)? onProgress});

  /// Removes the downloaded model; the next voice note asks again.
  Future<void> delete();

  /// The speech of the WAV at [wavPath], with its timing. Once [cancelled]
  /// completes, it stops at the next pause of the recording and throws
  /// [TranscriptionCancelled].
  Future<List<TranscriptSegment>> transcribe(
    String wavPath, {
    void Function(int percent)? onProgress,
    Future<void>? cancelled,
  });

  /// The transcriber of the app. Tests put a fake in its place.
  static Transcriber? _current;
  static Transcriber? _app;
  static Transcriber get current =>
      _current ?? (_app ??= TranscribePsyTranscriber.forApp());
  static set current(Transcriber? value) => _current = value;
}
