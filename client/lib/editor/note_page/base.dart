part of '../editor.dart';

/// A block as the database had it when the editor last loaded or saved it:
/// a save writes only the blocks that differ from it (sync design §5.7).
class _Saved {
  const _Saved(this.parentId, this.order, this.type, this.text);

  _Saved.of(BlockNode node)
    : this(
        node.parentId,
        node.order,
        node.type,
        node.blockContent.content ?? '',
      );

  /// The note for a top-level block, the block above for a nested one
  /// (FR-3.28): an indent alone is a change.
  final String? parentId;
  final double order;
  final BlockType type;
  final String text;

  bool same(BlockNode node) =>
      node.parentId == parentId &&
      node.order == order &&
      node.type == type &&
      (node.blockContent.content ?? '') == text;
}

/// What every part of the page of a note shares.
abstract class _NoteBase extends State<Editor> implements OpenEditor {
  /// The children as last loaded or saved, by id. A child not in it is new
  /// in this session; one in it but no longer in the note was deleted.
  late Map<String, _Saved> _baseline;

  /// The note's own content (its title) as last loaded or saved.
  String? _savedNoteContent;

  GlobalKey<RichTextEditorState> _editorKey = GlobalKey<RichTextEditorState>();

  /// Title as last saved; a change from a non-empty value is a rename (FR-5.5).
  late String _savedTitle;

  /// The note was deleted by a refactoring (a merge): never save it again.
  bool _deleted = false;

  /// A version of the note was kept at the first save of this session.
  bool _versionedThisSession = false;

  /// Bumped to rebuild the backlinks panel when coming back from another note.
  int _backlinksVersion = 0;

  final BlockDragController _drag = BlockDragController();

  /// A selection over several blocks was made with a finger (FR-3.34): the bar
  /// at the bottom is about it.
  final ValueNotifier<bool> _touchRange = ValueNotifier(false);

  /// The headings of the note (FR-4.13).
  final NoteOutline _outline = NoteOutline();

  @override
  String get noteId => widget.node.id;

  /// The note title as it will be saved: the first block's text, trimmed.
  String get _title {
    final children = widget.node.children ?? [];
    return (children.isNotEmpty ? children.first.blockContent.content : null)
            ?.trim() ??
        '';
  }

  /// Whether the note holds a block made by a newer version of the app: it
  /// is then shown read-only (FR-12.9, sync design §7.7).
  bool get _newer => NewerNoteView.holdsNewer(widget.node);

  static bool get _isPhone =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
}
