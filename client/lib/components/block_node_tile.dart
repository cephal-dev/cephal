import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/components/pdf_viewer_page.dart';
import 'package:Cephal/components/import_drop_region.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';

import 'package:any_link_preview/any_link_preview.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'dart:io';

class BlockNodeTile extends StatelessWidget {
  final BlockNode node;
  final Future<void> Function(BlockNode) onDelete;
  final Future<void> Function(BuildContext, int, {BlockNode? node}) onTap;
  final int order;
  final bool isGridView;
  final Future<void> Function(BlockNode dropped, BlockNode target)
  onDroppedOntoFolder;
  final Future<void> Function(BlockNode dropped) onDroppedToRoot;

  /// Whether this note or folder is in the pinned section (FR-4.10).
  final bool isPinned;

  /// Pins or unpins this note or folder; null hides the pin button.
  final Future<void> Function(BlockNode node)? onTogglePin;

  const BlockNodeTile({
    super.key,
    required this.node,
    required this.onDelete,
    required this.onTap,
    required this.order,
    required this.isGridView,
    required this.onDroppedOntoFolder,
    required this.onDroppedToRoot,
    this.isPinned = false,
    this.onTogglePin,
  });

  bool get _canPin =>
      onTogglePin != null &&
      (node.type == BlockType.note || node.type == BlockType.folder);

  /// The pin button of a grid card (top right, left of the bin).
  Widget _gridPinButton(BuildContext context) => SizedBox(
    width: 32,
    height: 32,
    child: Material(
      color: Colors.transparent,
      child: Tooltip(
        message:
            isPinned
                ? AppLocalizations.of(context).unpin
                : AppLocalizations.of(context).pin,
        child: InkWell(
          key: ValueKey('pin-${node.id}'),
          borderRadius: BorderRadius.circular(4),
          onTap: () => onTogglePin!(node),
          child: Icon(
            isPinned ? Icons.push_pin : Icons.push_pin_outlined,
            size: 18,
            color: isPinned ? Theme.of(context).colorScheme.primary : null,
          ),
        ),
      ),
    ),
  );

