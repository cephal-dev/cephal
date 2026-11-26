import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:Cephal/sync/fugue_text.dart';
import 'package:Cephal/sync/text_diff.dart';
import 'package:flutter_test/flutter_test.dart';

const a = '11111111-1111-4111-8111-111111111111';
const b = '22222222-2222-4222-8222-222222222222';
const c = '33333333-3333-4333-8333-333333333333';

/// Fuzz rounds in CI; `CEPHAL_FUZZ_ROUNDS` for longer local runs.
const defaultRounds = 300;

const _alphabet = [
  'a',
  'b',
  'c',
  'd',
  'e',
  ' ',
  'é',
  'ç',
  '\n',
  '😀',
  '👍🏽',
  '中',
  '#',
  '[',
];

String randomText(Random r, int max) =>
    List.generate(
      r.nextInt(max + 1),
      (_) => _alphabet[r.nextInt(_alphabet.length)],
    ).join();

/// A random edit of [text]: insert, delete or replace, sometimes at two
/// places at once (as a save after a few edits).
String randomEdit(Random r, String text) {
  var runes = text.runes.toList();
  final places = r.nextInt(4) == 0 ? 2 : 1;
  for (var p = 0; p < places; p++) {
    final at = r.nextInt(runes.length + 1);
    final del =
        r.nextInt(3) == 0 ? 0 : r.nextInt(min(6, runes.length - at) + 1);
    final ins = r.nextInt(3) == 0 ? '' : randomText(r, 8);
    runes = [...runes.sublist(0, at), ...ins.runes, ...runes.sublist(at + del)];
  }
  return String.fromCharCodes(runes);
}

