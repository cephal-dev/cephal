import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:Cephal/components/voice_note_sheet.dart';
import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/open_editors.dart';
import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/editor/note_panes.dart';
import 'package:Cephal/voice/transcribepsy_transcriber.dart';
import 'package:Cephal/voice/transcriber.dart';
import 'package:Cephal/voice/transcript.dart';
import 'package:Cephal/voice/transcription_queue.dart';
import 'package:Cephal/voice/voice_note_service.dart';
import 'package:Cephal/voice/voice_recorder.dart';
import 'package:Cephal/voice/wav.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/support.dart';

/// The text of a recording written in the background (FR-9.7): the app is
/// free meanwhile, the note open or closed, the app quit or not.

class _Recorder implements VoiceRecorder {
  String? path;

  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<Stream<double>> start(String path) async {
    this.path = path;
    return const Stream.empty();
  }

  @override
  Future<Duration> stop() async {
    await _writeWav(path!);
    return const Duration(seconds: 1);
  }

  @override
  Future<void> cancel() async {}

  @override
  void dispose() {}
}

/// Hears "Buy bread." then "Call Léa.", once [finish] is called.
class _Transcriber implements Transcriber {
  bool ready = true;
  int downloads = 0;
  int started = 0;
  bool cancelled = false;
  List<String> says = ['Buy bread.', 'Call Léa.'];
  Object? error;
  void Function(int percent)? progress;
  Completer<void> _gate = Completer();

  void finish() => _gate.complete();

  @override
  int get downloadBytes => 220000000;

  @override
  Future<bool> isReady() async => ready;

  @override
  Future<void> download({
    void Function(int received, int total)? onProgress,
  }) async {
    downloads++;
    ready = true;
  }

  @override
  Future<void> delete() async {}

  @override
  Future<List<TranscriptSegment>> transcribe(
    String wavPath, {
    void Function(int percent)? onProgress,
    Future<void>? cancelled,
  }) async {
    started++;
    progress = onProgress;
    expect(File(wavPath).existsSync(), isTrue);
    final stop = cancelled!.then((_) => this.cancelled = true);
    await Future.any([_gate.future, stop]);
    if (this.cancelled) throw const TranscriptionCancelled();
    _gate = Completer();
    if (error case final e?) throw e;
    return [
      for (final (i, text) in says.indexed)
        TranscriptSegment(
          Duration(seconds: 10 * i),
          Duration(seconds: 10 * i + 2),
          text,
        ),
    ];
  }
}

Future<void> _writeWav(String path) async {
  final writer = await WavWriter.open(path);
  await writer.add(Uint8List(WavFormat.sampleRate * 2));
  await writer.close();
}

late Database db;
late Directory dir;
late _Transcriber transcriber;

/// The texts nested under the block [id] in the database.
Future<List<String>> _under(String id) async => [
  for (final row in await db.rawQuery(
    'SELECT c.content FROM block b JOIN block_content c ON c.block_id = b.id '
    'WHERE b.parent_id = ? ORDER BY b."order"',
    [id],
  ))
    row['content'] as String,
];

Future<String> _file(String name) async {
  final reference = '${AttachmentStore.folderName}/$name/voice.wav';
  final path = AttachmentStore.instance.resolve(reference);
  await File(path).parent.create(recursive: true);
  await _writeWav(path);
  return reference;
}

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

