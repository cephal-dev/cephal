import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:Cephal/semantic/model_store.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/voice/transcriber.dart';
import 'package:Cephal/voice/transcript.dart';
import 'package:Cephal/voice/wav.dart';
import 'package:parakeet_ggml/parakeet_ggml.dart';
import 'package:path/path.dart' as p;

/// TranscribePsy2-250M ([SpeechModel]) on the engine of
/// `parakeet_ggml`. The engine gives text without timing: the
/// recording is cut at its pauses ([SpeechChunks]) and each piece keeps
/// its time, which also gives a piece in one language more often when the
/// speaker changes language.
class TranscribePsyTranscriber implements Transcriber {
  TranscribePsyTranscriber(this._store);

  factory TranscribePsyTranscriber.forApp() => TranscribePsyTranscriber(
    SpeechModel.store(AttachmentStore.instance.baseDir),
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
    final modelPath = p.join(_store.directory, SpeechModel.file);
    final threads = math.min(4, Platform.numberOfProcessors);
    final progress = ReceivePort();
    progress.listen((percent) => onProgress?.call(percent as int));
    final send = progress.sendPort;
    try {
      final found = await _inIsolate(modelPath, wavPath, threads, send);
      return [
        for (final (start, end, text) in found)
          TranscriptSegment(
            Duration(microseconds: start),
            Duration(microseconds: end),
            text,
          ),
      ];
    } finally {
      progress.close();
    }
  }

  /// The engine's calls block: the whole job runs in a worker isolate.
  /// Static, so that the closure sent there captures these values only:
  /// the VM keeps the variables of every closure of a function in one
  /// context, and a closure made in [transcribe] would carry `onProgress`,
  /// and with it the caller's widget state, which cannot be sent (#227).
  static Future<List<(int, int, String)>> _inIsolate(
    String modelPath,
    String wavPath,
    int threads,
    SendPort progress,
  ) => Isolate.run(
    () => transcribeFile(
      modelPath,
      wavPath,
      threads: threads,
      progress: progress,
    ),
  );

  /// The pieces of speech of the 16 kHz mono WAV at [wavPath], as (start,
  /// end, text) with times in microseconds; reports its progress to
  /// [progress] in percent. Blocks.
  static List<(int, int, String)> transcribeFile(
    String modelPath,
    String wavPath, {
    int threads = 0,
    SendPort? progress,
  }) {
    final pcm = samplesOfWav(File(wavPath).readAsBytesSync());
    final chunks = SpeechChunks.split(pcm);
    if (chunks.isEmpty) return const [];
    final engine = SpeechEngine.open(modelPath, threads: threads);
    try {
      final found = <(int, int, String)>[];
      var done = 0;
      for (final chunk in chunks) {
        final samples = Float32List(chunk.end - chunk.start);
        for (var i = 0; i < samples.length; i++) {
          samples[i] = pcm[chunk.start + i] / 32768;
        }
        final text = engine.transcribe(samples).trim();
        if (text.isNotEmpty) {
          found.add((
            _micros(chunk.speechStart),
            _micros(chunk.speechEnd),
            text,
          ));
        }
        done += chunk.end - chunk.start;
        progress?.send(done * 100 ~/ pcm.length);
      }
      return found;
    } finally {
      engine.close();
    }
  }

  static int _micros(int sample) => sample * 1000000 ~/ WavFormat.sampleRate;

  /// The samples of a 16-bit PCM WAV, after its `data` chunk's header.
  static Int16List samplesOfWav(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    var at = 12;
    while (at + 8 <= bytes.length) {
      final id = String.fromCharCodes(bytes.sublist(at, at + 4));
      final size = data.getUint32(at + 4, Endian.little);
      final body = at + 8;
      if (id == 'data') {
        final end = math.min(bytes.length, body + size);
        return WavAudio.samplesOf(Uint8List.sublistView(bytes, body, end));
      }
      at = body + size + (size & 1);
    }
    return Int16List(0);
  }
}
