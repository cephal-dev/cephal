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

  /// The download going on, and who follows it: the settings and a voice
  /// note may ask for the model at the same time, and it has one file.
  Future<void>? _download;
  final _followers = <void Function(int received, int total)>[];

  @override
  Future<void> download({void Function(int received, int total)? onProgress}) {
    if (onProgress != null) _followers.add(onProgress);
    return _download ??= _store
        .download(
          onProgress: (received, total) {
            for (final follower in _followers) {
              follower(received, total);
            }
          },
        )
        .whenComplete(() {
          _download = null;
          _followers.clear();
        });
  }

  @override
  Future<void> delete() => _store.delete();

  @override
  Future<List<TranscriptSegment>> transcribe(
    String wavPath, {
    void Function(int percent)? onProgress,
    Future<void>? cancelled,
  }) async {
    final modelPath = p.join(_store.directory, SpeechModel.file);
    final threads = math.min(4, Platform.numberOfProcessors);
    final progress = ReceivePort();
    // The worker sends where to tell it to stop, then its progress.
    progress.listen((message) {
      if (message is SendPort) {
        cancelled?.then((_) => message.send(null));
      } else {
        onProgress?.call(message as int);
      }
    });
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

  /// The pieces of speech of the WAV at [wavPath], as (start, end, text) with
  /// times in microseconds. [progress] gets a [SendPort] that stops the work
  /// between two pieces, then the progress in percent. Each piece blocks.
  static Future<List<(int, int, String)>> transcribeFile(
    String modelPath,
    String wavPath, {
    int threads = 0,
    SendPort? progress,
  }) async {
    final pcm = samplesOfWav(File(wavPath).readAsBytesSync());
    final chunks = SpeechChunks.split(pcm);
    if (chunks.isEmpty) return const [];
    final stop = ReceivePort();
    var stopped = false;
    stop.listen((_) => stopped = true);
    progress?.send(stop.sendPort);
    final engine = SpeechEngine.open(modelPath, threads: threads);
    try {
      final found = <(int, int, String)>[];
      var done = 0;
      for (final chunk in chunks) {
        // Lets the message to stop come in.
        await Future<void>.delayed(Duration.zero);
        if (stopped) throw const TranscriptionCancelled();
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
      stop.close();
    }
  }

  static int _micros(int sample) => sample * 1000000 ~/ WavFormat.sampleRate;

  /// The samples of a 16-bit PCM WAV, after its `data` chunk's header, in
  /// mono at 16 kHz: a WAV that comes from elsewhere is converted. Throws a
  /// [FormatException] for another kind of WAV.
  static Int16List samplesOfWav(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    var at = 12;
    var channels = WavFormat.channels;
    var rate = WavFormat.sampleRate;
    while (at + 8 <= bytes.length) {
      final id = String.fromCharCodes(bytes.sublist(at, at + 4));
      final size = data.getUint32(at + 4, Endian.little);
      final body = at + 8;
      if (id == 'fmt ' && body + 16 <= bytes.length) {
        channels = data.getUint16(body + 2, Endian.little);
        rate = data.getUint32(body + 4, Endian.little);
        final bits = data.getUint16(body + 14, Endian.little);
        if (bits != WavFormat.bitsPerSample || channels == 0 || rate == 0) {
          throw FormatException('WAV of $bits bits, $channels channels');
        }
      } else if (id == 'data') {
        final end = math.min(bytes.length, body + size);
        return _toSpeech(
          WavAudio.samplesOf(Uint8List.sublistView(bytes, body, end)),
          channels,
          rate,
        );
      }
      at = body + size + (size & 1);
    }
    return Int16List(0);
  }

  /// [samples] in mono at 16 kHz: each new sample is the mean of the ones it
  /// covers, or the nearest one when the rate goes up.
  static Int16List _toSpeech(Int16List samples, int channels, int rate) {
    if (channels == WavFormat.channels && rate == WavFormat.sampleRate) {
      return samples;
    }
    final frames = samples.length ~/ channels;
    final out = Int16List(frames * WavFormat.sampleRate ~/ rate);
    for (var i = 0; i < out.length; i++) {
      final from = i * rate ~/ WavFormat.sampleRate;
      final to = math.min(
        frames,
        math.max(from + 1, (i + 1) * rate ~/ WavFormat.sampleRate),
      );
      var sum = 0;
      for (var k = from * channels; k < to * channels; k++) {
        sum += samples[k];
      }
      out[i] = sum ~/ ((to - from) * channels);
    }
    return out;
  }
}
