import 'dart:async';

import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/refactoring_service.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Out of a folder by the left edge (FR-4.15): while a tile is dragged in a
/// folder, the left edge of the list holds the folder above. The tile brought
/// there makes it slide in with its name: let go, the tile goes into it; held
/// there, it opens and the drag goes on in it.
///
/// Around the list, which it lays under the edge; let go anywhere in a folder
/// opened this way, the tile goes into that folder.
class ParentEdgeZone extends StatefulWidget {
  const ParentEdgeZone({
    super.key,
    required this.manager,
    required this.onMoved,
    required this.child,
  });

  final HomeStateManager manager;

  /// Moves [node] to [folderId] (null = root), named [name].
  final Future<void> Function(BlockNode node, String? folderId, String name)
  onMoved;

  final Widget child;

  /// How wide the edge is, and the folder once it came in.
  static const edge = 28.0;
  static const open = 168.0;

  /// How long the tile is held there before the folder opens.
  static const hold = Duration(milliseconds: 900);

  /// Where the pointer was when the last drag began, told by the tiles: a
  /// tile taken by its left side starts on the edge, and must move before
  /// the edge counts.
  static Offset dragStart = Offset.zero;

  static const zoneKey = ValueKey('parent-edge-zone');
  static const panelKey = ValueKey('parent-edge-panel');
  static const hereKey = ValueKey('drop-here');

  @override
  State<ParentEdgeZone> createState() => _ParentEdgeZoneState();
}

class _ParentEdgeZoneState extends State<ParentEdgeZone> {
  Timer? _hold;
  var _open = false;

  /// Whether the tile came in by the lower half: the name of the folder is
  /// then at the top, where the tile does not hide it.
  var _low = false;

  /// The folder above has just opened: the pointer leaves the edge before
  /// the next one can come in.
  var _mustLeave = false;

  HomeStateManager get _manager => widget.manager;

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }

  void _close() {
    _hold?.cancel();
    _hold = null;
    if (!_open && !_mustLeave) return;
    setState(() => _open = _mustLeave = false);
  }

  void _onMove(DragTargetDetails<BlockNode> details) {
    if (_open || _mustLeave) return;
    if ((details.offset - ParentEdgeZone.dragStart).distance <
        ParentEdgeZone.edge) {
      return;
    }
    HapticFeedback.selectionClick();
    final box = context.findRenderObject() as RenderBox;
    setState(() {
      _open = true;
      _low = box.globalToLocal(details.offset).dy > box.size.height / 2;
    });
    _hold = Timer(ParentEdgeZone.hold, _enter);
  }

  void _enter() {
    if (!mounted || !_manager.isDragging) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _open = false;
      _mustLeave = true;
    });
    _manager.navigateBack();
  }

  /// The name of the folder [up] levels above the one shown.
  String _name(AppLocalizations l10n, int up) {
    final path = _manager.currentPath;
    return path.length > up ? path[path.length - 1 - up] : l10n.notes;
  }

  @override
  Widget build(BuildContext context) {
    final dragged = _manager.dragged;
    // Under a filter the list shows notes of every folder.
    final active = dragged != null && !_manager.hasSearchInput;
    if (!active) {
      _hold?.cancel();
      _open = _mustLeave = false;
    }
    final l10n = AppLocalizations.of(context);
    final ids = _manager.currentPathIds;
    final here = _manager.currentFolderId;
    final elsewhere = active && dragged.parentId != here;
    // The same tree with and without a drag: the list keeps its place, and
    // the tile its gesture.
    return Stack(
      children: [
        // The folder opened during the drag takes the tile anywhere.
        DragTarget<BlockNode>(
          onWillAcceptWithDetails:
              (d) =>
                  !_manager.hasSearchInput &&
                  d.data.parentId != _manager.currentFolderId,
          onAcceptWithDetails:
              (d) => widget.onMoved(d.data, here, _name(l10n, 0)),
          builder:
              (context, over, _) => Stack(
                children: [
                  widget.child,
                  // Not over one of its folders, which takes the tile itself.
                  if (dragged != null &&
                      (_manager.overFolder != null ||
                          (elsewhere && (over.isNotEmpty || _mustLeave))))
                    Positioned(
                      left: 16,
                      right: 16,
                      // Above the "Create a note" zone when it is there.
                      bottom:
                          RefactoringService.canBecomeNote(dragged.type)
                              ? 104
                              : 24,
                      child: IgnorePointer(
                        child: Center(
                          child: _Here(
                            name: _manager.overFolder ?? _name(l10n, 0),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
        ),
        if (active && ids.isNotEmpty)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: _open ? ParentEdgeZone.open : ParentEdgeZone.edge,
            child: DragTarget<BlockNode>(
              key: ParentEdgeZone.zoneKey,
              onWillAcceptWithDetails: (_) => true,
              onMove: _onMove,
              onLeave: (_) => _close(),
              onAcceptWithDetails: (d) {
                final into = _open;
                _close();
                if (into) {
                  final parent = ids.length > 1 ? ids[ids.length - 2] : null;
                  widget.onMoved(d.data, parent, _name(l10n, 1));
                } else if (elsewhere) {
                  widget.onMoved(d.data, here, _name(l10n, 0));
                }
              },
              builder:
                  (context, _, __) => _Edge(
                    open: _open,
                    atTop: _low,
                    name: _name(l10n, 1),
                    isRoot: ids.length == 1,
                  ),
            ),
          ),
      ],
    );
  }
}

/// The edge: a small tab that says there is something there, then the folder.
class _Edge extends StatelessWidget {
  const _Edge({
    required this.open,
    required this.atTop,
    required this.name,
    required this.isRoot,
  });

  final bool open;
  final bool atTop;
  final String name;
  final bool isRoot;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (!open) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Container(
          width: 20,
          height: 72,
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(12),
            ),
          ),
          child: Icon(
            Icons.chevron_left,
            size: 20,
            color: scheme.onPrimaryContainer,
          ),
        ),
      );
    }
    return TweenAnimationBuilder<double>(
      key: ParentEdgeZone.panelKey,
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      builder:
          (context, t, child) => FractionalTranslation(
            translation: Offset(t - 1, 0),
            child: child,
          ),
      child: Container(
        margin: const EdgeInsets.fromLTRB(0, 8, 8, 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 28),
        decoration: BoxDecoration(
          color: scheme.primaryContainer,
          borderRadius: const BorderRadius.horizontal(
            right: Radius.circular(20),
          ),
          border: Border.all(color: scheme.primary, width: 2),
        ),
        child: Column(
          mainAxisAlignment:
              atTop ? MainAxisAlignment.start : MainAxisAlignment.end,
          children: [
            Icon(
              isRoot ? Icons.home_outlined : Icons.folder_outlined,
              size: 36,
              color: scheme.onPrimaryContainer,
            ),
            const SizedBox(height: 8),
            Text(
              name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                color: scheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.edgeZoneHint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 12),
            // Fills until the folder opens.
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: ParentEdgeZone.hold,
              builder:
                  (context, value, _) => LinearProgressIndicator(
                    value: value,
                    borderRadius: BorderRadius.circular(4),
                    color: scheme.primary,
                    backgroundColor: scheme.primary.withValues(alpha: 0.2),
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Let go to put it in …", in a folder opened during the drag.
class _Here extends StatelessWidget {
  const _Here({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      key: ParentEdgeZone.hereKey,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.inverseSurface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        AppLocalizations.of(context).edgeDropHere(name),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: scheme.onInverseSurface,
        ),
      ),
    );
  }
}
