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
}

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
