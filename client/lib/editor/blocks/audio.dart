import 'dart:async';

import 'package:Cephal/components/attachment_presence.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/voice/audio_playback.dart';
import 'package:Cephal/voice/wav.dart';
import 'package:material_ui/material_ui.dart';

/// The audio block of a voice note (FR-9.7), one line high: a play / pause
/// button, the sound wave, which fills as it plays (a tap or a drag on it
/// goes there, as in any player), the time played and the length, and the
/// cross that removes the block when [onRemove] is set.
class AudioCard extends StatelessWidget {
  const AudioCard({super.key, required this.reference, this.onRemove});

  final String reference;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => AttachmentPresence(
    reference: reference,
    builder:
        (context, state) => switch (state) {
          AttachmentState.here => _AudioPlayer(
            path: AttachmentStore.instance.resolve(reference),
            onRemove: onRemove,
          ),
          AttachmentState.waiting => _Frame(
            onRemove: onRemove,
            child: const WaitingForSync(),
          ),
          AttachmentState.missing => _Frame(
            onRemove: onRemove,
            child: Text(AppLocalizations.of(context).audioMissing),
          ),
        },
  );
}

class _Frame extends StatelessWidget {
  const _Frame({required this.child, this.onRemove});

  final Widget child;
  final VoidCallback? onRemove;

  static const height = 44.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: EdgeInsetsDirectional.fromSTEB(
        4,
        0,
        onRemove == null ? 14 : 2,
        0,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(height / 2),
        border: Border.all(color: scheme.outlineVariant),
      ),
      constraints: const BoxConstraints(minHeight: height),
      child: Row(
        children: [
          Expanded(child: child),
          if (onRemove != null)
            IconButton(
              key: const ValueKey('audio-remove'),
              icon: const Icon(Icons.close, size: 16),
              tooltip: AppLocalizations.of(context).remove,
              padding: EdgeInsets.zero,
              style: const ButtonStyle(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              color: scheme.onSurfaceVariant,
              onPressed: onRemove,
            ),
        ],
      ),
    );
  }
}

class _AudioPlayer extends StatefulWidget {
  const _AudioPlayer({required this.path, this.onRemove});

  final String path;
  final VoidCallback? onRemove;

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

  /// While the finger drags on the wave, the player's own position is not
  /// shown.
  bool _dragging = false;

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
          if (mounted && !_dragging) setState(() => _position = at);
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

  Duration _at(double dx, double width, Duration length) =>
      width <= 0 ? Duration.zero : length * (dx / width).clamp(0.0, 1.0);

  /// Goes to [to]: playing goes on from there, a paused player starts there.
  Future<void> _seek(Duration to) async {
    setState(() => _position = to);
    final player = _player;
    if (player != null && _playing) await player.seek(to);
  }

  static String format(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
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
          onRemove: widget.onRemove,
          child: Row(
            children: [
              IconButton.filled(
                key: const ValueKey('audio-play'),
                tooltip: _playing ? l10n.audioPause : l10n.audioPlay,
                icon: Icon(_playing ? Icons.pause : Icons.play_arrow, size: 20),
                iconSize: 20,
                // The theme's icon colour is made for a light background.
                color: scheme.onPrimary,
                padding: EdgeInsets.zero,
                style: const ButtonStyle(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                constraints: const BoxConstraints.tightFor(
                  width: 34,
                  height: 34,
                ),
                onPressed: () => _toggle(length),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    return GestureDetector(
                      key: const ValueKey('audio-wave'),
                      behavior: HitTestBehavior.opaque,
                      onTapUp:
                          (d) => _seek(_at(d.localPosition.dx, width, length)),
                      onHorizontalDragStart: (d) {
                        _dragging = true;
                        setState(
                          () =>
                              _position = _at(
                                d.localPosition.dx,
                                width,
                                length,
                              ),
                        );
                      },
                      onHorizontalDragUpdate:
                          (d) => setState(
                            () =>
                                _position = _at(
                                  d.localPosition.dx,
                                  width,
                                  length,
                                ),
                          ),
                      onHorizontalDragEnd: (_) {
                        _dragging = false;
                        _seek(_position);
                      },
                      onHorizontalDragCancel: () => _dragging = false,
                      child: SizedBox(
                        height: _Frame.height - 4,
                        child: CustomPaint(
                          size: Size(width, _Frame.height - 4),
                          painter: WavePainter(
                            peaks: audio?.peaks ?? const [],
                            played: played,
                            playedColor: scheme.primary,
                            restColor: scheme.outline.withValues(alpha: 0.5),
                            vertical: 10,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${format(_position)} / ${format(length)}',
                key: const ValueKey('audio-time'),
                style: theme.textTheme.labelMedium?.copyWith(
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
    this.vertical = 0,
  });

  /// Space left free above and below the bars.
  final double vertical;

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
      final room = size.height - 2 * vertical;
      final h = (bars[i] * room).clamp(width, room);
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
