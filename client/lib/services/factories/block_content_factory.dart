import 'package:client/models/block_content.dart';
import 'package:client/services/factories/id_factory.dart';

class BlockContentFactory {
  static BlockContent create({
    required String blockId,
    required String content,
  }) {
    final now = DateTime.now();
    return BlockContent(
      id: IdFactory.generate(),
      blockId: blockId,
      content: content,
      createdAt: now,
      updatedAt: now,
    );
  }
}
