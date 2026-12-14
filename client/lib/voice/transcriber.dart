import 'dart:io';
import 'dart:math' as math;

import 'package:Cephal/semantic/model_store.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/voice/transcribepsy_transcriber.dart';
import 'package:Cephal/voice/transcript.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:whisper_ggml/whisper_ggml.dart';

/// The speech models the user chooses between (FR-9.7): one is on the
/// device at a time, pinned to one commit of its download page.
enum SpeechModel {
  /// whisper.cpp's multilingual `base` (74 M parameters), quantised: the
  /// smallest download, a few mistakes on rare words and names. The
  /// language is detected.
  fast(
    'ggml-base-q5_1.bin',
    'whisper-base-q5_1',
    59707625,
    '422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898',
    'https://huggingface.co/ggerganov/whisper.cpp/resolve/'
        '5359861c739e955e79d9a303bcbc70fb988958b1',
  ),

  /// TranscribePsy2-250M-EU-sub (Tether, Apache 2.0), quantised: about a
  /// third of the mistakes of `base` in French and quicker, with
  /// punctuation and capitals; eight European languages, found by the
  /// model. Run by qvac-fabric-speech.cpp through our package `parakeet_ggml`.
  accurate(
    'transcribepsy2-250m-eu-sub-q5_0-imat.gguf',
    'transcribepsy2-250m-eu-sub-q5_0',
    221505216,
    'a176517cae2ca659a5967fc6be2cbcef3713f7df712eb6e8c50facc065e1911b',
    'https://huggingface.co/qvac/TranscribePsy2-250M-EU-sub-ggufs/resolve/'
        'f1e93df6b578d31f9f48a74b588f3de6c7206cab',
  );

  const SpeechModel(this.file, this.folder, this.bytes, this.sha256, this.page);

  /// The model's file, and the folder of `<db dir>/models/` it goes in.
  final String file;
  final String folder;
  final int bytes;
  final String sha256;

  /// Where [file] is downloaded from, at a pinned commit.
  final String page;

  /// Where the model goes under [baseDir].
  ModelStore store(String baseDir) => ModelStore(
    baseDir,
    name: folder,
    modelFiles: [ModelFile(file, '$page/$file', bytes, sha256)],
  );

  /// Folders of models the app offered before: Whisper `small` (#206)
  /// gave way to TranscribePsy2, quicker and more accurate.
  static const retiredFolders = ['whisper-small-q5_1'];

  /// Deletes the [retiredFolders] under [baseDir]; called at startup.
  static Future<void> removeRetired(String baseDir) async {
    for (final folder in retiredFolders) {
      final dir = Directory(p.join(baseDir, 'models', folder));
      try {
        if (await dir.exists()) await dir.delete(recursive: true);
      } on FileSystemException {
        // Tried again at the next start.
      }
    }
  }
}

/// The speech model chosen, kept in `shared_preferences`; [SpeechModel.fast]
/// until the user chooses.
class SpeechModelChoice {
  SpeechModelChoice._();

  static const prefsKey = 'voice.model';

  static SpeechModel chosen = SpeechModel.fast;

  /// Reads the choice; called once at startup.
  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(prefsKey);
    chosen =
        SpeechModel.values.where((m) => m.name == name).firstOrNull ??
        SpeechModel.fast;
  }

  static Future<void> choose(SpeechModel model) async {
    chosen = model;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsKey, model.name);
  }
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

  /// The speech of the 16 kHz mono WAV at [wavPath], with its timing.
  Future<List<TranscriptSegment>> transcribe(
    String wavPath, {
    void Function(int percent)? onProgress,
  });

  /// The transcriber of the app: the one of the model chosen
  /// ([SpeechModelChoice]). Tests put a fake in its place.
  static Transcriber? _current;
  static Transcriber get current => _current ?? of(SpeechModelChoice.chosen);
  static set current(Transcriber? value) => _current = value;

  /// The transcriber of [model], whether chosen or not: the settings show
  /// both. Tests replace [create].
  static Transcriber of(SpeechModel model) => _byModel[model] ??= create(model);
  static final _byModel = <SpeechModel, Transcriber>{};
  static Transcriber Function(SpeechModel model) _create = forApp;
  static Transcriber forApp(SpeechModel model) => switch (model) {
    SpeechModel.fast => WhisperTranscriber.forApp(model),
    SpeechModel.accurate => TranscribePsyTranscriber.forApp(),
  };
  static Transcriber Function(SpeechModel model) get create => _create;
  static set create(Transcriber Function(SpeechModel model) value) {
    _create = value;
    _byModel.clear();
  }
}

/// whisper.cpp with its multilingual `base` model ([SpeechModel.fast]). The
/// language is detected.
class WhisperTranscriber implements Transcriber {
  WhisperTranscriber(this._store);

  /// The model in `<db dir>/models/<its folder>/`, next to the semantic
  /// model.
  factory WhisperTranscriber.forApp(SpeechModel model) =>
      WhisperTranscriber(model.store(AttachmentStore.instance.baseDir));

  static const model = SpeechModel.fast;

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

  @override
  Future<List<TranscriptSegment>> transcribe(
    String wavPath, {
    void Function(int percent)? onProgress,
  }) async {
    // A 16 kHz mono WAV goes straight to whisper.cpp: whisper_ggml (2.14)
    // only converts other files, into a temporary folder of its own.
    final response = await Whisper(model: WhisperModel.base).transcribe(
      transcribeRequest: TranscribeRequest(
        audio: wavPath,
        language: 'auto',
        threads: math.min(4, Platform.numberOfProcessors),
        suppressNonSpeechTokens: true,
      ),
      modelPath: p.join(_store.directory, model.file),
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
  }
}
