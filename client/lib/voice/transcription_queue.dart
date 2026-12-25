import 'dart:async';
import 'dart:convert';

import 'package:Cephal/editor/open_editors.dart';
import 'package:Cephal/semantic/model_store.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/voice/transcriber.dart';
import 'package:Cephal/voice/transcript.dart';
import 'package:Cephal/voice/voice_note_service.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the transcription of a recording stands.
enum TranscriptionPhase { waiting, downloading, transcribing }

/// Why a recording got no text; its row says so and offers to try again.
enum TranscriptionProblem { download, failed, nothingHeard }

/// A recording whose text is being written, or will be.
class TranscriptionJob {
  TranscriptionJob._(
    this.blockId, {
    this.reference,
    required this.download,
    this.starts = 0,
  });

  /// The audio block.
  final String blockId;

  /// Its file; read from the database when null.
  final String? reference;

  /// The user agreed to download the speech model for it.
  final bool download;

  /// How many times the engine was started on it.
  int starts;

  TranscriptionPhase phase = TranscriptionPhase.waiting;

  /// From 0 to 1; null until something is known.
  double? progress;

  final _cancelled = Completer<void>();
}

/// Writes the text of the recordings in the background (FR-9.7), one at a
/// time: the user goes on with the app, leaves the note or closes it. The
/// text goes into the open note, else into the database.
///
/// What is waiting is kept in the preferences of this device: a phone may
/// stop the app meanwhile, and [resume] takes it up again at the next start.
class TranscriptionQueue extends ChangeNotifier {
  TranscriptionQueue();

  static TranscriptionQueue instance = TranscriptionQueue();

  @visibleForTesting
  static const prefsKey = 'voice.transcriptions';

  /// A recording that was started this many times and never ended is left
  /// alone: it may be what stops the app. Its button stays.
  static const maxStarts = 3;

  /// In the order they were asked for.
  final _jobs = <String, TranscriptionJob>{};
  final _problems = <String, (TranscriptionProblem, String?)>{};
  Future<void>? _running;

  TranscriptionJob? jobOf(String blockId) => _jobs[blockId];

  /// Why the last try gave no text, with its cause if there is one.
  (TranscriptionProblem, String?)? problemOf(String blockId) =>
      _problems[blockId];

  /// Ends once nothing is left to transcribe.
  @visibleForTesting
  Future<void> get idle => _running ?? Future.value();

  /// Asks for the text of the audio block [blockId]. With [download], the
  /// speech model is fetched first if it is missing; without it and without
  /// the model, nothing happens.
  void add(String blockId, {String? reference, bool download = false}) {
    if (_jobs.containsKey(blockId)) return;
    _problems.remove(blockId);
    _jobs[blockId] = TranscriptionJob._(
      blockId,
      reference: reference,
      download: download,
    );
    notifyListeners();
    unawaited(_store());
    _run();
  }

  /// Gives up on [blockId]: its recording stays as it is.
  void cancel(String blockId) {
    final job = _jobs.remove(blockId);
    if (job == null) return;
    job._cancelled.complete();
    notifyListeners();
    unawaited(_store());
  }

  /// Takes up what the app left undone when it was last closed.
  Future<void> resume() async {
    final prefs = await SharedPreferences.getInstance();
    for (final entry in prefs.getStringList(prefsKey) ?? const <String>[]) {
      try {
        final json = jsonDecode(entry) as Map<String, Object?>;
        final id = json['id'] as String;
        final starts = json['starts'] as int;
        if (starts >= maxStarts || _jobs.containsKey(id)) continue;
        _jobs[id] = TranscriptionJob._(
          id,
          download: json['download'] as bool,
          starts: starts,
        );
      } catch (e) {
        debugPrint('Reading a waiting transcription failed: $e');
      }
    }
    await _store();
    if (_jobs.isEmpty) return;
    notifyListeners();
    _run();
  }

  /// The writes of the preferences, one after the other: the last one holds
  /// what is waiting now.
  Future<void> _stored = Future.value();

  Future<void> _store() =>
      _stored = _stored.then((_) async {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setStringList(prefsKey, [
            for (final job in _jobs.values)
              jsonEncode({
                'id': job.blockId,
                'download': job.download,
                'starts': job.starts,
              }),
          ]);
        } catch (e) {
          debugPrint('Keeping the waiting transcriptions failed: $e');
        }
      });

  void _run() => _running ??= _work().whenComplete(() => _running = null);

  Future<void> _work() async {
    while (_jobs.isNotEmpty) {
      final job = _jobs.values.first;
      (TranscriptionProblem, String?)? problem;
      try {
        problem = await _transcribe(job);
      } catch (e) {
        debugPrint('Transcription failed: $e');
        problem = (TranscriptionProblem.failed, '$e');
      }
      // Cancelled, and maybe asked for again, meanwhile.
      if (!identical(_jobs[job.blockId], job)) continue;
      _jobs.remove(job.blockId);
      if (problem != null) _problems[job.blockId] = problem;
      notifyListeners();
      await _store();
    }
  }

  void _set(TranscriptionJob job, TranscriptionPhase phase, double? progress) {
    if (job._cancelled.isCompleted) return;
    job
      ..phase = phase
      ..progress = progress;
    notifyListeners();
  }

  Future<(TranscriptionProblem, String?)?> _transcribe(
    TranscriptionJob job,
  ) async {
    final transcriber = Transcriber.current;
    final reference =
        job.reference ?? await VoiceNoteService.referenceOf(job.blockId);
    if (reference == null || !AttachmentStore.instance.has(reference)) {
      return null;
    }
    if (!await transcriber.isReady()) {
      if (!job.download) return null;
      _set(job, TranscriptionPhase.downloading, null);
      try {
        await transcriber.download(
          onProgress:
              (received, total) => _set(
                job,
                TranscriptionPhase.downloading,
                total > 0 ? received / total : null,
              ),
        );
      } on ModelDownloadException catch (e) {
        debugPrint('Speech model download failed: $e');
        return (TranscriptionProblem.download, null);
      }
      if (job._cancelled.isCompleted) return null;
    }

    _set(job, TranscriptionPhase.transcribing, null);
    job.starts++;
    await _store();
    final List<String> paragraphs;
    try {
      paragraphs = Transcript.paragraphs(
        await transcriber.transcribe(
          AttachmentStore.instance.resolve(reference),
          onProgress:
              (percent) =>
                  _set(job, TranscriptionPhase.transcribing, percent / 100),
          cancelled: job._cancelled.future,
        ),
      );
    } on TranscriptionCancelled {
      return null;
    }
    if (job._cancelled.isCompleted) return null;
    if (paragraphs.isEmpty) return (TranscriptionProblem.nothingHeard, null);
    if (!await OpenEditors.addTranscript(job.blockId, paragraphs)) {
      await VoiceNoteService.addTranscript(job.blockId, paragraphs);
    }
    return null;
  }
}
