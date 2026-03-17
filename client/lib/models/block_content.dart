class BlockContent {
  final String id;
  final String blockId;
  String? content;
  final DateTime createdAt;
  DateTime updatedAt;

  BlockContent({
    required this.id,
    required this.blockId,
    required this.content,
    required this.createdAt,
    required this.updatedAt,
  });

  void merge(BlockContent blockContent) {
    if (blockContent.content != null && blockContent.content!.isNotEmpty) {
      content = (content ?? "") + blockContent.content!;
      print("merged block content ${content}");
      updatedAt = DateTime.now();
    }
  }
}
