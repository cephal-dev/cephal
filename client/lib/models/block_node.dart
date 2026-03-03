import 'package:client/models/block.dart';
import 'package:client/models/block_content.dart';

class BlockNode {
  final String id;
  BlockType type;
  final double order;

  final BlockContent blockContent;
  final List<BlockNode> children;

  DateTime createdAt;
  DateTime updatedAt;

  BlockNode({
    required this.id,
    required this.type,
    required this.order,
    required this.blockContent,
    required this.children,
    required this.createdAt,
    required this.updatedAt,
  });
}