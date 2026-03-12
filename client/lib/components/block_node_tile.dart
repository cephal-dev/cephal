import 'package:any_link_preview/any_link_preview.dart';
import 'package:client/models/block.dart';
import 'package:client/models/block_node.dart';
import 'package:flutter/material.dart';

class BlockNodeTile extends StatelessWidget {
  final BlockNode node;
  final Future<void> Function(BlockNode) onDelete;
  final Future<void> Function(BuildContext, int, {BlockNode? node}) onTap;
  final int order;
  final Future<void> Function(BlockNode dropped, BlockNode target)
  onDroppedOntoFolder;
  final Future<void> Function(BlockNode dropped) onDroppedToRoot;

  const BlockNodeTile({
    super.key,
    required this.node,
    required this.onDelete,
    required this.onTap,
    required this.order,
    required this.onDroppedOntoFolder,
    required this.onDroppedToRoot,
  });

  // Returns true if [needle] is anywhere in the subtree rooted at [root].
  // Used to prevent creating folder cycles when dropping.
  bool _isDescendant(BlockNode root, BlockNode needle) {
    for (final child in root.children ?? []) {
      if (child.id == needle.id) return true;
      if (_isDescendant(child, needle)) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    switch (node.type) {
      case BlockType.folder:
        return _buildFolder(context);
      case BlockType.note:
        return _buildNote(context);
      case BlockType.webbookmark:
        return _buildBookmark();
      default:
        return const SizedBox.shrink();
    }
  }

  // ---------------------------------------------------------------------------
  // Note
  // ---------------------------------------------------------------------------

  Widget _buildNote(BuildContext context) {
    final tile = ListTile(
      title: Text(node.blockContent.content ?? ''),
      subtitle: Text(
        'Updated: ${node.updatedAt.day}/${node.updatedAt.month}/${node.updatedAt.year}',
      ),
      onTap: () => onTap(context, order, node: node),
      trailing: IconButton(
        icon: const Icon(Icons.delete),
        onPressed: () => onDelete(node),
      ),
    );

    return Draggable<BlockNode>(
      data: node,
      feedback: _DragFeedback(
        title: node.blockContent.content ?? '',
        icon: Icons.article_outlined,
      ),
      childWhenDragging: Opacity(opacity: 0.3, child: tile),
      child: tile,
    );
  }

  // ---------------------------------------------------------------------------
  // Folder
  // ---------------------------------------------------------------------------

  Widget _buildFolder(BuildContext context) {
    return Draggable<BlockNode>(
      data: node,
      feedback: _DragFeedback(
        title: node.blockContent.content ?? '',
        icon: Icons.folder,
      ),
      childWhenDragging: Opacity(
        opacity: 0.3,
        child: _folderDropTarget(context),
      ),
      child: _folderDropTarget(context),
    );
  }

  Widget _folderDropTarget(BuildContext context) {
    return DragTarget<BlockNode>(
      onWillAcceptWithDetails: (details) {
        final dropped = details.data;
        // Reject self-drop and moves that would create a cycle.
        return dropped.id != node.id && !_isDescendant(dropped, node);
      },
      onAcceptWithDetails: (details) =>
          onDroppedOntoFolder(details.data, node),
      builder: (context, candidateData, _) {
        final isHovered = candidateData.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          margin: const EdgeInsets.symmetric(vertical: 2),
          decoration: BoxDecoration(
            color: isHovered
                ? Theme.of(
                    context,
                  ).colorScheme.primaryContainer.withValues(alpha: 0.5)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: isHovered
                ? Border.all(
                    color: Theme.of(context).colorScheme.primary,
                    width: 1.5,
                  )
                : null,
          ),
          child: ExpansionTile(
            leading: Icon(
              isHovered ? Icons.folder_open : Icons.folder,
              color: isHovered
                  ? Theme.of(context).colorScheme.primary
                  : null,
            ),
            title: Text(node.blockContent.content ?? ''),
            trailing: IconButton(
              icon: const Icon(Icons.delete),
              onPressed: () => onDelete(node),
            ),
            children: (node.children ?? [])
                .map(
                  (child) => Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: BlockNodeTile(
                      node: child,
                      onTap: onTap,
                      order: order,
                      onDelete: onDelete,
                      onDroppedOntoFolder: onDroppedOntoFolder,
                      onDroppedToRoot: onDroppedToRoot,
                    ),
                  ),
                )
                .toList(),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Bookmark
  // ---------------------------------------------------------------------------

  Widget _buildBookmark() {
    return AnyLinkPreview(
      link: node.blockContent.content!,
      displayDirection: UIDirection.uiDirectionHorizontal,
      showMultimedia: true,
      bodyMaxLines: 10,
      bodyTextOverflow: TextOverflow.ellipsis,
      titleStyle: const TextStyle(
        color: Colors.black,
        fontWeight: FontWeight.bold,
        fontSize: 15,
      ),
      bodyStyle: const TextStyle(color: Colors.grey, fontSize: 12),
      errorBody: 'Show my custom error body',
      errorTitle: 'Show my custom error title',
      errorWidget: Container(
        color: Colors.grey[300],
        child: const Text('Oops!'),
      ),
      errorImage: "https://google.com/",
      cache: const Duration(days: 7),
      backgroundColor: Colors.grey[300],
      borderRadius: 12,
      removeElevation: false,
      boxShadow: const [BoxShadow(blurRadius: 3, color: Colors.grey)],
      onTap: () {},
    );
  }
}

// ---------------------------------------------------------------------------
// Drag feedback chip
// ---------------------------------------------------------------------------

class _DragFeedback extends StatelessWidget {
  final String title;
  final IconData icon;

  const _DragFeedback({required this.title, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 280),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                title.isEmpty ? 'Untitled' : title,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
