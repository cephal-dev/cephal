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
  image,
  webbookmark,
  document,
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
