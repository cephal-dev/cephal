import 'dart:io';

import 'package:any_link_preview/any_link_preview.dart';
import 'package:client/components/pdf_viewer_page.dart';
import 'package:client/models/block.dart';
import 'package:client/models/block_node.dart';
import 'package:client/services/home_state_manager.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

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
      case BlockType.image:
        return _buildImage(context);
      case BlockType.document:
        return _buildDocument(context);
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
      onDragStarted: () => context.read<HomeStateManager>().setDragging(true),
      onDragEnd: (_) => context.read<HomeStateManager>().setDragging(false),
      onDraggableCanceled: (_, __) => context.read<HomeStateManager>().setDragging(false),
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
      onDragStarted: () => context.read<HomeStateManager>().setDragging(true),
      onDragEnd: (_) => context.read<HomeStateManager>().setDragging(false),
      onDraggableCanceled: (_, __) => context.read<HomeStateManager>().setDragging(false),
      childWhenDragging: Opacity(
        opacity: 0.3,
        child: _folderDropTarget(context, isDragging: false),
      ),
      child: _folderDropTarget(context, isDragging: context.watch<HomeStateManager>().isDragging),
    );
  }

  Widget _folderDropTarget(BuildContext context, {required bool isDragging}) {
    final theme = Theme.of(context);
    return DragTarget<BlockNode>(
      onWillAcceptWithDetails: (details) {
        final dropped = details.data;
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
                ? theme.colorScheme.primaryContainer.withValues(alpha: 0.5)
                : isDragging
                    ? theme.colorScheme.primaryContainer.withValues(alpha: 0.15)
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: isHovered
                ? Border.all(color: theme.colorScheme.primary, width: 1.5)
                : isDragging
                    ? Border.all(
                        color: theme.colorScheme.primary.withValues(alpha: 0.3),
                        width: 1,
                      )
                    : null,
          ),
          child: ListTile(
            leading: Icon(
              isHovered ? Icons.folder_open : Icons.folder,
              color: isHovered
                  ? theme.colorScheme.primary
                  : isDragging
                      ? theme.colorScheme.primary.withValues(alpha: 0.6)
                      : null,
            ),
            title: Text(node.blockContent.content ?? ''),
            trailing: IconButton(
              icon: const Icon(Icons.delete),
              onPressed: () => onDelete(node),
            ),
            onTap: () => onTap(context, order, node: node),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Image
  // ---------------------------------------------------------------------------

  Widget _buildImage(BuildContext context) {
    final path = node.blockContent.content ?? '';
    final fileName = path.split('/').last;

    final tile = Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.all(4),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (path.isNotEmpty)
            Image.file(
              File(path),
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const Center(
                child: Icon(Icons.broken_image, size: 40),
              ),
            )
          else
            const Center(child: Icon(Icons.image, size: 40)),
          // Bottom label
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              color: Colors.black45,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                fileName,
                style: const TextStyle(color: Colors.white, fontSize: 11),
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
            ),
          ),
          // Delete button
          Positioned(
            top: 4,
            right: 4,
            child: Material(
              color: Colors.black38,
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => onDelete(node),
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.close, color: Colors.white, size: 16),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return Draggable<BlockNode>(
      data: node,
      feedback: _DragFeedback(title: fileName, icon: Icons.image),
      onDragStarted: () => context.read<HomeStateManager>().setDragging(true),
      onDragEnd: (_) => context.read<HomeStateManager>().setDragging(false),
      onDraggableCanceled: (_, __) => context.read<HomeStateManager>().setDragging(false),
      childWhenDragging: Opacity(opacity: 0.3, child: tile),
      child: tile,
    );
  }

  // ---------------------------------------------------------------------------
  // Document (PDF)
  // ---------------------------------------------------------------------------

  Widget _buildDocument(BuildContext context) {
    final path = node.blockContent.content ?? '';
    final fileName = path.split('/').last;

    final tile = ListTile(
      leading: Icon(Icons.picture_as_pdf, color: Colors.red.shade700, size: 28),
      title: Text(fileName, overflow: TextOverflow.ellipsis, maxLines: 1),
      subtitle: Text(
        'PDF · Appuyer pour ouvrir',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
      trailing: IconButton(
        icon: const Icon(Icons.delete),
        onPressed: () => onDelete(node),
      ),
      onTap: () => PdfViewerPage.open(context, path, fileName),
    );

    return Draggable<BlockNode>(
      data: node,
      feedback: _DragFeedback(title: fileName, icon: Icons.picture_as_pdf),
      onDragStarted: () => context.read<HomeStateManager>().setDragging(true),
      onDragEnd: (_) => context.read<HomeStateManager>().setDragging(false),
      onDraggableCanceled: (_, __) => context.read<HomeStateManager>().setDragging(false),
      childWhenDragging: Opacity(opacity: 0.3, child: tile),
      child: tile,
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
