import 'package:Cephal/components/block_node_tile.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';

import 'package:flutter/material.dart';

class BlockListView extends StatelessWidget {
  final List<BlockNode> nodes;
  final bool isGridView;
  final Future<void> Function(BlockNode) onDelete;
  final Future<void> Function(BuildContext, int, {BlockNode? node}) onTap;
  final Future<void> Function(BlockNode dropped, BlockNode target)
  onDroppedOntoFolder;
  final Future<void> Function(BlockNode dropped) onDroppedToRoot;
  final Future<void> Function(BlockNode folder)? onFolderTap;

  /// Ids of the pinned items, and the action of their pin button (FR-4.10).
  final Set<String> pinnedIds;
  final Future<void> Function(BlockNode node)? onTogglePin;

  const BlockListView({
    super.key,
    required this.nodes,
    required this.isGridView,
    required this.onDelete,
    required this.onTap,
    required this.onDroppedOntoFolder,
    required this.onDroppedToRoot,
    this.onFolderTap,
    this.pinnedIds = const {},
    this.onTogglePin,
  });

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final columnCount = (screenWidth / 180).floor().clamp(2, 6);

    return isGridView
        ? GridView.builder(
          padding: const EdgeInsets.all(8.0),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columnCount,
            childAspectRatio: 1.5,
            crossAxisSpacing: 8.0,
            mainAxisSpacing: 8.0,
          ),
          itemCount: nodes.length,
          itemBuilder: (context, index) {
            final node = nodes[index];
            return BlockNodeTile(
              node: node,
              isGridView: true,
              onTap:
                  node.type == BlockType.folder && onFolderTap != null
                      ? (context, order, {node}) => onFolderTap!(node!)
                      : onTap,
              order: index,
              onDelete: onDelete,
              onDroppedOntoFolder: onDroppedOntoFolder,
              onDroppedToRoot: onDroppedToRoot,
              isPinned: pinnedIds.contains(node.id),
              onTogglePin: onTogglePin,
            );
          },
        )
        : ListView.builder(
          itemCount: nodes.length,
          itemBuilder: (context, index) {
            final node = nodes[index];
            return BlockNodeTile(
              node: node,
              isGridView: false,
              onTap:
                  node.type == BlockType.folder && onFolderTap != null
                      ? (context, order, {node}) => onFolderTap!(node!)
                      : onTap,
              order: index,
              onDelete: onDelete,
              onDroppedOntoFolder: onDroppedOntoFolder,
              onDroppedToRoot: onDroppedToRoot,
              isPinned: pinnedIds.contains(node.id),
              onTogglePin: onTogglePin,
            );
          },
        );
  }
}
