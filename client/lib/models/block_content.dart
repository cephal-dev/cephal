class BlockContent {
  final String id;
  final String blockId;
  final String content;
  final DateTime createdAt;
  DateTime updatedAt;

  BlockContent({
    required this.id,
    required this.blockId,
    required this.content,
    required this.createdAt,
    required this.updatedAt,
  });
}