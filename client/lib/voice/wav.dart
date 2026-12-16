import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// The format of Cephal's recordings (FR-9.7): mono, 16 kHz, 16-bit PCM,
/// which the speech model reads as it is. About 1.9 MB a minute.
class WavFormat {
  static const sampleRate = 16000;
  static const channels = 1;
  static const bitsPerSample = 16;
  static const bytesPerSecond = sampleRate * channels * bitsPerSample ~/ 8;
  static const headerBytes = 44;

  /// The 44-byte header of a WAV file holding [dataBytes] bytes of samples.
  static Uint8List header(int dataBytes) {
    final b = ByteData(headerBytes);
    void ascii(int at, String s) {
      for (var i = 0; i < s.length; i++) {
        b.setUint8(at + i, s.codeUnitAt(i));
      }
    }

    ascii(0, 'RIFF');
    b.setUint32(4, 36 + dataBytes, Endian.little);
    ascii(8, 'WAVE');
    ascii(12, 'fmt ');
    b.setUint32(16, 16, Endian.little);
    b.setUint16(20, 1, Endian.little); // PCM
    b.setUint16(22, channels, Endian.little);
    b.setUint32(24, sampleRate, Endian.little);
    b.setUint32(28, bytesPerSecond, Endian.little);
    b.setUint16(32, channels * bitsPerSample ~/ 8, Endian.little);
    b.setUint16(34, bitsPerSample, Endian.little);
    ascii(36, 'data');
    b.setUint32(40, dataBytes, Endian.little);
    return b.buffer.asUint8List();
  }
}

/// Writes PCM samples to a WAV file as they arrive; the sizes in the header
/// are written by [close].
class WavWriter {
  WavWriter._(this._file);

  final RandomAccessFile _file;
  int _dataBytes = 0;
  // An odd byte left by a chunk, kept so that samples stay whole.
  int? _odd;

  static Future<WavWriter> open(String path) async {
    final file = await File(path).open(mode: FileMode.write);
    await file.writeFrom(WavFormat.header(0));
    return WavWriter._(file);
  }

  /// How long the samples written so far play.
  Duration get duration =>
      Duration(microseconds: _dataBytes * 1000000 ~/ WavFormat.bytesPerSecond);

  /// Appends [pcm] (16-bit little-endian samples) and returns its level, from
  /// 0 (silence) to 1, for the live wave of the recorder.
  Future<double> add(Uint8List pcm) async {
    var bytes = pcm;
    if (_odd != null) {
      bytes =
          Uint8List(pcm.length + 1)
            ..[0] = _odd!
            ..setRange(1, pcm.length + 1, pcm);
      _odd = null;
    }
    if (bytes.length.isOdd) {
      _odd = bytes.last;
      bytes = Uint8List.sublistView(bytes, 0, bytes.length - 1);
    }
    await _file.writeFrom(bytes);
    _dataBytes += bytes.length;
    return WavAudio.level(bytes);
  }

  /// Writes the header's sizes and closes the file.
  Future<void> close() async {
    await _file.setPosition(0);
    await _file.writeFrom(WavFormat.header(_dataBytes));
    await _file.close();
  }
}

/// What a recording looks like: its length and the peaks drawn as its wave.
class WavAudio {
  const WavAudio(this.duration, this.peaks);

  final Duration duration;

  /// One value per bar, from 0 to 1.
  final List<double> peaks;

  static const _empty = WavAudio(Duration.zero, []);

  /// Reads the file at [path]; a file that is not a 16-bit PCM WAV gives no
  /// duration and no wave.
  static Future<WavAudio> read(String path, {int bars = 64}) async {
    try {
      return parse(await File(path).readAsBytes(), bars: bars);
    } catch (_) {
      return _empty;
    }
  }

  /// [read] on bytes already in memory.
  static WavAudio parse(Uint8List bytes, {int bars = 64}) {
    final data = ByteData.sublistView(bytes);
    String tag(int at) => String.fromCharCodes(bytes.sublist(at, at + 4));
    if (bytes.length < 12 || tag(0) != 'RIFF' || tag(8) != 'WAVE') {
      return _empty;
    }
    var at = 12;
    int? rate, channels, bits;
    while (at + 8 <= bytes.length) {
      final id = tag(at);
      final size = data.getUint32(at + 4, Endian.little);
      final body = at + 8;
      if (id == 'fmt ' && body + 16 <= bytes.length) {
        channels = data.getUint16(body + 2, Endian.little);
        rate = data.getUint32(body + 4, Endian.little);
        bits = data.getUint16(body + 14, Endian.little);
      } else if (id == 'data') {
        if (rate == null || bits != 16 || channels == null || channels == 0) {
          return _empty;
        }
        final end = math.min(bytes.length, body + size) & ~1;
        final samples = samplesOf(Uint8List.sublistView(bytes, body, end));
        final frames = samples.length ~/ channels;
        return WavAudio(
          Duration(microseconds: frames * 1000000 ~/ rate),
          peaksOf(samples, bars),
        );
      }
      at = body + size + (size & 1);
    }
    return _empty;
  }

  /// The loudest sample of each of [bars] equal parts of [samples], from 0
  /// to 1, scaled so that the loudest bar is full.
  static List<double> peaksOf(Int16List samples, int bars) {
    if (samples.isEmpty || bars <= 0) return const [];
    final peaks = List<double>.filled(bars, 0);
    for (var bar = 0; bar < bars; bar++) {
      final from = samples.length * bar ~/ bars;
      final to = math.max(from + 1, samples.length * (bar + 1) ~/ bars);
      var peak = 0;
      for (var i = from; i < to && i < samples.length; i++) {
        final v = samples[i].abs();
        if (v > peak) peak = v;
      }
      peaks[bar] = peak / 32768;
    }
    final top = peaks.reduce(math.max);
    return top == 0 ? peaks : [for (final p in peaks) p / top];
  }

  /// The 16-bit samples of [pcm]; an odd last byte is left out. A view when
  /// [pcm] starts on an even byte of its buffer, a copy otherwise: the
  /// `record` plugin hands chunks at any offset of a larger buffer (#136).
  static Int16List samplesOf(Uint8List pcm) {
    final whole = Uint8List.sublistView(pcm, 0, pcm.length & ~1);
    return whole.offsetInBytes.isEven
        ? Int16List.sublistView(whole)
        : Int16List.sublistView(Uint8List.fromList(whole));
  }

  /// The loudness of [pcm] (16-bit little-endian samples), from 0 to 1.
  static double level(Uint8List pcm) {
    final samples = samplesOf(pcm);
    if (samples.isEmpty) return 0;
    var sum = 0.0;
    for (final s in samples) {
      sum += s * s;
    }
    final rms = math.sqrt(sum / samples.length) / 32768;
    // Speech sits far below full scale: lift it so the wave moves.
    return math.min(1, rms * 4);
  }
}
