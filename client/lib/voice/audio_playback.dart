import 'dart:async';

import 'package:audioplayers/audioplayers.dart';

/// Plays a recording of a note (FR-9.7).
abstract class AudioPlayback {
  Stream<Duration> get position;
  Stream<bool> get playing;

  Future<void> play(String path, {Duration? from});
  Future<void> pause();
  Future<void> seek(Duration to);
  Future<void> dispose();

  /// The player of the app; tests put a fake in its place.
  static AudioPlayback Function() create = SystemAudioPlayback.new;
}

/// The system's player, through `audioplayers` (GStreamer on Linux).
class SystemAudioPlayback implements AudioPlayback {
  final _player = AudioPlayer();

  @override
  Stream<Duration> get position => _player.onPositionChanged;

  @override
  Stream<bool> get playing =>
      _player.onPlayerStateChanged.map((s) => s == PlayerState.playing);

  /// The source is set, then the position, then it plays: the position
  /// given to `play` is not kept by every platform.
  @override
  Future<void> play(String path, {Duration? from}) async {
    await _player.setSource(DeviceFileSource(path));
    if (from != null && from > Duration.zero) await _player.seek(from);
    await _player.resume();
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration to) => _player.seek(to);

  @override
  Future<void> dispose() => _player.dispose();
}
