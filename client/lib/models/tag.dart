/// A tag with how much it is used. Counts include nested tags
/// (`topic` counts the uses of `topic/sub`).
class TagUsage {
  final String tag;
  final int noteCount;
  final int blockCount;

  const TagUsage({
    required this.tag,
    required this.noteCount,
    required this.blockCount,
  });
}

/// A block that carries a tag, with the note that contains it.
class TaggedBlock {
  final String noteId;
  final String noteTitle;
  final String blockId;
  final String content;

  const TaggedBlock({
    required this.noteId,
    required this.noteTitle,
    required this.blockId,
    required this.content,
  });
}
