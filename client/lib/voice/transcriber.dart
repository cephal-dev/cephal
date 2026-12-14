import 'dart:io';
import 'dart:math' as math;

import 'package:Cephal/semantic/model_store.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/voice/transcript.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:whisper_ggml/whisper_ggml.dart';

/// The speech models the user chooses between (FR-9.7): one is on the
/// device at a time. Both are whisper.cpp's multilingual models, quantised,
/// pinned to one commit of its model page.
enum SpeechModel {
  /// `base` (74 M parameters): quick on a phone, a few mistakes on rare
  /// words and names.
  fast(
    'ggml-base-q5_1.bin',
    'whisper-base-q5_1',
    59707625,
    '422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898',
  ),

  /// `small` (244 M parameters): fewer mistakes, about three times slower.
  accurate(
    'ggml-small-q5_1.bin',
    'whisper-small-q5_1',
    190085487,
    'ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb',
  );

  const SpeechModel(this.file, this.folder, this.bytes, this.sha256);

  /// The model's file, and the folder of `<db dir>/models/` it goes in.
  final String file;
  final String folder;
  final int bytes;
  final String sha256;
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
  static Transcriber Function(SpeechModel model) _create =
      WhisperTranscriber.forApp;
  static Transcriber Function(SpeechModel model) get create => _create;
  static set create(Transcriber Function(SpeechModel model) value) {
    _create = value;
    _byModel.clear();
  }
}

/// whisper.cpp with one of the multilingual [SpeechModel]s. The language is
/// detected.
class WhisperTranscriber implements Transcriber {
  WhisperTranscriber(this._store, {this.model = SpeechModel.fast});

  /// The model in `<db dir>/models/<its folder>/`, next to the semantic
  /// model.
  factory WhisperTranscriber.forApp(SpeechModel model) => WhisperTranscriber(
    store(AttachmentStore.instance.baseDir, model: model),
    model: model,
  );

  final SpeechModel model;

  /// Pinned to one commit of whisper.cpp's model page.
  static ModelStore store(
    String baseDir, {
    SpeechModel model = SpeechModel.fast,
  }) => ModelStore(
    baseDir,
    name: model.folder,
    modelFiles: [
      ModelFile(
        model.file,
        'https://huggingface.co/ggerganov/whisper.cpp/resolve/'
        '5359861c739e955e79d9a303bcbc70fb988958b1/${model.file}',
        model.bytes,
        model.sha256,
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

  @override
  Future<List<TranscriptSegment>> transcribe(
    String wavPath, {
    void Function(int percent)? onProgress,
  }) async {
    // A 16 kHz mono WAV goes straight to whisper.cpp: whisper_ggml (2.14)
    // only converts other files, into a temporary folder of its own.
    final response = await Whisper(
      model: switch (model) {
        SpeechModel.fast => WhisperModel.base,
        SpeechModel.accurate => WhisperModel.small,
      },
    ).transcribe(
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
