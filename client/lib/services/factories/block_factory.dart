import '../../models/block.dart';
import 'id_factory.dart';

class BlockFactory {
  /// Create a new block with defaults
  static Block create({
    String? parent,
    String content = '',
    BlockType type = BlockType.paragraph,
    int order = 0,
  }) {
    final now = DateTime.now();
    return Block(
      id: IdFactory.generate(),
      parentId: parent,
      content: content,
      type: type,
      order: order,
      createdAt: now,
      updatedAt: now,
    );
  }

}
