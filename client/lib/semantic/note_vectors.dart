import 'dart:math' as math;
import 'dart:typed_data';

import 'package:Cephal/native/kernels.dart';

/// The vector of each note, in memory (FR-7.8): side by side in a few large
/// blocks, so that comparing a query with 50 000 notes is one product of
/// matrices, not 50 000 calls.
class NoteVectors {
  NoteVectors(this.dimension);

  final int dimension;

  /// Notes per block: a block is never moved, however many notes there are.
  static const _rows = 1024;

  final _blocks = <Float32List>[];
  final _ids = <String>[];
  final _places = <String, int>{};

  int get length => _ids.length;

  Float32List _row(int place) => Float32List.sublistView(
    _blocks[place ~/ _rows],
    place % _rows * dimension,
    (place % _rows + 1) * dimension,
  );

  /// The vector of [id]; null when it has none.
  Float32List? operator [](String id) {
    final place = _places[id];
    return place == null ? null : _row(place);
  }

  void operator []=(String id, Float32List vector) {
    if (vector.length != dimension) throw ArgumentError('another model');
    var place = _places[id];
    if (place == null) {
      place = _ids.length;
      if (place == _blocks.length * _rows) {
        _blocks.add(Float32List(_rows * dimension));
      }
      _ids.add(id);
      _places[id] = place;
    }
    _row(place).setAll(0, vector);
  }

  void remove(String id) {
    final place = _places.remove(id);
    if (place == null) return;
    // The last one takes its place.
    final last = _ids.removeLast();
    if (last == id) return;
    _row(place).setAll(0, _row(_ids.length));
    _ids[place] = last;
    _places[last] = place;
  }

  /// The [count] notes closest to [vector], the closest first, with their
  /// cosine; those of [exclude] left out.
  List<(String, double)> closest(
    Float32List vector,
    int count, {
    Set<String> exclude = const {},
  }) {
    final best = <(int, double)>[];
    for (var b = 0; b * _rows < _ids.length; b++) {
      final rows = math.min(_rows, _ids.length - b * _rows);
      final scores = matmul(
        vector,
        _blocks[b],
        tokens: 1,
        inputs: dimension,
        // By four; what is past the last note is not looked at.
        outputs: (rows + 3) ~/ 4 * 4,
      );
      for (var i = 0; i < rows; i++) {
        final score = scores[i];
        if (best.length == count && score <= best.last.$2) continue;
        if (exclude.isNotEmpty && exclude.contains(_ids[b * _rows + i])) {
          continue;
        }
        if (best.length == count) best.removeLast();
        var at = best.length;
        while (at > 0 && best[at - 1].$2 < score) {
          at--;
        }
        best.insert(at, (b * _rows + i, score));
      }
    }
    return [for (final (place, score) in best) (_ids[place], score)];
  }
}
