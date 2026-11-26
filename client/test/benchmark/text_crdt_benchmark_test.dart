@Tags(['benchmark'])
@Timeout(Duration(minutes: 30))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:Cephal/sync/fugue_text.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Cost of the text CRDT (sync design §4.3, §8.2, §10) on the 50 000 notes of
/// CEPHAL_BENCH_DIR (`notes.jsonl`, see `fifty_thousand_notes_test.dart`).
/// Skipped without it. Run with
/// `flutter test test/benchmark/text_crdt_benchmark_test.dart --tags benchmark`.
final benchDir = Platform.environment['CEPHAL_BENCH_DIR'];

const a = '11111111-1111-4111-8111-111111111111';
const b = '22222222-2222-4222-8222-222222222222';

void main() {
  test(
    'text CRDT on 50 000 notes',
    () {
      final texts = <String>[];
      for (final line
          in File(p.join(benchDir!, 'notes.jsonl')).readAsLinesSync()) {
        final note = jsonDecode(line) as Map<String, dynamic>;
        texts.add(note['title'] as String);
        texts.addAll((note['blocks'] as List).cast<String>());
      }
      final textBytes = texts.fold<int>(0, (s, t) => s + utf8.encode(t).length);
      final report =
          StringBuffer()..writeln(
            '- ${texts.length} text blocks, $textBytes bytes of UTF-8',
          );

      // §8.2: a state for every block of an existing workspace.
      var watch = Stopwatch()..start();
      final states = [for (final t in texts) FugueText.initialState(t)];
      final createMs = watch.elapsedMilliseconds;
      final stateBytes = states.fold<int>(0, (s, x) => s + x.length);
      report..writeln(
        '- states for every block (sync turned on): $createMs ms, '
        '$stateBytes bytes (${(stateBytes / textBytes * 100).round()} % '
        'of the text, ${((stateBytes - textBytes) / texts.length).toStringAsFixed(1)} '
        'bytes per block more)',
      );

      // A full state exchange: decode, merge into an empty replica, encode.
      watch = Stopwatch()..start();
      var check = 0;
      for (final s in states) {
        check += FugueText.decode(s, b).encode().length;
      }
      report.writeln(
        '- decode and encode every state (a snapshot): '
        '${watch.elapsedMilliseconds} ms',
      );
      expect(check, stateBytes);

      // Editing: 2 000 blocks edited on two devices, 30 edits each with a
      // merge every 5 edits.
      final r = Random(7);
      final edited = [
        for (var i = 0; i < 2000; i++) texts[r.nextInt(texts.length)],
      ];
      var edits = 0, merges = 0;
      final editWatch = Stopwatch(), mergeWatch = Stopwatch();
      var finalBytes = 0, finalText = 0, tombstones = 0, nodes = 0;
      for (final t in edited) {
        final x = FugueText.fromText(t, a);
        final y = FugueText.fromText(t, b);
        for (var e = 0; e < 30; e++) {
          for (final z in [x, y]) {
            final after = _edit(r, z.text);
            editWatch.start();
            z.edit(after);
            editWatch.stop();
            edits++;
          }
          if (e % 5 == 4) {
            mergeWatch.start();
            final sx = x.encode(), sy = y.encode();
            x.merge(sy);
            y.merge(sx);
            mergeWatch.stop();
            merges += 2;
          }
        }
        expect(x.text, y.text);
        finalBytes += x.encode().length;
        finalText += utf8.encode(x.text).length;
        tombstones += x.tombstones;
        nodes += x.size;
      }
      report
        ..writeln(
          '- editing 2 000 blocks on two devices: '
          '${(editWatch.elapsedMicroseconds / edits).toStringAsFixed(0)} µs '
          'per edit, ${(mergeWatch.elapsedMicroseconds / merges).toStringAsFixed(0)} '
          'µs per merge (encode included)',
        )
        ..writeln(
          '- after 60 edits per block: states $finalBytes bytes for '
          '$finalText bytes of text (${(finalBytes / finalText * 100).round()} %), '
          '${(tombstones / nodes * 100).round()} % of the nodes are tombstones',
        );

      // A long block: 10 000 characters, 500 edits.
      final long = FugueText.fromText(
        List.generate(400, (i) => texts[i]).join(' ').substring(0, 10000),
        a,
      );
      watch = Stopwatch()..start();
      for (var e = 0; e < 500; e++) {
        long.edit(_edit(r, long.text));
      }
      report.writeln(
        '- a 10 000 character block, 500 edits: '
        '${(watch.elapsedMicroseconds / 500).toStringAsFixed(0)} µs per edit, '
        'state ${long.encode().length} bytes',
      );
      // ignore: avoid_print
      print(report);
    },
    skip:
        benchDir == null || !File(p.join(benchDir!, 'notes.jsonl')).existsSync()
            ? 'CEPHAL_BENCH_DIR with notes.jsonl not set'
            : false,
  );
}

/// An edit as typing makes them: a few characters typed or erased at one
/// place, sometimes a word replaced.
String _edit(Random r, String text) {
  final runes = text.runes.toList();
  final at = r.nextInt(runes.length + 1);
  switch (r.nextInt(3)) {
    case 0:
      return String.fromCharCodes([
        ...runes.sublist(0, at),
        ...'word '.runes,
        ...runes.sublist(at),
      ]);
    case 1:
      final end = min(runes.length, at + 1 + r.nextInt(4));
      return String.fromCharCodes([
        ...runes.sublist(0, at),
        ...runes.sublist(end),
      ]);
    default:
      final end = min(runes.length, at + 5);
      return String.fromCharCodes([
        ...runes.sublist(0, at),
        ...'other'.runes,
        ...runes.sublist(end),
      ]);
  }
}
