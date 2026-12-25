import 'dart:math';
import 'dart:typed_data';

import 'package:Cephal/semantic/note_vectors.dart';
import 'package:Cephal/semantic/vectors.dart';
import 'package:flutter_test/flutter_test.dart';

/// The vectors of the notes in memory (FR-7.8), against a plain list.
void main() {
  test('the closest notes, as notes come, change and go', () {
    final r = Random(1);
    Float32List vector() => Vectors.normalize(
      Float32List.fromList([
        for (var i = 0; i < 16; i++) r.nextDouble() - 0.5,
      ]),
    );
    final notes = NoteVectors(16);
    final plain = <String, Float32List>{};
    void check(int count, Set<String> exclude) {
      final query = vector();
      final expected = [
        for (final MapEntry(:key, :value) in plain.entries)
          if (!exclude.contains(key)) (key, Vectors.dot(query, value)),
      ]..sort((a, b) => b.$2.compareTo(a.$2));
      final found = notes.closest(query, count, exclude: exclude);
      expect(found.map((f) => f.$1), expected.take(count).map((e) => e.$1));
      for (final (i, (_, score)) in found.indexed) {
        expect(score, closeTo(expected[i].$2, 1e-5));
      }
    }

    check(5, {});
    for (var i = 0; i < 2600; i++) {
      plain['n$i'] = notes['n$i'] = vector();
    }
    check(50, {});
    check(50, {for (var i = 0; i < 1300; i++) 'n$i'});
    for (var i = 0; i < 1700; i++) {
      final id = 'n${r.nextInt(2700)}';
      if (r.nextBool()) {
        plain.remove(id);
        notes.remove(id);
      } else {
        plain[id] = notes[id] = vector();
      }
    }
    expect(notes.length, plain.length);
    expect(notes['n1'], plain['n1']);
    check(50, {});
    check(5000, {});
    expect(() => notes['x'] = Float32List(8), throwsArgumentError);
  });
}
