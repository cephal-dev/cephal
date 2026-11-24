class NoteLinkSuggestion {
  final String noteId;
  final String noteTitle;

  /// Matching block content snippet (null when the note title itself matched).
  final String? snippet;

  /// For an alias (FR-6.8): the title of the note it names. [noteTitle] is
  /// then the alias, which is what the link is written with.
  final String? aliasOf;

  const NoteLinkSuggestion({
    required this.noteId,
    required this.noteTitle,
    this.snippet,
    this.aliasOf,
  });
}
