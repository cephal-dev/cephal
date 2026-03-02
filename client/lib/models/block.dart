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
  final String? parentId;
  String content;
  BlockType type;
  int order;
  final DateTime createdAt;
  DateTime updatedAt;
  Map<String, dynamic>? metadata; // For image blocks: {url: '', alt: '', width: '', height: ''}

  Block({
    required this.id,
    required this.parentId,
    required this.content,
    this.type = BlockType.paragraph,
    required this.order,
    required this.createdAt,
    required this.updatedAt,
    this.metadata,
  });

  /// Check if this block is an image block
  bool get isImage => type == BlockType.image;

  /// Get image URL for image blocks
  String? get imageUrl => isImage ? (metadata?['url'] as String?) : null;

  /// Get alt text for image blocks
  String get altText => isImage ? content : '';
}
