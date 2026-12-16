import 'dart:async';

import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/open_editors.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/daily_note_service.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:material_ui/material_ui.dart';

/// What an editor shown in a pane asks of the page holding it (FR-4.12).
abstract interface class PaneHost {
  /// Two panes are shown.
  bool get split;

  /// The pane of [editor] is the one in use.
  bool isActive(OpenEditor editor);
  void makeActive(OpenEditor editor);

  /// The note of the other pane, or null.
  String? otherNoteId(OpenEditor editor);

  /// A plain link: [noteId] replaces the note of [from]'s pane.
  Future<void> openHere(
    OpenEditor from,
    String noteId, {
    String? heading,
    String? blockId,
  });

  /// [noteId] in the other pane, or that pane focused when it shows it
  /// already (the same note is never edited twice at once).
  Future<void> openBeside(
    OpenEditor from,
    String noteId, {
    String? heading,
    String? blockId,
  });

  /// The close button of [from]'s pane: the other note stays, alone.
  Future<void> close(OpenEditor from);

  /// The note of [from] is gone (deleted by a merge or on another device):
  /// its pane closes without saving.
  Future<void> gone(OpenEditor from);
}

/// Two notes side by side on a wide window (FR-4.12): two full editors,
/// saved separately, with a draggable divider and a close button each.
/// Below [minWidth], or once a pane is closed, it gives way to plain note
/// pages: the note in use is shown, the other one back-navigation away.
class NotePanes extends StatefulWidget {
  const NotePanes({
    super.key,
    required this.left,
    required this.right,
    this.rightHeading,
    this.rightBlockId,
  });

  final BlockNode left;
  final BlockNode right;
  final String? rightHeading;
  final String? rightBlockId;

  /// Windows at least this wide can show two notes.
  static const minWidth = 1100.0;

  /// The narrowest a pane gets when the divider is dragged.
  static const minPaneWidth = 400.0;

  static const dividerWidth = 9.0;

  /// The width of the window: the panes give each editor a narrower
  /// [MediaQuery], so this reads the view itself.
  static double windowWidth(BuildContext context) {
    final view = View.of(context);
    return view.physicalSize.width / view.devicePixelRatio;
  }

  static bool fits(BuildContext context) => windowWidth(context) >= minWidth;

  static Route<void> route({
    required BlockNode left,
    required BlockNode right,
    String? rightHeading,
    String? rightBlockId,
  }) => MaterialPageRoute(
    builder:
        (_) => NotePanes(
          left: left,
          right: right,
          rightHeading: rightHeading,
          rightBlockId: rightBlockId,
        ),
  );

  /// A note on its own page.
  static Route<void> single(
    BlockNode note, {
    String? heading,
    String? blockId,
  }) => MaterialPageRoute(
    builder:
        (_) => Editor(
          node: note,
          scrollToHeading: heading,
          scrollToBlockId: blockId,
        ),
  );

  /// A note and its blocks as the database has them; null when it is gone.
  static Future<BlockNode?> load(String noteId) async {
    final block = await BlockDatabase.instance.getBlockById(noteId);
    // A daily note not written yet (#219).
    if (block == null) return DailyNoteService.instance.draftNode(noteId);
    final content = await BlockContentDatabase.instance.selectBlockContent(
      noteId,
    );
    final node = BlockNode.fromBlockAndContent(block, content);
    final children = await BlockDatabase.instance.getBlocksByNoteId(noteId);
    final contents = await BlockContentDatabase.instance.selectListBlockContent(
      children,
    );
    final byBlock = {for (final c in contents) c.blockId: c};
    node.children = [
      for (final b in children)
        BlockNode.fromBlockAndContent(b, byBlock[b.id]!),
    ];
    return node;
  }

  @override
  State<NotePanes> createState() => NotePanesState();
}

class _Pane {
  _Pane(this.node, {this.heading, this.blockId});

  final BlockNode node;
  final String? heading;
  final String? blockId;
  final GlobalKey key = GlobalKey();

  OpenEditor? get editor => key.currentState as OpenEditor?;
}

class NotePanesState extends State<NotePanes> implements PaneHost {
  late final List<_Pane> _panes = [
    _Pane(widget.left),
    _Pane(
      widget.right,
      heading: widget.rightHeading,
      blockId: widget.rightBlockId,
    ),
  ];

  /// The share of the width of the left pane.
  double _fraction = 0.5;

  /// The pane in use: the one opened last at first.
  int _active = 1;

  /// The page is giving way to plain note pages.
  bool _leaving = false;

  /// What the panes show, for tests.
  @visibleForTesting
  List<String> get noteIds => [for (final p in _panes) p.node.id];

  @visibleForTesting
  int get activeIndex => _active;

  int _indexOf(OpenEditor editor) =>
      _panes.indexWhere((p) => identical(p.editor, editor));

  @override
  bool get split => _panes.length == 2;

  @override
  bool isActive(OpenEditor editor) => _indexOf(editor) == _active;

  @override
  void makeActive(OpenEditor editor) {
    final i = _indexOf(editor);
    if (i < 0 || i == _active) return;
    setState(() => _active = i);
  }

  @override
  String? otherNoteId(OpenEditor editor) {
    final i = _indexOf(editor);
    if (i < 0 || !split) return null;
    return _panes[1 - i].node.id;
  }

