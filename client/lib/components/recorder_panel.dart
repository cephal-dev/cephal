import 'dart:async';

import 'package:Cephal/components/live_wave.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/global_capture.dart';
import 'package:Cephal/voice/background_voice_note.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The recorder of a voice note started from the tray or its shortcut
/// (FR-9.9), over the whole app (`MaterialApp.builder`): a card at the bottom
/// of the window when the window was on screen, or alone in a small window
/// when it was hidden or minimised. The app below keeps its state.
class RecorderPanelLayer extends StatelessWidget {
  const RecorderPanelLayer({
    super.key,
    required this.capture,
    required this.child,
  });

  /// Null on phones: [child] alone.
  final GlobalCapture? capture;
  final Widget child;

  /// The app is laid out this big while the window is the recorder's, not
  /// squeezed into the small window.
  static const appMinimum = Size(1024, 720);

  @override
  Widget build(BuildContext context) {
    final capture = this.capture;
    if (capture == null || capture.voice == null) return child;
    return ListenableBuilder(
      listenable: capture,
      builder: (context, _) {
        final alone = capture.panel == RecorderPanel.window;
        return Stack(
          fit: StackFit.expand,
          children: [
            // Always the same widgets, so that the app keeps its state.
            Offstage(
              offstage: alone,
              // Its keys go to the recorder, not to the app hidden below.
              child: ExcludeFocus(
                excluding: alone,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    minWidth: alone ? appMinimum.width : null,
                    maxWidth: alone ? appMinimum.width : null,
                    minHeight: alone ? appMinimum.height : null,
                    maxHeight: alone ? appMinimum.height : null,
                    child: child,
                  ),
                ),
              ),
            ),
            if (capture.panel == RecorderPanel.window)
              Material(
                color: Theme.of(context).colorScheme.surface,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: RecorderPanelView(capture: capture, alone: true),
                  ),
                ),
              )
            else if (capture.panel == RecorderPanel.inApp)
              Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Material(
                      elevation: 6,
                      borderRadius: BorderRadius.circular(16),
                      color: Theme.of(context).colorScheme.surfaceContainerHigh,
                      child: RecorderPanelView(capture: capture, alone: false),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The recorder itself: while recording, the time and the voice's wave with
/// Stop and Cancel; then that the note is being written, then saved, with
/// Open.
class RecorderPanelView extends StatefulWidget {
  const RecorderPanelView({
    super.key,
    required this.capture,
    required this.alone,
  });

  final GlobalCapture capture;

  /// Alone in its window: Enter stops and Esc cancels (inside the app the
  /// keys stay the editor's).
  final bool alone;

  @override
  State<RecorderPanelView> createState() => _RecorderPanelViewState();
}

class _RecorderPanelViewState extends State<RecorderPanelView> {
  Timer? _clock;
  final _focus = FocusNode(debugLabel: 'recorder-panel');

  BackgroundVoiceNote get _voice => widget.capture.voice!;

  @override
  void initState() {
    super.initState();
    if (widget.alone) {
      // The route of the app below takes the focus when it can.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
    // The time moves on while recording.
    _clock = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted && _voice.state == BackgroundVoiceState.recording) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    _focus.dispose();
    super.dispose();
  }

  static String _time(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!widget.alone || event is! KeyDownEvent) return KeyEventResult.ignored;
    final capture = widget.capture;
    final key = event.logicalKey;
    final enter =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    if (_voice.state == BackgroundVoiceState.recording) {
      if (enter) {
        unawaited(capture.stopVoiceNote());
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.escape) {
        unawaited(capture.cancelVoiceNote());
        return KeyEventResult.handled;
      }
    } else if (capture.done) {
      if (enter && _voice.savedNote != null) {
        unawaited(capture.openSavedNote());
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.escape || enter) {
        unawaited(capture.closeRecorderPanel());
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final capture = widget.capture;
    final voice = _voice;

    final Widget top;
    Widget? middle;
    final List<Widget> actions;
    String? hint;
    if (voice.state == BackgroundVoiceState.recording) {
      top = Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: scheme.error,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              l10n.recorderRecording,
              style: theme.textTheme.titleMedium,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            _time(voice.elapsed),
            key: const ValueKey('recorder-time'),
            style: theme.textTheme.titleLarge?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      );
      middle = ValueListenableBuilder<List<double>>(
        valueListenable: voice.wave,
        builder: (context, levels, _) => LiveWave(levels: levels, height: 44),
      );
      actions = [
        TextButton(
          key: const ValueKey('recorder-cancel'),
          onPressed: capture.cancelVoiceNote,
          child: Text(l10n.cancel),
        ),
        FilledButton.icon(
          key: const ValueKey('recorder-stop'),
          autofocus: widget.alone,
          onPressed: capture.stopVoiceNote,
          icon: const Icon(Icons.stop),
          label: Text(l10n.recorderStop),
        ),
      ];
      if (widget.alone) hint = l10n.recorderKeys;
    } else if (voice.state == BackgroundVoiceState.saving) {
      top = Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              voice.transcribing
                  ? l10n.voiceTranscribing
                  : l10n.captureTraySavingVoiceNote,
              key: const ValueKey('recorder-saving'),
              style: theme.textTheme.titleMedium,
            ),
          ),
        ],
      );
      actions = const [];
    } else if (voice.failed) {
      top = Row(
        children: [
          Icon(Icons.error_outline, color: scheme.error),
          const SizedBox(width: 12),
          Expanded(child: Text(l10n.voiceSaveFailed)),
        ],
      );
      actions = [
        TextButton(
          onPressed: capture.closeRecorderPanel,
          child: Text(l10n.voiceClose),
        ),
      ];
      if (widget.alone) hint = l10n.recorderCloseKey;
    } else {
      top = Row(
        children: [
          Icon(Icons.check_circle, color: scheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              l10n.recorderSaved,
              key: const ValueKey('recorder-saved'),
              style: theme.textTheme.titleMedium,
            ),
          ),
        ],
      );
      actions = [
        TextButton(
          key: const ValueKey('recorder-close'),
          onPressed: capture.closeRecorderPanel,
          child: Text(l10n.voiceClose),
        ),
        if (voice.savedNote != null)
          FilledButton(
            key: const ValueKey('recorder-open'),
            autofocus: widget.alone,
            onPressed: capture.openSavedNote,
            child: Text(l10n.recorderOpen),
          ),
      ];
      if (widget.alone) {
        hint =
            voice.savedNote != null
                ? l10n.recorderDoneKeys
                : l10n.recorderCloseKey;
      }
    }

    return Focus(
      focusNode: _focus,
      autofocus: widget.alone,
      onKeyEvent: _onKey,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            top,
            if (middle != null) ...[const SizedBox(height: 10), middle],
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 4,
                children: actions,
              ),
            ],
            if (hint != null) ...[
              const SizedBox(height: 6),
              Text(
                hint,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
