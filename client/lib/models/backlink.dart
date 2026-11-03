/// A block in another note that links to the current note with `[[...]]`.
class Backlink {
  final String sourceNoteId;
  final String sourceNoteTitle;
  final String sourceBlockId;

  /// Full text of the linking block, used as context.
  final String content;

  const Backlink({
    required this.sourceNoteId,
    required this.sourceNoteTitle,
    required this.sourceBlockId,
    required this.content,
  });
}
