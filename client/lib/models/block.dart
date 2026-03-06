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
  webbookmark,
}

class Block {
  final String id;
  final String? parentId;
  BlockType type;
  double order;
  final DateTime createdAt;
  DateTime updatedAt;
  Map<String, dynamic>? metadata; // For image blocks: {url: '', alt: '', width: '', height: ''}

  Block({
    required this.id,
    required this.parentId,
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

}
