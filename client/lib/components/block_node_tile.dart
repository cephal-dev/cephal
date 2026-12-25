import 'package:Cephal/components/bookmark_card.dart';
import 'package:Cephal/components/attachment_presence.dart';
import 'package:Cephal/components/file_attachment.dart';
import 'package:Cephal/components/file_rename.dart';
import 'package:Cephal/components/image_viewer_page.dart';
import 'package:Cephal/services/file_names.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/components/pdf_viewer_page.dart';
import 'package:Cephal/components/import_drop_region.dart';
import 'package:Cephal/components/open_beside_menu.dart';
import 'package:Cephal/components/move_dialog.dart';
import 'package:Cephal/components/parent_edge_zone.dart';
import 'package:Cephal/components/scaled_file_image.dart';
import 'package:Cephal/services/refactoring_service.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'dart:io';

/// What a tile stands for, which sets the color of its icon badge.
enum TileKind { note, folder, pdf, file }

/// The icon of a note, folder, PDF or file in a small tinted square: amber
/// for folders, red for PDFs, the tertiary tint for files ([icon] says which
/// kind), neutral for notes.
class TileBadge extends StatelessWidget {
  const TileBadge({
    super.key,
    required this.kind,
    this.open = false,
    this.size = 36,
    this.icon,
  });

  final TileKind kind;

  /// The icon of a [TileKind.file], from its kind (FR-9.12).
  final IconData? icon;

  /// A folder something is dragged over shows itself open.
  final bool open;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (IconData icon, Color bg, Color fg) = switch (kind) {
      TileKind.folder => (
        open ? Icons.folder_open : Icons.folder,
        scheme.secondaryContainer,
        scheme.secondary,
      ),
      TileKind.pdf => (
        Icons.picture_as_pdf_outlined,
        scheme.errorContainer,
        scheme.onErrorContainer,
      ),
      TileKind.file => (
        this.icon ?? Icons.insert_drive_file_outlined,
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
      ),
      TileKind.note => (
        Icons.article_outlined,
        scheme.surfaceContainerHigh,
        scheme.onSurfaceVariant,
      ),
    };
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Icon(icon, size: size * 0.56, color: fg),
    );
  }
}

/// Builds its child with whether the pointer is over it. On phones and
/// tablets, with no pointer, it always says yes, so actions stay reachable.
class _Hover extends StatefulWidget {
  const _Hover({required this.builder});
  final Widget Function(bool hovered) builder;

  @override
  State<_Hover> createState() => _HoverState();
}

