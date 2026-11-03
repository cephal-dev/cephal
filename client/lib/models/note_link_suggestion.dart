class NoteLinkSuggestion {
  final String noteId;
  final String noteTitle;

  /// Matching block content snippet (null when the note title itself matched).
  final String? snippet;

  const NoteLinkSuggestion({
    required this.noteId,
    required this.noteTitle,
    this.snippet,
  });
}
