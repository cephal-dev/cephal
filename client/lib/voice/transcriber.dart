import 'dart:io';
import 'dart:math' as math;

import 'package:Cephal/semantic/model_store.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/voice/transcript.dart';
import 'package:path/path.dart' as p;
import 'package:whisper_ggml/whisper_ggml.dart';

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

  /// The speech of the 16 kHz mono WAV at [wavPath], with its timing.
  /// [language] (`fr`, `en`) is the app's: the speech's own is detected where
  /// the engine can, else it is assumed to be this one.
  Future<List<TranscriptSegment>> transcribe(
    String wavPath, {
    void Function(int percent)? onProgress,
    String? language,
  });

  /// The transcriber of the app; tests put a fake in its place.
  static Transcriber? _current;
  static Transcriber get current => _current ??= WhisperTranscriber.forApp();
  static set current(Transcriber? value) => _current = value;
}

/// whisper.cpp with the multilingual `base` model, quantised (60 MB): good
/// enough in French and English, and quick on a phone. The language is
/// detected.
class WhisperTranscriber implements Transcriber {
  WhisperTranscriber(this._store);

  /// The model in `<db dir>/models/whisper-base-q5_1/`, next to the semantic
  /// model.
  factory WhisperTranscriber.forApp() =>
      WhisperTranscriber(store(AttachmentStore.instance.baseDir));

  static const modelFile = 'ggml-base-q5_1.bin';

  /// Pinned to one commit of whisper.cpp's model page.
  static ModelStore store(String baseDir) => ModelStore(
    baseDir,
    name: 'whisper-base-q5_1',
    modelFiles: const [
      ModelFile(
        modelFile,
        'https://huggingface.co/ggerganov/whisper.cpp/resolve/'
            '5359861c739e955e79d9a303bcbc70fb988958b1/$modelFile',
        59707625,
        '422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898',
      ),
    ],
  );

  final ModelStore _store;

  @override
  int get downloadBytes => _store.totalBytes;

  @override
  Future<bool> isReady() => _store.isInstalled();

  @override
  Future<void> download({void Function(int received, int total)? onProgress}) =>
      _store.download(onProgress: onProgress);

  @override
  Future<void> delete() => _store.delete();

  /// What whisper_ggml is asked for. Its iOS and macOS code refuses `auto`
  /// ("unknown language", whisper_ggml 2.10.0; Android, Linux and Windows
  /// detect the language), so there the app's language is used.
  static String languageFor(String? appLanguage, {required bool apple}) =>
      apple ? (appLanguage ?? 'en') : 'auto';

  @override
  Future<List<TranscriptSegment>> transcribe(
    String wavPath, {
    void Function(int percent)? onProgress,
    String? language,
  }) async {
    // whisper_ggml writes a converted copy next to its input: work on a copy
    // in a folder of our own, never in the attachments.
    final work = await Directory.systemTemp.createTemp('cephal-voice-');
    try {
      final input = await File(wavPath).copy(p.join(work.path, 'audio.wav'));
      final response = await const Whisper(model: WhisperModel.base).transcribe(
        transcribeRequest: TranscribeRequest(
          audio: input.path,
          language: languageFor(
            language,
            apple: Platform.isIOS || Platform.isMacOS,
          ),
          threads: math.min(4, Platform.numberOfProcessors),
          suppressNonSpeechTokens: true,
        ),
        modelPath: p.join(_store.directory, modelFile),
        onProgress: onProgress,
      );
      final segments = response.segments;
      if (segments == null || segments.isEmpty) {
        return [
          if (response.text.trim().isNotEmpty)
            TranscriptSegment(Duration.zero, Duration.zero, response.text),
        ];
      }
      return [
        for (final s in segments) TranscriptSegment(s.fromTs, s.toTs, s.text),
      ];
    } finally {
      await work.delete(recursive: true);
    }
  }
}
