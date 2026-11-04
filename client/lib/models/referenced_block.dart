/// The block a `((block-id))` reference points to (FR-5.11).
class ReferencedBlock {
  final String id;

  /// The note that holds the block (its parent), or null at the root.
  final String? noteId;
  final String noteTitle;
  final String type;
  final String text;

  const ReferencedBlock({
    required this.id,
    required this.noteId,
    required this.noteTitle,
    required this.type,
    required this.text,
  });
}
