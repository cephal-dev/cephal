import 'dart:async';

import 'package:Cephal/components/attachment_presence.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/voice/audio_playback.dart';
import 'package:Cephal/voice/wav.dart';
import 'package:material_ui/material_ui.dart';

/// The audio block of a voice note (FR-9.7): a play / pause button and the
/// sound wave, which fills as it plays; a tap on the wave goes there.
class AudioCard extends StatelessWidget {
  const AudioCard({super.key, required this.reference});

  final String reference;

  @override
  Widget build(BuildContext context) => AttachmentPresence(
    reference: reference,
    builder:
        (context, state) => switch (state) {
          AttachmentState.here => _AudioPlayer(
            path: AttachmentStore.instance.resolve(reference),
          ),
          AttachmentState.waiting => const _Frame(child: WaitingForSync()),
          AttachmentState.missing => _Frame(
            child: Text(AppLocalizations.of(context).audioMissing),
          ),
        },
  );
}

class _Frame extends StatelessWidget {
  const _Frame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: scheme.outlineVariant),
      ),
      constraints: const BoxConstraints(minHeight: 56),
      alignment: Alignment.centerLeft,
      child: child,
    );
  }
}

class _AudioPlayer extends StatefulWidget {
  const _AudioPlayer({required this.path});

  final String path;

  @override
  State<_AudioPlayer> createState() => _AudioPlayerState();
}

class _AudioPlayerState extends State<_AudioPlayer> {
  static const _bars = 56;

  late Future<WavAudio> _audio = WavAudio.read(widget.path, bars: _bars);
  AudioPlayback? _player;
  final _subscriptions = <StreamSubscription<Object?>>[];
  Duration _position = Duration.zero;
  bool _playing = false;

  @override
  void didUpdateWidget(_AudioPlayer old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) {
      _audio = WavAudio.read(widget.path, bars: _bars);
      _release();
      _position = Duration.zero;
      _playing = false;
    }
  }

  AudioPlayback _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final player = _player = AudioPlayback.create();
    _subscriptions
      ..add(
        player.position.listen((at) {
          if (mounted) setState(() => _position = at);
        }),
      )
      ..add(
        player.playing.listen((on) {
          if (mounted) setState(() => _playing = on);
        }),
      );
    return player;
  }

  void _release() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    _subscriptions.clear();
    _player?.dispose();
    _player = null;
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  Future<void> _toggle(Duration length) async {
    final player = _ensurePlayer();
    if (_playing) {
      await player.pause();
      return;
    }
    // Played to the end: start again.
    final from =
        length > Duration.zero && _position >= length
            ? Duration.zero
            : _position;
    setState(() => _playing = true);
    await player.play(widget.path, from: from);
  }

  Future<void> _seek(double fraction, Duration length) async {
    final to = length * fraction.clamp(0.0, 1.0);
    setState(() => _position = to);
    if (_player != null) await _player!.seek(to);
  }

  static String format(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder<WavAudio>(
      future: _audio,
      builder: (context, snapshot) {
        final audio = snapshot.data;
        final length = audio?.duration ?? Duration.zero;
        final played =
            length == Duration.zero
                ? 0.0
                : (_position.inMilliseconds / length.inMilliseconds).clamp(
                  0.0,
                  1.0,
                );
        return _Frame(
          child: Row(
            children: [
              IconButton.filled(
                key: const ValueKey('audio-play'),
                tooltip: _playing ? l10n.audioPause : l10n.audioPlay,
                icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                onPressed: () => _toggle(length),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: LayoutBuilder(
                  builder:
                      (context, constraints) => GestureDetector(
                        key: const ValueKey('audio-wave'),
                        behavior: HitTestBehavior.opaque,
                        onTapDown:
                            (details) => _seek(
                              details.localPosition.dx / constraints.maxWidth,
                              length,
                            ),
                        child: SizedBox(
                          height: 40,
                          child: CustomPaint(
                            size: Size(constraints.maxWidth, 40),
                            painter: WavePainter(
                              peaks: audio?.peaks ?? const [],
                              played: played,
                              playedColor: scheme.primary,
                              restColor: scheme.outline.withValues(alpha: 0.5),
                            ),
                          ),
                        ),
                      ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                _playing || _position > Duration.zero
                    ? format(_position)
                    : format(length),
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Draws a recording as rounded bars; the part already played in [playedColor].
class WavePainter extends CustomPainter {
  WavePainter({
    required this.peaks,
    required this.played,
    required this.playedColor,
    required this.restColor,
  });

  final List<double> peaks;
  final double played;
  final Color playedColor;
  final Color restColor;

  @override
  void paint(Canvas canvas, Size size) {
    final bars = peaks.isEmpty ? List<double>.filled(40, 0) : peaks;
    final step = size.width / bars.length;
    final width = (step * 0.6).clamp(1.5, 4.0);
    final paint = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < bars.length; i++) {
      final x = step * (i + 0.5);
      final h = (bars[i] * size.height).clamp(width, size.height);
      paint
        ..strokeWidth = width
        ..color = (i + 0.5) / bars.length <= played ? playedColor : restColor;
      canvas.drawLine(
        Offset(x, (size.height - h) / 2),
        Offset(x, (size.height + h) / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(WavePainter old) =>
      old.peaks != peaks ||
      old.played != played ||
      old.playedColor != playedColor ||
      old.restColor != restColor;
}
