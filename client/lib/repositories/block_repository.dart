import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_content.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/block_factory.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';

/// Repository for block-related database operations.
/// Provides a clean abstraction layer over direct database access.
class BlockRepository {
  /// Creates a new folder block with the given name and parent ID.
  /// Returns the created folder block.
  Future<Block> createFolder({
    required String name,
    required String parentId,
  }) async {
    final folder = BlockFactory.create(
      type: BlockType.folder,
      parent: parentId,
    );
    final folderContent = BlockContentFactory.create(
      content: name,
      blockId: folder.id,
    );

    await BlockDatabase.instance.insertBlock(folder);
    await BlockContentDatabase.instance.insertBlockContent(
      folderContent,
      folder,
    );

    return folder;
  }

  /// Creates a new block of the specified type.
  Future<Block> createBlock({
    required BlockType type,
    String? parentId,
    String? content,
  }) async {
    final block = BlockFactory.create(type: type, parent: parentId);

    if (content != null) {
      final blockContent = BlockContentFactory.create(
        content: content,
        blockId: block.id,
      );
      await BlockContentDatabase.instance.insertBlockContent(
        blockContent,
        block,
      );
    }

    await BlockDatabase.instance.insertBlock(block);
    return block;
  }

  /// Gets a block by its ID.
  Future<Block?> getBlock(String id) async {
    return BlockDatabase.instance.getBlockById(id);
  }

  /// Gets all blocks with the specified parent ID.
  Future<List<Block>> getBlocksByParent(String parentId) async {
    // Note: The current database doesn't have a direct method for this.
    // We would need to implement it or use a different approach.
    // For now, returning empty list as a placeholder.
    // TODO: Implement proper parent-child relationship queries
    return <Block>[];
  }

  /// Gets the content for a block.
  Future<BlockContent?> getBlockContent(String blockId) async {
    return BlockContentDatabase.instance.selectBlockContent(blockId);
  }

  /// Updates a block's content.
  Future<void> updateBlockContent({
    required String blockId,
    required String content,
  }) async {
    try {
      // Get the existing block content first
      final existingContent = await BlockContentDatabase.instance
          .selectBlockContent(blockId);

      // Get the block
      final block = await BlockDatabase.instance.getBlockById(blockId);
      if (block == null) return;

      // Update with new content
      final updatedContent = BlockContent(
        id: existingContent.id,
        blockId: blockId,
        content: content,
        createdAt: existingContent.createdAt,
        updatedAt: DateTime.now(),
      );
      await BlockContentDatabase.instance.updateBlockContent(
        updatedContent,
        block,
      );
    } catch (e) {
      // Handle case where content doesn't exist
      debugPrint('Failed to update block content: $e');
      rethrow;
    }
  }

  /// Deletes a block and its associated content.
  Future<void> deleteBlock(String blockId) async {
    await BlockContentDatabase.instance.deleteBlockContent(blockId);
    await BlockDatabase.instance.deleteBlock(blockId);
  }
}
