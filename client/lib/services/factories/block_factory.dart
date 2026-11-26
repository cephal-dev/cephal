import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/factories/id_factory.dart';

class BlockFactory {
  /// Create a new block with defaults
  static Block create({
    String? parent,
    BlockType type = BlockType.paragraph,
    double order = 0,
    String? id,
  }) {
    final now = DateTime.now();
    return Block(
      id: id ?? IdFactory.generate(),
      parentId: parent,
      type: type,
      order: order,
      createdAt: now,
      updatedAt: now,
    );
  }
}
