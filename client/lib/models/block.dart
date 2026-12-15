enum BlockType {
  note,
  folder,
  paragraph,
  heading1,
  heading2,
  heading3,
  listItem,
  numberedItem,
  quote,
  code,
  // To-do items (FR-3.20): the checked state is the type, so it is saved,
  // searched, exported and synchronised like any other block.
  todoItem,
  todoDone,
  image,
  webbookmark,
  document,
  // Any other file (FR-9.12): its content is the attachment reference, like
  // an image or a PDF.
  file,
  // A recording (FR-9.7): its content is the attachment reference of a WAV
  // file; the transcript follows it as ordinary text blocks.
  audio,
  // A query (FR-8.6): its text is a query, its result is drawn under it and
  // never stored.
  query,
  // A list of to-dos (FR-3.32): it holds the items that follow each other,
  // has no text, and carries how they show (`todo_view`). The editor makes
  // and removes it; Markdown does not see it.
  todoList,
  // A table (FR-3.24): its text is the Markdown table, read and changed
  // through `TableModel`; drawn as a grid of cells.
  table,
}

/// The block types whose content is an attachment reference
/// (`attachments/<id>/<name>`, FR-2.11): images, PDFs, other files and
/// recordings.
const attachmentTypes = {
  BlockType.image,
  BlockType.document,
  BlockType.file,
  BlockType.audio,
};

/// [attachmentTypes] as an SQL list, for `type IN $attachmentTypesSql`.
const attachmentTypesSql = "('image', 'document', 'file', 'audio')";

extension BlockTypeAttachment on BlockType {
  /// Whether the content of a block of this type is an attachment reference.
  bool get isAttachment => attachmentTypes.contains(this);

  /// Whether the text of a block of this type is kept as typed (FR-3.11,
  /// FR-8.6): no tag, link or reference is read in it, no Markdown shortcut
  /// applies, Enter adds a line.
  bool get isVerbatim => verbatimTypes.contains(this);
}

/// The block types whose text is kept as typed: code, and queries (a
/// `#tag` in a query asks for the tag, it does not tag the note).
const verbatimTypes = {BlockType.code, BlockType.query};

/// [verbatimTypes] as an SQL list, for `type IN $verbatimTypesSql`.
const verbatimTypesSql = "('code', 'query')";

class Block {
  final String id;
  final String? parentId;
  BlockType type;
  double order;
  final DateTime createdAt;
  DateTime updatedAt;
  Map<String, dynamic>?
  metadata; // For image blocks: {url: '', alt: '', width: '', height: ''}

  Block({
    required this.id,
    required this.parentId,
    this.type = BlockType.paragraph,
    required this.order,
    required this.createdAt,
    required this.updatedAt,
    this.metadata,
  });
}
