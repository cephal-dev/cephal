import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:Cephal/components/voice_note_sheet.dart';
import 'package:Cephal/components/voice_settings.dart';
import 'package:Cephal/editor/blocks/audio.dart';
import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/semantic/model_store.dart';
import 'package:Cephal/services/app_lock_service.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/capture_service.dart';
import 'package:Cephal/services/screen_awake.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/utils/file_kinds.dart';
import 'package:Cephal/voice/audio_playback.dart';
import 'package:Cephal/voice/transcribepsy_transcriber.dart';
import 'package:Cephal/voice/transcriber.dart';
import 'package:Cephal/voice/transcript.dart';
import 'package:Cephal/voice/voice_note_service.dart';
import 'package:Cephal/voice/voice_recorder.dart';
import 'package:Cephal/voice/wav.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Voice notes (FR-9.7): the WAV file, the transcript's paragraphs, the note
/// made, the recorder sheet and the audio block.

/// [seconds] of a 440 Hz tone, as 16-bit little-endian samples.
Uint8List _tone(double seconds, {double volume = 0.5}) {
  final count = (WavFormat.sampleRate * seconds).round();
  final samples = Int16List(count);
  for (var i = 0; i < count; i++) {
    samples[i] =
        (math.sin(2 * math.pi * 440 * i / WavFormat.sampleRate) *
                32767 *
                volume)
            .round();
  }
  return samples.buffer.asUint8List();
}

Future<void> _writeWav(String path, double seconds) async {
  final writer = await WavWriter.open(path);
  await writer.add(_tone(seconds));
  await writer.close();
}

class _NoBiometrics implements Biometrics {
  @override
  Future<bool> available() async => false;

  @override
  Future<bool> authenticate(String reason) async => false;
}

class _FakeRecorder implements VoiceRecorder {
  _FakeRecorder({this.allowed = true, this.fails = false});

  final bool allowed;
  // Stop and cancel throw, as a recording whose chunks could not be written.
  final bool fails;
  String? path;
  final _levels = StreamController<double>.broadcast();

  @override
  Future<bool> hasPermission() async => allowed;

  @override
  Future<Stream<double>> start(String path) async {
    this.path = path;
    return _levels.stream;
  }

  @override
  Future<Duration> stop() async {
    if (fails) throw StateError('chunk not written');
    await _writeWav(path!, 1);
    await _levels.close();
    return const Duration(seconds: 1);
  }

  @override
  Future<void> cancel() async {
    await _levels.close();
    if (fails) throw StateError('chunk not written');
  }

  @override
  void dispose() {}
}

class _FakeTranscriber implements Transcriber {
  _FakeTranscriber({
    this.ready = false,
    this.failures = 0,
    this.bytes = 60000000,
  });

  bool ready;
  final int bytes;

  /// How many transcriptions fail before one works.
  int failures;
  int downloads = 0;
  String? heard;

  @override
  int get downloadBytes => bytes;

  @override
  Future<bool> isReady() async => ready;

  @override
  Future<void> download({
    void Function(int received, int total)? onProgress,
  }) async {
    downloads++;
    onProgress?.call(downloadBytes, downloadBytes);
    ready = true;
  }

  @override
  Future<void> delete() async => ready = false;

  @override
  Future<List<TranscriptSegment>> transcribe(
    String wavPath, {
    void Function(int percent)? onProgress,
  }) async {
    heard = wavPath;
    expect(File(wavPath).existsSync(), isTrue);
    if (failures > 0) {
      failures--;
      throw Exception('symbol not found: request');
    }
    return const [
      TranscriptSegment(Duration.zero, Duration(seconds: 2), ' Buy bread'),
      TranscriptSegment(
        Duration(seconds: 2),
        Duration(seconds: 3),
        'and milk #shopping.',
      ),
      TranscriptSegment(
        Duration(seconds: 6),
        Duration(seconds: 8),
        'Call the plumber.',
      ),
    ];
  }
}

class _FakePlayback implements AudioPlayback {
  final played = <String>[];
  final from = <Duration?>[];
  final seeks = <Duration>[];
  final _position = StreamController<Duration>.broadcast();
  final _playing = StreamController<bool>.broadcast();

  @override
  Stream<Duration> get position => _position.stream;

  @override
  Stream<bool> get playing => _playing.stream;

  @override
  Future<void> play(String path, {Duration? from}) async {
    played.add(path);
    this.from.add(from);
    _playing.add(true);
  }

  @override
  Future<void> pause() async => _playing.add(false);

