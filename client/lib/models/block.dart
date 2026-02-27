enum BlockType {
  note,
  folder,
  paragraph,
  heading1,
  heading2,
  heading3,
  listItem,
  quote,
  code,
  image,      // New image block type
}

class Block {
  final String id;
  final String noteId;
  String content;
  BlockType type;
  int order;
  final DateTime createdAt;
  DateTime updatedAt;
  Map<String, dynamic>? metadata; // For image blocks: {url: '', alt: '', width: '', height: ''}

  Block({
    required this.id,
    required this.noteId,
    required this.content,
    this.type = BlockType.paragraph,
    required this.order,
    required this.createdAt,
    required this.updatedAt,
    this.metadata,
  });

  /// Create an image block
  factory Block.image({
    required String id,
    required String noteId,
    required String imageUrl,
    String altText = '',
    required int order,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Block(
      id: id,
      noteId: noteId,
      content: altText,
      type: BlockType.image,
      order: order,
      createdAt: createdAt ?? DateTime.now(),
      updatedAt: updatedAt ?? DateTime.now(),
      metadata: {
        'url': imageUrl,
        'alt': altText,
        'width': '',
        'height': '',
      },
    );
  }

  /// Check if this block is an image block
  bool get isImage => type == BlockType.image;

  /// Get image URL for image blocks
  String? get imageUrl => isImage ? (metadata?['url'] as String?) : null;

  /// Get alt text for image blocks
  String get altText => isImage ? content : '';
}