  @override
  Future<void> openHere(
    OpenEditor from,
    String noteId, {
    String? heading,
    String? blockId,
  }) async {
    final i = _indexOf(from);
    if (i < 0) return;
    if (noteId == otherNoteId(from)) {
      return _focus(1 - i, heading: heading, blockId: blockId);
    }
    if (!await from.saveForLeaving()) return;
    final node = await NotePanes.load(noteId);
    if (node == null || !mounted) return;
    setState(() {
      _panes[i] = _Pane(node, heading: heading, blockId: blockId);
      _active = i;
    });
  }

  @override
  Future<void> openBeside(
    OpenEditor from,
    String noteId, {
    String? heading,
    String? blockId,
  }) async {
    final i = _indexOf(from);
    if (i < 0) return;
    if (noteId == from.noteId) {
      return from.reveal(heading: heading, blockId: blockId);
    }
    final j = 1 - i;
    if (noteId == _panes[j].node.id) {
      return _focus(j, heading: heading, blockId: blockId);
    }
    final other = _panes[j].editor;
    if (other != null && !await other.saveForLeaving()) return;
    final node = await NotePanes.load(noteId);
    if (node == null || !mounted) return;
    setState(() {
      _panes[j] = _Pane(node, heading: heading, blockId: blockId);
      _active = j;
    });
  }

  Future<void> _focus(int i, {String? heading, String? blockId}) async {
    setState(() => _active = i);
    final editor = _panes[i].editor;
    if (editor == null) return;
    OpenEditors.used(editor);
    if (heading != null || blockId != null) {
      await editor.reveal(heading: heading, blockId: blockId);
    }
  }

  @override
  Future<void> close(OpenEditor from) async {
    final i = _indexOf(from);
    if (i < 0 || _leaving) return;
    if (!await from.saveForLeaving()) return;
    await _keepOnly(1 - i);
  }

  @override
  Future<void> gone(OpenEditor from) async {
    final i = _indexOf(from);
    if (i < 0 || _leaving) return;
    await _keepOnly(1 - i);
  }

  /// Pane [i] stays, on its own page.
  Future<void> _keepOnly(int i) async {
    final keep = _panes[i];
    final editor = keep.editor;
    if (editor != null && !await editor.saveForLeaving()) return;
    final node = await NotePanes.load(keep.node.id) ?? keep.node;
    if (!mounted) return;
    _leaving = true;
    await Navigator.of(context).pushReplacement(NotePanes.single(node));
  }

  /// The window got narrower than [NotePanes.minWidth]: the note in use is
  /// shown, the other one back-navigation away.
  Future<void> _collapse() async {
    if (_leaving) return;
    _leaving = true;
    for (final p in _panes) {
      final editor = p.editor;
      if (editor != null && !await editor.saveForLeaving()) {
        _leaving = false;
        return;
      }
    }
    final front = await NotePanes.load(_panes[_active].node.id);
    final back = await NotePanes.load(_panes[1 - _active].node.id);
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (front == null || back == null) {
      final only = front ?? back;
      if (only == null) {
        navigator.pop();
      } else {
        unawaited(navigator.pushReplacement(NotePanes.single(only)));
      }
      return;
    }
    unawaited(navigator.pushReplacement(NotePanes.single(back)));
    unawaited(navigator.push(NotePanes.single(front)));
  }

  /// Back: both notes are saved, then the page goes.
  Future<void> _leave() async {
    for (final p in _panes) {
      final editor = p.editor;
      if (editor != null && !await editor.saveForLeaving()) return;
    }
    if (!mounted) return;
    _leaving = true;
    Navigator.of(context).pop();
  }

  Widget _pane(int i, double width, MediaQueryData media) {
    final pane = _panes[i];
    final active = i == _active && split;
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      child: Listener(
        onPointerDown: (_) {
          if (_active != i) setState(() => _active = i);
        },
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(
                color: active ? scheme.primary : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          // Each editor lays itself out for its pane, not the window.
          child: MediaQuery(
            data: media.copyWith(size: Size(width, media.size.height)),
            child: Editor(
              key: pane.key,
              node: pane.node,
              pane: this,
              scrollToHeading: pane.heading,
              scrollToBlockId: pane.blockId,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    if (!_leaving && NotePanes.windowWidth(context) < NotePanes.minWidth) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _collapse());
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        body: LayoutBuilder(
          builder: (context, constraints) {
            final total = constraints.maxWidth - NotePanes.dividerWidth;
            final min = NotePanes.minPaneWidth.clamp(0.0, total / 2);
            final left = (total * _fraction).clamp(min, total - min);
            return Row(
              children: [
                _pane(0, left, media),
                MouseRegion(
                  cursor: SystemMouseCursors.resizeColumn,
                  child: GestureDetector(
                    key: const ValueKey('pane-divider'),
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: (d) {
                      setState(() {
                        _fraction = ((left + d.delta.dx) / total).clamp(
                          min / total,
                          1 - min / total,
                        );
                      });
                    },
                    child: SizedBox(
                      width: NotePanes.dividerWidth,
                      child: Center(
                        child: VerticalDivider(
                          width: 1,
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                    ),
                  ),
                ),
                _pane(1, total - left, media),
              ],
            );
          },
        ),
      ),
    );
  }
}
