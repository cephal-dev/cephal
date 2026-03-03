class BlockProperty {
  final String id;
  final String blockId;
  final String key;
  final String value;
  final DateTime createdAt;
  DateTime updatedAt;

  BlockProperty({
    required this.id,
    required this.blockId,
    required this.key,
    required this.value,
    required this.createdAt,
    required this.updatedAt,
  });
}
