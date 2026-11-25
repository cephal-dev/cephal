class SearchResult {
  final String blockId;
  final String blockType;
  final String content;
  final String noteId;
  final String noteTitle;

  /// The weighted bm25 rank of a keyword match, lower is better.
  final double? rank;

  SearchResult({
    required this.blockId,
    required this.blockType,
    required this.content,
    required this.noteId,
    required this.noteTitle,
    this.rank,
  });
}
