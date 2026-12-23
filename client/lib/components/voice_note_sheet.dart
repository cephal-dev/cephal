import 'dart:async';
import 'dart:io';

import 'package:Cephal/components/live_wave.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/semantic/model_store.dart';
import 'package:Cephal/services/app_lock_service.dart';
import 'package:Cephal/services/screen_awake.dart';
import 'package:Cephal/voice/transcriber.dart';
import 'package:Cephal/voice/transcript.dart';
import 'package:Cephal/voice/transcription_queue.dart';
import 'package:Cephal/voice/voice_note_service.dart';
import 'package:Cephal/voice/voice_recorder.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

enum _Step {
  starting,
  recording,
  askDownload,
  downloading,
  transcribing,
  transcriptionFailed,
}

/// Records a voice note (FR-9.7): a note in the Inbox holding the recording,
/// made as soon as it stops; its text is written in the background
/// ([TranscriptionQueue]). The first time, the speech model is downloaded
/// once the user agrees, in the background too; without it, the note keeps
/// the recording alone.
///
/// With [block], the recording goes into a note that is open instead. With
/// [into], a dictation: the sheet stays until the text is there, since the
/// user waits for it at the caret.
class VoiceNoteSheet extends StatefulWidget {
  const VoiceNoteSheet({
    super.key,
    this.parentId,
    this.inbox = true,
    this.block,
    this.into,
  });

  /// Where the note goes; when null, the Inbox, or the root without [inbox].
  final String? parentId;
  final bool inbox;

  /// Puts the WAV in a note that is open and returns its audio block and
  /// file, null when it could not; the WAV is deleted once it returns.
  final Future<({String audioId, String reference})?> Function(String wavPath)?
  block;

  /// Takes the WAV and its transcript (empty without the speech model) in
  /// place of a new note; the file is deleted once it returns.
  final Future<void> Function(String wavPath, List<String> paragraphs)? into;

  /// Shows the recorder for a note that is open: [block] puts the recording
  /// in it, and its text follows in the background.
  static Future<void> recordBlock(
    BuildContext context,
    Future<({String audioId, String reference})?> Function(String wavPath)
    block,
  ) => showModalBottomSheet<String>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    showDragHandle: true,
    builder: (_) => VoiceNoteSheet(block: block),
  );

  /// Shows the recorder for a dictation: [into] gets the recording and its
  /// text. Returns whether it did, false when the user called it off.
  static Future<bool> recordInto(
    BuildContext context,
    Future<void> Function(String wavPath, List<String> paragraphs) into,
  ) async =>
      await showModalBottomSheet<String>(
        context: context,
        isDismissible: false,
        enableDrag: false,
        showDragHandle: true,
        builder: (_) => VoiceNoteSheet(into: into),
      ) !=
      null;

  /// Shows the recorder; returns the id of the note made, null when the user
  /// called it off or the microphone is refused.
  static Future<String?> record(
    BuildContext context, {
    String? parentId,
    bool inbox = true,
  }) =>
      showModalBottomSheet<String>(
        context: context,
        isDismissible: false,
        enableDrag: false,
        showDragHandle: true,
        builder: (_) => VoiceNoteSheet(parentId: parentId, inbox: inbox),
      );

  @override
  State<VoiceNoteSheet> createState() => VoiceNoteSheetState();
}

class VoiceNoteSheetState extends State<VoiceNoteSheet> {
  final VoiceRecorder _recorder = VoiceRecorder.create();
  _Step _step = _Step.starting;
  String? _path;
  StreamSubscription<double>? _levels;
  final List<double> _wave = [];
  final _clock = Stopwatch();
  Timer? _tick;
  double _progress = 0;
  String? _error;
  bool _stopping = false;

  /// While recording, the app does not lock (FR-11.11) and the screen stays
  /// on: [_hold] and [_release].
  bool _held = false;
  VoidCallback? _keepUnlocked;

  /// Why the transcription failed, shown with Retry and "Keep the audio only".
  String? _failure;

  /// At most this many characters of an error are shown.
  static const failureLength = 400;

