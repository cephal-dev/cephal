class Folder {
 final String id;
   String? parentId;
  String? name;
  final DateTime createdAt;
  DateTime updatedAt;

  Folder({
    required this.id,
    this.parentId,
    required this.createdAt,
    required this.updatedAt
  });
}