  /// The trailing buttons of a list row: pin (notes and folders), delete.
  Widget _listTrailing(BuildContext context) {
    final delete = IconButton(
      icon: const Icon(Icons.delete),
      onPressed: () => onDelete(node),
    );
    if (!_canPin) return delete;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: ValueKey('pin-${node.id}'),
          tooltip:
              isPinned
                  ? AppLocalizations.of(context).unpin
                  : AppLocalizations.of(context).pin,
          icon: Icon(
            isPinned ? Icons.push_pin : Icons.push_pin_outlined,
            color: isPinned ? Theme.of(context).colorScheme.primary : null,
          ),
          onPressed: () => onTogglePin!(node),
        ),
        delete,
      ],
    );
  }

  bool _isDescendant(BlockNode root, BlockNode needle) {
    for (final child in root.children ?? []) {
      if (child.id == needle.id) return true;
      if (_isDescendant(child, needle)) return true;
    }
    return false;
  }

  String _formatDate(DateTime date) {
    return '${date.day}/${date.month}/${date.year}';
  }

  Widget _buildGridCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,

    /// What a tap does. Defaults to opening the note editor, which is only
    /// right for notes: media must pass their own action.
    VoidCallback? onTapOverride,
  }) {
    final tile = Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.all(4),
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTapOverride ?? () => onTap(context, order, node: node),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.max,
                children: [
                  Icon(icon, size: 32),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          title.isEmpty
                              ? AppLocalizations.of(context).untitled
                              : title,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w500),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          subtitle,
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.outline,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_canPin) _gridPinButton(context),
                SizedBox(
                  width: 32,
                  height: 32,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(4),
                      onTap: () => onDelete(node),
                      child: const Icon(Icons.delete, size: 18),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return LongPressDraggable<BlockNode>(
      delay: const Duration(milliseconds: 100),
      data: node,
      feedback: _DragFeedback(title: title, icon: icon),
      onDragStarted: () => context.read<HomeStateManager>().setDragging(true),
      onDragEnd: (_) => context.read<HomeStateManager>().setDragging(false),
      onDraggableCanceled:
          (_, __) => context.read<HomeStateManager>().setDragging(false),
      childWhenDragging: Opacity(opacity: 0.3, child: tile),
      child: tile,
    );
  }

  Widget _buildGridFolder(BuildContext context) {
    return LongPressDraggable<BlockNode>(
      data: node,
      feedback: _DragFeedback(
        title: node.blockContent.content ?? '',
        icon: Icons.folder,
      ),
      onDragStarted: () => context.read<HomeStateManager>().setDragging(true),
      onDragEnd: (_) => context.read<HomeStateManager>().setDragging(false),
      onDraggableCanceled:
          (_, __) => context.read<HomeStateManager>().setDragging(false),
      childWhenDragging: Opacity(
        opacity: 0.3,
        child: _gridFolderDropTarget(context, isDragging: false),
      ),
      child: _gridFolderDropTarget(
        context,
        isDragging: context.watch<HomeStateManager>().isDragging,
      ),
    );
  }

  Widget _gridFolderDropTarget(
    BuildContext context, {
    required bool isDragging,
  }) {
    final theme = Theme.of(context);
    return DragTarget<BlockNode>(
      onWillAcceptWithDetails: (details) {
        final dropped = details.data;
        return dropped.id != node.id && !_isDescendant(dropped, node);
      },
      onAcceptWithDetails: (details) => onDroppedOntoFolder(details.data, node),
      builder: (context, candidateData, _) {
        final isHovered = candidateData.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          margin: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color:
                isHovered
                    ? theme.colorScheme.primaryContainer.withValues(alpha: 0.5)
                    : isDragging
                    ? theme.colorScheme.primaryContainer.withValues(alpha: 0.15)
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border:
                isHovered
                    ? Border.all(color: theme.colorScheme.primary, width: 1.5)
                    : isDragging
                    ? Border.all(
                      color: theme.colorScheme.primary.withValues(alpha: 0.3),
                      width: 1,
                    )
                    : null,
          ),
          child: Card(
            clipBehavior: Clip.antiAlias,
            margin: EdgeInsets.zero,
            child: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onTap(context, order, node: node),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.max,
                      children: [
                        Icon(
                          isHovered ? Icons.folder_open : Icons.folder,
                          size: 32,
                          color: isHovered ? theme.colorScheme.primary : null,
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                node.blockContent.content ??
                                    AppLocalizations.of(context).untitled,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w500,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                _formatDate(node.updatedAt),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.outline,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 4,
                  right: 4,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_canPin) _gridPinButton(context),
                      SizedBox(
                        width: 32,
                        height: 32,
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(4),
                            onTap: () => onDelete(node),
                            child: const Icon(Icons.delete, size: 18),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    switch (node.type) {
      case BlockType.folder:
        // Markdown files dropped from the desktop land in this folder.
        return ImportDropRegion(
          folderId: node.id,
          child: _buildFolder(context),
        );
      case BlockType.note:
        return _buildNote(context);
      case BlockType.webbookmark:
        return _buildBookmark(context);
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
    if (isGridView) {
      return _buildGridCard(
        context,
        icon: Icons.article_outlined,
        title: node.blockContent.content ?? '',
        subtitle: _formatDate(node.updatedAt),
      );
    }

    final tile = ListTile(
      title: Text(node.blockContent.content ?? ''),
      subtitle: Text(
        AppLocalizations.of(context).updatedOn(
          '${node.updatedAt.day}/${node.updatedAt.month}/${node.updatedAt.year}',
        ),
      ),
      onTap: () => onTap(context, order, node: node),
      trailing: _listTrailing(context),
    );

    return Draggable<BlockNode>(
      data: node,
      feedback: _DragFeedback(
        title: node.blockContent.content ?? '',
        icon: Icons.article_outlined,
      ),
      onDragStarted: () => context.read<HomeStateManager>().setDragging(true),
      onDragEnd: (_) => context.read<HomeStateManager>().setDragging(false),
      onDraggableCanceled:
          (_, __) => context.read<HomeStateManager>().setDragging(false),
      childWhenDragging: Opacity(opacity: 0.3, child: tile),
      child: tile,
    );
  }

  // ---------------------------------------------------------------------------
  // Folder
  // ---------------------------------------------------------------------------

  Widget _buildFolder(BuildContext context) {
    if (isGridView) {
      return _buildGridFolder(context);
    }

    return Draggable<BlockNode>(
      data: node,
      feedback: _DragFeedback(
        title: node.blockContent.content ?? '',
        icon: Icons.folder,
      ),
      onDragStarted: () => context.read<HomeStateManager>().setDragging(true),
      onDragEnd: (_) => context.read<HomeStateManager>().setDragging(false),
      onDraggableCanceled:
          (_, __) => context.read<HomeStateManager>().setDragging(false),
      childWhenDragging: Opacity(
        opacity: 0.3,
        child: _folderDropTarget(context, isDragging: false),
      ),
      child: _folderDropTarget(
        context,
        isDragging: context.watch<HomeStateManager>().isDragging,
      ),
    );
  }

  Widget _folderDropTarget(BuildContext context, {required bool isDragging}) {
    final theme = Theme.of(context);
    return DragTarget<BlockNode>(
      onWillAcceptWithDetails: (details) {
        final dropped = details.data;
        return dropped.id != node.id && !_isDescendant(dropped, node);
      },
      onAcceptWithDetails: (details) => onDroppedOntoFolder(details.data, node),
      builder: (context, candidateData, _) {
        final isHovered = candidateData.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          margin: const EdgeInsets.symmetric(vertical: 2),
          decoration: BoxDecoration(
            color:
                isHovered
                    ? theme.colorScheme.primaryContainer.withValues(alpha: 0.5)
                    : isDragging
                    ? theme.colorScheme.primaryContainer.withValues(alpha: 0.15)
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border:
                isHovered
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
              color:
                  isHovered
                      ? theme.colorScheme.primary
                      : isDragging
                      ? theme.colorScheme.primary.withValues(alpha: 0.6)
                      : null,
            ),
            title: Text(node.blockContent.content ?? ''),
            trailing: _listTrailing(context),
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
              File(AttachmentStore.instance.resolve(path)),
              fit: BoxFit.cover,
              errorBuilder:
                  (_, __, ___) =>
                      const Center(child: Icon(Icons.broken_image, size: 40)),
            )
          else
            const Center(child: Icon(Icons.image, size: 40)),
          // Bottom info (filename + date)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              color: Colors.black54,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fileName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                  Text(
                    _formatDate(node.updatedAt),
                    style: const TextStyle(color: Colors.white70, fontSize: 10),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ],
              ),
            ),
          ),
          // Delete button
          Positioned(
            top: 4,
            right: 4,
            child: SizedBox(
              width: 32,
              height: 32,
              child: Material(
                color: Colors.black38,
                borderRadius: BorderRadius.circular(4),
                child: InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: () => onDelete(node),
                  child: const Icon(
                    Icons.delete,
                    color: Colors.white,
                    size: 16,
                  ),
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
      onDraggableCanceled:
          (_, __) => context.read<HomeStateManager>().setDragging(false),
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

    if (isGridView) {
      return _buildGridCard(
        context,
        icon: Icons.picture_as_pdf,
        title: fileName,
        subtitle: _formatDate(node.updatedAt),
        onTapOverride:
            () => PdfViewerPage.open(
              context,
              AttachmentStore.instance.resolve(path),
              fileName,
            ),
      );
    }

    final tile = ListTile(
      leading: Icon(Icons.picture_as_pdf, color: Colors.red.shade700, size: 28),
      title: Text(fileName, overflow: TextOverflow.ellipsis, maxLines: 1),
      subtitle: Text(
        AppLocalizations.of(context).pdfTapToOpen,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
      trailing: IconButton(
        icon: const Icon(Icons.delete),
        onPressed: () => onDelete(node),
      ),
      onTap:
          () => PdfViewerPage.open(
            context,
            AttachmentStore.instance.resolve(path),
            fileName,
          ),
    );

    return Draggable<BlockNode>(
      data: node,
      feedback: _DragFeedback(title: fileName, icon: Icons.picture_as_pdf),
      onDragStarted: () => context.read<HomeStateManager>().setDragging(true),
      onDragEnd: (_) => context.read<HomeStateManager>().setDragging(false),
      onDraggableCanceled:
          (_, __) => context.read<HomeStateManager>().setDragging(false),
      childWhenDragging: Opacity(opacity: 0.3, child: tile),
      child: tile,
    );
  }

  // ---------------------------------------------------------------------------
  // Bookmark
  // ---------------------------------------------------------------------------

  Widget _buildBookmark(BuildContext context) {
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
      errorBody: AppLocalizations.of(context).previewUnavailable,
      errorTitle: AppLocalizations.of(context).previewUnavailable,
      errorWidget: Container(
        color: Colors.grey[300],
        child: Text(AppLocalizations.of(context).previewError),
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
                title.isEmpty ? AppLocalizations.of(context).untitled : title,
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