  @override
  void initState() {
    super.initState();
    // After the first frame: the strings are read from the context.
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _release();
    _tick?.cancel();
    _levels?.cancel();
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final l10n = AppLocalizations.of(context);
    if (!await _recorder.hasPermission()) {
      if (!mounted) return;
      setState(() => _error = l10n.voiceNoMicrophone);
      return;
    }
    final dir = await Directory.systemTemp.createTemp('cephal-recording-');
    final path =
        _path = p.join(
          dir.path,
          'voice-${DateFormat('yyyyMMdd-HHmmss').format(DateTime.now())}.wav',
        );
    try {
      _hold();
      final levels = await _recorder.start(path);
      if (!mounted) return;
      _levels = levels.listen((level) {
        if (!mounted) return;
        setState(() {
          _wave.add(level);
          if (_wave.length > 60) _wave.removeAt(0);
        });
      });
      _clock.start();
      _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (mounted) setState(() {});
      });
      setState(() => _step = _Step.recording);
    } catch (e) {
      _release();
      debugPrint('Recording failed: $e');
      if (mounted) setState(() => _error = l10n.voiceRecordingFailed);
    }
  }

  void _hold() {
    if (_held) return;
    _held = true;
    _keepUnlocked = AppLockService.current?.keepUnlocked();
    ScreenAwake.set(true);
  }

  void _release() {
    if (!_held) return;
    _held = false;
    _keepUnlocked?.call();
    _keepUnlocked = null;
    ScreenAwake.set(false);
  }

  Future<void> _cancel() async {
    _tick?.cancel();
    if (_step == _Step.recording) {
      try {
        await _recorder.cancel();
      } catch (e) {
        // Cancel always closes the sheet (#136).
        debugPrint('Cancelling the recording failed: $e');
      }
    }
    _release();
    await _deleteRecording();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _deleteRecording() async {
    final path = _path;
    if (path == null) return;
    try {
      await Directory(p.dirname(path)).delete(recursive: true);
    } catch (_) {}
  }

  Future<void> _stop() async {
    if (_stopping) return;
    _stopping = true;
    _tick?.cancel();
    _clock.stop();
    try {
      await _recorder.stop();
    } catch (e) {
      _release();
      // Say so rather than stay on the recorder (#136); Close deletes the
      // file.
      debugPrint('Stopping the recording failed: $e');
      await _levels?.cancel();
      if (mounted) {
        setState(() {
          _step = _Step.starting;
          _error = AppLocalizations.of(context).voiceRecordingBroken;
        });
      }
      return;
    }
    _release();
    await _levels?.cancel();
    if (!mounted) return;
    final transcriber = Transcriber.current;
    if (await transcriber.isReady()) {
      return widget.into == null ? _save(transcribe: true) : _transcribe();
    }
    if (mounted) setState(() => _step = _Step.askDownload);
  }

  Future<void> _download() async {
    if (widget.into == null) return _save(transcribe: true, download: true);
    setState(() {
      _step = _Step.downloading;
      _progress = 0;
      _error = null;
    });
    try {
      await Transcriber.current.download(
        onProgress: (received, total) {
          if (mounted) setState(() => _progress = received / total);
        },
      );
    } on ModelDownloadException catch (e) {
      debugPrint('Speech model download failed: $e');
      if (!mounted) return;
      setState(() {
        _step = _Step.askDownload;
        _error = AppLocalizations.of(context).voiceDownloadFailed;
      });
      return;
    }
    await _transcribe();
  }

  Future<void> _transcribe() async {
    setState(() {
      _step = _Step.transcribing;
      _progress = 0;
    });
    final List<String> paragraphs;
    try {
      final segments = await Transcriber.current.transcribe(
        _path!,
        onProgress: (percent) {
          if (mounted) setState(() => _progress = percent / 100);
        },
      );
      paragraphs = Transcript.paragraphs(segments);
    } catch (e) {
      // Said, with its cause: the user tries again or keeps the recording
      // alone; nothing is lost either way.
      debugPrint('Transcription failed: $e');
      final cause = '$e';
      if (mounted) {
        setState(() {
          _step = _Step.transcriptionFailed;
          _failure =
              cause.length > failureLength
                  ? '${cause.substring(0, failureLength)}…'
                  : cause;
        });
      }
      return;
    }
    await _handOver(paragraphs);
  }

  /// Gives a dictation to the editor.
  Future<void> _handOver(List<String> paragraphs) async {
    try {
      await widget.into!(_path!, paragraphs);
      await _deleteRecording();
      if (mounted) Navigator.pop(context, '');
    } catch (e) {
      debugPrint('Adding the recording to the note failed: $e');
      if (mounted) {
        setState(() => _error = AppLocalizations.of(context).voiceSaveFailed);
      }
    }
  }

  /// "Keep the audio only".
  Future<void> _keepAudio() =>
      widget.into == null ? _save() : _handOver(const []);

  /// Saves the recording, in the open note or a new one, closes, and with
  /// [transcribe] leaves its text to the background.
  Future<void> _save({bool transcribe = false, bool download = false}) async {
    final l10n = AppLocalizations.of(context);
    void write(String audioId, [String? reference]) {
      if (!transcribe) return;
      TranscriptionQueue.instance.add(
        audioId,
        reference: reference,
        download: download,
      );
    }

    if (widget.block case final block?) {
      try {
        final made = await block(_path!);
        if (made == null) throw StateError('not added');
        await _deleteRecording();
        write(made.audioId, made.reference);
        if (mounted) Navigator.pop(context, '');
      } catch (e) {
        debugPrint('Adding the recording to the note failed: $e');
        if (mounted) setState(() => _error = l10n.voiceSaveFailed);
      }
      return;
    }
    final locale = Localizations.localeOf(context).toString();
    final now = DateTime.now();
    final title = l10n.voiceNoteTitle(
      '${DateFormat.yMMMd(locale).format(now)} ${DateFormat.Hm(locale).format(now)}',
    );
    try {
      final made = await VoiceNoteService.create(
        wavPath: _path!,
        title: title,
        parentId: widget.parentId,
        inbox: widget.inbox,
      );
      await _deleteRecording();
      write(made.audioId);
      if (mounted) Navigator.pop(context, made.noteId);
    } catch (e) {
      debugPrint('Saving the voice note failed: $e');
      if (mounted) setState(() => _error = l10n.voiceSaveFailed);
    }
  }

  static String _time(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final Widget body;
    final List<Widget> actions;
    if (_error != null && _step != _Step.askDownload) {
      body = Text(_error!, textAlign: TextAlign.center);
      actions = [TextButton(onPressed: _cancel, child: Text(l10n.voiceClose))];
    } else {
      switch (_step) {
        case _Step.starting:
          body = const SizedBox(
            height: 72,
            child: Center(child: CircularProgressIndicator()),
          );
          actions = [TextButton(onPressed: _cancel, child: Text(l10n.cancel))];
        case _Step.recording:
          body = Column(
            children: [
              Text(
                _time(_clock.elapsed),
                key: const ValueKey('voice-time'),
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 12),
              LiveWave(levels: _wave),
            ],
          );
          actions = [
            TextButton(onPressed: _cancel, child: Text(l10n.cancel)),
            FilledButton.icon(
              key: const ValueKey('voice-stop'),
              onPressed: _stop,
              icon: const Icon(Icons.stop),
              label: Text(l10n.voiceStop),
            ),
          ];
        case _Step.askDownload:
          body = Column(
            children: [
              Text(
                l10n.voiceDownloadAsk(
                  (Transcriber.current.downloadBytes / 1000000).toStringAsFixed(
                    0,
                  ),
                ),
                textAlign: TextAlign.center,
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: scheme.error)),
              ],
            ],
          );
          actions = [
            TextButton(
              key: const ValueKey('voice-skip'),
              onPressed: _keepAudio,
              child: Text(l10n.voiceWithoutText),
            ),
            FilledButton(
              key: const ValueKey('voice-download'),
              onPressed: _download,
              child: Text(l10n.voiceDownload),
            ),
          ];
        case _Step.transcriptionFailed:
          body = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.voiceTranscriptionFailed, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              SelectableText(
                _failure ?? '',
                key: const ValueKey('voice-failure'),
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ],
          );
          actions = [
            TextButton(
              key: const ValueKey('voice-keep-audio'),
              onPressed: _keepAudio,
              child: Text(l10n.voiceWithoutText),
            ),
            FilledButton(
              key: const ValueKey('voice-retry'),
              onPressed: _transcribe,
              child: Text(l10n.voiceRetry),
            ),
          ];
        case _Step.downloading || _Step.transcribing:
          body = Column(
            children: [
              Text(
                _step == _Step.downloading
                    ? l10n.voiceDownloading
                    : l10n.voiceTranscribing,
              ),
              const SizedBox(height: 16),
              LinearProgressIndicator(value: _progress == 0 ? null : _progress),
            ],
          );
          actions = const [];
      }
    }

    // Scrolls when the text and the buttons are taller than the sheet.
    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.mic, color: scheme.primary),
                  const SizedBox(width: 10),
                  Text(
                    widget.into == null && widget.block == null
                        ? l10n.voiceNote
                        : l10n.slashVoice,
                    style: theme.textTheme.titleMedium,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              body,
              const SizedBox(height: 20),
              // One above the other when the labels do not fit side by side
              // (a phone in French, #139).
              OverflowBar(
                alignment: MainAxisAlignment.end,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: 8,
                overflowSpacing: 8,
                children: actions,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
