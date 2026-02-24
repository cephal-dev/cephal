enum BlockType {
  paragraph,
  heading1,
  heading2,
  heading3,
  listItem,
  quote,
  code,
}

class Block {
  final String id;
  final String noteId;
  String content;
  BlockType type;
  int order;
  final DateTime createdAt;
  DateTime updatedAt;

  Block({
    required this.id,
    required this.noteId,
    required this.content,
    this.type = BlockType.paragraph,
    required this.order,
    required this.createdAt,
    required this.updatedAt,
  });
}
