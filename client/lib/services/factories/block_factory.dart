import '../../models/block.dart';
import 'id_factory.dart';

class BlockFactory {
  /// Create a new block with defaults
  static Block create({
    required String noteId,
    String content = '',
    BlockType type = BlockType.paragraph,
    int order = 0,
    String? parentBlockId,
  }) {
    final now = DateTime.now();
    return Block(
      id: IdFactory.generate(),
      noteId: noteId,
      content: content,
      type: type,
      order: order,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// Create a new image block
  static Block createImage({
    required String noteId,
    required String imageUrl,
    String altText = '',
    int order = 0,
  }) {
    return Block.image(
      id: IdFactory.generate(),
      noteId: noteId,
      imageUrl: imageUrl,
      altText: altText,
      order: order,
    );
  }
}
