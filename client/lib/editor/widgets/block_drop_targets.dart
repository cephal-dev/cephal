import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block_node.dart';

import 'package:material_ui/material_ui.dart';

/// The block being dragged in the editor, told by the list when a drag
/// starts and ends. When a drop lands on another note, [consumed] tells the
/// list not to reorder.
class BlockDragController extends ChangeNotifier {
  BlockNode? _dragging;
  bool _consumed = false;

  BlockNode? get dragging => _dragging;
  bool get consumed => _consumed;

  void start(BlockNode node) {
    _dragging = node;
    _consumed = false;
    notifyListeners();
  }

  void end() {
    if (_dragging == null) return;
    _dragging = null;
    notifyListeners();
  }

  /// The drop went to another note: the reorder that follows is ignored.
  void consume() => _consumed = true;
}

/// Where a dragged block can go (FR-3.4): a note, or [other] for the note
/// picker.
class BlockDropTarget {
  const BlockDropTarget({
    required this.noteId,
    required this.title,
    this.linked = false,
    this.beside = false,
  }) : out = false;

  /// "Another note…": the picker with its search.
  const BlockDropTarget.other()
    : noteId = null,
      title = '',
      linked = false,
      beside = false,
      out = false;

  /// "Take out of the note": a link or an attachment goes to the note's
  /// folder (derived text design §4).
  const BlockDropTarget.outOfNote()
    : noteId = null,
      title = '',
      linked = false,
      beside = false,
      out = true;

  final String? noteId;
  final String title;

  /// Linked to or from the note being edited (else a recent note).
  final bool linked;

  /// The note open in the pane beside (FR-4.12).
  final bool beside;

  /// Out of the note, to its folder.
  final bool out;

  bool get isOther => noteId == null && !out;
}

/// Over the editor while a block is dragged by its handle (FR-3.4): a panel
/// of notes (the linked ones, then the recent ones, then "Another note…").
/// Dropping the block on one moves it there; dropping it anywhere else
/// reorders it as before.
class BlockDropOverlay extends StatefulWidget {
  const BlockDropOverlay({
    super.key,
    required this.drag,
    required this.loadTargets,
    required this.onDrop,
    required this.child,
  });

  final BlockDragController drag;
  final Future<List<BlockDropTarget>> Function() loadTargets;
  final void Function(BlockNode block, BlockDropTarget target) onDrop;
  final Widget child;

  @override
  State<BlockDropOverlay> createState() => _BlockDropOverlayState();
}

class _BlockDropOverlayState extends State<BlockDropOverlay> {
  List<BlockDropTarget> _targets = const [];
  final _keys = <String, GlobalKey>{};
  String? _hovered;

  static String _keyOf(BlockDropTarget t) =>
      t.out ? 'out' : t.noteId ?? 'other';

  @override
  void initState() {
    super.initState();
    widget.drag.addListener(_onDrag);
  }

  @override
  void didUpdateWidget(BlockDropOverlay old) {
    super.didUpdateWidget(old);
    if (old.drag != widget.drag) {
      old.drag.removeListener(_onDrag);
      widget.drag.addListener(_onDrag);
    }
  }

  @override
  void dispose() {
    widget.drag.removeListener(_onDrag);
    super.dispose();
  }

  Future<void> _onDrag() async {
    if (widget.drag.dragging == null) {
      if (mounted) setState(() => _hovered = null);
      return;
    }
    setState(() {});
    final targets = await widget.loadTargets();
    if (!mounted || widget.drag.dragging == null) return;
    setState(() => _targets = [...targets, const BlockDropTarget.other()]);
  }

  String? _hit(Offset global) {
    for (final t in _targets) {
      final box =
          _keys[_keyOf(t)]?.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (rect.contains(global)) return _keyOf(t);
    }
    return null;
  }

  void _onMove(PointerMoveEvent e) {
    if (widget.drag.dragging == null) return;
    final hit = _hit(e.position);
    if (hit != _hovered) setState(() => _hovered = hit);
  }

  void _onUp(PointerUpEvent e) {
    final block = widget.drag.dragging;
    if (block == null) return;
    final hit = _hit(e.position);
    if (hit == null) return;
    final target = _targets.firstWhere((t) => _keyOf(t) == hit);
    // Before the list's own drop: it must not reorder the block too.
    widget.drag.consume();
    setState(() => _hovered = null);
    widget.onDrop(block, target);
  }

  @override
  Widget build(BuildContext context) {
    final dragging = widget.drag.dragging != null;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 720;
          return Stack(
            children: [
              Positioned.fill(child: widget.child),
              if (dragging)
                wide
                    ? Positioned(
                      top: 12,
                      bottom: 12,
                      right: 12,
                      width: 250,
                      child: _panel(context, vertical: true),
                    )
                    : Positioned(
                      left: 8,
                      right: 8,
                      bottom: 8,
                      child: _panel(context, vertical: false),
                    ),
            ],
          );
        },
      ),
    );
  }

  Widget _panel(BuildContext context, {required bool vertical}) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    Widget tile(BlockDropTarget t) {
      final key = _keyOf(t);
      final hovered = _hovered == key;
      final label =
          t.out
              ? l10n.takeOutOfNote
              : t.isOther
              ? l10n.dropOtherNote
              : (t.title.trim().isEmpty ? l10n.untitled : t.title);
      return AnimatedContainer(
        key: _keys.putIfAbsent(key, GlobalKey.new),
        duration: const Duration(milliseconds: 120),
        margin: const EdgeInsets.symmetric(vertical: 3, horizontal: 3),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color:
              hovered
                  ? theme.colorScheme.primaryContainer
                  : theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color:
                hovered
                    ? theme.colorScheme.primary
                    : theme.colorScheme.outlineVariant,
            width: hovered ? 2 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              t.out
                  ? Icons.drive_file_move_outline
                  : t.isOther
                  ? Icons.search
                  : t.beside
                  ? Icons.vertical_split_outlined
                  : t.linked
                  ? Icons.link
                  : Icons.description_outlined,
              size: 18,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                key: ValueKey('drop-target-$key'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    }

    final tiles = [for (final t in _targets) tile(t)];
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(14),
      color: theme.colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          key: const ValueKey('block-drop-panel'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
              child: Text(
                l10n.dropOnNoteTitle,
                style: theme.textTheme.labelLarge,
              ),
            ),
            if (vertical)
              Flexible(child: ListView(shrinkWrap: true, children: tiles))
            else
              Wrap(children: tiles),
          ],
        ),
      ),
    );
  }
}
