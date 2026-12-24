import 'package:Cephal/services/add_button_settings.dart';
import 'package:Cephal/components/block_node_tile.dart';
import 'package:Cephal/components/create_note_drop_zone.dart';
import 'package:Cephal/components/drag_auto_scroll.dart';
import 'package:Cephal/components/parent_edge_zone.dart';
import 'package:Cephal/components/tile_swipe.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/refactoring_service.dart';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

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

  /// "Open beside" in a note's right-click menu (FR-4.12).
  final void Function(BlockNode note)? onOpenBeside;

  /// Exports a note or folder as Markdown (FR-11.2).
  final Future<void> Function(BlockNode node)? onExport;

  /// Moves a tile to another folder (FR-4.3); null hides the button.
  final Future<void> Function(BlockNode node)? onMove;

  /// Makes a note around a PDF or a link (FR-4.3); null hides the button.
  final Future<void> Function(BlockNode item)? onCreateNote;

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
    this.onExport,
    this.onMove,
    this.onCreateNote,
    this.onOpenBeside,
  });

  Widget _tile(BlockNode node, int index) => BlockNodeTile(
    node: node,
    isGridView: isGridView,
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
    onExport: onExport,
    onMove: onMove,
    onCreateNote: onCreateNote,
    onOpenBeside: onOpenBeside,
  );

  /// A row of the list, which slides under a finger on a phone (FR-4.16).
  Widget _row(BlockNode node, int index, {required bool canGoBack}) {
    final tile = _tile(node, index);
    final phone =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    if (!phone) return tile;
    final canPin =
        onTogglePin != null &&
        (node.type == BlockType.note || node.type == BlockType.folder);
    return TileSwipe(
      key: ValueKey('swipe-${node.id}'),
      isPinned: pinnedIds.contains(node.id),
      onTogglePin: canPin ? () => onTogglePin!(node) : null,
      onDelete: () => onDelete(node),
      leavesEdge: canGoBack,
      child: tile,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (nodes.isEmpty) return const _EmptyFolder();
    final manager = context.watch<HomeStateManager>();
    final dragged = manager.dragged;
    return DragAutoScroll(
      dragging: dragged != null,
      start: () => ParentEdgeZone.dragStart,
      // The folder above comes in by the left edge (FR-4.15), and "Create a
      // note" is at the bottom (FR-4.3).
      leftInset: manager.currentFolderId == null ? 0 : ParentEdgeZone.edge,
      bottomInset:
          dragged != null && RefactoringService.canBecomeNote(dragged.type)
              ? CreateNoteDropZone.room
              : 0,
      builder:
          (controller) => _list(
            controller,
            canGoBack:
                manager.currentFolderId != null && !manager.hasSearchInput,
          ),
    );
  }

  // Room at the bottom so the last items clear the add button.
  Widget _list(ScrollController controller, {required bool canGoBack}) =>
      isGridView
          ? GridView.builder(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 240,
              mainAxisExtent: 124,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
            ),
            itemCount: nodes.length,
            itemBuilder: (context, index) => _tile(nodes[index], index),
          )
          : ListView.builder(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 96),
            itemCount: nodes.length,
            itemBuilder:
                (context, index) =>
                    _row(nodes[index], index, canGoBack: canGoBack),
          );
}

/// What an empty folder shows.
class _EmptyFolder extends StatelessWidget {
  const _EmptyFolder();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 0, 32, 64),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(
                  Icons.inventory_2_outlined,
                  size: 30,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                l10n.emptyFolder,
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                AddButtonSettings.instance.makesFolders
                    ? l10n.emptyFolderHintList
                    : l10n.emptyFolderHint,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
