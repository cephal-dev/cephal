import 'dart:async';
import 'dart:typed_data';

import 'package:Cephal/voice/wav.dart';
import 'package:record/record.dart';

/// Records the microphone into a WAV file (FR-9.7).
abstract class VoiceRecorder {
  /// Whether the app may use the microphone; asks the system the first time.
  Future<bool> hasPermission();

  /// Starts recording into [path]; the stream gives the level of the voice,
  /// from 0 to 1, a few times a second.
  Future<Stream<double>> start(String path);

  /// Ends the recording and writes the file; returns its length.
  Future<Duration> stop();

  /// Ends the recording; the caller deletes the file.
  Future<void> cancel();

  void dispose();

  /// The recorder of the app; tests put a fake in its place.
  static VoiceRecorder Function() create = MicrophoneRecorder.new;
}

/// The `record` package, read as a stream of 16 kHz mono samples written to
/// the file by Cephal: the same WAV on every platform, without an encoder.
class MicrophoneRecorder implements VoiceRecorder {
  final _recorder = AudioRecorder();
  WavWriter? _writer;
  StreamSubscription<Uint8List>? _samples;
  Future<void> _pending = Future.value();

  @override
  Future<bool> hasPermission() => _recorder.hasPermission();

  @override
  Future<Stream<double>> start(String path) async {
    final writer = _writer = await WavWriter.open(path);
    final levels = StreamController<double>.broadcast();
    final stream = await _recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: WavFormat.sampleRate,
        numChannels: WavFormat.channels,
      ),
    );
    _samples = stream.listen((chunk) {
      // Chunks are written in order, one after the other.
      _pending = _pending.then((_) async {
        final level = await writer.add(chunk);
        if (!levels.isClosed) levels.add(level);
      });
    }, onDone: levels.close);
    return levels.stream;
  }

  Future<Duration> _finish() async {
    await _recorder.stop();
    await _samples?.cancel();
    _samples = null;
    await _pending;
    final writer = _writer;
    _writer = null;
    if (writer == null) return Duration.zero;
    await writer.close();
    return writer.duration;
  }

  @override
  Future<Duration> stop() => _finish();

  @override
  Future<void> cancel() => _finish();

  @override
  void dispose() => _recorder.dispose();
}
