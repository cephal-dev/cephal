import 'package:Cephal/models/search_result.dart';
import 'package:Cephal/semantic/semantic_index.dart';

/// How a note was found: by its words (bm25), by its meaning, or both.
enum MatchKind { words, meaning, both }

/// One note of the hybrid search (FR-7.9), with what explains it (FR-7.12).
class HybridResult {
  const HybridResult({
    required this.noteId,
    required this.noteTitle,
    required this.kind,
    required this.score,
    this.keyword,
    this.semantic,
  });

  final String noteId;
  final String noteTitle;
  final MatchKind kind;

  /// The fused score: higher is better.
  final double score;

  /// The best keyword hit of the note, when its words matched.
  final SearchResult? keyword;

  /// Its closest passage, when its meaning matched.
  final SemanticMatch? semantic;

  /// What a tap opens: the keyword hit (it may be a folder, an image or a
  /// PDF), else the closest passage.
  SearchResult get target =>
      keyword ??
      SearchResult(
        blockId: semantic!.blockId,
        blockType: 'paragraph',
        content: semantic!.blockText,
        noteId: semantic!.noteId,
        noteTitle: semantic!.noteTitle,
      );

  @override
  String toString() =>
      'HybridResult($noteTitle, ${kind.name}, ${score.toStringAsFixed(4)})';
}

/// Merges the keyword and the semantic results into one list (FR-7.9) by
/// reciprocal rank fusion: a note gets `weight / (k + rank)` from each list
/// it is in, and the sums are compared. A bm25 score and a cosine cannot be
/// compared, their ranks can; a note found both ways comes first.
///
/// Keyword results are blocks: a note counts once, at the rank of its best
/// block. Words weigh a little more than meaning, so that an exact name is
/// not passed by notes that are only about the same thing.
class HybridSearch {
  HybridSearch._();

  /// The usual constant of reciprocal rank fusion: it keeps the first ranks
  /// from weighing everything.
  static const k = 60.0;

  static const wordsWeight = 1.0;
  static const meaningWeight = 0.8;

  static List<HybridResult> fuse(
    List<SearchResult> keyword,
    List<SemanticMatch> semantic, {
    double wordsWeight = HybridSearch.wordsWeight,
    double meaningWeight = HybridSearch.meaningWeight,
    int limit = 30,
  }) {
    final byWords = <String, (int, SearchResult)>{};
    for (final r in keyword) {
      byWords.putIfAbsent(r.noteId, () => (byWords.length, r));
    }
    final byMeaning = <String, (int, SemanticMatch)>{};
    for (final m in semantic) {
      byMeaning.putIfAbsent(m.noteId, () => (byMeaning.length, m));
    }

    final out = <HybridResult>[];
    for (final id in {...byWords.keys, ...byMeaning.keys}) {
      final w = byWords[id];
      final m = byMeaning[id];
      final score =
          (w == null ? 0.0 : wordsWeight / (k + w.$1 + 1)) +
          (m == null ? 0.0 : meaningWeight / (k + m.$1 + 1));
      out.add(
        HybridResult(
          noteId: id,
          noteTitle: w?.$2.noteTitle ?? m!.$2.noteTitle,
          kind:
              w != null && m != null
                  ? MatchKind.both
                  : w != null
                  ? MatchKind.words
                  : MatchKind.meaning,
          score: score,
          keyword: w?.$2,
          semantic: m?.$2,
        ),
      );
    }
    // Ties keep the keyword order first.
    out.sort((a, b) {
      final c = b.score.compareTo(a.score);
      if (c != 0) return c;
      return (byWords[a.noteId]?.$1 ?? 1 << 30).compareTo(
        byWords[b.noteId]?.$1 ?? 1 << 30,
      );
    });
    return out.take(limit).toList();
  }

  /// The keyword results alone, one per note, as [fuse] would list them
  /// before the semantic ones arrive.
  static List<HybridResult> wordsOnly(List<SearchResult> keyword) =>
      fuse(keyword, const []);

  /// [shown] with the notes of [semantic] it lacks added at the end, in
  /// their order: for semantic results that came too late to be merged, so
  /// that nothing on screen moves.
  static List<HybridResult> appendLate(
    List<HybridResult> shown,
    List<SemanticMatch> semantic,
  ) {
    final ids = {for (final r in shown) r.noteId};
    final words = {for (final r in shown) r.noteId: r};
    final out = [
      for (final r in shown)
        // A note on screen that the meaning confirms says so, in place.
        if (semantic.any((m) => m.noteId == r.noteId))
          HybridResult(
            noteId: r.noteId,
            noteTitle: r.noteTitle,
            kind: MatchKind.both,
            score: r.score,
            keyword: r.keyword,
            semantic: semantic.firstWhere((m) => m.noteId == r.noteId),
          )
        else
          r,
    ];
    for (final m in semantic) {
      if (ids.contains(m.noteId) || words.containsKey(m.noteId)) continue;
      out.add(
        HybridResult(
          noteId: m.noteId,
          noteTitle: m.noteTitle,
          kind: MatchKind.meaning,
          score: 0,
          semantic: m,
        ),
      );
    }
    return out;
  }
}