class _HoverState extends State<_Hover> {
  static final bool _touch = Platform.isAndroid || Platform.isIOS;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    child: widget.builder(_touch || _hovered),
  );
}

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

  /// Exports this note or folder as Markdown (FR-11.2); null hides the button.
  final Future<void> Function(BlockNode node)? onExport;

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
    this.onExport,
    this.onOpenBeside,
    this.onMove,
    this.onCreateNote,
  });

  /// Makes a note around this PDF or link (FR-4.3), as the "Create a note"
  /// zone does; null hides the button.
  final Future<void> Function(BlockNode item)? onCreateNote;

  /// Moves this tile to another folder (FR-4.3): "Move to…" in its
  /// right-click menu; null leaves it out.
  final Future<void> Function(BlockNode node)? onMove;

  /// "Open beside" in the right-click menu of a note (FR-4.12).
  final void Function(BlockNode note)? onOpenBeside;

  bool get _canPin =>
      onTogglePin != null &&
      (node.type == BlockType.note || node.type == BlockType.folder);

  String get _title => node.blockContent.content ?? '';

  String _date(BuildContext context) => DateFormat.yMMMd(
    Localizations.localeOf(context).toString(),
  ).format(node.updatedAt);

  bool _isDescendant(BlockNode root, BlockNode needle) {
    for (final child in root.children ?? []) {
      if (child.id == needle.id) return true;
      if (_isDescendant(child, needle)) return true;
    }
    return false;
  }

  // ---------------------------------------------------------------------------
  // Actions: pin (notes and folders) and delete. They show when the pointer
  // is over the tile; a pinned item always shows its pin.
  // ---------------------------------------------------------------------------

  Widget _actions(BuildContext context, {required bool hovered}) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    Widget button({
      Key? key,
      required IconData icon,
      required String tooltip,
      required VoidCallback onPressed,
      Color? color,
      required bool visible,
    }) => AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 120),
      child: IconButton(
        key: key,
        icon: Icon(icon, size: 19, color: color ?? scheme.onSurfaceVariant),
        tooltip: tooltip,
        onPressed: onPressed,
        visualDensity: VisualDensity.compact,
        style: IconButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_canPin)
          button(
            key: ValueKey('pin-${node.id}'),
            icon: isPinned ? Icons.push_pin : Icons.push_pin_outlined,
            tooltip: isPinned ? l10n.unpin : l10n.pin,
            color: isPinned ? scheme.primary : null,
            onPressed: () => onTogglePin!(node),
            visible: hovered || isPinned,
          ),
        if (onExport != null &&
            (node.type == BlockType.note || node.type == BlockType.folder))
          button(
            key: ValueKey('export-${node.id}'),
            icon: Icons.file_download_outlined,
            tooltip: l10n.exportTooltip,
            onPressed: () => onExport!(node),
            visible: hovered,
          ),
        if (_canCreateNote)
          button(
            key: ValueKey('create-note-${node.id}'),
            icon: Icons.note_add_outlined,
            tooltip: l10n.createNoteDrop,
            onPressed: () => onCreateNote!(node),
            visible: hovered,
          ),
        if (_movable)
          button(
            key: ValueKey('move-${node.id}'),
            icon: Icons.drive_file_move_outline,
            tooltip: l10n.moveTo,
            onPressed: () => onMove!(node),
            visible: hovered,
          ),
        button(
          icon: Icons.delete_outline,
          tooltip: l10n.delete,
          onPressed: () => onDelete(node),
          visible: hovered,
        ),
      ],
    );
  }

  bool get _canCreateNote =>
      onCreateNote != null && RefactoringService.canBecomeNote(node.type);

  /// A link or an attachment has a button for "Move to…", which also puts it
  /// into a note: a phone has no right click to reach the menu.
  bool get _movable =>
      onMove != null && RefactoringService.canGoIntoNote(node.type);

  Widget _moveButton(BuildContext context, {bool tonal = false}) {
    final l10n = AppLocalizations.of(context);
    return tonal
        ? IconButton.filledTonal(
          key: ValueKey('move-${node.id}'),
          icon: const Icon(Icons.drive_file_move_outline, size: 18),
          tooltip: l10n.moveTo,
          visualDensity: VisualDensity.compact,
          onPressed: () => onMove!(node),
        )
        : IconButton(
          key: ValueKey('move-${node.id}'),
          icon: const Icon(Icons.drive_file_move_outline, size: 19),
          tooltip: l10n.moveTo,
          visualDensity: VisualDensity.compact,
          onPressed: () => onMove!(node),
        );
  }

  // ---------------------------------------------------------------------------
  // Shapes shared by notes, folders and PDFs
  // ---------------------------------------------------------------------------

  /// A card of the grid. [highlight] is 1 while something is dragged, 2
  /// while it is dragged over this folder.
  Widget _gridCard(
    BuildContext context, {
    required TileKind kind,
    IconData? icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    int highlight = 0,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final side = switch (highlight) {
      2 => BorderSide(color: scheme.primary, width: 1.5),
      1 => BorderSide(color: scheme.primary.withValues(alpha: 0.4)),
      _ => BorderSide(color: scheme.outlineVariant),
    };
    return _Hover(
      builder:
          (hovered) => AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                if (hovered && highlight == 0)
                  BoxShadow(
                    color: scheme.shadow.withValues(alpha: 0.08),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
              ],
            ),
            child: Card(
              clipBehavior: Clip.antiAlias,
              color:
                  highlight == 2
                      ? scheme.primaryContainer.withValues(alpha: 0.6)
                      : null,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: side,
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  InkWell(
                    onTap: onTap,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TileBadge(
                            kind: kind,
                            icon: icon,
                            open: highlight == 2,
                          ),
                          // The title takes the room left under the badge:
                          // on a phone's narrow card two lines may not fit.
                          Expanded(
                            child: Align(
                              alignment: Alignment.bottomLeft,
                              child: Text(
                                title.isEmpty
                                    ? AppLocalizations.of(context).untitled
                                    : title,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: scheme.onSurface,
                                  height: 1.25,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            subtitle,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Right of the badge; scaled down on the narrow cards of a
                  // phone rather than drawn over it.
                  Positioned(
                    top: 6,
                    left: 56,
                    right: 6,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _actions(context, hovered: hovered),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
    );
  }

  /// A row of the list.
  Widget _listRow(
    BuildContext context, {
    required TileKind kind,
    IconData? icon,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
    int highlight = 0,
    bool withActions = true,
    Widget? leading,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return _Hover(
      builder:
          (hovered) => AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            margin: const EdgeInsets.symmetric(vertical: 1),
            decoration: BoxDecoration(
              color: switch (highlight) {
                2 => scheme.primaryContainer.withValues(alpha: 0.6),
                1 => scheme.primaryContainer.withValues(alpha: 0.2),
                _ => Colors.transparent,
              },
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: switch (highlight) {
                  2 => scheme.primary,
                  1 => scheme.primary.withValues(alpha: 0.3),
                  _ => Colors.transparent,
                },
                width: highlight == 2 ? 1.5 : 1,
              ),
            ),
            // The tint of a folder during a drag would hide the ink.
            child: Material(
              type: MaterialType.transparency,
              child: ListTile(
                leading:
                    leading ??
                    TileBadge(kind: kind, icon: icon, open: highlight == 2),
                title: Text(
                  title.isEmpty ? AppLocalizations.of(context).untitled : title,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurface,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: subtitle == null ? null : Text(subtitle),
                hoverColor: scheme.surfaceContainerHigh.withValues(alpha: 0.6),
                trailing:
                    withActions ? _actions(context, hovered: hovered) : null,
                onTap: onTap,
              ),
            ),
          ),
    );
  }

  Widget _draggable(
    BuildContext context, {
    required Widget child,
    required Widget dragging,
    required String title,
    required IconData icon,
    bool longPress = false,
    Duration delay = kLongPressTimeout,
  }) {
    // The card follows the pointer with its icon right under it, wherever
    // the tile was grabbed.
    final feedback = Transform.translate(
      offset: const Offset(-_DragFeedback.iconCentre, 0),
      child: FractionalTranslation(
        translation: const Offset(0, -0.5),
        child: _DragFeedback(title: title, icon: icon),
      ),
    );
    // Notes have their own menu, with "Open beside". An image, a PDF or a
    // file is renamed from it on a computer (#251).
    final reference = node.blockContent.content ?? '';
    final renamable = node.type.isAttachment && reference.isNotEmpty;
    if (node.type != BlockType.note && (onMove != null || renamable)) {
      child = OpenBesideMenu(
        onOpen: () {},
        onOpenBeside: null,
        onMove: onMove == null ? null : () => onMove!(node),
        onRename:
            renamable
                ? () => FileRename.ask(
                  context,
                  blockId: node.id,
                  reference: reference,
                )
                : null,
        child: child,
      );
    }
    // Under a finger a drag that starts at once would take the scroll of the
    // list and the swipe to the parent folder (FR-4.4): on phones every tile
    // is held first.
    final phone =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    // Not the tile's context: it may be gone when the drag ends, in another
    // folder (FR-4.15).
    final manager = Provider.of<HomeStateManager>(context, listen: false);
    Offset anchor(Draggable<Object> draggable, BuildContext c, Offset at) {
      ParentEdgeZone.dragStart = at;
      return pointerDragAnchorStrategy(draggable, c, at);
    }

    if (longPress || phone) {
      return LongPressDraggable<BlockNode>(
        delay: delay,
        data: node,
        feedback: feedback,
        dragAnchorStrategy: anchor,
        onDragStarted: () => manager.setDragging(true, node: node),
        onDragCompleted: () => manager.setDragging(false),
        onDraggableCanceled: (_, __) => manager.setDragging(false),
        childWhenDragging: Opacity(opacity: 0.3, child: dragging),
        child: child,
      );
    }
    return Draggable<BlockNode>(
      data: node,
      feedback: feedback,
      dragAnchorStrategy: anchor,
      onDragStarted: () => manager.setDragging(true, node: node),
      onDragCompleted: () => manager.setDragging(false),
      onDraggableCanceled: (_, __) => manager.setDragging(false),
      childWhenDragging: Opacity(opacity: 0.3, child: dragging),
      child: child,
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
      // Their names may change (#251).
      case BlockType.image:
        return ListenableBuilder(
          listenable: FileNames.instance,
          builder: (context, _) => _buildImage(context),
        );
      case BlockType.document:
        return ListenableBuilder(
          listenable: FileNames.instance,
          builder: (context, _) => _buildDocument(context),
        );
      case BlockType.file:
        return ListenableBuilder(
          listenable: FileNames.instance,
          builder: (context, _) => _buildFile(context),
        );
      case BlockType.unknown:
        return _buildNewer(context);
      default:
        return const SizedBox.shrink();
    }
  }

  /// An item made by a newer version of the app (sync design §7.7): it can
  /// be moved and deleted, not opened.
  Widget _buildNewer(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    void open() {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.newerItemOpen)));
    }

    final tile =
        isGridView
            ? _gridCard(
              context,
              kind: TileKind.file,
              icon: Icons.upgrade,
              title: l10n.newerItem,
              subtitle: _date(context),
              onTap: open,
            )
            : _listRow(
              context,
              kind: TileKind.file,
              icon: Icons.upgrade,
              title: l10n.newerItem,
              subtitle: l10n.newerItemOpen,
              onTap: open,
            );
    return _draggable(
      context,
      child: tile,
      dragging: tile,
      title: l10n.newerItem,
      icon: Icons.upgrade,
    );
  }

  // ---------------------------------------------------------------------------
  // Note
  // ---------------------------------------------------------------------------

  Widget _buildNote(BuildContext context) {
    void open() => onTap(context, order, node: node);
    Widget tileOf(int highlight) =>
        isGridView
            ? _gridCard(
              context,
              kind: TileKind.note,
              title: _title,
              subtitle: _date(context),
              onTap: open,
              highlight: highlight,
            )
            : _listRow(
              context,
              kind: TileKind.note,
              title: _title,
              subtitle: AppLocalizations.of(context).updatedOn(_date(context)),
              onTap: open,
              highlight: highlight,
            );
    // A link or an attachment dropped on a note becomes its last block.
    final tile = DragTarget<BlockNode>(
      onWillAcceptWithDetails:
          (details) => RefactoringService.canGoIntoNote(details.data.type),
      onAcceptWithDetails:
          (details) => MoveDialog.intoNote(context, details.data, node.id),
      builder:
          (context, candidateData, _) =>
              tileOf(candidateData.isNotEmpty ? 2 : 0),
    );
    final menu = OpenBesideMenu(
      onOpen: open,
      onOpenBeside: onOpenBeside == null ? null : () => onOpenBeside!(node),
      onMove: onMove == null ? null : () => onMove!(node),
      child: tile,
    );
    return _draggable(
      context,
      child: menu,
      dragging: tile,
      title: _title,
      icon: Icons.article_outlined,
      longPress: isGridView,
      // A row of the list also slides under the finger (FR-4.16): it is held
      // as long as a folder before it is moved.
      delay: isGridView ? const Duration(milliseconds: 100) : kLongPressTimeout,
    );
  }

  // ---------------------------------------------------------------------------
  // Folder
  // ---------------------------------------------------------------------------

  Widget _buildFolder(BuildContext context) {
    return _draggable(
      context,
      child: _folderDropTarget(
        context,
        isDragging: context.watch<HomeStateManager>().isDragging,
      ),
      dragging: _folderDropTarget(context, isDragging: false),
      title: _title,
      icon: Icons.folder,
      longPress: isGridView,
    );
  }

  Widget _folderDropTarget(BuildContext context, {required bool isDragging}) {
    return DragTarget<BlockNode>(
      onWillAcceptWithDetails: (details) {
        final dropped = details.data;
        return dropped.id != node.id && !_isDescendant(dropped, node);
      },
      onAcceptWithDetails: (details) => onDroppedOntoFolder(details.data, node),
      builder: (context, candidateData, _) {
        final highlight =
            candidateData.isNotEmpty
                ? 2
                : isDragging
                ? 1
                : 0;
        void open() => onTap(context, order, node: node);
        return isGridView
            ? _gridCard(
              context,
              kind: TileKind.folder,
              title: _title,
              subtitle: _date(context),
              onTap: open,
              highlight: highlight,
            )
            : _listRow(
              context,
              kind: TileKind.folder,
              title: _title,
              onTap: open,
              highlight: highlight,
            );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Image
  // ---------------------------------------------------------------------------

  Widget _buildImage(BuildContext context) {
    final path = node.blockContent.content ?? '';
    final fileName = FileNames.instance.of(node.id, path);
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    if (!isGridView) return _imageRow(context, path, fileName);

    final tile = _Hover(
      builder:
          (hovered) => Card(
            clipBehavior: Clip.antiAlias,
            margin: EdgeInsets.zero,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (path.isNotEmpty)
                  AttachmentPresence(
                    reference: path,
                    builder:
                        (context, state) =>
                            state == AttachmentState.waiting
                                ? const WaitingForSync(compact: true)
                                : ScaledFileImage(
                                  File(AttachmentStore.instance.resolve(path)),
                                  cropped: true,
                                  errorBuilder:
                                      (_, __, ___) => Center(
                                        child: Icon(
                                          Icons.broken_image_outlined,
                                          size: 40,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                ),
                  )
                else
                  Center(
                    child: Icon(
                      Icons.image_outlined,
                      size: 40,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                // File name and date over a fade to dark, readable on any
                // picture.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x00000000), Color(0xB3000000)],
                      ),
                    ),
                    padding: const EdgeInsets.fromLTRB(10, 18, 10, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fileName,
                          style: const TextStyle(
                            color: Color(0xFFFFFFFF),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                        Text(
                          _date(context),
                          style: const TextStyle(
                            color: Color(0xCCFFFFFF),
                            fontSize: 11,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      ],
                    ),
                  ),
                ),
                // A tap opens the image whole, its name renamable (#251).
                if (path.isNotEmpty)
                  Positioned.fill(
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        key: ValueKey('open-image-${node.id}'),
                        onTap:
                            () => ImageViewerPage.open(
                              context,
                              blockId: node.id,
                              reference: path,
                            ),
                      ),
                    ),
                  ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: AnimatedOpacity(
                    opacity: hovered ? 1 : 0,
                    duration: const Duration(milliseconds: 120),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_movable) _moveButton(context, tonal: true),
                        IconButton.filledTonal(
                          icon: const Icon(Icons.delete_outline, size: 18),
                          tooltip: l10n.delete,
                          visualDensity: VisualDensity.compact,
                          onPressed: () => onDelete(node),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
    );

    return _draggable(
      context,
      child: tile,
      dragging: tile,
      title: fileName,
      icon: Icons.image_outlined,
    );
  }

  /// An image in the list: a row like the others, with a small picture
  /// where they have their badge (#272).
  Widget _imageRow(BuildContext context, String path, String fileName) {
    final l10n = AppLocalizations.of(context);
    const badge = TileBadge(kind: TileKind.file, icon: Icons.image_outlined);
    Widget row(AttachmentState state) => _listRow(
      context,
      kind: TileKind.file,
      leading:
          state == AttachmentState.here
              ? ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox.square(
                  dimension: 36,
                  child: ScaledFileImage(
                    File(AttachmentStore.instance.resolve(path)),
                    cropped: true,
                    errorBuilder: (_, __, ___) => badge,
                  ),
                ),
              )
              : badge,
      title: fileName,
      subtitle: switch (state) {
        AttachmentState.waiting => l10n.attachmentWaitingForSync,
        AttachmentState.missing => l10n.attachmentMissing,
        AttachmentState.here => l10n.updatedOn(_date(context)),
      },
      onTap: () {
        if (path.isEmpty) return;
        ImageViewerPage.open(context, blockId: node.id, reference: path);
      },
    );
    final tile = AttachmentPresence(
      reference: path,
      builder: (context, state) => row(state),
    );
    return _draggable(
      context,
      child: tile,
      dragging: tile,
      title: fileName,
      icon: Icons.image_outlined,
    );
  }

  // ---------------------------------------------------------------------------
  // Document (PDF)
  // ---------------------------------------------------------------------------

  Widget _buildDocument(BuildContext context) {
    final path = node.blockContent.content ?? '';
    final fileName = FileNames.instance.of(node.id, path);
    return AttachmentPresence(
      reference: path,
      builder:
          (context, state) => _documentTile(
            context,
            path,
            fileName,
            waiting: state == AttachmentState.waiting,
          ),
    );
  }

  Widget _documentTile(
    BuildContext context,
    String path,
    String fileName, {
    required bool waiting,
  }) {
    void open() {
      if (waiting) return;
      PdfViewerPage.open(
        context,
        AttachmentStore.instance.resolve(path),
        fileName,
        blockId: node.id,
        reference: path,
      );
    }

    final tile =
        isGridView
            ? _gridCard(
              context,
              kind: TileKind.pdf,
              title: fileName,
              subtitle: _date(context),
              onTap: open,
            )
            : _listRow(
              context,
              kind: TileKind.pdf,
              title: fileName,
              subtitle:
                  waiting
                      ? AppLocalizations.of(context).attachmentWaitingForSync
                      : AppLocalizations.of(context).pdfTapToOpen,
              onTap: open,
            );

    return _draggable(
      context,
      child: tile,
      dragging: tile,
      title: fileName,
      icon: Icons.picture_as_pdf_outlined,
    );
  }

  // ---------------------------------------------------------------------------
  // File (FR-9.12)
  // ---------------------------------------------------------------------------

  Widget _buildFile(BuildContext context) {
    final reference = node.blockContent.content ?? '';
    final name = FileNames.instance.of(node.id, reference);
    final icon = FileAttachment.iconOf(FileAttachment.nameOf(reference));
    return AttachmentPresence(
      reference: reference,
      builder: (context, state) {
        final l10n = AppLocalizations.of(context);
        final here = state == AttachmentState.here;
        void open() {
          if (here) FileAttachment.open(context, reference);
        }

        final tile =
            isGridView
                ? _gridCard(
                  context,
                  kind: TileKind.file,
                  icon: icon,
                  title: name,
                  subtitle: _date(context),
                  onTap: open,
                )
                : _listRow(
                  context,
                  kind: TileKind.file,
                  icon: icon,
                  title: name,
                  subtitle: switch (state) {
                    AttachmentState.waiting => l10n.attachmentWaitingForSync,
                    AttachmentState.missing => l10n.attachmentMissing,
                    AttachmentState.here => l10n.tapToOpen,
                  },
                  onTap: open,
                );
        return _draggable(
          context,
          child: tile,
          dragging: tile,
          title: name,
          icon: icon,
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Bookmark
  // ---------------------------------------------------------------------------

  Widget _buildBookmark(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final url = node.blockContent.content ?? '';
    final card = BookmarkCard(
      url: url,
      actions: [
        if (_canCreateNote)
          IconButton(
            key: ValueKey('create-note-${node.id}'),
            icon: const Icon(Icons.note_add_outlined, size: 19),
            tooltip: l10n.createNoteDrop,
            visualDensity: VisualDensity.compact,
            onPressed: () => onCreateNote!(node),
          ),
        if (_movable) _moveButton(context),
        IconButton(
          icon: const Icon(Icons.delete_outline, size: 19),
          tooltip: l10n.delete,
          visualDensity: VisualDensity.compact,
          onPressed: () => onDelete(node),
        ),
      ],
    );
    // Moved like a note: to a folder, or into a note where it becomes a
    // block (FR-4.3).
    return _draggable(
      context,
      child: card,
      dragging: card,
      title: BookmarkCard.hostOf(url),
      icon: Icons.link,
      longPress: isGridView,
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

  static const _padding = 16.0;
  static const _iconSize = 18.0;

  /// How far the middle of the icon is from the left edge of the card.
  static const iconCentre = _padding + _iconSize / 2;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 6,
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 280),
        padding: const EdgeInsets.symmetric(horizontal: _padding, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: _iconSize, color: scheme.onSurfaceVariant),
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