  @override
  Future<void> seek(Duration to) async => seeks.add(to);

  void at(Duration position) => _position.add(position);

  @override
  Future<void> dispose() async {}
}

late Database db;
late Directory dir;

Future<List<(BlockType, String)>> _childrenOf(String noteId) async {
  final rows = await db.rawQuery(
    'SELECT b.type, c.content FROM block b JOIN block_content c '
    'ON c.block_id = b.id WHERE b.parent_id = ? ORDER BY b."order"',
    [noteId],
  );
  return [
    for (final r in rows)
      (
        BlockType.values.byName(r['type'] as String),
        r['content'] as String? ?? '',
      ),
  ];
}

Widget _app(void Function(String?) onDone) => MaterialApp(
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(
    body: Builder(
      builder:
          (context) => TextButton(
            onPressed: () async => onDone(await VoiceNoteSheet.record(context)),
            child: const Text('record'),
          ),
    ),
  ),
);

Future<void> _settle(
  WidgetTester tester, {
  int rounds = 10,
  Finder? until,
}) async {
  // With [until], waits for it instead (a slow machine, the Windows runner,
  // may need more than the usual rounds for the files to be written).
  for (var i = 0; i < (until == null ? rounds : 200); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    if (until != null && until.evaluate().isNotEmpty) return;
  }
}

