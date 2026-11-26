/// One change between two texts, in code points of the old text: at
/// [start], [deleted] code points removed and [inserted] put in their place.
class TextHunk {
  const TextHunk(this.start, this.deleted, this.inserted);

  final int start;
  final int deleted;

  /// Code points.
  final List<int> inserted;

  @override
  String toString() =>
      'TextHunk($start, -$deleted, +"${String.fromCharCodes(inserted)}")';
}

/// The changes that turn one text into another (sync design §4.3): the
/// common prefix and suffix are cut, then a Myers diff finds the edits of
/// the middle, so two edits far apart stay two small changes. Works on code
/// points, so a hunk never cuts a surrogate pair.
class TextDiff {
  TextDiff._();

  /// Above this many edits in the middle, the middle is one replacement:
  /// the trace of Myers grows with the square of the distance.
  static const maxEdits = 400;

  static List<TextHunk> of(String before, String after) {
    if (before == after) return const [];
    final a = before.runes.toList(growable: false);
    final b = after.runes.toList(growable: false);
    var prefix = 0;
    while (prefix < a.length && prefix < b.length && a[prefix] == b[prefix]) {
      prefix++;
    }
    var suffix = 0;
    while (suffix < a.length - prefix &&
        suffix < b.length - prefix &&
        a[a.length - 1 - suffix] == b[b.length - 1 - suffix]) {
      suffix++;
    }
    final midA = a.sublist(prefix, a.length - suffix);
    final midB = b.sublist(prefix, b.length - suffix);
    if (midA.isEmpty || midB.isEmpty) {
      return [TextHunk(prefix, midA.length, midB)];
    }
    final hunks = _myers(midA, midB);
    if (hunks == null) return [TextHunk(prefix, midA.length, midB)];
    return [
      for (final h in hunks) TextHunk(h.start + prefix, h.deleted, h.inserted),
    ];
  }

  /// Myers' O(ND) diff, null when it needs more than [maxEdits] edits.
  static List<TextHunk>? _myers(List<int> a, List<int> b) {
    final n = a.length, m = b.length;
    final limit = maxEdits < n + m ? maxEdits : n + m;
    final offset = limit + 1;
    var v = List<int>.filled(2 * limit + 3, 0);
    final trace = <List<int>>[];
    for (var d = 0; d <= limit; d++) {
      trace.add(List<int>.of(v));
      for (var k = -d; k <= d; k += 2) {
        var x =
            (k == -d || (k != d && v[offset + k - 1] < v[offset + k + 1]))
                ? v[offset + k + 1]
                : v[offset + k - 1] + 1;
        var y = x - k;
        while (x < n && y < m && a[x] == b[y]) {
          x++;
          y++;
        }
        v[offset + k] = x;
        if (x >= n && y >= m) return _hunks(trace, offset, a, b);
      }
    }
    return null;
  }

  static List<TextHunk> _hunks(
    List<List<int>> trace,
    int offset,
    List<int> a,
    List<int> b,
  ) {
    // Walk back from the end: 0 = equal, 1 = delete a[x], 2 = insert b[y].
    final ops = <(int kind, int x, int y)>[];
    var x = a.length, y = b.length;
    for (var d = trace.length - 1; d >= 0; d--) {
      final v = trace[d];
      final k = x - y;
      final prevK =
          (k == -d || (k != d && v[offset + k - 1] < v[offset + k + 1]))
              ? k + 1
              : k - 1;
      final prevX = v[offset + prevK];
      final prevY = prevX - prevK;
      while (x > prevX && y > prevY) {
        x--;
        y--;
        ops.add((0, x, y));
      }
      if (d > 0) {
        if (x == prevX) {
          ops.add((2, x, prevY));
        } else {
          ops.add((1, prevX, y));
        }
      }
      x = prevX;
      y = prevY;
    }
    final hunks = <TextHunk>[];
    int? start;
    var deleted = 0;
    var inserted = <int>[];
    void close() {
      if (start != null) hunks.add(TextHunk(start!, deleted, inserted));
      start = null;
      deleted = 0;
      inserted = <int>[];
    }

    for (final (kind, ox, oy) in ops.reversed) {
      if (kind == 0) {
        close();
        continue;
      }
      start ??= ox;
      if (kind == 1) {
        deleted++;
      } else {
        inserted.add(b[oy]);
      }
    }
    close();
    return hunks;
  }

  /// Applies [hunks] (as [of] gives them) to [before]; for tests.
  static String apply(String before, List<TextHunk> hunks) {
    final a = before.runes.toList();
    for (final h in hunks.reversed) {
      a.replaceRange(h.start, h.start + h.deleted, h.inserted);
    }
    return String.fromCharCodes(a);
  }
}
