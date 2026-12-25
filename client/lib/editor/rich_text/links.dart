part of '../rich_text_editor.dart';

/// Links between notes: followed, previewed (FR-5.16), shown as broken.
mixin _Links on _EditorBase, _Images, _Nesting, _Tables, _Media, _Completion, _Todos, _Voice, _Folding, _Find, _Outline, _Undo {
  /// Re-checks which `[[links]]` point to no note, shortly after typing stops.
  Timer? _linkStatusTimer;

  /// The inside of the `[[link]]` drawn under [global] in [block], or null.
  String? linkAtPoint(EditorBlock block, Offset global) {
    if (block.isCode) return null;
    final editable =
        block.focusNode.context?.findAncestorStateOfType<EditableTextState>();
    if (editable == null || !editable.mounted) return null;
    final render = editable.renderEditable;
    if (!render.attached || !render.hasSize) return null;
    final text = block.text;
    final links = BlockParser.parseLinks(text);
    if (links.isEmpty) return null;
    final local = render.globalToLocal(global);
    final offset = render.getPositionForPoint(global).offset;
    for (final link in links) {
      if (offset < link.start || offset > link.end) continue;
      final boxes = render.getBoxesForSelection(
        TextSelection(baseOffset: link.start, extentOffset: link.end),
      );
      if (boxes.any((b) => b.toRect().inflate(1).contains(local))) {
        return link.value.trim();
      }
    }
    return null;
  }

  void _onPointerHover(EditorBlock block, Offset global) {
    if (!previewOnHover) return;
    final link = linkAtPoint(block, global);
    final popup = _preview ??= LinkPreviewPopup(context: context);
    if (link == null || link.isEmpty) {
      popup.leave();
      return;
    }
    popup.hover(
      LinkPreviewTarget.link(link),
      global,
      onOpen: (_) => () => _onLinkTapped(link, beside: false),
      onOpenBeside:
          NotePanes.fits(context)
              ? (_) => () => _onLinkTapped(link, beside: true)
              : null,
    );
  }

  /// The `[[link]]` the caret or selection of [block] is in, or null.
  String? _linkAtCaret(EditorBlock block) {
    if (block.isCode) return null;
    final offset = block.selection.baseOffset;
    if (offset < 0) return null;
    return block.controller.linkTitleAtOffset(offset);
  }

  /// Marks the `[[links]]` that point to no note (FR-5.7). The note's own title
  /// counts as known: it may not be saved yet.
  @override
  Future<void> refreshLinkStatus() async {
    final links = {
      for (final b in editorBlocks)
        if (!b.isCode)
          for (final t in BlockParser.parseLinks(b.text))
            if (t.value.trim().isNotEmpty) t.value.trim(),
    };
    final ownTitle =
        editorBlocks.isEmpty
            ? ''
            : NoteTitles.normalize(editorBlocks.first.text);
    final unresolved = <String>{};
    final brokenHeadings = <String>{};
    if (links.isNotEmpty) {
      final titles = {for (final l in links) BlockParser.splitLink(l).title};
      final resolved = await LinkDatabase.instance.getNoteIdsByTitles(
        titles.toList(),
      );
      if (!mounted) return;
      final idOf = {
        for (final e in resolved.entries) NoteTitles.normalize(e.key): e.value,
      };
      final headingsOf = <String, List<OutlineHeading>>{};
      final db = await BlockDatabase.instance.database;
      for (final link in links) {
        final (:title, :heading) = BlockParser.splitLink(link);
        final key = NoteTitles.normalize(title);
        final own = key == ownTitle;
        if (!own && !idOf.containsKey(key)) {
          unresolved.add(NoteTitles.normalize(link));
          continue;
        }
        if (heading == null) continue;
        final List<OutlineHeading> list;
        if (own) {
          list = headings;
        } else {
          final id = idOf[key]!;
          list = headingsOf[id] ??= await NoteSections.headingsOf(db, id);
          if (!mounted) return;
        }
        if (NoteOutline.find(list, heading) == null) {
          brokenHeadings.add(NoteTitles.normalize(link));
        }
      }
    }
    for (final b in editorBlocks) {
      b.controller.unresolvedLinks = unresolved;
      b.controller.brokenHeadingLinks = brokenHeadings;
    }
  }

  /// [link] is the inside of the `[[...]]` tapped: a title, or a title and a
  /// heading (FR-5.15). A link to a heading of this very note scrolls to it.
  Future<void> _onLinkTapped(String link, {bool? beside}) async {
    // Read now: the key may be released before the note is found.
    final keyboard = HardwareKeyboard.instance;
    final openBeside =
        beside ?? (keyboard.isControlPressed || keyboard.isMetaPressed);
    final (:title, :heading) = BlockParser.splitLink(link);
    final ownTitle = editorBlocks.isEmpty ? '' : editorBlocks.first.text;
    if (heading != null &&
        NoteTitles.normalize(title) == NoteTitles.normalize(ownTitle)) {
      final target = NoteOutline.find(headings, heading);
      if (target != null) await scrollToBlock(target.blockId);
      return;
    }
    final noteId = await LinkDatabase.instance.getNoteIdByTitle(title);
    if (noteId != null) {
      widget.onNavigateToNote?.call(
        noteId,
        heading: heading,
        beside: openBeside,
      );
      return;
    }
    await _offerToCreateNote(title);
  }

  /// FR-5.7: activating an unresolved link offers to create the note, in the
  /// folder of the current note (the Inbox at the root), and opens it.
  Future<void> _offerToCreateNote(String title) async {
    final ownTitle = editorBlocks.isEmpty ? '' : editorBlocks.first.text;
    if (NoteTitles.normalize(title) == NoteTitles.normalize(ownTitle)) return;
    if (!mounted) return;

    final create = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(AppLocalizations.of(context).noteNotFound),
            content: Text(AppLocalizations.of(context).noteNotFoundBody(title)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(AppLocalizations.of(context).cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(AppLocalizations.of(context).create),
              ),
            ],
          ),
    );
    if (create != true || !mounted) return;

    final id = await CaptureService().createNote(
      title,
      parentId: widget.node.parentId,
    );
    await refreshLinkStatus();
    widget.onNavigateToNote?.call(id);
  }

  /// Rewrites `[[oldTitle]]` to `[[newTitle]]` in the blocks held in memory
  /// (FR-5.5), keeping the cursor where it was.
  /// The kept states are rewritten too: an undo must not bring back a link
  /// to a title that no longer exists.
  void renameLinkInBlocks(String oldTitle, String newTitle) {
    _changeQuietly(() {
      for (final block in editorBlocks) {
        final value = block.value;
        final text = BlockParser.renameLink(value.text, oldTitle, newTitle);
        if (text == value.text) continue;
        final offset = value.selection.baseOffset.clamp(0, text.length);
        block.controller.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: offset),
        );
      }
    });
    _history.rewrite(
      (text) => BlockParser.renameLink(text, oldTitle, newTitle),
    );
    refreshLinkStatus();
  }
}