/// Lets the sheet finish its work (files, database) until it closes.
Future<void> _untilClosed(WidgetTester tester) async {
  for (
    var i = 0;
    i < 100 && find.byType(VoiceNoteSheet).evaluate().isNotEmpty;
    i++
  ) {
    await _settle(tester, rounds: 1);
  }
  await _settle(tester, rounds: 2);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('cephal-voice-test-');
    AttachmentStore.instance = AttachmentStore(dir.path);
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: BlockDatabase.schemaVersion,
        onCreate: BlockDatabase.onCreate,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    BlockDatabase.useDatabaseForTesting(db);
  });

  tearDown(() async {
    Transcriber.current = null;
    Transcriber.create = Transcriber.forApp;
    SpeechModelChoice.chosen = SpeechModel.fast;
    VoiceRecorder.create = MicrophoneRecorder.new;
    AudioPlayback.create = SystemAudioPlayback.new;
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
    try {
      await dir.delete(recursive: true);
    } on FileSystemException {
      // On Windows a file still read by a widget test (whose I/O never ends in
      // the fake async zone) cannot be deleted: the temporary folder stays.
      if (!Platform.isWindows) rethrow;
    }
  });

  group('WAV', () {
    test('a file written in odd chunks reads back whole', () async {
      final path = '${dir.path}/a.wav';
      final writer = await WavWriter.open(path);
      final pcm = _tone(1.5);
      // Chunks that cut samples in two.
      for (var at = 0; at < pcm.length; at += 1001) {
        await writer.add(
          Uint8List.sublistView(pcm, at, math.min(at + 1001, pcm.length)),
        );
      }
      await writer.close();

      final bytes = await File(path).readAsBytes();
      expect(bytes.length, WavFormat.headerBytes + pcm.length);
      expect(writer.duration, const Duration(milliseconds: 1500));
      final audio = WavAudio.parse(bytes, bars: 32);
      expect(audio.duration, const Duration(milliseconds: 1500));
      expect(audio.peaks, hasLength(32));
      expect(audio.peaks.reduce(math.max), 1.0);
    });

    test('a chunk at an odd offset of its buffer is read (#136)', () async {
      // The record plugin on Android hands views of a larger buffer.
      final pcm = _tone(0.1);
      final buffer = Uint8List(pcm.length + 5)
        ..setRange(5, pcm.length + 5, pcm);
      final chunk = Uint8List.sublistView(buffer, 5);
      expect(chunk.offsetInBytes, 5);
      expect(WavAudio.level(chunk), WavAudio.level(pcm));

      final dir = await Directory.systemTemp.createTemp('cephal-wav-');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/odd.wav';
      final writer = await WavWriter.open(path);
      await writer.add(chunk);
      await writer.close();
      final audio = WavAudio.parse(await File(path).readAsBytes());
      expect(audio.duration, const Duration(milliseconds: 100));
    });

    test('silence has no level, a voice has one', () {
      expect(WavAudio.level(Uint8List(3200)), 0);
      expect(WavAudio.level(_tone(0.1)), greaterThan(0.5));
    });

    test('something that is not a WAV gives no wave', () {
      final audio = WavAudio.parse(Uint8List.fromList('not a wav'.codeUnits));
      expect(audio.duration, Duration.zero);
      expect(audio.peaks, isEmpty);
    });

    test('a WAV dropped or picked becomes an audio block', () {
      expect(FileKinds.blockTypeFor('/x/memo.WAV'), BlockType.audio);
      expect(FileKinds.blockTypeFor('/x/song.mp3'), BlockType.file);
    });
  });

  group('transcript', () {
    TranscriptSegment s(int from, int to, String text) => TranscriptSegment(
      Duration(milliseconds: from),
      Duration(milliseconds: to),
      text,
    );

    test('a long pause starts a paragraph; what is not speech goes', () {
      expect(
        Transcript.paragraphs([
          s(0, 900, ' Hello [Music]'),
          s(1000, 2000, 'there.'),
          s(4000, 5000, ' (silence) '),
          s(5000, 6000, 'Second one.'),
        ]),
        ['Hello there.', 'Second one.'],
      );
    });

    test('nothing said gives no paragraph', () {
      expect(Transcript.paragraphs([s(0, 1000, '[BLANK_AUDIO]')]), isEmpty);
      expect(Transcript.paragraphs(const []), isEmpty);
    });

    test('a long paragraph ends at a sentence end', () {
      final sentence = '${'word ' * 130}end.';
      final found = Transcript.paragraphs([
        s(0, 1000, sentence),
        s(1000, 2000, 'Next.'),
      ]);
      expect(found, hasLength(2));
    });
  });

  group('voice note', () {
    test('keeps the recording and the transcript, in the Inbox', () async {
      final wav = '${dir.path}/rec.wav';
      await _writeWav(wav, 1);

      final id = await VoiceNoteService.create(
        wavPath: wav,
        title: 'Voice note',
        paragraphs: ['First #idea.', 'Second.'],
      );
      final again = await VoiceNoteService.create(
        wavPath: wav,
        title: 'Voice note',
        paragraphs: const [],
      );

      final note = await BlockDatabase.instance.getBlockById(id);
      expect(note!.parentId, await CaptureService().ensureInbox());
      final children = await _childrenOf(id);
      expect(
        [for (final c in children) c.$1],
        [
          BlockType.heading1,
          BlockType.audio,
          BlockType.paragraph,
          BlockType.paragraph,
        ],
      );
      expect(children[0].$2, 'Voice note');
      expect(children[2].$2, 'First #idea.');
      expect(AttachmentStore.instance.has(children[1].$2), isTrue);
      final tags = await db.rawQuery('SELECT tag FROM block_tags');
      expect(tags.single['tag'], 'idea');

      // A second one gets its own title and one empty paragraph to write in.
      final second = await _childrenOf(again);
      expect(second[0].$2, isNot('Voice note'));
      expect(
        [for (final c in second) c.$1],
        [BlockType.heading1, BlockType.audio, BlockType.paragraph],
      );
      expect(second[2].$2, '');
      expect(
        (await BlockContentDatabase.instance.selectBlockContent(id)).content,
        'Voice note',
      );
    });

    testWidgets('records, downloads the model once, writes the text', (
      tester,
    ) async {
      final recorder = _FakeRecorder();
      final transcriber = _FakeTranscriber();
      VoiceRecorder.create = () => recorder;
      Transcriber.current = transcriber;
      String? made;
      await tester.pumpWidget(_app((id) => made = id));

      await tester.tap(find.text('record'));
      await _settle(tester);
      expect(find.byKey(const ValueKey('voice-time')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('voice-stop')));
      await _settle(tester, until: find.textContaining('60 MB'));
      expect(find.textContaining('60 MB'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('voice-download')));
      await _untilClosed(tester);

      expect(transcriber.downloads, 1);
      expect(made, isNotNull);
      final children = await tester.runAsync(() => _childrenOf(made!));
      expect(
        [for (final c in children!.skip(1)) c.$2.split('/').first],
        [
          AttachmentStore.folderName,
          'Buy bread and milk #shopping.',
          'Call the plumber.',
        ],
      );
      // The recording left the temporary folder for the attachments.
      expect(File(recorder.path!).existsSync(), isFalse);
      expect(find.byType(VoiceNoteSheet), findsNothing);
    });

    testWidgets('the settings download the speech model, then delete it', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final transcriber = _FakeTranscriber();
      final accurate = _FakeTranscriber(bytes: 190000000);
      Transcriber.create =
          (m) => m == SpeechModel.fast ? transcriber : accurate;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: VoiceSettings()),
        ),
      );
      await _settle(tester);
      final download = find.byKey(const ValueKey('voice-model-download'));
      expect(download, findsOneWidget);
      expect(find.text('Download the model (60 MB)'), findsOneWidget);

      // Asked first; Cancel downloads nothing.
      await tester.tap(download);
      await _settle(tester);
      await tester.tap(find.text('Cancel'));
      await _settle(tester);
      expect(transcriber.downloads, 0);

      await tester.tap(download);
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('voice-model-confirm')));
      await _settle(tester);
      expect(transcriber.downloads, 1);
      expect(transcriber.ready, isTrue);
      final delete = find.byKey(const ValueKey('voice-model-delete'));
      expect(delete, findsOneWidget);

      await tester.tap(delete);
      await _settle(tester);
      expect(transcriber.ready, isFalse);
      expect(download, findsOneWidget);
    });

    testWidgets('choosing the accurate model downloads it, then deletes the '
        'fast one', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final fast = _FakeTranscriber(ready: true);
      final accurate = _FakeTranscriber(bytes: 190000000);
      Transcriber.create = (m) => m == SpeechModel.fast ? fast : accurate;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: SingleChildScrollView(child: VoiceSettings()),
          ),
        ),
      );
      await _settle(tester);
      expect(find.textContaining('190 MB'), findsOneWidget);

      // Cancelled: the fast model stays, and stays chosen.
      await tester.tap(find.byKey(const ValueKey('voice-model-accurate')));
      await _settle(tester);
      await tester.tap(find.text('Cancel'));
      await _settle(tester);
      expect(accurate.downloads, 0);
      expect(SpeechModelChoice.chosen, SpeechModel.fast);
      expect(Transcriber.current, same(fast));

      await tester.tap(find.byKey(const ValueKey('voice-model-accurate')));
      await _settle(tester);
      expect(
        find.textContaining('The accurate model (190 MB)'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('voice-model-confirm')));
      await _settle(tester);
      expect(accurate.downloads, 1);
      expect(SpeechModelChoice.chosen, SpeechModel.accurate);
      expect(Transcriber.current, same(accurate));
      expect(fast.ready, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(SpeechModelChoice.prefsKey), 'accurate');

      // Read back at the next launch.
      SpeechModelChoice.chosen = SpeechModel.fast;
      await SpeechModelChoice.load();
      expect(SpeechModelChoice.chosen, SpeechModel.accurate);
    });
    for (final retry in [true, false]) {
      testWidgets('a failed transcription says why, then '
          '${retry ? 'tries again' : 'keeps the audio only'}', (tester) async {
        VoiceRecorder.create = _FakeRecorder.new;
        final transcriber = _FakeTranscriber(ready: true, failures: 1);
        Transcriber.current = transcriber;
        String? made;
        await tester.pumpWidget(_app((id) => made = id));

        await tester.tap(find.text('record'));
        await _settle(tester);
        await tester.tap(find.byKey(const ValueKey('voice-stop')));
        final failure = find.byKey(const ValueKey('voice-failure'));
        await _settle(tester, until: failure);
        expect(
          find.textContaining('symbol not found: request'),
          findsOneWidget,
        );
        expect(made, isNull);

        await tester.tap(
          find.byKey(ValueKey(retry ? 'voice-retry' : 'voice-keep-audio')),
        );
        await _untilClosed(tester);
        final children = await tester.runAsync(() => _childrenOf(made!));
        expect(
          [for (final c in children!) c.$1],
          retry
              ? hasLength(4)
              : [BlockType.heading1, BlockType.audio, BlockType.paragraph],
        );
        if (retry) expect(children[2].$2, 'Buy bread and milk #shopping.');
      });
    }

    testWidgets('without the model the note keeps the recording only', (
      tester,
    ) async {
      VoiceRecorder.create = _FakeRecorder.new;
      final transcriber = _FakeTranscriber();
      Transcriber.current = transcriber;
      String? made;
      await tester.pumpWidget(_app((id) => made = id));

      await tester.tap(find.text('record'));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('voice-stop')));
      await _settle(tester, until: find.byKey(const ValueKey('voice-skip')));
      await tester.tap(find.byKey(const ValueKey('voice-skip')));
      await _untilClosed(tester);

      expect(transcriber.downloads, 0);
      expect(transcriber.heard, isNull);
      final children = await tester.runAsync(() => _childrenOf(made!));
      expect(
        [for (final c in children!) c.$1],
        [BlockType.heading1, BlockType.audio, BlockType.paragraph],
      );
    });

    testWidgets(
      'the app does not lock and the screen stays on while recording',
      (tester) async {
        VoiceRecorder.create = _FakeRecorder.new;
        Transcriber.current = _FakeTranscriber(ready: true);
        final lock = AppLockService(
          store: MemoryLockStore(),
          biometrics: _NoBiometrics(),
          iterations: 10,
        );
        await tester.runAsync(() => lock.setCode('2468'));
        AppLockService.current = lock;
        final screen = <bool>[];
        ScreenAwake.set = (on) async => screen.add(on);
        addTearDown(() {
          AppLockService.current = null;
          ScreenAwake.set = (_) async {};
        });
        await tester.pumpWidget(_app((_) {}));

        await tester.tap(find.text('record'));
        await _settle(tester);
        expect(lock.keptUnlocked, isTrue);
        expect(screen, [true]);
        lock.onBackground();
        expect(lock.locked, isFalse);
        lock.onForeground();

        await tester.tap(find.byKey(const ValueKey('voice-stop')));
        await _untilClosed(tester);
        expect(lock.keptUnlocked, isFalse);
        expect(screen, [true, false]);

        // Cancel lets it go too.
        await tester.pumpWidget(_app((_) {}));
        await tester.tap(find.text('record'));
        await _settle(tester);
        expect(lock.keptUnlocked, isTrue);
        await tester.tap(find.text('Cancel'));
        await _settle(tester);
        expect(lock.keptUnlocked, isFalse);
        expect(lock.locked, isFalse);
        expect(screen, [true, false, true, false]);
      },
    );

    testWidgets('a failed stop says so, and Close closes (#136)', (
      tester,
    ) async {
      VoiceRecorder.create = () => _FakeRecorder(fails: true);
      Transcriber.current = _FakeTranscriber(ready: true);
      var done = false;
      String? made;
      await tester.pumpWidget(
        _app((id) {
          done = true;
          made = id;
        }),
      );

      await tester.tap(find.text('record'));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('voice-stop')));
      await _settle(
        tester,
        until: find.text('The recording failed: nothing was kept.'),
      );
      expect(find.byKey(const ValueKey('voice-stop')), findsNothing);
      expect(
        find.text('The recording failed: nothing was kept.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Close'));
      await _settle(tester);

      expect(done, isTrue);
      expect(made, isNull);
      expect(find.byType(VoiceNoteSheet), findsNothing);
    });

    testWidgets('Cancel closes even when the recorder fails (#136)', (
      tester,
    ) async {
      final recorder = _FakeRecorder(fails: true);
      VoiceRecorder.create = () => recorder;
      Transcriber.current = _FakeTranscriber(ready: true);
      var done = false;
      await tester.pumpWidget(_app((id) => done = true));

      await tester.tap(find.text('record'));
      await _settle(tester);
      await tester.tap(find.text('Cancel'));
      await _settle(tester);

      expect(done, isTrue);
      expect(find.byType(VoiceNoteSheet), findsNothing);
      expect(Directory(File(recorder.path!).parent.path).existsSync(), isFalse);
    });

    testWidgets('into an open note: hands the WAV and the text over (FR-9.7)', (
      tester,
    ) async {
      final recorder = _FakeRecorder();
      VoiceRecorder.create = () => recorder;
      Transcriber.current = _FakeTranscriber(ready: true);
      List<String>? got;
      bool? done;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder:
                  (context) => TextButton(
                    onPressed:
                        () async =>
                            done = await VoiceNoteSheet.recordInto(context, (
                              wav,
                              paragraphs,
                            ) async {
                              expect(File(wav).existsSync(), isTrue);
                              got = paragraphs;
                            }),
                    child: const Text('record'),
                  ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('record'));
      await _settle(tester);
      expect(find.text('Voice recording'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('voice-stop')));
      await _untilClosed(tester);

      expect(done, isTrue);
      expect(got, ['Buy bread and milk #shopping.', 'Call the plumber.']);
      // The temporary recording is gone; no note was made.
      expect(File(recorder.path!).existsSync(), isFalse);
      final notes = await tester.runAsync(
        () => db.query('block', where: 'type = ?', whereArgs: ['note']),
      );
      expect(notes, isEmpty);
    });

    testWidgets('the editor puts the audio and its text after a block', (
      tester,
    ) async {
      BlockNode para(String text) =>
          BlockNode.paragraphFromScratch(0)..blockContent.content = text;
      final first = para('Before');
      final note = BlockNode(
        id: 'n1',
        parentId: null,
        type: BlockType.note,
        order: 0,
        blockContent: BlockNode.NoteFromScratch(0).blockContent,
        children: [
          BlockNode.heading1FromScratch(0)..blockContent.content = 'Meeting',
          first,
          para('After'),
        ],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: RichTextEditor(node: note)),
        ),
      );
      await tester.pump();
      final editor = tester.state<RichTextEditorState>(
        find.byType(RichTextEditor),
      );
      final wav = '${dir.path}/memo.wav';
      await tester.runAsync(() => _writeWav(wav, 1));

      await tester.runAsync(
        () => editor.insertVoiceRecording(wav, [
          'First idea.',
          'Second idea.',
        ], after: editor.editorBlocks[1]),
      );
      await tester.pump();

      final blocks = [
        for (final b in editor.editorBlocks)
          (b.node.type, b.node.blockContent.content),
      ];
      expect(
        [for (final b in blocks) b.$1],
        [
          BlockType.heading1,
          BlockType.paragraph,
          BlockType.audio,
          BlockType.paragraph,
          BlockType.paragraph,
          BlockType.paragraph,
        ],
      );
      expect(blocks[2].$2, startsWith('${AttachmentStore.folderName}/'));
      expect(
        [for (final b in blocks.skip(3)) b.$2],
        ['First idea.', 'Second idea.', 'After'],
      );
      // Every block sits at the top level, in order.
      expect(
        {for (final b in editor.editorBlocks.skip(1)) b.node.parentId},
        {'n1'},
      );
      expect(find.byType(AudioCard), findsOneWidget);
    });

    Future<RichTextEditorState> openNote(
      WidgetTester tester,
      List<String> texts,
    ) async {
      final note = BlockNode(
        id: 'n1',
        parentId: null,
        type: BlockType.note,
        order: 0,
        blockContent: BlockNode.NoteFromScratch(0).blockContent,
        children: [
          BlockNode.heading1FromScratch(0)..blockContent.content = texts.first,
          for (final t in texts.skip(1))
            BlockNode.paragraphFromScratch(0)..blockContent.content = t,
        ],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: RichTextEditor(node: note)),
        ),
      );
      await tester.pump();
      return tester.state<RichTextEditorState>(find.byType(RichTextEditor));
    }

    Future<void> dictate(
      WidgetTester tester,
      RichTextEditorState editor,
    ) async {
      unawaited(editor.recordVoiceHere());
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('voice-stop')));
      await _untilClosed(tester);
    }

    testWidgets('the microphone button dictates at the caret, the recording '
        'nested and hidden', (tester) async {
      VoiceRecorder.create = _FakeRecorder.new;
      Transcriber.current = _FakeTranscriber(ready: true);
      final editor = await openNote(tester, [
        'Meeting',
        'One',
        'Two words',
        'Three',
      ]);
      // The caret was after "Two", then the button took the focus away.
      final two = editor.editorBlocks[2];
      two.focusNode.requestFocus();
      await tester.pump();
      two.selection = const TextSelection.collapsed(offset: 3);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();

      await dictate(tester, editor);

      expect(
        [for (final b in editor.editorBlocks) b.node.blockContent.content],
        [
          'Meeting',
          'One',
          'Two buy bread and milk #shopping. Call the plumber. words',
          predicate<String>((s) => s.startsWith(AttachmentStore.folderName)),
          'Three',
        ],
      );
      final audio = editor.editorBlocks[3];
      expect(audio.node.type, BlockType.audio);
      expect(audio.node.parentId, two.node.id);
      expect(
        two.selection.baseOffset,
        'Two Buy bread and milk #shopping. '
                'Call the plumber.'
            .length,
      );

      // Hidden; the microphone after the block shows it, and hides it again.
      expect(find.byType(AudioCard), findsNothing);
      final mic = find.byKey(ValueKey('recordings-${two.node.id}'));
      expect(mic, findsOneWidget);
      expect(find.byKey(ValueKey('fold-${two.node.id}')), findsNothing);
      await tester.tap(mic);
      await tester.pump();
      expect(find.byType(AudioCard), findsOneWidget);
      await tester.tap(mic);
      await tester.pump();
      expect(find.byType(AudioCard), findsNothing);

      // A second dictation at the end of the same block.
      two.selection = TextSelection.collapsed(offset: two.text.length);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await dictate(tester, editor);
      expect(
        two.text,
        'Two buy bread and milk #shopping. Call the plumber. words '
        'buy bread and milk #shopping. Call the plumber.',
      );
      expect(
        editor.editorBlocks.where((b) => b.node.parentId == two.node.id),
        hasLength(2),
      );

      // Before a full stop, after one: the transcript's own stop goes, its
      // capital stays.
      two.controller.text = 'Done. Then.';
      two.selection = const TextSelection.collapsed(offset: 10);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await dictate(tester, editor);
      expect(
        two.text,
        'Done. Then buy bread and milk #shopping. Call the plumber.',
      );
      two.selection = const TextSelection.collapsed(offset: 5);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await dictate(tester, editor);
      expect(
        two.text,
        startsWith(
          'Done. Buy bread and milk #shopping. Call '
          'the plumber. Then buy',
        ),
      );
      expect(find.byType(AudioCard), findsNothing);
    });

    testWidgets('a dictation from the title goes into a new paragraph', (
      tester,
    ) async {
      VoiceRecorder.create = _FakeRecorder.new;
      Transcriber.current = _FakeTranscriber(ready: true);
      final editor = await openNote(tester, ['Meeting', 'One']);
      editor.editorBlocks[0].focusNode.requestFocus();
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();

      await dictate(tester, editor);

      expect(
        [for (final b in editor.editorBlocks) b.node.type],
        [
          BlockType.heading1,
          BlockType.paragraph,
          BlockType.audio,
          BlockType.paragraph,
        ],
      );
      final para = editor.editorBlocks[1];
      expect(para.text, 'Buy bread and milk #shopping. Call the plumber.');
      expect(editor.editorBlocks[2].node.parentId, para.node.id);
      expect(editor.editorBlocks[3].text, 'One');
      expect(find.byType(AudioCard), findsNothing);
    });

    testWidgets('"Voice recording" of the / menu keeps the player shown', (
      tester,
    ) async {
      VoiceRecorder.create = _FakeRecorder.new;
      Transcriber.current = _FakeTranscriber(ready: true);
      final editor = await openNote(tester, ['Meeting', 'One']);
      final wav = await tester.runAsync(() async {
        final path = '${dir.path}/memo.wav';
        await _writeWav(path, 1);
        return path;
      });
      await tester.runAsync(
        () => editor.insertVoiceRecording(wav!, [
          'Said.',
        ], after: editor.editorBlocks[1]),
      );
      await _settle(tester);
      expect(
        [for (final b in editor.editorBlocks) b.node.type],
        [
          BlockType.heading1,
          BlockType.paragraph,
          BlockType.audio,
          BlockType.paragraph,
          BlockType.paragraph,
        ],
      );
      expect(find.byType(AudioCard), findsOneWidget);
    });

    testWidgets('the download offer fits a narrow phone in French (#139)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      VoiceRecorder.create = _FakeRecorder.new;
      Transcriber.current = _FakeTranscriber();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('fr'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder:
                  (context) => TextButton(
                    onPressed: () => VoiceNoteSheet.record(context),
                    child: const Text('record'),
                  ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('record'));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('voice-stop')));
      await _settle(
        tester,
        until: find.byKey(const ValueKey('voice-download')),
      );

      expect(find.byKey(const ValueKey('voice-download')), findsOneWidget);
      expect(find.byKey(const ValueKey('voice-skip')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a refused microphone says so and makes nothing', (
      tester,
    ) async {
      VoiceRecorder.create = () => _FakeRecorder(allowed: false);
      Transcriber.current = _FakeTranscriber(ready: true);
      var done = false;
      String? made;
      await tester.pumpWidget(
        _app((id) {
          done = true;
          made = id;
        }),
      );

      await tester.tap(find.text('record'));
      await _settle(tester);
      expect(find.textContaining('microphone'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await _settle(tester);

      expect(done, isTrue);
      expect(made, isNull);
    });
  });

  testWidgets('the audio block shows the length and plays the file', (
    tester,
  ) async {
    final playback = _FakePlayback();
    AudioPlayback.create = () => playback;
    final reference = await tester.runAsync(() async {
      final wav = '${dir.path}/memo.wav';
      await _writeWav(wav, 2);
      return AttachmentStore.instance.import(wav);
    });

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: AudioCard(reference: reference!)),
      ),
    );
    await _settle(tester);
    expect(find.text('0:00 / 0:02'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('audio-play')));
    await _settle(tester);
    expect(playback.played, [AttachmentStore.instance.resolve(reference)]);
    expect(find.byTooltip('Pause'), findsOneWidget);
  });

  testWidgets('the audio block is one line, and the wave chooses where to '
      'play from', (tester) async {
    final playback = _FakePlayback();
    AudioPlayback.create = () => playback;
    final reference = await tester.runAsync(() async {
      final wav = '${dir.path}/memo.wav';
      await _writeWav(wav, 4);
      return AttachmentStore.instance.import(wav);
    });
    var removed = false;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              child: AudioCard(
                reference: reference!,
                onRemove: () => removed = true,
              ),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
    expect(tester.getSize(find.byType(AudioCard)).height, lessThan(56));

    // A tap on the wave, paused: playing starts there.
    final wave = tester.getRect(find.byKey(const ValueKey('audio-wave')));
    await tester.tapAt(Offset(wave.left + wave.width / 2, wave.center.dy));
    await tester.pump();
    expect(find.text('0:02 / 0:04'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('audio-play')));
    await _settle(tester);
    expect(playback.from.single!.inMilliseconds, closeTo(2000, 50));

    // A drag while playing goes where the finger is let go.
    final finger = await tester.startGesture(
      Offset(wave.left + wave.width / 4, wave.center.dy),
    );
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(Offset(wave.width / 20, 0));
      await tester.pump();
    }
    expect(playback.seeks, isEmpty);
    await finger.up();
    await tester.pump();
    expect(playback.seeks.single.inMilliseconds, closeTo(3000, 100));
    expect(find.text('0:03 / 0:04'), findsOneWidget);

    // The player's own position is shown as it plays.
    playback.at(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('0:01 / 0:04'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('audio-remove')));
    expect(removed, isTrue);
  });

  test('the speech models are pinned by their checksum', () {
    final store = SpeechModel.fast.store('/data');
    expect(store.directory, p.join('/data', 'models', 'whisper-base-q5_1'));
    expect(store.modelFiles.single.url, contains('/resolve/5359861c'));
    expect(store.totalBytes, 59707625);
    final accurate = SpeechModel.accurate.store('/data');
    expect(
      accurate.directory,
      p.join('/data', 'models', 'transcribepsy2-250m-eu-sub-q5_0'),
    );
    expect(
      accurate.modelFiles.single.url,
      'https://huggingface.co/qvac/TranscribePsy2-250M-EU-sub-ggufs/resolve/'
      'f1e93df6b578d31f9f48a74b588f3de6c7206cab/'
      'transcribepsy2-250m-eu-sub-q5_0-imat.gguf',
    );
    expect(accurate.totalBytes, 221505216);
    expect(ModelStore('/data').totalBytes, ModelStore.downloadBytes);
  });

  test('the model offered before is removed', () async {
    final base = await Directory.systemTemp.createTemp('retired');
    addTearDown(() => base.delete(recursive: true));
    final old = Directory(p.join(base.path, 'models', 'whisper-small-q5_1'));
    await File(p.join(old.path, 'ggml-small-q5_1.bin')).create(recursive: true);
    final kept = Directory(p.join(base.path, 'models', 'whisper-base-q5_1'));
    await kept.create(recursive: true);

    await SpeechModel.removeRetired(base.path);

    expect(old.existsSync(), isFalse);
    expect(kept.existsSync(), isTrue);
  });

  test('the samples of a WAV are read after its data header', () {
    final pcm = Int16List.fromList([0, 1000, -1000, 32767]);
    final bytes = BytesBuilder()
      ..add(WavFormat.header(pcm.lengthInBytes))
      ..add(pcm.buffer.asUint8List());
    expect(
      TranscribePsyTranscriber.samplesOfWav(bytes.toBytes()),
      orderedEquals(pcm),
    );
    expect(TranscribePsyTranscriber.samplesOfWav(Uint8List(10)), isEmpty);
  });

  test(
    'TranscribePsy2 transcribes a recording piece by piece',
    () async {
      final found = TranscribePsyTranscriber.transcribeFile(
        Platform.environment['CEPHAL_SPEECH_MODEL']!,
        Platform.environment['CEPHAL_SPEECH_WAV']!,
        threads: 4,
      );
      expect(found, isNotEmpty);
      for (final (start, end, text) in found) {
        expect(end, greaterThan(start));
        expect(text.trim(), isNotEmpty);
      }
    },
    // A TranscribePsy GGUF and a 16 kHz mono WAV of speech.
    skip:
        Platform.environment['CEPHAL_SPEECH_MODEL'] == null ||
            Platform.environment['CEPHAL_SPEECH_WAV'] == null
        ? 'no model or WAV given'
        : false,
  );
}
