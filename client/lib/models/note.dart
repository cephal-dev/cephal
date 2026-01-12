import 'package:client/models/block.dart';

class Note {
  final String id;
  String title;
  String? folderId;
  final DateTime createdAt;
  DateTime updatedAt;
  final List<Block> blocks;
  int isSync;

  Note({
    required this.id,
    required this.title,
    this.folderId,
    required this.createdAt,
    required this.updatedAt,
    required this.blocks,
    required this.isSync,
  });
}