RichTextEditorState _editor(WidgetTester tester) =>
    tester.state<RichTextEditorState>(find.byType(RichTextEditor));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TranscriptionQueue.instance = TranscriptionQueue();
    dir = await Directory.systemTemp.createTemp('cephal-background-voice-');
    AttachmentStore.instance = AttachmentStore(dir.path);
    db = await openTestDatabase();
    BlockDatabase.useDatabaseForTesting(db);
    Transcriber.current = transcriber = _Transcriber();
    VoiceRecorder.create = _Recorder.new;

    // A note with a recording that has no text, and a line after it.
    await insertBlock(db, 'n', 'note', 'Meeting');
    await insertBlock(db, 't', 'heading1', 'Meeting', parentId: 'n', order: 0);
    await insertBlock(
      db,
      'rec',
      'audio',
      await _file('one'),
      parentId: 'n',
      order: 1,
    );
    await insertBlock(db, 'p', 'paragraph', 'After', parentId: 'n', order: 2);
  });

  tearDown(() async {
    Transcriber.current = null;
    VoiceRecorder.create = MicrophoneRecorder.new;
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
    try {
      await dir.delete(recursive: true);
    } on FileSystemException {
      // Windows keeps a file read in the fake async zone open.
      if (!Platform.isWindows) rethrow;
    }
  });

  /// Opens the note, over an empty home page.
  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(_app(const Scaffold(body: Text('Home'))));
    final note = await tester.runAsync(() => NotePanes.load('n'));
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(MaterialPageRoute<void>(builder: (_) => Editor(node: note!))),
    );
    await settleUntil(tester, () => OpenEditors.current?.noteId == 'n');
    await settle(tester);
  }

  final transcribe = find.byKey(const ValueKey('transcribe-rec'));
  final transcribing = find.byKey(const ValueKey('transcribing-rec'));

  Future<void> start(WidgetTester tester) async {
    await tester.tap(transcribe);
    await settleUntil(tester, () => transcriber.started > 0);
    await settle(tester, rounds: 2);
  }

  Future<void> finish(WidgetTester tester) async {
    transcriber.finish();
    var done = false;
    unawaited(TranscriptionQueue.instance.idle.then((_) => done = true));
    await settleUntil(tester, () => done);
    await settle(tester);
  }

  testWidgets('"Transcribe" writes the text under the recording, one undo step '
      'away', (tester) async {
    await open(tester);
    expect(find.text('Transcribe'), findsOneWidget);
    await start(tester);
    expect(transcribe, findsNothing);
    transcriber.progress!(40);
    await tester.pump();
    expect(find.textContaining('40 %'), findsOneWidget);

    await finish(tester);
    expect(transcribing, findsNothing);
    expect(find.text('Buy bread.'), findsOneWidget);
    expect(find.text('Transcript'), findsOneWidget);
    expect(await tester.runAsync(() => _under('rec')), [
      'Buy bread.',
      'Call Léa.',
    ]);

    _editor(tester).undo();
    await settle(tester);
    expect(find.text('Buy bread.'), findsNothing);
    expect(transcribe, findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('the note is left while the text is being written: it is there '
      'on return', (tester) async {
    await open(tester);
    await start(tester);
    await tester.binding.handlePopRoute();
    await settleUntil(tester, () => find.byType(Editor).evaluate().isEmpty);
    expect(OpenEditors.all, isEmpty);
    expect(find.text('Home'), findsOneWidget);

    await finish(tester);
    expect(await tester.runAsync(() => _under('rec')), [
      'Buy bread.',
      'Call Léa.',
    ]);

    await open(tester);
    expect(find.text('Buy bread.'), findsOneWidget);
    expect(find.text('After'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('what is typed meanwhile is kept, and the line written on does '
      'not move: the text comes folded', (tester) async {
    await open(tester);
    await start(tester);
    final after = _editor(tester).editorBlocks[2];
    after.focusNode.requestFocus();
    await tester.pump();
    after.controller.text = 'After, longer';
    final top = tester.getTopLeft(find.text('After, longer')).dy;

    await finish(tester);
    expect(find.text('Buy bread.'), findsNothing);
    expect(find.text('Transcript · 2'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('After, longer')).dy,
      moreOrLessEquals(top, epsilon: 4),
    );
    expect(await tester.runAsync(() => _under('n')), contains('After, longer'));
    await closeApp(tester);
  });

  testWidgets('Cancel stops it and leaves the recording', (tester) async {
    await open(tester);
    await start(tester);
    await tester.tap(find.byKey(const ValueKey('transcribe-cancel-rec')));
    await settleUntil(tester, () => transcriber.cancelled);
    await settle(tester);
    expect(transcribe, findsOneWidget);
    expect(await tester.runAsync(() => _under('rec')), isEmpty);
    await closeApp(tester);
  });

  testWidgets('a failure and a silent recording say so, and can be tried '
      'again', (tester) async {
    await open(tester);
    transcriber.error = Exception('no memory');
    await start(tester);
    await finish(tester);
    expect(find.textContaining('no memory'), findsOneWidget);

    transcriber
      ..error = null
      ..says = [];
    await start(tester);
    await finish(tester);
    expect(find.text('Nothing was heard in this recording.'), findsOneWidget);

    transcriber.says = ['Now.'];
    await start(tester);
    await finish(tester);
    expect(find.text('Now.'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('without the speech model, asks before downloading it', (
    tester,
  ) async {
    transcriber.ready = false;
    await open(tester);
    await tester.tap(transcribe);
    await settle(tester);
    expect(find.textContaining('220 MB'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(transcriber.downloads, 0);
    expect(transcribe, findsOneWidget);

    await tester.tap(transcribe);
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('voice-model-confirm')));
    await settleUntil(tester, () => transcriber.started > 0);
    await finish(tester);
    expect(transcriber.downloads, 1);
    expect(find.text('Buy bread.'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('a voice note is saved as soon as it stops, its text follows', (
    tester,
  ) async {
    String? made;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Builder(
            builder:
                (context) => TextButton(
                  onPressed:
                      () async => made = await VoiceNoteSheet.record(context),
                  child: const Text('record'),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('record'));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('voice-stop')));
    await settleUntil(tester, () => made != null);
    await settle(tester);
    // The sheet is gone while the text is still being written.
    expect(find.byType(VoiceNoteSheet), findsNothing);
    final audio = await tester.runAsync(
      () => db.query(
        'block',
        where: "parent_id = ? AND type = 'audio'",
        whereArgs: [made],
      ),
    );
    final id = audio!.single['id'] as String;
    expect(TranscriptionQueue.instance.jobOf(id), isNotNull);
    expect(await tester.runAsync(() => _under(id)), isEmpty);

    await finish(tester);
    expect(await tester.runAsync(() => _under(id)), [
      'Buy bread.',
      'Call Léa.',
    ]);
  });

  test(
    'quit before the end: taken up at the next start, three times',
    () async {
      TranscriptionQueue.instance.add('rec');
      await pumpEventQueue();
      expect(transcriber.started, 1);

      // The app is killed: a new queue, the same preferences.
      for (var start = 2; start <= TranscriptionQueue.maxStarts; start++) {
        final again = TranscriptionQueue();
        await again.resume();
        await pumpEventQueue();
        expect(transcriber.started, start);
        expect(again.jobOf('rec'), isNotNull);
      }

      // It may be what stops the app: left alone, its button stays.
      final last = TranscriptionQueue();
      await last.resume();
      await pumpEventQueue();
      expect(transcriber.started, TranscriptionQueue.maxStarts);
      expect(last.jobOf('rec'), isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(TranscriptionQueue.prefsKey), isEmpty);
    },
  );

  test('several wait their turn; one whose block is gone is dropped', () async {
    await insertBlock(
      db,
      'two',
      'audio',
      await _file('two'),
      parentId: 'n',
      order: 3,
    );
    SharedPreferences.setMockInitialValues({
      TranscriptionQueue.prefsKey: [
        for (final id in ['gone', 'rec', 'two'])
          jsonEncode({'id': id, 'download': false, 'starts': 0}),
        'not json',
      ],
    });
    final queue = TranscriptionQueue();
    await queue.resume();
    await pumpEventQueue();
    expect(queue.jobOf('gone'), isNull);
    expect(queue.jobOf('rec')!.phase, TranscriptionPhase.transcribing);
    expect(queue.jobOf('two')!.phase, TranscriptionPhase.waiting);
    transcriber.finish();
    await pumpEventQueue();
    transcriber.finish();
    await queue.idle;
    expect(await _under('rec'), hasLength(2));
    expect(await _under('two'), hasLength(2));
  });

  test('a dictation kept without its text gets it in its own block', () async {
    await insertBlock(db, 'line', 'listItem', '', parentId: 'n', order: 3);
    await insertBlock(
      db,
      'said',
      'audio',
      await _file('said'),
      parentId: 'line',
    );
    await VoiceNoteService.addTranscript('said', ['Buy bread.', '#home']);
    expect(await _under('said'), isEmpty);
    expect(await _under('n'), contains('Buy bread. #home'));
    final tags = await db.query('block_tags');
    expect(tags.single['block_id'], 'line');
    final type = await db.query('block', where: "id = 'line'");
    expect(type.single['type'], BlockType.listItem.name);
  });

  test('a WAV from elsewhere is read as the speech model wants it', () {
    // One second at 48 kHz in stereo: left 1000, right 3000.
    const rate = 48000;
    final samples = Int16List(rate * 2);
    for (var i = 0; i < rate; i++) {
      samples[2 * i] = 1000;
      samples[2 * i + 1] = 3000;
    }
    Uint8List wav(int bits) {
      final header = WavFormat.header(samples.lengthInBytes);
      ByteData.sublistView(header)
        ..setUint16(22, 2, Endian.little)
        ..setUint32(24, rate, Endian.little)
        ..setUint16(34, bits, Endian.little);
      return Uint8List.fromList([...header, ...samples.buffer.asUint8List()]);
    }

    final speech = TranscribePsyTranscriber.samplesOfWav(wav(16));
    expect(speech, hasLength(WavFormat.sampleRate));
    expect(speech.toSet(), {2000});
    expect(
      () => TranscribePsyTranscriber.samplesOfWav(wav(24)),
      throwsFormatException,
    );
  });
}