void main() {
  group('TextDiff', () {
    test('turns one text into the other', () {
      final r = Random(1);
      for (var i = 0; i < 2000; i++) {
        final before = randomText(r, 30);
        final after = r.nextBool() ? randomEdit(r, before) : randomText(r, 30);
        final hunks = TextDiff.of(before, after);
        expect(
          TextDiff.apply(before, hunks),
          after,
          reason: '$before → $after',
        );
      }
    });

    test('two edits far apart are two small hunks', () {
      final hunks = TextDiff.of(
        'The quick brown fox jumps over the lazy dog',
        'The quick red fox jumps over the lazy cat',
      );
      expect(hunks.first.start, lessThan(15));
      expect(hunks.last.start, greaterThan(35));
      expect(hunks.fold<int>(0, (s, h) => s + h.deleted), lessThanOrEqualTo(8));
    });

    test('never cuts a surrogate pair', () {
      final hunks = TextDiff.of('a😀b', 'a😃b');
      expect(hunks.single.deleted, 1);
      expect(String.fromCharCodes(hunks.single.inserted), '😃');
    });

    test('a large rewrite is one replacement', () {
      final r = Random(2);
      final before = randomText(r, 3000);
      final after = randomText(r, 3000);
      final hunks = TextDiff.of(before, after);
      expect(TextDiff.apply(before, hunks), after);
    });
  });

  group('FugueText', () {
    test('local edits give the text, and the state round-trips', () {
      final r = Random(3);
      var crdt = FugueText(a);
      for (var i = 0; i < 300; i++) {
        final after = randomEdit(r, crdt.text);
        crdt.edit(after);
        expect(crdt.text, after);
        if (i % 50 == 0) crdt = FugueText.decode(crdt.encode(), a);
        expect(crdt.text, after);
      }
    });

    test('two devices typing at the same place do not mix letters', () {
      final base = FugueText.fromText('ab', a);
      final onA = FugueText.decode(base.encode(), a)..edit('aXYZb');
      final onB = FugueText.decode(base.encode(), b)..edit('a123b');
      onA.merge(onB.encode());
      onB.merge(onA.encode());
      expect(onA.text, onB.text);
      expect(onA.text, anyOf('aXYZ123b', 'a123XYZb'));
    });

    test('two devices appending to the end do not mix letters', () {
      final onA = FugueText.fromText('List:', a)..edit('List: milk eggs');
      final onB = FugueText.fromText('List:', b)..edit('List: bread jam');
      onA.merge(onB.encode());
      expect(
        onA.text,
        anyOf('List: milk eggs bread jam', 'List: bread jam milk eggs'),
      );
    });

    test('an insert inside text deleted elsewhere is kept', () {
      final base = FugueText.fromText('hello world', a);
      final onA = FugueText.decode(base.encode(), a)..edit('hello ');
      final onB = FugueText.decode(base.encode(), b)..edit('hello woXrld');
      onA.merge(onB.encode());
      onB.merge(onA.encode());
      expect(onA.text, 'hello X');
      expect(onB.text, 'hello X');
    });

    test('a local edit after a merge only changes what it changes', () {
      final onA = FugueText.fromText('one two three', a);
      final onB = FugueText.decode(onA.encode(), b);
      onA.edit('ONE two three');
      onB.edit('one two THREE');
      // B saves an editor that loaded "one two three" and changed "two",
      // after A's change was merged: the diff is against the merged text.
      onB.merge(onA.encode());
      onB.edit(onB.text.replaceFirst('two', '2'));
      onA.merge(onB.encode());
      expect(onA.text, 'ONE 2 THREE');
      expect(onB.text, 'ONE 2 THREE');
    });

    test('merge is idempotent and commutative', () {
      final base = FugueText.fromText('base text', a);
      final x = FugueText.decode(base.encode(), a)..edit('base and text');
      final y = FugueText.decode(base.encode(), b)..edit('the base text!');
      final z = FugueText.decode(base.encode(), c)..edit('base tex');
      final one =
          FugueText.decode(x.encode(), a)
            ..merge(y.encode())
            ..merge(z.encode())
            ..merge(y.encode());
      final two =
          FugueText.decode(z.encode(), c)
            ..merge(y.encode())
            ..merge(x.encode())
            ..merge(z.encode());
      expect(one.text, two.text);
    });

    test('the same text before sync is not doubled', () {
      final onA = FugueText.fromText('Getting started 🚀', a);
      final onB = FugueText.fromText('Getting started 🚀', b);
      onA.merge(onB.encode());
      expect(onA.text, 'Getting started 🚀');
    });

    test('different texts before sync are both kept', () {
      final onA = FugueText.fromText('mine', a);
      final onB = FugueText.fromText('yours', b);
      onA.merge(onB.encode());
      onB.merge(onA.encode());
      expect(onA.text, onB.text);
      expect(onA.text, anyOf('mineyours', 'yoursmine'));
    });

    test('a bad state is refused', () {
      final crdt = FugueText.fromText('keep me', a);
      for (final bad in [
        Uint8List(0),
        Uint8List.fromList([1, 2, 3, 4, 5]),
        Uint8List.fromList(List.filled(40, 0xff)),
      ]) {
        expect(() => crdt.merge(bad), throwsFormatException);
        expect(crdt.text, 'keep me');
      }
    });

    test('converges: 3 replicas, random edits, random delivery', () {
      final rounds =
          int.tryParse(Platform.environment['CEPHAL_FUZZ_ROUNDS'] ?? '') ??
          defaultRounds;
      for (var seed = 0; seed < rounds; seed++) {
        final r = Random(seed);
        final start = randomText(r, 12);
        final replicas = [
          for (final id in [a, b, c]) FugueText.fromText(start, id),
        ];
        final inbox = [for (var i = 0; i < 3; i++) <Uint8List>[]];
        for (var step = 0; step < 40; step++) {
          final i = r.nextInt(3);
          switch (r.nextInt(3)) {
            case 0:
              final after = randomEdit(r, replicas[i].text);
              replicas[i].edit(after);
              expect(replicas[i].text, after, reason: 'seed $seed');
            case 1:
              inbox[(i + 1 + r.nextInt(2)) % 3].add(replicas[i].encode());
            case 2:
              if (inbox[i].isEmpty) break;
              final m = r.nextInt(inbox[i].length);
              replicas[i].merge(inbox[i][m]);
              // Sometimes delivered twice.
              if (r.nextInt(4) != 0) inbox[i].removeAt(m);
          }
        }
        final finals = [for (final x in replicas) x.encode()];
        for (final x in replicas) {
          for (final f in finals) {
            x.merge(f);
          }
        }
        expect(
          replicas.map((x) => x.text).toSet().length,
          1,
          reason: 'seed $seed: ${replicas.map((x) => x.text).toList()}',
        );
        // A state rebuilt from its encoding reads the same.
        final again = FugueText.decode(replicas[0].encode(), a);
        expect(again.text, replicas[0].text, reason: 'seed $seed');
      }
    });
  });

  group('FugueText encoding', () {
    test('equal states encode to equal bytes', () {
      final x = FugueText.fromText('abc', a)..edit('aXbc');
      final y = FugueText.fromText('abc', b)..edit('abcY');
      final one = FugueText.decode(x.encode(), a)..merge(y.encode());
      final two = FugueText.decode(y.encode(), b)..merge(x.encode());
      expect(one.encode(), two.encode());
    });

    test('the state of a text before sync is built without a tree', () {
      for (final t in ['', 'a', 'Getting started 🚀', 'é' * 300]) {
        final state = FugueText.initialState(t);
        expect(FugueText.decode(state, a).encode(), state);
        expect(FugueText.decode(state, a).text, t);
      }
    });

    test('deletions do not cut runs', () {
      final crdt = FugueText(a)..edit('a' * 1000);
      for (var i = 0; i < 50; i++) {
        final t = crdt.text;
        crdt.edit(t.substring(0, i * 10) + t.substring(i * 10 + 1));
      }
      expect(crdt.encode().length, lessThan(1000 + 40 + 50 * 3));
    });

    test('text typed in order is one run', () {
      final crdt = FugueText(a)..edit('a' * 1000);
      expect(crdt.encode().length, lessThan(1000 + 40));
    });

    test('a long chain does not overflow the stack', () {
      final crdt = FugueText(a);
      final buffer = StringBuffer();
      for (var i = 0; i < 2000; i++) {
        buffer.write('x');
        crdt.edit(buffer.toString());
      }
      final copy = FugueText.decode(crdt.encode(), b);
      expect(copy.text.length, 2000);
    });

    test('a state with a missing parent is refused', () {
      final x = FugueText.fromText('ab', a)..edit('aXb');
      final bytes = x.encode();
      // Drop the genesis replica's run: X's parent is missing.
      final y = FugueText(b);
      expect(
        () => y.merge(Uint8List.fromList(bytes.sublist(0, 10))),
        throwsFormatException,
      );
      expect(y.text, '');
    });
  });
}
